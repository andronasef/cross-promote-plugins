# Changelog

## 1.2.0

Needs a Cross Promote server 0.6.0 or newer for the new data. Older servers keep working without it.

- `getMoreApps`: a "More from us" list. No show limits, new order every time.
- `startSession`: which screen gets a card this time. One card in every 5 opens, at random, due until seen.
- `nextRewardedPromotion` and `recordOtherRewardedAd`: our own video in place of every third rewarded ad.
- How often cards and our videos appear is set in the dashboard, so it changes without an app update.
- `trailerUrl` on a promotion: its video ad, in the user's language or the closest one.
- Events say where the promotion was (`placement`), what was tapped (`element`), and how many times the user had seen it.
- `recordDismiss`, `recordVideoComplete`, and `appResumed` to report accidental taps.

## 1.1.0

- Show limits from the dashboard: each promoted app stops after its limit, or after the user taps it. Counted on the device, so pass a persistent storage.
- `sourceAppId` can be the app's package name or bundle ID.
- `categories`: choose which app categories to show. By default the server sends what is picked for the app in the dashboard.
- `PromotionItem.media`: screenshots, banners and videos of the promoted app.

## 1.0.0

- Initial release of `cross-promote-rn` pure headless React Native & Expo SDK.
- Support for pinned API v1 contract (`/api/v1/feed` and `/api/v1/events`).
- Offline resilience and SWR revalidation with `If-None-Match` HTTP 304 handling.
- Client-side defense-in-depth self-exclusion filtering (`target_app_id !== sourceAppId`).
- Fire-and-forget telemetry helpers (`recordImpression` and `recordClick`).
- Dual-casing tolerance for camelCase and snake_case properties.
