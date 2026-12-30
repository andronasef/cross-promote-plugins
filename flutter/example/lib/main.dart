import 'package:cross_promote_flutter/cross_promote_flutter.dart';

/// Concrete demonstration of integrating the headless CrossPromote SDK
/// into a Flutter application with custom native UI flows.
void main() {
  // 1. Initialize the SDK with your pinned base URL and host app ID
  CrossPromote.init(
    baseUrl: 'https://promo.myportfolio.com',
    sourceAppId: 'app_flutter_demo_001',
    cacheTtl: const Duration(hours: 1),
    deviceOs: 'ios',
    locale: 'en-US',
  );

  print('CrossPromote SDK Initialized successfully.');
}

/// Example helper illustrating custom UI presentation patterns.
class CrossPromoteUiDemo {
  /// Loads promotions using immediate SWR caching.
  static Future<List<PromotionItem>> loadPromotions() async {
    final items = await CrossPromote.getPromotions();
    print('Loaded ${items.length} eligible promotions for display.');
    return items;
  }

  /// Handles when a promotion card or banner becomes visible in the viewport.
  static void onPromotionVisible(PromotionItem item) {
    print('Reporting impression for campaign: ${item.campaignId}');
    CrossPromote.recordImpression(
      campaignId: item.campaignId,
      targetAppId: item.targetAppId,
    );
  }

  /// Handles user tap / interaction on a house ad.
  static void onPromotionTapped(PromotionItem item) {
    print('Reporting click for campaign: ${item.campaignId} -> ${item.clickUrl}');
    CrossPromote.recordClick(
      campaignId: item.campaignId,
      targetAppId: item.targetAppId,
    );
  }
}
