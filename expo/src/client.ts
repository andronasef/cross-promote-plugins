import type {
  EventType,
  CrossPromoteConfig,
  GetPromotionsOptions,
  PromotionItem,
  RecordTelemetryOptions,
  ShowRules,
  CrossPromoteStorage,
  VideoEventOptions,
} from './types.js';
import { normalizeBaseUrl, buildFeedUrl, buildEventsUrl } from './url-helper.js';
import {
  resolveStorage,
  serializeCache,
  deserializeCache,
  mayShow,
  noteShown,
  type CachedFeedPayload,
  type SeenApps,
} from './storage.js';

/** Placement name of the "More from us" page. Showings there do not count toward the limits. */
export const PLACEMENT_MORE = 'more';
/** Placement name of our video in place of a rewarded ad. */
export const PLACEMENT_REWARDED = 'rewarded';

/** open = opens in the current round, pick = the open that gets a card, rewarded = other rewarded ads since ours. */
type Pace = { open?: number; pick?: number; seen?: boolean; rewarded?: number };

const DAY = 86_400_000;

/** Set by React Native: true in a development build. */
declare const __DEV__: boolean | undefined;

interface PromoteEvent {
  type: EventType;
  targetAppId?: string;
  placement?: string;
  element?: string;
  shows?: number;
  seconds?: number;
  apps?: number;
}

/**
 * The images worth saving for one app: its icon, the trailer's cover when the trailer comes first, then its first
 * pictures. Banners only when there is nothing else.
 */
function imagesOf(promo: PromotionItem, screenshots: number): string[] {
  const media = (banner: boolean) =>
    promo.media
      .filter((m) => (m.type === 'banner') === banner)
      .map((m) => (m.type === 'video' ? m.thumbnailUrl : m.url));
  let shots = media(false).filter(Boolean);
  if (!shots.length) shots = media(true);
  if (!shots.length) shots = [promo.creativeUrl ?? null];
  return [promo.iconUrl, promo.trailerFirst ? promo.trailerPosterUrl : null, ...shots.slice(0, screenshots)].filter(
    (url): url is string => !!url
  );
}

const randomInt = (max: number) => Math.floor(Math.random() * max);

function shuffled<T>(items: T[]): T[] {
  const list = [...items];
  for (let i = list.length - 1; i > 0; i--) {
    const j = randomInt(i + 1);
    [list[i], list[j]] = [list[j], list[i]];
  }
  return list;
}

export class CrossPromoteClient {
  readonly config: CrossPromoteConfig;
  private readonly storage: CrossPromoteStorage;
  private readonly seenKey: string;
  private readonly paceKey: string;
  private readonly refreshing = new Map<string, Promise<CachedFeedPayload | null>>();
  private readonly names = new Map<string, string>();
  private readonly campaigns = new Map<string, string>();
  private seen?: Promise<SeenApps>;
  private pace?: Promise<Pace>;
  private cardPlacement: string | null = null;
  private lastClick?: { at: number; options: RecordTelemetryOptions };

  constructor(config: CrossPromoteConfig, customStorage?: CrossPromoteStorage) {
    this.config = {
      ...config,
      baseUrl: normalizeBaseUrl(config.baseUrl),
      cacheTtlMs: config.cacheTtlMs ?? DAY,
      timeoutMs: config.timeoutMs ?? 5000,
    };
    this.storage = resolveStorage(customStorage);
    this.seenKey = `cp_seen_v1_${this.config.sourceAppId}`;
    this.paceKey = `cp_pace_v1_${this.config.sourceAppId}`;
  }

  private cacheKey(more: boolean): string {
    return `cp_feed_v1_${this.config.sourceAppId}${more ? '_more' : ''}`;
  }

  static generateEventId(): string {
    const rand = Math.floor(Math.random() * 1000000)
      .toString()
      .padStart(6, '0');
    return `cp_${Date.now()}_${rand}`;
  }

  /**
   * Normalizes incoming raw API JSON items into typed PromotionItem objects
   * supporting both camelCase and snake_case properties.
   */
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  static normalizePromotion(raw: any): PromotionItem {
    const id = String(raw.id ?? raw.campaign_id ?? raw.campaignId ?? '');
    const campaignId = String(raw.campaign_id ?? raw.campaignId ?? raw.id ?? '');
    const targetAppId = String(raw.target_app_id ?? raw.targetAppId ?? '');
    const title = String(raw.title ?? '');
    const tagline = (raw.tagline as string) || null;
    const description = (raw.description as string) || null;
    const iconUrl = (raw.icon_url ?? raw.iconUrl ?? null) as string | null;
    const creativeUrl = (raw.creative_url ?? raw.creativeUrl ?? null) as string | null;
    const media = (Array.isArray(raw.media) ? raw.media : []).map(
      // eslint-disable-next-line @typescript-eslint/no-explicit-any
      (m: any) => ({ type: m.type, url: m.url, thumbnailUrl: m.thumbnail_url ?? m.thumbnailUrl ?? null })
    );
    const trailerUrl = (raw.trailer_url ?? raw.trailerUrl ?? null) as string | null;
    const trailerYoutubeUrl = (raw.trailer_youtube_url ?? raw.trailerYoutubeUrl ?? null) as string | null;
    const trailerYoutubeLandscapeUrl = (raw.trailer_youtube_landscape_url ?? raw.trailerYoutubeLandscapeUrl ?? null) as string | null;
    const trailerPosterUrl = (raw.trailer_poster_url ?? raw.trailerPosterUrl ?? null) as string | null;
    const trailerFirst = (raw.trailer_first ?? raw.trailerFirst) === true;
    const primary = raw.primary !== false;
    const category = (raw.category as string) || null;
    const clickUrl = String(raw.click_url ?? raw.clickUrl ?? '');

    const rawStores = raw.store_urls ?? raw.storeUrls ?? {};
    const storeUrls = {
      ios: rawStores.ios || null,
      android: rawStores.android || null,
      web: rawStores.web || null,
    };

    return {
      id,
      campaignId,
      targetAppId,
      title,
      tagline,
      description,
      iconUrl,
      creativeUrl,
      media,
      trailerUrl,
      trailerYoutubeUrl,
      trailerYoutubeLandscapeUrl,
      trailerPosterUrl,
      trailerFirst,
      primary,
      category,
      clickUrl,
      storeUrls,

      // Dual casing aliases
      campaign_id: campaignId,
      target_app_id: targetAppId,
      icon_url: iconUrl,
      creative_url: creativeUrl,
      click_url: clickUrl,
      store_urls: storeUrls,
    };
  }

  /**
   * Strictly enforces client-side self-exclusion (RN-04).
   */
  private filterSelfExclusion(items: PromotionItem[]): PromotionItem[] {
    return items.filter((item) => item.targetAppId !== this.config.sourceAppId);
  }

  private loadSeen(): Promise<SeenApps> {
    return (this.seen ??= (async () => {
      try {
        return (JSON.parse((await this.storage.getItem(this.seenKey)) ?? '{}') as SeenApps) ?? {};
      } catch {
        return {};
      }
    })());
  }

  /** Updates what this user saw. Returns how many times they have seen the app. */
  private async remember(targetAppId: string, eventType: EventType, placement?: string): Promise<number> {
    const seen = await this.loadSeen();
    if (eventType === 'click') {
      (seen[targetAppId] ??= { at: [] }).clicked = true;
      await this.storage.setItem(this.seenKey, JSON.stringify(seen));
    } else if (eventType === 'impression' && placement !== PLACEMENT_MORE) {
      noteShown(seen, targetAppId, Date.now());
      await this.storage.setItem(this.seenKey, JSON.stringify(seen));
      if (placement && (placement === this.cardPlacement || placement === PLACEMENT_REWARDED)) {
        const pace = await this.loadPace();
        if (placement === PLACEMENT_REWARDED) pace.rewarded = 0;
        else pace.seen = true;
        await this.savePace();
      }
    }
    return seen[targetAppId]?.at.length ?? 0;
  }

  private loadPace(): Promise<Pace> {
    return (this.pace ??= (async () => {
      try {
        return (JSON.parse((await this.storage.getItem(this.paceKey)) ?? '{}') as Pace) ?? {};
      } catch {
        return {};
      }
    })());
  }

  private async savePace(): Promise<void> {
    try {
      await this.storage.setItem(this.paceKey, JSON.stringify(await this.loadPace()));
    } catch {
      // Pacing continues in memory
    }
  }

  private async cachedRules(): Promise<ShowRules | undefined> {
    try {
      return deserializeCache(await this.storage.getItem(this.cacheKey(false)))?.rules;
    } catch {
      return undefined;
    }
  }

  /**
   * Call once when the app opens. Returns the one placement, picked at random from `cardPlacements`,
   * that gets a card in this session, or null.
   *
   * One open in every N gets a card, at random. N is set in the dashboard (default 5, 0 = never); `every` overrides it. A card nobody saw stays due on the next opens, until
   * `recordImpression` is called with that placement. The first session never gets one.
   */
  async startSession(cardPlacements: string[], every?: number): Promise<string | null> {
    every ??= (await this.cachedRules())?.card_every ?? 5;
    const pick = 1 + randomInt(Math.max(1, every));
    const pace = await this.loadPace();
    this.cardPlacement = null;
    if (pace.open === undefined) {
      Object.assign(pace, { open: 0, pick, seen: false });
    } else {
      pace.open++;
      if (pace.open > every && pace.seen) Object.assign(pace, { open: 1, pick, seen: false });
      // min: the setting may have changed since the open was picked
      if (every > 0 && !pace.seen && pace.open >= Math.min(pace.pick ?? 1, every)) this.cardPlacement = cardPlacements[randomInt(cardPlacements.length)] ?? null;
    }
    await this.savePace();
    return this.cardPlacement;
  }

  /**
   * The promotion to show in place of the next rewarded ad, or null when it is AdMob's turn.
   *
   * Every Nth rewarded ad is ours (N is set in the dashboard, default 3, 0 = never; `every` overrides it), if an app with a trailer may still be shown. Calling this changes
   * nothing, so call it early and load the video. If the video fails, show AdMob; ours stays next.
   * With `screenshots`, an app without a trailer counts too, if it has screenshots: show them for 20 seconds instead.
   */
  async nextRewardedPromotion(every?: number, { screenshots = false } = {}): Promise<PromotionItem | null> {
    every ??= (await this.cachedRules())?.rewarded_every ?? 3;
    if (every <= 0 || ((await this.loadPace()).rewarded ?? 0) < every - 1) return null;
    const canShow = (p: PromotionItem) => p.trailerUrl || (screenshots && p.media.some((m) => m.type === 'screenshot'));
    return (await this.getPromotions()).find(canShow) ?? null;
  }

  /** Call after a rewarded ad that was not ours. */
  async recordOtherRewardedAd(): Promise<void> {
    const pace = await this.loadPace();
    pace.rewarded = (pace.rewarded ?? 0) + 1;
    await this.savePace();
  }

  /** Leaves out this app itself, and apps that reached the show limit or were tapped. */
  private async visible(feed: { promotions: PromotionItem[]; rules?: ShowRules }, more: boolean): Promise<PromotionItem[]> {
    for (const promo of feed.promotions) {
      this.names.set(promo.targetAppId, promo.title);
      this.campaigns.set(promo.targetAppId, promo.campaignId);
    }
    if (more) {
      // The user asked for this page: nothing is hidden, and each group gets a new order every time.
      const items = shuffled(this.filterSelfExclusion(feed.promotions));
      return [...items.filter((p) => p.primary !== false), ...items.filter((p) => p.primary === false)];
    }
    const seen = await this.loadSeen();
    const now = Date.now();
    return this.filterSelfExclusion(feed.promotions).filter((p) => mayShow(seen, p.targetAppId, feed.rules, now));
  }

  /**
   * The promotions to show now. Saved ones come back at once, also with no internet, and are refreshed
   * behind the scenes when older than `cacheTtlMs`.
   */
  async getPromotions(options?: GetPromotionsOptions): Promise<PromotionItem[]> {
    return this.load(false, options);
  }

  /**
   * Every app for a "More from us" page, in a new order each time, the closest ones first.
   * The show limits do not apply. Which apps it lists is set in the dashboard.
   */
  async getMoreApps(options?: GetPromotionsOptions): Promise<PromotionItem[]> {
    return this.load(true, options);
  }

  private async load(more: boolean, options?: GetPromotionsOptions): Promise<PromotionItem[]> {
    const cached = await this.read(more);
    if (cached && !options?.forceRefresh && cached.locale === (options?.locale ?? this.locale)) {
      const items = await this.visible(cached, more);
      if (!this.isFresh(cached)) void this.refresh(more, cached, options);
      return items;
    }

    // Nothing saved in this language yet. Without a connection, another language is better than nothing.
    const feed = (await this.refresh(more, options?.forceRefresh ? null : cached, options)) ?? cached;
    return feed ? this.visible(feed, more) : [];
  }

  private async read(more: boolean): Promise<CachedFeedPayload | null> {
    try {
      return deserializeCache(await this.storage.getItem(this.cacheKey(more)));
    } catch {
      return null;
    }
  }

  private isFresh(feed: CachedFeedPayload): boolean {
    // abs: the phone's clock may have been moved back
    return Math.abs(Date.now() - feed.cachedAt) < (this.config.cacheTtlMs ?? DAY);
  }

  /** Asks the server and saves the answer. null when that failed. Same requests at the same time are sent once. */
  private refresh(
    more: boolean,
    cached: CachedFeedPayload | null,
    options?: GetPromotionsOptions
  ): Promise<CachedFeedPayload | null> {
    const locale = options?.locale ?? this.locale;
    const key = JSON.stringify([more, locale, options?.limit, options?.os, options?.categories]);
    let running = this.refreshing.get(key);
    if (!running) {
      running = this.fetchFeed(more, cached, locale, options)
        .catch(() => null)
        .finally(() => this.refreshing.delete(key));
      this.refreshing.set(key, running);
    }
    return running;
  }

  private async fetchFeed(
    more: boolean,
    cached: CachedFeedPayload | null,
    locale: string | undefined,
    options?: GetPromotionsOptions
  ): Promise<CachedFeedPayload | null> {
    const result = await this.fetchNetwork(more, cached?.locale === locale ? cached?.etag : undefined, options);
    if (result.notModified && !cached) return null;
    const feed: CachedFeedPayload = result.notModified
      ? { ...cached!, cachedAt: Date.now() }
      : {
          promotions: this.filterSelfExclusion(result.promotions ?? []),
          rules: result.rules,
          etag: result.etag,
          locale,
          cachedAt: Date.now(),
        };
    try {
      await this.storage.setItem(this.cacheKey(more), serializeCache(feed));
    } catch {
      // Shown now, asked for again next time
    }
    return feed;
  }

  private localeOverride?: string;

  /** The language promotions are asked for when a call passes none: `setLocale`'s, or the config's. */
  get locale(): string | undefined {
    return this.localeOverride ?? this.config.locale;
  }

  /**
   * Call when the user changes the app's language. Later calls use it, and it gets the new language's promotions
   * and pictures ready at once. Then load the cards again: they come back in the new language.
   */
  setLocale(locale: string): Promise<void> {
    this.localeOverride = locale;
    return this.prefetch();
  }

  /**
   * Call once per app open, without waiting for it. Gets everything ready for a phone with no internet:
   * the cards, the "More from us" list, and their icons and first screenshots (with `prefetchImage`),
   * never videos. Asks the server only when `cacheTtlMs` has passed (default: once a day).
   */
  async prefetch(options?: { locale?: string }): Promise<void> {
    const feeds: CachedFeedPayload[] = [];
    for (const more of [false, true]) {
      const cached = await this.read(more);
      const current = cached && this.isFresh(cached) && cached.locale === (options?.locale ?? this.locale);
      const feed = current ? cached : ((await this.refresh(more, cached, options)) ?? cached);
      if (feed) feeds.push(feed);
    }
    const { prefetchImage, savedScreenshots = 4 } = this.config;
    if (!prefetchImage) return;
    const perApp = feeds.flatMap((feed) => feed.promotions.map((promo) => imagesOf(promo, savedScreenshots)));
    // One picture of every app before the second of any, so an interrupted download still helps all.
    const urls = new Set<string>();
    for (let i = 0; i <= savedScreenshots; i++) for (const list of perApp) if (list[i]) urls.add(list[i]);
    let failures = 0;
    for (const url of urls) {
      try {
        // The image library skips what it already has on disk
        if ((await prefetchImage(url)) === false) failures++;
      } catch {
        failures++;
      }
      if (failures >= 3) return; // No connection: the rest is tried on the next open
    }
  }

  private async fetchNetwork(
    more: boolean,
    cachedEtag?: string,
    options?: GetPromotionsOptions
  ): Promise<{ promotions?: PromotionItem[]; rules?: ShowRules; etag?: string; notModified?: boolean }> {
    const url = buildFeedUrl(this.config.baseUrl, this.config.sourceAppId, {
      os: options?.os ?? this.config.deviceOs,
      locale: options?.locale ?? this.locale,
      limit: options?.limit,
      categories: options?.categories ?? this.config.categories,
      view: more ? 'more' : undefined,
    });

    const headers: Record<string, string> = {
      Accept: 'application/json',
    };
    if (cachedEtag) {
      headers['If-None-Match'] = cachedEtag;
    }

    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), this.config.timeoutMs);

    try {
      const response = await fetch(url, {
        method: 'GET',
        headers,
        signal: controller.signal,
      });

      if (response.status === 304) {
        return { notModified: true };
      }

      if (response.ok) {
        const data = await response.json();
        // eslint-disable-next-line @typescript-eslint/no-explicit-any
        const rawItems = (data && Array.isArray((data as any).promotions) ? (data as any).promotions : []) as any[];
        const promotions = rawItems.map((item) => CrossPromoteClient.normalizePromotion(item));
        const etag = response.headers.get('etag') ?? response.headers.get('ETag') ?? undefined;

        // eslint-disable-next-line @typescript-eslint/no-explicit-any
        return { promotions, rules: (data as any)?.rules, etag };
      }

      throw new Error(`Feed request failed with status: ${response.status}`);
    } finally {
      clearTimeout(timer);
    }
  }

  /** The promotion is on screen. Counts as one showing, except on the "More from us" page. */
  recordImpression(options: RecordTelemetryOptions): void {
    this.record('impression', options);
  }

  /** The user tapped the promotion. */
  recordClick(options: RecordTelemetryOptions): void {
    this.lastClick = { at: Date.now(), options };
    this.record('click', options);
  }

  /** The user closed the promotion with the ×. */
  recordDismiss(options: RecordTelemetryOptions): void {
    this.record('dismiss', options);
  }

  /** The user watched the trailer to the end. */
  recordVideoComplete(options: RecordTelemetryOptions): void {
    this.record('video_complete', options);
  }

  /**
   * Our video started playing: in place of a rewarded ad by default, or as a card's App Preview (pass the card's
   * `placement` and `element: 'preview'`).
   */
  recordVideoStart(options: VideoEventOptions): void {
    this.record('video_start', this.videoEvent(options));
  }

  /** Our video was closed or scrolled away before the end, after `seconds`. */
  recordVideoClose(options: VideoEventOptions & { seconds: number }): void {
    this.record('video_close', this.videoEvent(options), options.seconds);
  }

  /** An app shown without a campaign has the campaign id `app-<its id>`. */
  private videoEvent(options: VideoEventOptions): RecordTelemetryOptions {
    const { targetAppId, element } = options;
    const campaignId = options.campaignId ?? this.campaigns.get(targetAppId) ?? `app-${targetAppId}`;
    return { campaignId, targetAppId, element, placement: options.placement ?? PLACEMENT_REWARDED };
  }

  /** The user opened the "More from us" page, listing `apps` apps. */
  recordMoreOpen(options: { apps: number }): void {
    void this.send({ type: 'more_open', placement: PLACEMENT_MORE, apps: options.apps }).catch(() => {});
  }

  /** Hands one event to `onEvent`. An error there is ignored. */
  private async tell(e: PromoteEvent): Promise<void> {
    if (!this.config.onEvent) return;
    const name = e.targetAppId && this.names.get(e.targetAppId);
    const parameters: Record<string, string | number> = {};
    const add = (key: string, value: string | number | undefined) => {
      if (value !== undefined && value !== '') parameters[key] = value;
    };
    add('target_app_id', e.targetAppId);
    add('target_app_name', name ? name.slice(0, 100) : undefined);
    add('placement', e.placement);
    add('element', e.element);
    add('shows', e.shows);
    add('seconds', e.seconds);
    add('apps', e.apps);
    try {
      await this.config.onEvent({ type: e.type, name: `cross_promote_${e.type}`, parameters });
    } catch {
      // The app's own analytics must not stop anything
    }
  }

  /**
   * Call when the app comes back to the front. Back within 5 seconds of a tap means the tap was
   * probably an accident, and is reported as such.
   */
  appResumed(): void {
    const click = this.lastClick;
    this.lastClick = undefined;
    if (click && Date.now() - click.at < 5000) this.record('quick_return', { ...click.options, eventId: undefined });
  }

  private record(eventType: EventType, options: RecordTelemetryOptions, seconds?: number): void {
    this.sendTelemetry(eventType, options, seconds).catch(() => {
      // Never throw telemetry errors to host app
    });
  }

  private async sendTelemetry(type: EventType, params: RecordTelemetryOptions, seconds?: number): Promise<void> {
    const { targetAppId, placement, element } = params;
    const shows = await this.remember(targetAppId, type, placement).catch(() => {
      // A storage failure must not stop telemetry
      return undefined;
    });
    await this.send({ type, targetAppId, placement, element, shows, seconds }, params);
  }

  /**
   * The only way out for an event: to `onEvent`, then to our server.
   * A development build sends nothing, so our own testing never gets into the numbers.
   */
  private async send(
    event: PromoteEvent,
    { campaignId, eventId, deviceOs }: Partial<RecordTelemetryOptions> = {}
  ): Promise<void> {
    if (typeof __DEV__ !== 'undefined' && __DEV__) {
      console.log(`CrossPromote: ${event.type} not sent (development build)`);
      return;
    }
    await this.tell(event);
    const url = buildEventsUrl(this.config.baseUrl);
    const payload = {
      events: [
        {
          event_id: eventId ?? CrossPromoteClient.generateEventId(),
          campaign_id: campaignId,
          source_app_id: this.config.sourceAppId,
          app_key: this.config.appKey || undefined,
          target_app_id: event.targetAppId,
          event_type: event.type,
          device_os: deviceOs ?? this.config.deviceOs ?? 'ios',
          placement: event.placement,
          element: event.element,
          shows: event.shows,
          seconds: event.seconds,
        },
      ],
    };

    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), this.config.timeoutMs);

    try {
      await fetch(url, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(payload),
        signal: controller.signal,
      });
    } finally {
      clearTimeout(timer);
    }
  }

  /** Clears the saved promotions. Images stay in the image cache; what this user already saw stays. */
  async clearCache(): Promise<void> {
    await this.storage.removeItem(this.cacheKey(false));
    await this.storage.removeItem(this.cacheKey(true));
  }
}

/**
 * The YouTube trailer that fits the screen: the landscape one when it is wider than tall, else the portrait one.
 * When that one is missing, the other. Null when the app has none.
 */
export function youtubeTrailer(
  promo: Pick<PromotionItem, 'trailerYoutubeUrl' | 'trailerYoutubeLandscapeUrl'>,
  landscape: boolean
): string | null {
  const { trailerYoutubeUrl: up, trailerYoutubeLandscapeUrl: wide } = promo;
  return (landscape ? wide ?? up : up ?? wide) ?? null;
}
