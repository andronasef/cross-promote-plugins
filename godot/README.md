# Cross Promote for Godot 4

One script, no UI: the game draws the card.

1. Copy [cross_promote.gd](cross_promote.gd) into the game.
2. Project Settings > Globals > Autoload: add it with the name `CrossPromote`.
3. Android: turn on `permissions/internet` in the export preset.

```gdscript
CrossPromote.base_url = "https://promo.example.com"
CrossPromote.source_app_id = "<app id>"
await CrossPromote.refresh()                 # once per launch; until then promotions holds the last run's
if not CrossPromote.promotions.is_empty():
	var promo: Dictionary = CrossPromote.promotions[0]
	# draw promo["title"], promo["tagline"], promo["icon_url"], promo["media"]
	CrossPromote.shown(promo, "menu")        # when the card is really on screen; "menu" is where it is
	# on tap: CrossPromote.open(promo, "menu", "button")
	# on ×: CrossPromote.dismissed(promo, "menu")
```

- `start_session(["menu", "win"])`, once per launch: which place gets a card this time, or `""`. One card in every 5 opens.
- `more_apps()`: the list for a "More from us" page, in a new order every time. Pass `CrossPromote.PLACEMENT_MORE` to `shown` and `open`.
- `next_rewarded_promotion()`: our own video in place of every third rewarded ad. Call `other_rewarded_ad_shown()` after the others.
  Godot plays only Ogg Theora by itself, so an mp4 trailer needs a video plugin.
