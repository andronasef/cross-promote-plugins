import type {
  EventType,
  CrossPromoteConfig,
  GetPromotionsOptions,
  PromotionItem,
  RecordTelemetryOptions,
  ShowRules,
  CrossPromoteStorage,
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
  private seen?: Promise<SeenApps>;
  private pace?: Promise<Pace>;
  private cardPlacement: string | null = null;
  private lastClick?: { at: number; options: RecordTelemetryOptions };

  constructor(config: CrossPromoteConfig, customStorage?: CrossPromoteStorage) {
    this.config = {
      ...config,
      baseUrl: normalizeBaseUrl(config.baseUrl),
      cacheTtlMs: config.cacheTtlMs ?? 3600000,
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
   */
  async nextRewardedPromotion(every?: number): Promise<PromotionItem | null> {
    every ??= (await this.cachedRules())?.rewarded_every ?? 3;
    if (every <= 0 || ((await this.loadPace()).rewarded ?? 0) < every - 1) return null;
    return (await this.getPromotions()).find((p) => p.trailerUrl) ?? null;
  }

  /** Call after a rewarded ad that was not ours. */
  async recordOtherRewardedAd(): Promise<void> {
    const pace = await this.loadPace();
    pace.rewarded = (pace.rewarded ?? 0) + 1;
    await this.savePace();
  }

  /** Leaves out this app itself, and apps that reached the show limit or were tapped. */
  private async visible(feed: { promotions: PromotionItem[]; rules?: ShowRules }, more: boolean): Promise<PromotionItem[]> {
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
   * Fetches promotions with offline resilience & SWR (RN-02, RN-03).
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
    let cached: CachedFeedPayload | null = null;
    try {
      const raw = await this.storage.getItem(this.cacheKey(more));
      cached = deserializeCache(raw);
    } catch {
      // Ignore cache read failures
    }

    if (cached && !options?.forceRefresh) {
      const safeCached = await this.visible(cached, more);

      // Trigger background revalidation (SWR)
      this.revalidate(more, cached.etag, options).catch(() => {
        // Silent error in background SWR
      });

      return safeCached;
    }

    // Network fetch
    try {
      const result = await this.fetchNetwork(
        more,
        options?.forceRefresh ? undefined : cached?.etag,
        options
      );

      if (result.notModified && cached) {
        return this.visible(cached, more);
      }

      if (result.promotions) {
        const safeItems = this.filterSelfExclusion(result.promotions);
        const newCache: CachedFeedPayload = {
          promotions: safeItems,
          rules: result.rules,
          etag: result.etag,
          cachedAt: Date.now(),
        };
        await this.storage.setItem(this.cacheKey(more), serializeCache(newCache));
        return this.visible(newCache, more);
      }
    } catch {
      // Fallback to cached promotions on network error
      if (cached) {
        return this.visible(cached, more);
      }
    }

    return [];
  }

  private async revalidate(more: boolean, cachedEtag?: string, options?: GetPromotionsOptions): Promise<void> {
    try {
      const result = await this.fetchNetwork(more, cachedEtag, options);
      if (result.promotions) {
        const safeItems = this.filterSelfExclusion(result.promotions);
        const newCache: CachedFeedPayload = {
          promotions: safeItems,
          rules: result.rules,
          etag: result.etag,
          cachedAt: Date.now(),
        };
        await this.storage.setItem(this.cacheKey(more), serializeCache(newCache));
      }
    } catch {
      // Silent error during background SWR
    }
  }

  private async fetchNetwork(
    more: boolean,
    cachedEtag?: string,
    options?: GetPromotionsOptions
  ): Promise<{ promotions?: PromotionItem[]; rules?: ShowRules; etag?: string; notModified?: boolean }> {
    const url = buildFeedUrl(this.config.baseUrl, this.config.sourceAppId, {
      os: options?.os ?? this.config.deviceOs,
      locale: options?.locale ?? this.config.locale,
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
   * Call when the app comes back to the front. Back within 5 seconds of a tap means the tap was
   * probably an accident, and is reported as such.
   */
  appResumed(): void {
    const click = this.lastClick;
    this.lastClick = undefined;
    if (click && Date.now() - click.at < 5000) this.record('quick_return', { ...click.options, eventId: undefined });
  }

  private record(eventType: EventType, options: RecordTelemetryOptions): void {
    this.sendTelemetry(eventType, options).catch(() => {
      // Never throw telemetry errors to host app
    });
  }

  private async sendTelemetry(eventType: EventType, params: RecordTelemetryOptions): Promise<void> {
    const shows = await this.remember(params.targetAppId, eventType, params.placement).catch(() => {
      // A storage failure must not stop telemetry
      return undefined;
    });
    const url = buildEventsUrl(this.config.baseUrl);
    const eventId = params.eventId ?? CrossPromoteClient.generateEventId();
    const deviceOs = params.deviceOs ?? this.config.deviceOs ?? 'ios';

    const payload = {
      events: [
        {
          event_id: eventId,
          campaign_id: params.campaignId,
          source_app_id: this.config.sourceAppId,
          target_app_id: params.targetAppId,
          event_type: eventType,
          device_os: deviceOs,
          placement: params.placement,
          element: params.element,
          shows,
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

  async clearCache(): Promise<void> {
    await this.storage.removeItem(this.cacheKey(false));
    await this.storage.removeItem(this.cacheKey(true));
  }
}
