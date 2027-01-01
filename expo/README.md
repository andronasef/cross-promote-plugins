# cross-promote-rn (React Native & Expo)

Pure headless, low-latency, privacy-first cross-promotion SDK for React Native and Expo applications.

Grow your portfolio app installs organically at **zero ad network fees** using intelligent house ads.

---

## Features

- **Pure Headless:** Zero opinionated UI widgets bundled. Full freedom to design native React Native components matching your app's exact design language.
- **Works offline:** `prefetch` saves the promotions, and each app's icon and first screenshots through your image library (`prefetchImage`). It asks the server at most once a day.
- **Your analytics:** every event also goes to `onEvent`, ready for Firebase and the others. A development build (`__DEV__`) sends no events at all. The list is in the [main README](../README.md#events).
- **Client-Side Self-Exclusion:** Defense-in-depth guarantee ensuring your host app never promotes itself (`target_app_id !== sourceAppId`).
- **Fire-and-Forget Telemetry:** Asynchronous impression & click logging with deduplicated client event IDs that never block navigation or UI threads.
- **Dual Casing Resilience:** Fully typed interfaces supporting both `camelCase` and `snake_case` attributes.
- **Pinned API v1 Target:** Cleanly normalizes base URLs and connects to `/api/v1/feed` and `/api/v1/events`.

---

## Installation

Not on npm. Install the built package from the GitHub release:

```bash
npx expo install @react-native-async-storage/async-storage expo-image
npm install https://github.com/andronasef/cross-promote-plugins/releases/download/v1.7.0/cross-promote-rn-1.7.0.tgz   # or: yarn add / bun add
```

---

## Quick Start

### 1. Initialize the SDK

Call `CrossPromote.init` during your app startup (e.g. in `App.tsx` or root layout):

```typescript
import { CrossPromote } from 'cross-promote-rn';
import AsyncStorage from '@react-native-async-storage/async-storage';
import { Image } from 'expo-image';

CrossPromote.init(
  {
    baseUrl: 'https://promo.myportfolio.com', // or with /api/v1
    sourceAppId: 'app_my_rn_game',           // registered ID of this app
    appKey: process.env.EXPO_PUBLIC_CROSS_PROMOTE_KEY, // its key, from the build; only events with it count
    deviceOs: 'ios',                         // optional 'ios' | 'android'
    locale: 'en-US',                         // optional BCP-47 locale tag
    prefetchImage: (url) => Image.prefetch(url, 'disk'), // saves icons and screenshots for offline use
    onEvent: (e) => analytics().logEvent(e.name, e.parameters), // your analytics
  },
  AsyncStorage // pass it, or everything is forgotten on restart
);
CrossPromote.prefetch(); // once per open, without waiting: promotions and images for offline use
// When the user changes the app's language: await CrossPromote.setLocale('ar'); then reload the card
```

---

### 2. Fetch Promotions

```typescript
// The saved ones at once, also offline. Asked for again when a day has passed.
const promotions = await CrossPromote.getPromotions();

// Draw pictures with expo-image's <Image>, which reads the cache prefetch filled
<Image source={promotions[0].iconUrl} cachePolicy="disk" />

// Or force a fresh network sync
const fresh = await CrossPromote.getPromotions({ forceRefresh: true });
```

---

### 3. Record Telemetry (Impression & Click)

```typescript
import { Linking } from 'react-native';

// When the promotion is displayed on screen
CrossPromote.recordImpression({
  campaignId: promo.campaignId,
  targetAppId: promo.targetAppId,
});

// When the user taps the promotion
function handlePress(promo: PromotionItem) {
  CrossPromote.recordClick({
    campaignId: promo.campaignId,
    targetAppId: promo.targetAppId,
  });

  // Launch smart link
  Linking.openURL(promo.clickUrl);
}
```

---

### 4. Cards, rewarded videos and "More from us"

```typescript
import { AppState } from 'react-native';
import { CrossPromote, PLACEMENT_MORE, PLACEMENT_REWARDED } from 'cross-promote-rn';

// Once per app open: which screen gets a card this time, or null (most of the time)
const cardScreen = await CrossPromote.startSession(['discover', 'folders']);

// Pass where it is, and what was tapped
const where = { campaignId: promo.campaignId, targetAppId: promo.targetAppId, placement: 'discover' };
CrossPromote.recordImpression(where);
CrossPromote.recordClick({ ...where, element: 'button' });
CrossPromote.recordDismiss(where);

// Accidental taps: back in the app within 5 seconds
AppState.addEventListener('change', (state) => state === 'active' && CrossPromote.appResumed());

// Rewarded: every third one is ours. Ask early, so the video is loaded in time
const ours = await CrossPromote.nextRewardedPromotion(undefined, { screenshots: true }); // null = show AdMob, then:
await CrossPromote.recordOtherRewardedAd();
// ours: play ours.trailerUrl (none: show the screenshots in ours.media for 20 seconds, a new one every 3). No × before the end.
// Then recordImpression with PLACEMENT_REWARDED, then recordVideoComplete

// "More from us" page: no limits, new order every time
const apps = await CrossPromote.getMoreApps(); // use PLACEMENT_MORE

// App Preview: promo.trailerFirst = draw promo.trailerUrl as the card's first picture (expo-video).
// On a card it plays by itself, muted; on the "More from us" page show promo.trailerPosterUrl (or the first
// screenshot) and load the video only on a tap. Report it like this:
CrossPromote.recordVideoStart({ targetAppId: promo.targetAppId, placement: 'folders', element: 'preview' });
```

---

## Native UI Integration Example

### Modal House Ad

```tsx
import React from 'react';
import { Modal, View, Text, Image, TouchableOpacity, Linking, StyleSheet } from 'react-native';
import { CrossPromote, type PromotionItem } from 'cross-promote-rn';

export function HouseAdModal({
  promo,
  visible,
  onClose,
}: {
  promo: PromotionItem;
  visible: boolean;
  onClose: () => void;
}) {
  React.useEffect(() => {
    if (visible && promo) {
      CrossPromote.recordImpression({
        campaignId: promo.campaignId,
        targetAppId: promo.targetAppId,
      });
    }
  }, [visible, promo]);

  const handleDownload = () => {
    CrossPromote.recordClick({
      campaignId: promo.campaignId,
      targetAppId: promo.targetAppId,
    });
    onClose();
    Linking.openURL(promo.clickUrl);
  };

  return (
    <Modal visible={visible} transparent animationType="slide">
      <View style={styles.overlay}>
        <View style={styles.card}>
          {promo.iconUrl && (
            <Image source={{ uri: promo.iconUrl }} style={styles.icon} />
          )}
          <Text style={styles.title}>{promo.title}</Text>
          {promo.tagline && <Text style={styles.tagline}>{promo.tagline}</Text>}
          <TouchableOpacity style={styles.button} onPress={handleDownload}>
            <Text style={styles.buttonText}>Get App</Text>
          </TouchableOpacity>
        </View>
      </View>
    </Modal>
  );
}

const styles = StyleSheet.create({
  overlay: { flex: 1, backgroundColor: 'rgba(0,0,0,0.5)', justifyContent: 'center', alignItems: 'center' },
  card: { width: 300, padding: 24, backgroundColor: '#fff', borderRadius: 16, alignItems: 'center' },
  icon: { width: 64, height: 64, borderRadius: 12, marginBottom: 12 },
  title: { fontSize: 18, fontWeight: 'bold', marginBottom: 4 },
  tagline: { fontSize: 14, color: '#666', textAlign: 'center', marginBottom: 16 },
  button: { backgroundColor: '#0284c7', paddingVertical: 10, paddingHorizontal: 24, borderRadius: 8 },
  buttonText: { color: '#fff', fontWeight: 'bold' },
});
```

---

## License

MIT
