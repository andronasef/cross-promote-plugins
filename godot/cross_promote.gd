extends Node
## Cross-promotion client for Godot 4. Add as an autoload named CrossPromote, then set base_url and source_app_id.
## It has no UI: the game draws the card. Android export needs permissions/internet=true.

const CACHE_PATH := "user://cross_promote.json"
const SEEN_PATH := "user://cross_promote_seen.json"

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
var _rules := {}
## What the player already saw: target app id -> { "at": times shown (unix seconds), "clicked": bool }
var _seen := {}

signal updated


func _ready() -> void:
	var cached := _load(CACHE_PATH)
	if cached.get("promotions") is Array:
		_feed = cached["promotions"]
	if cached.get("rules") is Dictionary:
		_rules = cached["rules"]
	_seen = _load(SEEN_PATH)


## Call once per launch. Never blocks and never fails loudly: with no network the cache stays.
func refresh() -> void:
	var query := "source_app_id=%s&os=%s&locale=%s" % [
		source_app_id.uri_encode(), _os(), OS.get_locale().replace("_", "-").uri_encode()]
	if not categories.is_empty():
		query += "&categories=" + ",".join(categories).uri_encode()
	var http := _request()
	if http.request("%s/api/v1/feed?%s" % [base_url, query]) != OK:
		http.queue_free()
		return
	var result: Array = await http.request_completed
	http.queue_free()
	if result[0] != HTTPRequest.RESULT_SUCCESS or result[1] != 200:
		return
	var body: Variant = JSON.parse_string((result[3] as PackedByteArray).get_string_from_utf8())
	if body is Dictionary and body.get("promotions") is Array:
		_feed = body["promotions"].filter(func(p: Dictionary) -> bool: return p["target_app_id"] != source_app_id)
		_rules = body["rules"] if body.get("rules") is Dictionary else {}
		_save(CACHE_PATH, {"promotions": _feed, "rules": _rules})
		updated.emit()


## Call when the card is really on screen, once per showing.
func shown(promo: Dictionary) -> void:
	var times: Array = _seen_app(promo)["at"]
	times.append(Time.get_unix_time_from_system())
	if times.size() > 100: # the dashboard allows limits up to 100
		times.pop_front()
	_save(SEEN_PATH, _seen)
	_track(promo, "impression")


## Call when the player taps the card: counts the click and opens the store.
func open(promo: Dictionary) -> void:
	_seen_app(promo)["clicked"] = true
	_save(SEEN_PATH, _seen)
	_track(promo, "click")
	if promo["click_url"] != "":
		OS.shell_open(promo["click_url"])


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


func _track(promo: Dictionary, type: String) -> void:
	var event := {
		"event_id": "cp_%d_%06d" % [Time.get_unix_time_from_system() * 1000, randi() % 1000000],
		"campaign_id": promo["campaign_id"],
		"source_app_id": source_app_id,
		"target_app_id": promo["target_app_id"],
		"event_type": type,
		"device_os": _os(),
	}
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
