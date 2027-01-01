extends SceneTree
## A debug build sends nothing; a release build sends every event with the app key, to both places. Run it with run.sh.

const PROMO := {"campaign_id": "app-a", "target_app_id": "a", "title": "App A", "click_url": ""}

var _told := []
var _posted := []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var server := TCPServer.new()
	server.listen(0, "127.0.0.1")
	var promote: Node = load("res://cross_promote.gd").new()
	promote.base_url = "http://127.0.0.1:%d" % server.get_local_port()
	promote.source_app_id = "host"
	promote.app_key = "key"
	promote.event.connect(func(name: String, _p: Dictionary) -> void: _told.append(name))
	root.add_child(promote)

	_use(promote)
	await _serve(server, 0.5)
	_check(_told.is_empty() and _posted.is_empty(), "a debug build sends nothing")

	promote._is_release = true
	_use(promote)
	await _serve(server, 2.0)
	var types := _posted.map(func(e: Dictionary) -> String: return e["event_type"])
	types.sort()
	_check(types == ["click", "impression", "more_open", "video_close", "video_start"], "a release build sends all: %s" % [types])
	_check(_told.size() == 5, "the game's analytics gets all")
	_check(_posted.all(func(e: Dictionary) -> bool: return e.get("app_key") == "key"), "every event has the key")
	for e: Dictionary in _posted:
		if e["event_type"] == "video_close":
			_check(e["seconds"] == 4.0 and e["campaign_id"] == "app-a" and e.has("shows"), "details are sent")
		if e["event_type"] == "more_open":
			_check(not e.has("target_app_id"), "the opened page has no app")
	print("ok")
	quit(0)


func _use(promote: Node) -> void:
	promote.shown(PROMO, "home")
	promote.open(PROMO, "home", "button")
	promote.video_started(PROMO)
	promote.video_closed(PROMO, 4)
	promote.more_opened(3)


func _serve(server: TCPServer, seconds: float) -> void:
	var open := {}
	var until := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < until:
		await process_frame
		if server.is_connection_available():
			open[server.take_connection()] = ""
		for peer: StreamPeerTCP in open.keys():
			peer.poll()
			if peer.get_available_bytes() > 0:
				open[peer] += peer.get_utf8_string(peer.get_available_bytes())
			var body: Variant = JSON.parse_string(open[peer].get_slice("\r\n\r\n", 1)) if open[peer].ends_with("}") else null
			if body is Dictionary:
				_posted.append_array(body["events"])
				peer.put_data("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}".to_utf8_buffer())
				open.erase(peer)


func _check(ok: bool, what: String) -> void:
	if not ok:
		printerr("FAILED: ", what)
		quit(1)
		assert(false)
