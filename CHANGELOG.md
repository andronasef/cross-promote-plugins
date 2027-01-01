# What changed

What each version brings to the apps that use Cross Promote, in plain words. It is the same for Flutter, Expo and
Godot. The details for developers are in each folder's `CHANGELOG.md`.

## 1.7.0 (2 January 2027)

- The dashboard only counts what really comes from our apps. Each app has its own key, and anything without it stays
  out of the numbers.
- Testing an app while building it no longer adds to the numbers. The ads still show, but nothing is sent, neither to us
  nor to the app's own analytics.
- The dashboard now also knows when our video starts, when it is closed early and after how many seconds, and when
  someone opens the "More from us" page.

## 1.6.0 (1 January 2027)

- An app can have two YouTube trailers, one upright and one sideways. A phone held sideways gets the sideways one, and
  an upright phone the upright one. When an app has only one of them, that one shows everywhere. Flutter, Expo and Godot.

## 1.5.0 (31 December 2026)

- Our ad in place of a rewarded ad can play its video from YouTube in the Flutter and Expo apps too, as the Godot games
  already do. When the video does not start, the screenshots show instead.

## 1.4.0 (31 December 2026)

- Our ad in place of a rewarded ad no longer needs a video. An app without one shows its screenshots for 15 seconds,
  and the user gets the same reward.

## 1.3.1 (31 December 2026)

- When someone changes the app's language, the ads and the "More from us" page switch to it at once. Before, the
  old language stayed until the app was closed and opened again.
- How often ads appear can now be set once for all apps in the dashboard. An app can still have its own numbers.

## 1.3.0 (31 December 2026)

- The ads load once a day and are kept on the phone, with their pictures. They show at once, also with no internet.
- Each ad event can also go to the app's own analytics (Firebase and the like), so you see in one place who saw,
  tapped or closed an ad, and who watched a video.
- App Preview: an app's video can be the first thing in its ad, like on the stores. In the ad it plays by itself
  without sound; on the "More from us" page it plays only after a tap, so it uses no data before that. The video
  can have its own cover picture.

## 1.2.0 (30 December 2026)

- Three places for ads: a card inside the app's lists, our video instead of some rewarded ads (the user gets the
  same reward), and a "More from us" page.
- The card appears once every few opens, and our video replaces every few rewarded ads. Both are set in the
  dashboard, so they change without an app update.
- Ads can have a video, in the user's language.
- We can tell which place an ad was in, what was tapped, and which taps were by mistake.

## 1.1.0 (30 December 2026)

- First version: our apps advertise each other.
- Each person sees an ad only a limited number of times, and never again after tapping it.
- The dashboard picks which apps each app shows.
