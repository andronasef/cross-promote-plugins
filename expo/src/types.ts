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
  /**
   * Video ad as a YouTube link, in the user's language or the closest one that has it.
   * Play it in a web view, with the screenshots when it does not start.
   */
  trailerYoutubeUrl?: string | null;
  /** A landscape version of `trailerYoutubeUrl`, when the app has one. Use `youtubeTrailer` to pick. */
  trailerYoutubeLandscapeUrl?: string | null;
  /** Still image shown in place of the trailer until it plays. Saved for offline use when `trailerFirst`. */
  trailerPosterUrl?: string | null;
  /**
   * Show the trailer as the first picture of the card, like a store's App Preview: playing by itself (muted)
   * on a card, waiting for a tap on the "More from us" page. Always false without a trailer.
   */
  trailerFirst?: boolean;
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
   * This app's key, from its page in the dashboard. The dashboard only counts events that carry it.
   * Pass it from the build (`EXPO_PUBLIC_...`), never write it in public code.
   */
  appKey?: string;

  /**
   * How long saved promotions are used before asking the server again, in ms (default: a day).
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

  /**
   * Saves one image in the disk cache of the app's image library, used by `prefetch`. With expo-image:
   * `(url) => Image.prefetch(url, 'disk')`, then draw with expo-image's `<Image>`. Without it images are not saved.
   */
  prefetchImage?: (url: string) => Promise<unknown> | unknown;

  /** How many screenshots of each app to save (default: 4, what fits on a card). */
  savedScreenshots?: number;

  /** Gets every event, for the analytics the app already has. Release builds only, like our own count. The list is in the README of the plugins repo. */
  onEvent?: (event: CrossPromoteEvent) => Promise<unknown> | unknown;
}

export type CrossPromoteEventType = EventType;

export interface CrossPromoteEvent {
  type: CrossPromoteEventType;
  /** Event name, e.g. `cross_promote_click`. Fits Firebase, Amplitude, Mixpanel and the others. */
  name: string;
  /**
   * Only text and whole numbers, texts at most 100 characters, nothing empty: `target_app_id`, `target_app_name`,
   * `placement`, `element`, `shows`, `seconds`, `apps`.
   */
  parameters: Record<string, string | number>;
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
  /** What was tapped: `button`, `icon`, `screenshot`, `preview`, `card`. */
  element?: string;
}

/** Where our video played: the rewarded ad by default, or a card's App Preview (`element: 'preview'`). */
export interface VideoEventOptions {
  targetAppId: string;
  /** Found by itself when left out. */
  campaignId?: string;
  /** The card's placement for an App Preview. Default `rewarded`. */
  placement?: string;
  element?: string;
}

export type EventType = 'impression' | 'click' | 'dismiss' | 'quick_return' | 'video_complete' | 'video_start' | 'video_close' | 'more_open';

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
