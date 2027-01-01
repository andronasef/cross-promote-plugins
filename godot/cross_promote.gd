extends Node
## Cross-promotion client for Godot 4. Add as an autoload named CrossPromote, then set base_url and source_app_id.
## It has no UI: the game draws the card. Android export needs permissions/internet=true.
## Godot has no common image cache plugin, so promotions and their images are saved with Godot's own files in user://.

const CACHE_PATH := "user://cross_promote.json"
const SEEN_PATH := "user://cross_promote_seen.json"
const PACE_PATH := "user://cross_promote_pace.json"
const IMAGES_DIR := "user://cross_promote_images"
## Placement name of the "More from us" page. Showings there do not count toward the limits.
const PLACEMENT_MORE := "more"
## Placement name of our video in place of a rewarded ad.
const PLACEMENT_REWARDED := "rewarded"

## Address of the Cross Promote server, e.g. "https://promo.example.com".
@export var base_url := ""

## This game's id in the dashboard. Its Android package name or iOS bundle ID works too.
@export var source_app_id := ""

## This game's key, from its page in the dashboard. The dashboard only counts events that carry it.
## Set it from a file that is not in a public repo.
@export var app_key := ""

## Leave empty: what this game shows is picked in the dashboard, and can change without an update.
@export var categories: PackedStringArray = []

## How long saved promotions are used before asking the server again (default: a day).
@export var cache_seconds := 86400

## How many screenshots of each app refresh() saves, besides its icon. 0 = save no images.
@export var saved_screenshots := 4

## Promotions that may be shown now, in display order. Filled from the last run's cache, then from the network.
## Apps that reached the show limit set in the dashboard, or that the player tapped, are left out.
var promotions: Array:
	get:
		return _feed.filter(_may_show)

var _feed: Array = []
var _more: Array = []
var _rules := {}
var _cached_at := 0.0
var _cached_locale := ""
## What the player already saw: target app id -> { "at": times shown (unix seconds), "clicked": bool }
var _seen := {}

## When cards and rewarded videos are due: open, pick, seen, rewarded.
var _pace := {}
var _card_placement := ""
var _last_click := {}

## Events are sent only by a release export, so our own testing never gets into the numbers.
var _is_release := not OS.is_debug_build()

signal updated

## Every event of a release export, for the analytics the game already has. name is e.g. "cross_promote_click"; parameters holds only
## text and whole numbers. The list is in the README of the plugins repo.
signal event(name: String, parameters: Dictionary)


func _ready() -> void:
	var cached := _load(CACHE_PATH)
	if cached.get("promotions") is Array:
		_feed = cached["promotions"]
	if cached.get("rules") is Dictionary:
		_rules = cached["rules"]
	if cached.get("more") is Array:
		_more = cached["more"]
	_cached_at = float(cached.get("cached_at", 0))
	_cached_locale = str(cached.get("locale", ""))
	_seen = _load(SEEN_PATH)
	_pace = _load(PACE_PATH)


## Back within 5 seconds of a tap means the tap was probably an accident, and is reported as such.
func _notification(what: int) -> void:
	if what != NOTIFICATION_APPLICATION_RESUMED or _last_click.is_empty():
		return
	var click := _last_click
	_last_click = {}
	if Time.get_ticks_msec() - click["at"] < 5000:
		_track(click["promo"], "quick_return", click["placement"], click["element"])


## Call once per launch, without waiting for it. Gets everything ready for a phone with no internet: the cards,
## the "More from us" list, and their icons and first screenshots, never videos. Asks the server only when
## cache_seconds have passed or the language changed. Never fails loudly: with no network the saved ones stay.
func refresh(force := false) -> void:
	var age := absf(Time.get_unix_time_from_system() - _cached_at) # abs: the clock may have been moved back
	if force or age >= cache_seconds or _cached_locale != _locale():
		var body := await _fetch("")
		if not body.is_empty():
			_feed = body["promotions"]
			_rules = body["rules"] if body.get("rules") is Dictionary else {}
			var more := await _fetch("&view=more")
			if not more.is_empty():
				_more = more["promotions"]
			_cached_at = Time.get_unix_time_from_system()
			_cached_locale = _locale()
			_save_cache()
			updated.emit()
	await _save_images()


## The saved icon or screenshot at url, or null: then load it from the network.
func image(url: String) -> Texture2D:
	var path := _image_path(url)
	if not FileAccess.file_exists(path):
		return null
	var bytes := FileAccess.get_file_as_bytes(path)
	var img := Image.new()
	for loader: Callable in [img.load_png_from_buffer, img.load_jpg_from_buffer, img.load_webp_from_buffer]:
		if loader.call(bytes) == OK:
			return ImageTexture.create_from_image(img)
	return null


## Downloads the images that are missing, one picture of every app before the second of any,
## then deletes the ones no longer used. Stops after 3 failures: the rest comes on the next launch.
func _save_images() -> void:
	if saved_screenshots <= 0:
		return
	DirAccess.make_dir_recursive_absolute(IMAGES_DIR)
	var per_app := (_feed + _more).map(_images_of)
	var keep := {}
	var failures := 0
	for i in saved_screenshots + 2: # icon, trailer cover, screenshots
		for urls: Array in per_app:
			if i >= urls.size() or keep.has(_image_path(urls[i])):
				continue
			var path := _image_path(urls[i])
			keep[path] = true
			if FileAccess.file_exists(path) or failures >= 3:
				continue
			var http := _request()
			http.timeout = 30.0
			http.download_file = path + ".part" # renamed when complete, so a killed game leaves no half image
			var result: Array = [HTTPRequest.RESULT_CANT_CONNECT, 0]
			if http.request(urls[i]) == OK:
				result = await http.request_completed
			http.queue_free()
			if result[0] == HTTPRequest.RESULT_SUCCESS and result[1] == 200:
				DirAccess.rename_absolute(path + ".part", path)
			else:
				DirAccess.remove_absolute(path + ".part")
				failures += 1
	if failures >= 3:
		return # keep everything until a full run
	for file in DirAccess.get_files_at(IMAGES_DIR):
		if not keep.has(IMAGES_DIR.path_join(file)):
			DirAccess.remove_absolute(IMAGES_DIR.path_join(file))


## The icon, the trailer's cover when the trailer comes first, then the first screenshots (a video's still image
## instead of the video). Banners only when there is nothing else.
func _images_of(promo: Dictionary) -> Array:
	var shots := []
	var banners := []
	for m: Dictionary in promo.get("media", []):
		var url = m.get("thumbnail_url") if m.get("type") == "video" else m.get("url")
		if url is String and url != "":
			(banners if m.get("type") == "banner" else shots).append(url)
	if shots.is_empty():
		shots = banners
	if shots.is_empty() and promo.get("creative_url") is String:
		shots = [promo["creative_url"]]
	var urls := [promo["icon_url"]] if promo.get("icon_url") is String else []
	if promo.get("trailer_first") == true and promo.get("trailer_poster_url") is String:
		urls.append(promo["trailer_poster_url"])
	return urls + shots.slice(0, saved_screenshots)


func _image_path(url: String) -> String:
	return IMAGES_DIR.path_join(url.md5_text())


## The game's language (TranslationServer), so a game with its own language picker gets promotions in it.
## After the player changes language, call refresh(): it asks for the new language at once.
func _locale() -> String:
	return TranslationServer.get_locale().replace("_", "-")


## Every app for a "More from us" page, in a new order each time, the closest ones first.
## The show limits do not apply. Which apps it lists is set in the dashboard. Comes from what refresh() saved;
## asks the server only when nothing is saved.
func more_apps() -> Array:
	if _more.is_empty():
		var body := await _fetch("&view=more")
		if not body.is_empty():
			_more = body["promotions"]
			_save_cache()
	var apps := _more.duplicate()
	apps.shuffle()
	return apps.filter(func(p: Dictionary) -> bool: return p.get("primary") != false) \
		+ apps.filter(func(p: Dictionary) -> bool: return p.get("primary") == false)


func _fetch(extra: String) -> Dictionary:
	var query := "source_app_id=%s&os=%s&locale=%s" % [
		source_app_id.uri_encode(), _os(), _locale().uri_encode()]
	if not categories.is_empty():
		query += "&categories=" + ",".join(categories).uri_encode()
	var http := _request()
	if http.request("%s/api/v1/feed?%s" % [base_url, query + extra]) != OK:
		http.queue_free()
		return {}
	var result: Array = await http.request_completed
	http.queue_free()
	if result[0] != HTTPRequest.RESULT_SUCCESS or result[1] != 200:
		return {}
	var body: Variant = JSON.parse_string((result[3] as PackedByteArray).get_string_from_utf8())
	if not (body is Dictionary and body.get("promotions") is Array):
		return {}
	body["promotions"] = body["promotions"].filter(func(p: Dictionary) -> bool: return p["target_app_id"] != source_app_id)
	return body


func _save_cache() -> void:
	_save(CACHE_PATH, {"promotions": _feed, "rules": _rules, "more": _more, "cached_at": _cached_at, "locale": _cached_locale})


## Call once when the game opens. Returns the one placement, picked at random from card_placements,
## that gets a card in this session, or "".
## One open in every N gets a card, at random. N is set in the dashboard (default 5, 0 = never); every overrides it. A card nobody saw stays due on the next opens, until
## shown() is called with that placement. The first session never gets one.
func start_session(card_placements: Array[String], every := -1) -> String:
	if every < 0:
		every = int(_rules.get("card_every", 5))
	var pick := randi_range(1, maxi(1, every))
	_card_placement = ""
	if not _pace.has("open"):
		_pace.merge({"open": 0, "pick": pick, "seen": false}, true)
	else:
		_pace["open"] += 1
		if _pace["open"] > every and _pace["seen"]:
			_pace.merge({"open": 1, "pick": pick, "seen": false}, true)
		# mini: the setting may have changed since the open was picked
		if every > 0 and not _pace["seen"] and _pace["open"] >= mini(_pace["pick"], every) and not card_placements.is_empty():
			_card_placement = card_placements.pick_random()
	_save(PACE_PATH, _pace)
	return _card_placement


## The promotion to show in place of the next rewarded ad, or {} when it is AdMob's turn.
## Every Nth rewarded ad is ours (N is set in the dashboard, default 3, 0 = never; every overrides it), if an app with a trailer may still be shown. Calling this changes
## nothing, so call it early and load the video. If the video fails, show AdMob; ours stays next.
## Godot plays only Ogg Theora by itself: an mp4 trailer needs a video plugin.
## With screenshots, an app without a trailer counts too, if it has screenshots: show them for 20 seconds instead.
func next_rewarded_promotion(every := -1, screenshots := false) -> Dictionary:
	if every < 0:
		every = int(_rules.get("rewarded_every", 3))
	if every == 0 or _pace.get("rewarded", 0) < every - 1:
		return {}
	for promo: Dictionary in promotions:
		if promo.get("trailer_url"):
			return promo
		if screenshots and promo.get("media", []).any(func(m: Dictionary) -> bool: return m.get("type") == "screenshot"):
			return promo
	return {}


## The YouTube trailer that fits the screen: the landscape one when it is wider than tall, else the portrait one. When
## that one is missing, the other. "" when the app has none.
static func youtube_trailer(promo: Dictionary, landscape: bool) -> String:
	var up: String = promo.get("trailer_youtube_url") if promo.get("trailer_youtube_url") is String else ""
	var wide: String = promo.get("trailer_youtube_landscape_url") if promo.get("trailer_youtube_landscape_url") is String else ""
	return (wide if wide else up) if landscape else (up if up else wide)


## Call after a rewarded ad that was not ours.
func other_rewarded_ad_shown() -> void:
	_pace["rewarded"] = _pace.get("rewarded", 0) + 1
	_save(PACE_PATH, _pace)


## Call when the card is really on screen, once per showing.
func shown(promo: Dictionary, placement := "") -> void:
	if placement != PLACEMENT_MORE:
		var times: Array = _seen_app(promo)["at"]
		times.append(Time.get_unix_time_from_system())
		if times.size() > 100: # the dashboard allows limits up to 100
			times.pop_front()
		_save(SEEN_PATH, _seen)
		if placement == PLACEMENT_REWARDED:
			_pace["rewarded"] = 0
			_save(PACE_PATH, _pace)
		elif placement != "" and placement == _card_placement:
			_pace["seen"] = true
			_save(PACE_PATH, _pace)
	_track(promo, "impression", placement)


## Call when the player taps the card: counts the click and opens the store.
## element is what they tapped: button, icon, screenshot, preview, card.
func open(promo: Dictionary, placement := "", element := "") -> void:
	_seen_app(promo)["clicked"] = true
	_save(SEEN_PATH, _seen)
	_last_click = {"at": Time.get_ticks_msec(), "promo": promo, "placement": placement, "element": element}
	_track(promo, "click", placement, element)
	if promo["click_url"] != "":
		OS.shell_open(promo["click_url"])


## Call when the player closes the card with the ×.
func dismissed(promo: Dictionary, placement := "") -> void:
	_track(promo, "dismiss", placement)


## Call when the player watched the trailer to the end.
func video_completed(promo: Dictionary, placement := PLACEMENT_REWARDED) -> void:
	_track(promo, "video_complete", placement)


## Call when our video starts playing: in place of a rewarded ad by default, or as a card's App Preview
## (pass the card's placement and element "preview").
func video_started(promo: Dictionary, placement := PLACEMENT_REWARDED, element := "") -> void:
	_track(promo, "video_start", placement, element)


## Call when our video was closed or scrolled away before the end, after seconds.
func video_closed(promo: Dictionary, seconds: int, placement := PLACEMENT_REWARDED, element := "") -> void:
	_track(promo, "video_close", placement, element, {"seconds": seconds})


## Call when the "More from us" page opens, listing apps apps.
func more_opened(apps: int) -> void:
	_track({}, "more_open", PLACEMENT_MORE, "", {"apps": apps})


func _tell(type: String, promo: Dictionary, placement := "", element := "", extra := {}) -> void:
	var parameters := {}
	if promo.has("target_app_id"):
		parameters["target_app_id"] = promo["target_app_id"]
		if promo.get("title") is String and promo["title"] != "":
			parameters["target_app_name"] = promo["title"].left(100)
	if placement != "":
		parameters["placement"] = placement
	if element != "":
		parameters["element"] = element
	parameters.merge(extra)
	event.emit("cross_promote_" + type, parameters)


## Showings are kept as times, so a limit changed later applies to past showings.
func _may_show(promo: Dictionary) -> bool:
	var app: Dictionary = _seen.get(promo["target_app_id"], {})
	if _rules.get("stop_after_click") == true and app.get("clicked") == true:
		return false
	if _rules.get("max_shows") == null:
		return true
	var since := 0.0
	if _rules.get("per_days") != null:
		since = Time.get_unix_time_from_system() - float(_rules["per_days"]) * 86400.0
	return app.get("at", []).filter(func(t: float) -> bool: return t > since).size() < int(_rules["max_shows"])


func _seen_app(promo: Dictionary) -> Dictionary:
	return _seen.get_or_add(promo["target_app_id"], {"at": []})


func _load(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if data is Dictionary else {}


func _save(path: String, data: Dictionary) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(data))


## The only way out for an event: to the event signal, then to our server. promo is empty for "more_open".
func _track(promo: Dictionary, type: String, placement := "", element := "", extra := {}) -> void:
	if not _is_release:
		print("CrossPromote: %s not sent (debug build)" % type)
		return
	var payload := {
		"event_id": "cp_%d_%06d" % [Time.get_unix_time_from_system() * 1000, randi() % 1000000],
		"source_app_id": source_app_id,
		"event_type": type,
		"device_os": _os(),
	}
	if app_key != "":
		payload["app_key"] = app_key
	if promo.has("target_app_id"):
		payload["campaign_id"] = promo["campaign_id"]
		payload["target_app_id"] = promo["target_app_id"]
		extra = extra.merged({"shows": _seen.get(promo["target_app_id"], {"at": []})["at"].size()})
	if placement != "":
		payload["placement"] = placement
	if element != "":
		payload["element"] = element
	payload.merge(extra)
	_tell(type, promo, placement, element, extra)
	var http := _request()
	http.request_completed.connect(func(_r, _c, _h, _b) -> void: http.queue_free())
	if http.request(base_url + "/api/v1/events", ["Content-Type: application/json"], HTTPClient.METHOD_POST,
			JSON.stringify({"events": [payload]})) != OK:
		http.queue_free()


func _request() -> HTTPRequest:
	var http := HTTPRequest.new()
	http.timeout = 5.0
	add_child(http)
	return http


func _os() -> String:
	return "ios" if OS.get_name() == "iOS" else "android"
