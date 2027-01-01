# Cross Promote Plugins

Your apps advertise each other. Someone who uses one of your apps sees your other apps inside it, as a card,
a short video, or a "More from us" page, and installs the next one for free: no ad network takes a cut, and the
data stays yours.

These are the client packages that go inside the apps. They need a Cross Promote server, which holds the apps,
their texts and pictures, and the settings. The packages are **headless**: they do all the work, the app only
draws the card in its own style.

This file is the full picture. Keep it up to date with every change to the plugins.

| Platform | Folder | Install | Pictures saved with |
| --- | --- | --- | --- |
| Flutter | [flutter](flutter) | `git` dependency in `pubspec.yaml` | [flutter_cache_manager](https://pub.dev/packages/flutter_cache_manager), the cache `CachedNetworkImage` reads |
| React Native / Expo | [expo](expo) | package file from the [latest release](https://github.com/andronasef/cross-promote-plugins/releases/latest) | your image library, e.g. [expo-image](https://docs.expo.dev/versions/latest/sdk/image/) `Image.prefetch` |
| Godot 4 | [godot](godot) | copy one script | Godot's own files in `user://` (Godot has no common image cache plugin) |

Not published to pub.dev or npm. All packages share one version: pin a tag such as `v1.3.0`.

## How it works, start to end

```
Dashboard ──► Server ──► GET /api/v1/feed ──► Plugin ──► the app draws a card / video / page
                                                 │
                                                 ├──► POST /api/v1/events ──► Server ──► dashboard stats
                                                 └──► onEvent ──► the app's own analytics (Firebase, …)
```

1. **In the dashboard** you register each app once (both stores in one record), with its card in every language:
   title, short text, icon, screenshots, and an optional mp4 trailer with its cover picture. Per app you also
   choose what it shows (categories or single apps), how often, and whether its trailer comes first on its cards
   (App Preview).
2. **The app opens** and calls `prefetch` (`refresh` in Godot). The plugin asks the server for two lists,
   the cards and the "More from us" page, in the user's language and only for the phone's store.
   It saves both, plus each app's icon, its trailer cover when the trailer comes first, and its first
   4 screenshots. Never videos.
3. **It asks the server at most once a day.** Every other open uses what was saved, also with no internet.
   A new language is asked for at once. So a change in the dashboard reaches phones within a day.
4. **The app shows a promotion** when the plugin says it is time, and tells the plugin when it was really seen,
   tapped or closed.
5. **Every event of a release build goes two ways:** to the Cross Promote server for the dashboard, and to the app's own analytics
   through `onEvent`. The plugins depend on no analytics SDK.
   A debug build sends nothing (see [App key and debug builds](#app-key-and-debug-builds)).

The plugin also never shows the app itself, and remembers on the phone what each user saw, so the limits
work without accounts.

## The three places

| Place | When | Placement name |
| --- | --- | --- |
| **Card** inside a list, like a store listing: icon, name, one line, screenshots, button, × | One card in every 5 app opens, never in the first one. It stays due until seen. | the screen, e.g. `folders`, `discover` |
| **Our video** in place of a rewarded ad | Every 3rd rewarded ad, if an app with a trailer can still be shown. The user gets the same reward. | `rewarded` |
| **"More from us" page** the user opens | Always. Shows all apps picked for it, in a new order each time, with no limits. | `more` |

Use the same lowercase screen names in every app, so the numbers compare.

### App Preview: the trailer first

When an app's **Trailer first** switch is on in the dashboard, its promotions come with `trailer_first: true`
(`trailerFirst` in Flutter and Expo). Then the trailer is the first picture of its card, like a store's App Preview:

| Where | Plays | Before it plays |
| --- | --- | --- |
| Card | By itself, muted, looped, while half of it is on screen. A small button turns the sound on. | — |
| "More from us" page | Only after a tap. Nothing of the video loads before. | The cover: `trailer_poster_url`, or the first screenshot |

A tap on the video shows a big play/pause button and a seek bar, which hide after 2 seconds. Only one video
plays at a time. The tile takes the video's shape (tall or wide). Videos are streamed, never saved; with no
connection the card starts with the first screenshot. Report it with `recordVideoStart` / `recordVideoClose`
with the card's placement and `element: preview`, never `recordVideoComplete` (that one is for the rewarded video).

A trailer on **YouTube** (`trailer_youtube_url`) is the first picture of its card without the switch. It follows the same
table, and a tap opens it over the whole screen, from the start, with sound. When it ends, the app's icon, name, line and
"Download now" take its place, as at the end of the rewarded ad.

An app can have two of them: portrait (`trailer_youtube_url`) and landscape (`trailer_youtube_landscape_url`). Ask the plugin for the
one that fits the screen (1.6.0, see the versions below); it gives the other one when that one is missing. With none, show the screenshots.

In Godot, which plays only Ogg Theora, play `trailer_youtube_url` (server 0.8.0) with a [YouTube player](https://github.com/andronasef/godot-youtube-video-player). For a video inside a card use its `touches = false`, `zoom` and `cover_first`: swipes still scroll the list and a tap is the card's. The player is above the game, so hide it while anything opens over the card.

## Limits, set in the dashboard

Changed in the dashboard, so they change without an app update (within a day). The plugin applies them.
Set them once for every app on the dashboard's **Settings** page; an app can have its own values, which win.

| Setting | Default | Meaning |
| --- | --- | --- |
| `maxShows` | none | Times one user sees each promoted app, cards and videos together. 0 = show nothing. |
| `maxShowsDays` | forever | Count `maxShows` over the last N days. |
| after a tap | always | An app the user tapped is not shown to them again (the "More from us" page still lists it). |
| `cardEvery` | 5 | One card in every N opens. 0 = no cards. |
| `rewardedEvery` | 3 | Every Nth rewarded ad is our video. 0 = never. |

## Events

Every event reaches the app's `onEvent` with a ready name and parameters. They fit Firebase Analytics,
Amplitude, Mixpanel and the others: names under 40 characters, only text and whole numbers, texts at most
100 characters, nothing empty.

| Event | When | To our server too |
| --- | --- | --- |
| `cross_promote_impression` | A card, video, or app on the "More from us" page was really on screen (half of it, for a second) | yes |
| `cross_promote_click` | The user tapped it | yes |
| `cross_promote_dismiss` | The user closed the card with the × | yes |
| `cross_promote_quick_return` | The user came back within 5 seconds of a tap: probably an accident | yes |
| `cross_promote_video_start` | Our video started playing (rewarded, or the card's App Preview) | yes |
| `cross_promote_video_complete` | Our video was watched to the end | yes |
| `cross_promote_video_close` | Our video was closed, or scrolled away, before the end | yes |
| `cross_promote_more_open` | The user opened the "More from us" page | yes |

| Parameter | On | Meaning |
| --- | --- | --- |
| `target_app_id` | all but `more_open` | The promoted app's id on the server |
| `target_app_name` | all but `more_open` | Its title, in the language it was shown in |
| `placement` | all | Where: the screen name, `rewarded` or `more` |
| `element` | `click`, `quick_return`, App Preview videos | What was tapped: `button`, `icon`, `screenshot`, `preview` or `card`. `preview` on `video_start` and `video_close` of an App Preview |
| `shows` | all but `more_open` | How many times this user had seen this app |
| `seconds` | `video_close` | Seconds watched |
| `apps` | `more_open` | Apps on the page |

### Send them to your analytics

```dart
// Flutter, Firebase Analytics
CrossPromote.init(
  // ...
  onEvent: (e) => FirebaseAnalytics.instance.logEvent(name: e.name, parameters: e.parameters),
);
```

```ts
// React Native, Firebase Analytics
CrossPromote.init({
  // ...
  onEvent: (e) => analytics().logEvent(e.name, e.parameters),
}, AsyncStorage);
```

```gdscript
# Godot: any analytics plugin
CrossPromote.event.connect(func(name: String, parameters: Dictionary) -> void:
	MyAnalytics.log_event(name, parameters))
```

An error in `onEvent` never stops the plugin or our own count.

### App key and debug builds

**App key.** Each app has its own key on its page in the dashboard. Pass it when you start the plugin: `appKey` in Flutter
and Expo, `app_key` in Godot. The dashboard only counts events that carry the right key, so nobody else can change
the numbers by calling the server. Events without it are kept apart and shown as a count. Cards, limits and links work
the same with or without a key.

Keep the key out of public code: pass it from the build (`--dart-define`, `EXPO_PUBLIC_...`, a file git ignores), and let
a release build stop when it is missing. Someone patient can still take it out of the app. All they could do with it is
spoil statistics.

**Debug builds send nothing.** Ads show as usual, but no event leaves the phone, neither to our server nor to `onEvent`.
The plugin prints one line for each instead, such as `CrossPromote: click not sent (debug build)`. It finds out by itself:

| Platform | Sends only when |
| --- | --- |
| Flutter | `kReleaseMode` is true (so a profile build sends nothing either) |
| Expo | `__DEV__` is not true |
| Godot | `OS.is_debug_build()` is false: a release export. The editor and debug exports send nothing |

## Setting it up

Each folder's README has the code. Every app does the same steps:

1. **Start it** with the server address, the app's id (or its package name / bundle ID), its key, the phone's OS and the
   app's language, a storage that survives restarts, and `onEvent`.
   When the user changes the app's language, call `setLocale(newLanguage)` (in Godot, `refresh()` after
   `TranslationServer.set_locale`), then load the card and the "More from us" page again: they switch at once.
2. **Once per open:** `prefetch()` (`refresh()` in Godot) without waiting for it, then
   `startSession([...card screens])`: the screen that gets a card this time, or none.
3. **Draw** the card on that screen. Load pictures through the same cache the plugin filled
   (`CachedNetworkImage`, expo-image `<Image>`, `CrossPromote.image(url)` in Godot), so they show offline.
4. **Report** `recordImpression` when it is really seen, `recordClick` and open `click_url` on a tap,
   `recordDismiss` on the ×, and `appResumed` when the app comes back to the front.
5. **Rewarded ads:** before each one, `nextRewardedPromotion()`. Got one: play its `trailer_url`
   or `trailer_youtube_url` (`recordVideoStart`, then `recordVideoComplete` or `recordVideoClose`). YouTube needs its own player: a web view
   with YouTube's IFrame player, loaded with an https base URL (YouTube refuses a page without one). No video, or it did not start in a
   few seconds: ask with `screenshots: true`
   and show the app's screenshots for 20 seconds, a new one every 3, with the same reports. No × before the end, unless the video
   breaks, and no way to pause it. Then the app's icon, name, line, "Download now" and Done, which gives the reward. Got none: show the ad network's, then
   `recordOtherRewardedAd()`.
6. **"More from us" page:** `getMoreApps()`, then `recordMoreOpen`. Use the placement `more`.
7. **App Preview:** when a promotion has `trailer_first`, or a `trailer_youtube_url`, draw its trailer as the first picture (see above).

Leave `categories` out: what an app shows is picked in the dashboard.

## Privacy

No account, no advertising id. The phone keeps what it saw. The server stores no IP address or user agent:
only a hash that changes every day. The app key says which app an event
comes from, not which user.

## Versions

| Version | What changed |
| --- | --- |
| 1.7.0 | `appKey` (`app_key` in Godot): only events with the app's key count (API v1.9, server 0.10.0, needed for the next point too). `video_start`, `video_close` and `more_open` also go to our server. Debug builds send no events at all. |
| 1.6.0 | Two YouTube trailers, portrait and landscape (API v1.8, server 0.9.0), and a function that picks: `youtubeTrailer(landscape: ...)` in Flutter, `youtubeTrailer(promo, landscape)` in Expo, `CrossPromote.youtube_trailer(promo, landscape)` in Godot. |
| 1.5.0 | `trailerYoutubeUrl` (Flutter, Expo): the video ad as a YouTube link (API v1.7, server 0.8.0). In Godot it is `trailer_youtube_url`, as before. |
| 1.4.0 | Our rewarded ad without a video: the app's screenshots, with `nextRewardedPromotion(screenshots: true)`. |
| 1.3.1 | `setLocale` (Flutter, Expo): a language change shows at once, no restart. Godot follows the game's language (`TranslationServer`). Works with the limits for every app (server 0.7.1). |
| 1.3.0 | Asks the server at most once a day and saves icons and screenshots, so everything shows offline. `onEvent` for the app's own analytics, with three new events: `video_start`, `video_close`, `more_open`. App Preview: `trailerFirst` and the trailer cover `trailerPosterUrl` (API v1.6, server 0.7.0); video events take a placement and `element: preview`. |
| 1.2.0 | Cards, our video in place of rewarded ads, the "More from us" page, settings from the dashboard. |
| 1.1.0 | First version: feed, show limits, impressions and clicks. |

What changed, in plain words: [CHANGELOG.md](CHANGELOG.md). Details for developers in each folder's `CHANGELOG.md`. A release is a `vX.Y.Z` tag plus a GitHub release with the packed Expo `.tgz`,
because npm cannot install a folder of a git repo.

## License

[MIT](LICENSE)
