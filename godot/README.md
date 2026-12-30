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
	CrossPromote.shown(promo)                # when the card is really on screen
	# on tap: CrossPromote.open(promo)
```
