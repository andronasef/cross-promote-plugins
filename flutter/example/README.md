# CrossPromote Flutter Example

This example demonstrates how to integrate the pure headless `cross_promote` package in a Flutter application.

## Key Integration Patterns

1. **Initialization (`main.dart`)**:
   ```dart
   CrossPromote.init(
     baseUrl: 'https://promo.myportfolio.com',
     sourceAppId: 'app_flutter_demo_001',
   );
   ```

2. **Fetching Promotions with SWR**:
   ```dart
   final promotions = await CrossPromote.getPromotions();
   ```

3. **Telemetry Tracking**:
   - `CrossPromote.recordImpression(...)` when a card enters the viewport or bottom sheet opens.
   - `CrossPromote.recordClick(...)` when the user taps the action button, followed by launching `promotion.clickUrl`.
