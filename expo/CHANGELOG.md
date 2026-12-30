# Changelog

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
