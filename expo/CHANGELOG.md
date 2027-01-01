# Changelog

## 1.7.0

- `CrossPromote.init({ appKey })`: the app's key from its page in the dashboard (server 0.10.0). The dashboard only counts events that carry it. Pass it from the build, never from public code.
- No event leaves the app when `__DEV__` is true: not to our server and not to `onEvent`. One line in the log instead. Promotions still show.
- `recordVideoStart`, `recordVideoClose` and `recordMoreOpen` also go to our server, and need server 0.10.0. The two video ones take an optional `campaignId`; without it the plugin finds it.

## 1.6.0

- `trailerYoutubeLandscapeUrl`: a landscape version of the YouTube trailer (server 0.9.0), and `youtubeTrailer(promo, landscape)`, which picks the one that fits the screen or the other one when it is missing.

## 1.5.0

- `trailerYoutubeUrl`: the video ad as a YouTube link (server 0.8.0). Play it in a web view in place of a rewarded ad, and show the screenshots when it does not start.
- Screenshots now run 20 seconds, a new one every 3 (it is the app that times them).

## 1.4.0

- `nextRewardedPromotion(undefined, { screenshots: true })`: also gives an app that has no trailer, if it has screenshots. Show them full screen for 15 seconds, then give the reward and call `recordVideoComplete` as for a video. Without it nothing changes.

## 1.3.1

- `setLocale(locale)`: call it when the user changes the app's language. It gets the cards and the "More from us" list in that language at once, and every later call uses it. Before, the language given to `init` stayed until the app restarted.

## 1.3.0

- Asks the server at most once a day (`cacheTtl` default is now a day, was an hour). Every other open uses what was saved, also offline. A new language is asked for at once.
- `prefetch()`: call once per open. Saves the cards, the "More from us" list, and each app's icon and first 4 screenshots, never videos.
- `onEvent`: every event also goes to the app's own analytics, with a ready name and parameters. New events for it only: `video_start`, `video_close`, `more_open` (`recordVideoStart`, `recordVideoClose`, `recordMoreOpen`). The list is in the main README.
- Same requests at the same time are sent once.
- App Preview: `trailerFirst` says the trailer should be the first picture of the card, and `trailerPosterUrl` is its cover. The cover is saved with the other images when the trailer comes first. Needs server 0.7.0 (API v1.6); older servers send neither, so nothing changes.
- `recordVideoStart` and `recordVideoClose` take an optional `placement` and `element`: pass the card's placement and `preview` for an App Preview.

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
