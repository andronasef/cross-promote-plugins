export interface StoreUrls {
  ios?: string | null;
  android?: string | null;
  web?: string | null;
}

/** A screenshot, banner or video of the promoted app, already filtered for this device's platform. */
export interface PromotionMedia {
  type: 'screenshot' | 'banner' | 'video';
  url: string;
  /** Still image to show before a video plays. */
  thumbnailUrl: string | null;
}

export interface PromotionItem {
  id: string;
  campaignId: string;
  targetAppId: string;
  title: string;
  tagline?: string | null;
  description?: string | null;
  iconUrl?: string | null;
  creativeUrl?: string | null;
  /** Screenshots, banners and videos in display order. Empty when the app has none. */
  media: PromotionMedia[];
  /** Video ad as a direct file, in the user's language or the closest one that has it. */
  trailerUrl?: string | null;
  /** `false` only in the "More from us" list, for apps shown because it lists all apps. */
  primary?: boolean;
  category?: string | null;
  clickUrl: string;
  storeUrls: StoreUrls;

  // Dual casing aliases for developer convenience
  campaign_id: string;
  target_app_id: string;
  icon_url?: string | null;
  creative_url?: string | null;
  click_url: string;
  store_urls: StoreUrls;
}

export interface CrossPromoteConfig {
  /**
   * Base API URL of your My Cross-Promote server (e.g. `https://promo.myportfolio.com`).
   * Can be passed with or without trailing `/api/v1`.
   */
  baseUrl: string;

  /**
   * This app's ID in the dashboard, or its Android package name / iOS bundle ID.
   */
  sourceAppId: string;

  /**
   * Local cache duration in milliseconds (default: 3,600,000 ms / 1 hour).
   */
  cacheTtlMs?: number;

  /**
   * Target mobile platform ('ios' | 'android' | 'desktop').
   */
  deviceOs?: 'ios' | 'android' | 'desktop';

  /**
   * BCP-47 locale tag (e.g. 'en-US', 'ar-SA').
   */
  locale?: string;

  /**
   * Categories to show promotions from (e.g. `['Games']`). Default: what is picked for this app in the dashboard, which can change without an app update.
   */
  categories?: string[];

  /**
   * HTTP request timeout in milliseconds (default: 5,000 ms).
   */
  timeoutMs?: number;
}

export interface GetPromotionsOptions {
  /**
   * If true, bypasses the local cache and forces a network fetch.
   */
  forceRefresh?: boolean;

  /**
   * Max items to retrieve (clamped between 1 and 50).
   */
  limit?: number;

  /**
   * Override device locale for this request.
   */
  locale?: string;

  /**
   * Categories to show promotions from (e.g. `['Games']`). Default: the value given to `init`.
   */
  categories?: string[];

  /**
   * Override OS platform for this request.
   */
  os?: 'ios' | 'android' | 'desktop';
}

export interface RecordTelemetryOptions {
  campaignId: string;
  targetAppId: string;
  eventId?: string;
  deviceOs?: 'ios' | 'android' | 'desktop';
  /** Where in the app, e.g. `discover`. Use `more` for the "More from us" page and `rewarded` for our rewarded video. */
  placement?: string;
  /** What was tapped: `button`, `icon`, `screenshot`, `card`. */
  element?: string;
}

export type EventType = 'impression' | 'click' | 'dismiss' | 'quick_return' | 'video_complete';

export interface CrossPromoteStorage {
  getItem(key: string): Promise<string | null> | string | null;
  setItem(key: string, value: string): Promise<void> | void;
  removeItem(key: string): Promise<void> | void;
}

/** Limits set in the dashboard for this app. The SDK applies them, so the host app has nothing to do. */
export interface ShowRules {
  /** Times one user sees each promoted app. null = no limit. */
  max_shows: number | null;
  /** The limit counts the last N days. null = forever. */
  per_days: number | null;
  /** Stop showing an app the user already tapped. */
  stop_after_click: boolean;
  /** One card in every N app opens. Default 5, 0 = never. */
  card_every?: number;
  /** Every Nth rewarded ad is our own trailer. Default 3, 0 = never. */
  rewarded_every?: number;
}
