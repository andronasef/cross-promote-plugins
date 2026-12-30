extends Node
## Cross-promotion client for Godot 4. Add as an autoload named CrossPromote, then set base_url and source_app_id.
## It has no UI: the game draws the card. Android export needs permissions/internet=true.

const CACHE_PATH := "user://cross_promote.json"
const SEEN_PATH := "user://cross_promote_seen.json"
const PACE_PATH := "user://cross_promote_pace.json"
## Placement name of the "More from us" page. Showings there do not count toward the limits.
const PLACEMENT_MORE := "more"
## Placement name of our video in place of a rewarded ad.
const PLACEMENT_REWARDED := "rewarded"

## Address of the Cross Promote server, e.g. "https://promo.example.com".
@export var base_url := ""

## This game's id in the dashboard. Its Android package name or iOS bundle ID works too.
@export var source_app_id := ""

## Leave empty: what this game shows is picked in the dashboard, and can change without an update.
@export var categories: PackedStringArray = []

## Promotions that may be shown now, in display order. Filled from the last run's cache, then from the network.
## Apps that reached the show limit set in the dashboard, or that the player tapped, are left out.
var promotions: Array:
	get:
		return _feed.filter(_may_show)

var _feed: Array = []
var _more: Array = []
var _rules := {}
## What the player already saw: target app id -> { "at": times shown (unix seconds), "clicked": bool }
var _seen := {}

## When cards and rewarded videos are due: open, pick, seen, rewarded.
var _pace := {}
var _card_placement := ""
var _last_click := {}

signal updated


func _ready() -> void:
	var cached := _load(CACHE_PATH)
	if cached.get("promotions") is Array:
		_feed = cached["promotions"]
	if cached.get("rules") is Dictionary:
		_rules = cached["rules"]
	if cached.get("more") is Array:
		_more = cached["more"]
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


## Call once per launch. Never blocks and never fails loudly: with no network the cache stays.
func refresh() -> void:
	var body := await _fetch("")
	if body.is_empty():
		return
	_feed = body["promotions"]
	_rules = body["rules"] if body.get("rules") is Dictionary else {}
	_save_cache()
	updated.emit()


## Every app for a "More from us" page, in a new order each time, the closest ones first.
## The show limits do not apply. Which apps it lists is set in the dashboard.
func more_apps() -> Array:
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
		source_app_id.uri_encode(), _os(), OS.get_locale().replace("_", "-").uri_encode()]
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
	_save(CACHE_PATH, {"promotions": _feed, "rules": _rules, "more": _more})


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
func next_rewarded_promotion(every := -1) -> Dictionary:
	if every < 0:
		every = int(_rules.get("rewarded_every", 3))
	if every == 0 or _pace.get("rewarded", 0) < every - 1:
		return {}
	for promo: Dictionary in promotions:
		if promo.get("trailer_url"):
			return promo
	return {}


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
## element is what they tapped: button, icon, screenshot, card.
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
func video_completed(promo: Dictionary, placement := "") -> void:
	_track(promo, "video_complete", placement)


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


func _track(promo: Dictionary, type: String, placement := "", element := "") -> void:
	var event := {
		"event_id": "cp_%d_%06d" % [Time.get_unix_time_from_system() * 1000, randi() % 1000000],
		"campaign_id": promo["campaign_id"],
		"source_app_id": source_app_id,
		"target_app_id": promo["target_app_id"],
		"event_type": type,
		"device_os": _os(),
		"shows": _seen.get(promo["target_app_id"], {"at": []})["at"].size(),
	}
	if placement != "":
		event["placement"] = placement
	if element != "":
		event["element"] = element
	var http := _request()
	http.request_completed.connect(func(_r, _c, _h, _b) -> void: http.queue_free())
	if http.request(base_url + "/api/v1/events", ["Content-Type: application/json"], HTTPClient.METHOD_POST,
			JSON.stringify({"events": [event]})) != OK:
		http.queue_free()


func _request() -> HTTPRequest:
	var http := HTTPRequest.new()
	http.timeout = 5.0
	add_child(http)
	return http


func _os() -> String:
	return "ios" if OS.get_name() == "iOS" else "android"
