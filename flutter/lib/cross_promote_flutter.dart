library cross_promote_flutter;

import 'package:http/http.dart' as http;

import 'src/client/cross_promote_client.dart';
import 'src/models/config.dart';
import 'src/models/promotion_item.dart';
import 'src/storage/storage_adapter.dart';

export 'src/client/cross_promote_client.dart';
export 'src/models/config.dart';
export 'src/models/promotion_item.dart';
export 'src/storage/storage_adapter.dart';
export 'src/utils/url_helper.dart';

/// Static entry-point for the CrossPromote Flutter/Dart SDK.
class CrossPromote {
  static CrossPromoteClient? _instance;

  /// Returns the current active client instance.
  /// Throws [StateError] if [init] has not been called.
  static CrossPromoteClient get client {
    final inst = _instance;
    if (inst == null) {
      throw StateError(
        'CrossPromote has not been initialized. Call CrossPromote.init() first.',
      );
    }
    return inst;
  }

  /// Whether the SDK has been initialized.
  static bool get isInitialized => _instance != null;

  /// Initializes the CrossPromote SDK singleton (FLUTTER-01).
  static void init({
    required String baseUrl,
    required String sourceAppId,
    Duration cacheTtl = const Duration(hours: 1),
    String? deviceOs,
    String? locale,
    List<String>? categories,
    Duration timeout = const Duration(seconds: 5),
    CrossPromoteStorage? storage,
    http.Client? httpClient,
  }) {
    final config = CrossPromoteConfig(
      baseUrl: baseUrl,
      sourceAppId: sourceAppId,
      cacheTtl: cacheTtl,
      deviceOs: deviceOs,
      locale: locale,
      categories: categories,
      timeout: timeout,
    );

    _instance?.dispose();
    _instance = CrossPromoteClient(
      config: config,
      storage: storage,
      httpClient: httpClient,
    );
  }

  /// Manually set or override the client instance (useful for unit testing).
  static void setMockClient(CrossPromoteClient client) {
    _instance?.dispose();
    _instance = client;
  }

  /// Resets the singleton state.
  static void reset() {
    _instance?.dispose();
    _instance = null;
  }

  /// Retrieves promotions with offline resilience & SWR background refresh (FLUTTER-02, FLUTTER-03).
  static Future<List<PromotionItem>> getPromotions({
    bool forceRefresh = false,
    int? limit,
    String? locale,
    String? os,
  }) {
    return client.getPromotions(
      forceRefresh: forceRefresh,
      limit: limit,
      locale: locale,
      os: os,
    );
  }

  /// Every app for a "More from us" page. See [CrossPromoteClient.getMoreApps].
  static Future<List<PromotionItem>> getMoreApps({bool forceRefresh = false, String? locale, String? os}) =>
      client.getMoreApps(forceRefresh: forceRefresh, locale: locale, os: os);

  /// The promotion is on screen. See [CrossPromoteClient.recordImpression].
  static void recordImpression({
    required String campaignId,
    required String targetAppId,
    String? eventId,
    String? deviceOs,
    String? placement,
  }) =>
      client.recordImpression(
        campaignId: campaignId,
        targetAppId: targetAppId,
        eventId: eventId,
        deviceOs: deviceOs,
        placement: placement,
      );

  /// The user tapped the promotion. See [CrossPromoteClient.recordClick].
  static void recordClick({
    required String campaignId,
    required String targetAppId,
    String? eventId,
    String? deviceOs,
    String? placement,
    String? element,
  }) =>
      client.recordClick(
        campaignId: campaignId,
        targetAppId: targetAppId,
        eventId: eventId,
        deviceOs: deviceOs,
        placement: placement,
        element: element,
      );

  /// The user closed the promotion with the ×.
  static void recordDismiss({required String campaignId, required String targetAppId, String? placement}) =>
      client.recordDismiss(campaignId: campaignId, targetAppId: targetAppId, placement: placement);

  /// The user watched the trailer to the end.
  static void recordVideoComplete({required String campaignId, required String targetAppId, String? placement}) =>
      client.recordVideoComplete(campaignId: campaignId, targetAppId: targetAppId, placement: placement);

  /// Call when the app comes back to the front. See [CrossPromoteClient.appResumed].
  static void appResumed() => client.appResumed();

  /// Call once when the app opens. See [CrossPromoteClient.startSession].
  static Future<String?> startSession(List<String> cardPlacements, {int? every}) =>
      client.startSession(cardPlacements, every: every);

  /// The promotion to show in place of the next rewarded ad. See [CrossPromoteClient.nextRewardedPromotion].
  static Future<PromotionItem?> nextRewardedPromotion({int? every}) => client.nextRewardedPromotion(every: every);

  /// Call after a rewarded ad that was not ours.
  static Future<void> recordOtherRewardedAd() => client.recordOtherRewardedAd();

  /// Clears stored cached promotions for the current source app.
  static Future<void> clearCache() {
    return client.clearCache();
  }
}
