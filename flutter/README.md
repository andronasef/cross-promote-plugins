# cross_promote_flutter (Flutter / Dart)

Pure headless, low-latency, privacy-first cross-promotion SDK for Flutter applications.

Grow your portfolio app installs organically at **zero ad network fees** using intelligent house ads.

---

## Features

- **Pure Headless:** Zero opinionated UI widgets bundled. Full freedom to design native Flutter widgets matching your app's exact design language.
- **Works offline:** `prefetch` saves the promotions and each app's icon and first screenshots (in the `CachedNetworkImage` cache). It asks the server at most once a day.
- **Your analytics:** every event also goes to `onEvent`, ready for Firebase and the others. Only a release build sends events. The list is in the [main README](../README.md#events).
- **Client-Side Self-Exclusion:** Defense-in-depth guarantee ensuring your host app never promotes itself (`target_app_id !== sourceAppId`).
- **Fire-and-Forget Telemetry:** Asynchronous impression & click logging with deduplicated client event IDs that never block navigation or UI threads.
- **Pinned API v1 Target:** Cleanly normalizes base URLs and connects to `/api/v1/feed` and `/api/v1/events`.

---

## Installation

Add to your `pubspec.yaml`:

```yaml
dependencies:
  cross_promote_flutter:
    git:
      url: https://github.com/andronasef/cross-promote-plugins.git
      path: flutter
      ref: v1.7.0
```

---

## Quick Start

### 1. Initialize the SDK

Call `CrossPromote.init` during your app startup (e.g. in `main()`):

```dart
import 'package:cross_promote_flutter/cross_promote_flutter.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  CrossPromote.init(
    baseUrl: 'https://promo.myportfolio.com', // or with /api/v1
    sourceAppId: 'app_my_flutter_game',       // registered ID of this app
    appKey: const String.fromEnvironment('CROSS_PROMOTE_KEY'), // its key, from the build; only events with it count
    storage: PrefsStorage(),                  // your CrossPromoteStorage; the default forgets everything on restart
    onEvent: (e) => FirebaseAnalytics.instance.logEvent(name: e.name, parameters: e.parameters),
    deviceOs: 'ios',                          // optional 'ios' | 'android'
    locale: 'en-US',                          // optional BCP-47 locale tag
  );
  unawaited(CrossPromote.prefetch()); // once per open: promotions and images for offline use
  // When the user changes the app's language: await CrossPromote.setLocale('ar'); then reload the card

  runApp(const MyApp());
}
```

---

### 2. Fetch Promotions

```dart
// The saved ones at once, also offline. Asked for again when a day has passed.
final List<PromotionItem> promotions = await CrossPromote.getPromotions();

// Draw pictures from the cache prefetch filled, so they show offline
CachedNetworkImage(imageUrl: promotions.first.iconUrl!);

// Or force a fresh network sync
final List<PromotionItem> fresh = await CrossPromote.getPromotions(forceRefresh: true);
```

---

### 3. Record Telemetry (Impression & Click)

```dart
// When the promotion is displayed on screen
CrossPromote.recordImpression(
  campaignId: promo.campaignId,
  targetAppId: promo.targetAppId,
);

// When the user taps the promotion
CrossPromote.recordClick(
  campaignId: promo.campaignId,
  targetAppId: promo.targetAppId,
);

// Launch the clickUrl or storeUrl
await launchUrl(Uri.parse(promo.clickUrl));
```

---

### 4. Cards, rewarded videos and "More from us"

```dart
// Once per app open: which screen gets a card this time, or null (most of the time)
final cardScreen = await CrossPromote.startSession(['discover', 'folders']);

// Pass where it is, and what was tapped
CrossPromote.recordImpression(campaignId: p.campaignId, targetAppId: p.targetAppId, placement: 'discover');
CrossPromote.recordClick(campaignId: p.campaignId, targetAppId: p.targetAppId, placement: 'discover', element: 'button');
CrossPromote.recordDismiss(campaignId: p.campaignId, targetAppId: p.targetAppId, placement: 'discover');

// Accidental taps: back in the app within 5 seconds
AppLifecycleListener(onResume: CrossPromote.appResumed);

// Rewarded: every third one is ours. Ask early, so the video is loaded in time
final ours = await CrossPromote.nextRewardedPromotion(screenshots: true); // null = show AdMob, then:
await CrossPromote.recordOtherRewardedAd();
// ours: play ours.trailerUrl (none: show the screenshots in ours.media for 20 seconds, a new one every 3). No × before the end.
// Then recordImpression(placement: CrossPromoteClient.placementRewarded), then recordVideoComplete

// "More from us" page: no limits, new order every time
final apps = await CrossPromote.getMoreApps(); // use placement: CrossPromoteClient.placementMore

// App Preview: promo.trailerFirst = draw promo.trailerUrl as the card's first picture (video_player).
// On a card it plays by itself, muted; on the "More from us" page show promo.trailerPosterUrl (or the first
// screenshot) and load the video only on a tap. Report it like this:
CrossPromote.recordVideoStart(targetAppId: promo.targetAppId, placement: 'folders', element: 'preview');
```

---

## Native UI Integration Examples

### Dismissible Bottom Sheet

```dart
void showCrossPromoteSheet(BuildContext context, PromotionItem promo) {
  CrossPromote.recordImpression(
    campaignId: promo.campaignId,
    targetAppId: promo.targetAppId,
  );

  showModalBottomSheet(
    context: context,
    builder: (ctx) => Padding(
      padding: const EdgeInsets.all(24.0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (promo.iconUrl != null)
            Image.network(promo.iconUrl!, width: 64, height: 64),
          const SizedBox(height: 12),
          Text(promo.title, style: Theme.of(ctx).textTheme.titleLarge),
          if (promo.tagline != null)
            Text(promo.tagline!, style: Theme.of(ctx).textTheme.bodyMedium),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: () {
              CrossPromote.recordClick(
                campaignId: promo.campaignId,
                targetAppId: promo.targetAppId,
              );
              Navigator.pop(ctx);
              launchUrl(Uri.parse(promo.clickUrl));
            },
            child: const Text('Download Free'),
          ),
        ],
      ),
    ),
  );
}
```

---

## License

MIT
