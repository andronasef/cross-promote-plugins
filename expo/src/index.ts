import { CrossPromoteClient } from './client.js';
import type {
  CrossPromoteConfig,
  GetPromotionsOptions,
  PromotionItem,
  RecordTelemetryOptions,
  CrossPromoteStorage,
  VideoEventOptions,
} from './types.js';

export * from './types.js';
export * from './url-helper.js';
export * from './storage.js';
export { CrossPromoteClient, PLACEMENT_MORE, PLACEMENT_REWARDED, youtubeTrailer } from './client.js';

/**
 * Static facade for the Cross-Promote React Native & Expo SDK.
 */
export class CrossPromote {
  private static _client: CrossPromoteClient | null = null;

  static get client(): CrossPromoteClient {
    if (!this._client) {
      throw new Error(
        'CrossPromote is not initialized. Please call CrossPromote.init() first.'
      );
    }
    return this._client;
  }

  static get isInitialized(): boolean {
    return this._client !== null;
  }

  /**
   * Initializes the CrossPromote SDK singleton (RN-01).
   */
  static init(config: CrossPromoteConfig, storage?: CrossPromoteStorage): CrossPromoteClient {
    this._client = new CrossPromoteClient(config, storage);
    return this._client;
  }

  static reset(): void {
    this._client = null;
  }

  /**
   * Fetches promotions with offline resilience & SWR (RN-02, RN-03).
   */
  static async getPromotions(options?: GetPromotionsOptions): Promise<PromotionItem[]> {
    return this.client.getPromotions(options);
  }

  /**
   * Records an ad impression asynchronously without blocking UI threads (RN-05).
   */
  static recordImpression(options: RecordTelemetryOptions): void {
    this.client.recordImpression(options);
  }

  /**
   * Records an ad click asynchronously without blocking UI navigation (RN-05).
   */
  static recordClick(options: RecordTelemetryOptions): void {
    this.client.recordClick(options);
  }

  /** Call once per app open: saves promotions and images for offline use. */
  /** The user changed the app's language: later calls use it, and its promotions and pictures get ready. */
  static async setLocale(locale: string): Promise<void> {
    return this.client.setLocale(locale);
  }

  static async prefetch(options?: { locale?: string }): Promise<void> {
    return this.client.prefetch(options);
  }

  /** Our video started. Goes to the app's analytics only. */
  static recordVideoStart(options: VideoEventOptions): void {
    this.client.recordVideoStart(options);
  }

  /** Our video was closed before the end. Goes to the app's analytics only. */
  static recordVideoClose(options: VideoEventOptions & { seconds: number }): void {
    this.client.recordVideoClose(options);
  }

  /** The "More from us" page opened. Goes to the app's analytics only. */
  static recordMoreOpen(options: { apps: number }): void {
    this.client.recordMoreOpen(options);
  }

  /** Every app for a "More from us" page, in a new order each time. The show limits do not apply. */
  static async getMoreApps(options?: GetPromotionsOptions): Promise<PromotionItem[]> {
    return this.client.getMoreApps(options);
  }

  /** The user closed the promotion with the ×. */
  static recordDismiss(options: RecordTelemetryOptions): void {
    this.client.recordDismiss(options);
  }

  /** The user watched the trailer to the end. */
  static recordVideoComplete(options: RecordTelemetryOptions): void {
    this.client.recordVideoComplete(options);
  }

  /** Call when the app comes back to the front, to catch accidental taps. */
  static appResumed(): void {
    this.client.appResumed();
  }

  /** Call once when the app opens: the placement that gets a card in this session, or null. */
  static async startSession(cardPlacements: string[], every?: number): Promise<string | null> {
    return this.client.startSession(cardPlacements, every);
  }

  /** The promotion to show in place of the next rewarded ad, or null when it is AdMob's turn. */
  static async nextRewardedPromotion(every?: number, options?: { screenshots?: boolean }): Promise<PromotionItem | null> {
    return this.client.nextRewardedPromotion(every, options);
  }

  /** Call after a rewarded ad that was not ours. */
  static async recordOtherRewardedAd(): Promise<void> {
    return this.client.recordOtherRewardedAd();
  }

  /**
   * Clears stored cache for the current host app.
   */
  static async clearCache(): Promise<void> {
    return this.client.clearCache();
  }
}
