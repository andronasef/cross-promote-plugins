# Cross Promote for Godot 4

One script, no UI: the game draws the card.

1. Copy [cross_promote.gd](cross_promote.gd) into the game.
2. Project Settings > Globals > Autoload: add it with the name `CrossPromote`.
3. Android: turn on `permissions/internet` in the export preset.

```gdscript
CrossPromote.base_url = "https://promo.example.com"
CrossPromote.source_app_id = "<app id>"
CrossPromote.app_key = "<app key>"  # from a file git ignores; only events with it count
CrossPromote.event.connect(func(name, parameters): MyAnalytics.log_event(name, parameters))  # your analytics
CrossPromote.refresh()                       # once per launch: asks the server at most once a day, saves the images
# Promotions follow the game's language (TranslationServer). After the player changes it, call refresh() again.
if not CrossPromote.promotions.is_empty():
	var promo: Dictionary = CrossPromote.promotions[0]
	# draw promo["title"], promo["tagline"], CrossPromote.image(promo["icon_url"]) (null: not saved yet), promo["media"]
	CrossPromote.shown(promo, "menu")        # when the card is really on screen; "menu" is where it is
	# on tap: CrossPromote.open(promo, "menu", "button")
	# on ×: CrossPromote.dismissed(promo, "menu")
```

- `start_session(["menu", "win"])`, once per launch: which place gets a card this time, or `""`. One card in every 5 opens.
- `more_apps()`: the list for a "More from us" page, in a new order every time. Pass `CrossPromote.PLACEMENT_MORE` to `shown` and `open`.
- `next_rewarded_promotion()`: our own video in place of every third rewarded ad. `next_rewarded_promotion(-1, true)` also gives apps without a video: show their screenshots for 20 seconds, a new one every 3. Call `other_rewarded_ad_shown()` after the others.
  Godot plays only Ogg Theora by itself, so an mp4 trailer needs a video plugin.
- `CrossPromote.youtube_trailer(promo, landscape)`: the YouTube trailer that fits the screen, or the other one when it is missing, or `""`.
- App Preview: when `promo["trailer_first"]` is true, the trailer is the first picture of the card. Without a video
  plugin, show `CrossPromote.image(promo["trailer_poster_url"])` (saved for offline) with a play button that opens
  `promo["trailer_url"]`. Report it with `video_started(promo, "menu", "preview")` and `video_closed(promo, seconds, "menu", "preview")`.
