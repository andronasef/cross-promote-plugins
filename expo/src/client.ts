import type {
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

export class CrossPromoteClient {
  readonly config: CrossPromoteConfig;
  private readonly storage: CrossPromoteStorage;
  private readonly cacheKey: string;
  private readonly seenKey: string;
  private seen?: Promise<SeenApps>;

  constructor(config: CrossPromoteConfig, customStorage?: CrossPromoteStorage) {
    this.config = {
      ...config,
      baseUrl: normalizeBaseUrl(config.baseUrl),
      cacheTtlMs: config.cacheTtlMs ?? 3600000,
      timeoutMs: config.timeoutMs ?? 5000,
    };
    this.storage = resolveStorage(customStorage);
    this.cacheKey = `cp_feed_v1_${this.config.sourceAppId}`;
    this.seenKey = `cp_seen_v1_${this.config.sourceAppId}`;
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

  private async remember(targetAppId: string, eventType: 'impression' | 'click'): Promise<void> {
    const seen = await this.loadSeen();
    if (eventType === 'click') (seen[targetAppId] ??= { at: [] }).clicked = true;
    else noteShown(seen, targetAppId, Date.now());
    await this.storage.setItem(this.seenKey, JSON.stringify(seen));
  }

  /** Leaves out this app itself, and apps that reached the show limit or were tapped. */
  private async visible(feed: { promotions: PromotionItem[]; rules?: ShowRules }): Promise<PromotionItem[]> {
    const seen = await this.loadSeen();
    const now = Date.now();
    return this.filterSelfExclusion(feed.promotions).filter((p) => mayShow(seen, p.targetAppId, feed.rules, now));
  }

  /**
   * Fetches promotions with offline resilience & SWR (RN-02, RN-03).
   */
  async getPromotions(options?: GetPromotionsOptions): Promise<PromotionItem[]> {
    let cached: CachedFeedPayload | null = null;
    try {
      const raw = await this.storage.getItem(this.cacheKey);
      cached = deserializeCache(raw);
    } catch {
      // Ignore cache read failures
    }

    if (cached && !options?.forceRefresh) {
      const safeCached = await this.visible(cached);

      // Trigger background revalidation (SWR)
      this.revalidate(cached.etag, options).catch(() => {
        // Silent error in background SWR
      });

      return safeCached;
    }

    // Network fetch
    try {
      const result = await this.fetchNetwork(
        options?.forceRefresh ? undefined : cached?.etag,
        options
      );

      if (result.notModified && cached) {
        return this.visible(cached);
      }

      if (result.promotions) {
        const safeItems = this.filterSelfExclusion(result.promotions);
        const newCache: CachedFeedPayload = {
          promotions: safeItems,
          rules: result.rules,
          etag: result.etag,
          cachedAt: Date.now(),
        };
        await this.storage.setItem(this.cacheKey, serializeCache(newCache));
        return this.visible(newCache);
      }
    } catch {
      // Fallback to cached promotions on network error
      if (cached) {
        return this.visible(cached);
      }
    }

    return [];
  }

  private async revalidate(cachedEtag?: string, options?: GetPromotionsOptions): Promise<void> {
    try {
      const result = await this.fetchNetwork(cachedEtag, options);
      if (result.promotions) {
        const safeItems = this.filterSelfExclusion(result.promotions);
        const newCache: CachedFeedPayload = {
          promotions: safeItems,
          rules: result.rules,
          etag: result.etag,
          cachedAt: Date.now(),
        };
        await this.storage.setItem(this.cacheKey, serializeCache(newCache));
      }
    } catch {
      // Silent error during background SWR
    }
  }

  private async fetchNetwork(
    cachedEtag?: string,
    options?: GetPromotionsOptions
  ): Promise<{ promotions?: PromotionItem[]; rules?: ShowRules; etag?: string; notModified?: boolean }> {
    const url = buildFeedUrl(this.config.baseUrl, this.config.sourceAppId, {
      os: options?.os ?? this.config.deviceOs,
      locale: options?.locale ?? this.config.locale,
      limit: options?.limit,
      categories: options?.categories ?? this.config.categories,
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

  /**
   * Fire-and-forget impression telemetry dispatch (RN-05).
   */
  recordImpression(options: RecordTelemetryOptions): void {
    this.sendTelemetry({
      ...options,
      eventType: 'impression',
    }).catch(() => {
      // Never throw telemetry errors to host app
    });
  }

  /**
   * Fire-and-forget click telemetry dispatch (RN-05).
   */
  recordClick(options: RecordTelemetryOptions): void {
    this.sendTelemetry({
      ...options,
      eventType: 'click',
    }).catch(() => {
      // Never throw telemetry errors to host app
    });
  }

  private async sendTelemetry(params: {
    campaignId: string;
    targetAppId: string;
    eventType: 'impression' | 'click';
    eventId?: string;
    deviceOs?: 'ios' | 'android' | 'desktop';
  }): Promise<void> {
    await this.remember(params.targetAppId, params.eventType).catch(() => {
      // A storage failure must not stop telemetry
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
          event_type: params.eventType,
          device_os: deviceOs,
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
    await this.storage.removeItem(this.cacheKey);
  }
}
