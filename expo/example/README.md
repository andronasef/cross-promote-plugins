# CrossPromote React Native Example

This example demonstrates how to integrate the pure headless `cross-promote-rn` package in a React Native / Expo application.

## Key Integration Patterns

1. **Initialization (`App.tsx`)**:
   ```typescript
   CrossPromote.init({
     baseUrl: 'https://promo.myportfolio.com',
     sourceAppId: 'app_rn_demo_001',
   });
   ```

2. **Fetching Promotions with SWR**:
   ```typescript
   const promotions = await CrossPromote.getPromotions();
   ```

3. **Telemetry Tracking**:
   - `CrossPromote.recordImpression(...)` when a card enters the viewport or mounts (`onLayout`).
   - `CrossPromote.recordClick(...)` when the user taps the action button, followed by opening `promo.clickUrl` via `Linking.openURL`.
