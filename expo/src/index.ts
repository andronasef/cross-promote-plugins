import { CrossPromoteClient } from './client.js';
import type {
  CrossPromoteConfig,
  GetPromotionsOptions,
  PromotionItem,
  RecordTelemetryOptions,
  CrossPromoteStorage,
} from './types.js';

export * from './types.js';
export * from './url-helper.js';
export * from './storage.js';
export { CrossPromoteClient };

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

  /**
   * Clears stored cache for the current host app.
   */
  static async clearCache(): Promise<void> {
    return this.client.clearCache();
  }
}
