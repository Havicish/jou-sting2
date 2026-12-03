extends Node

class_name MultiplayerManager

var is_host: bool = false
var is_client: bool = false
var peer: WebRTCMultiplayerPeer = WebRTCMultiplayerPeer.new()
var own_peer_id: int = 0
var host_peer_id: int = 0
var current_room_code: String = ""

## Where the signaling server is: an IP or hostname, e.g. "127.0.0.1" or "something-8080.app.github.dev".
## The manager picks ws:// vs wss:// (and http:// vs https://) for you. See _get_signaling_url().
@export var main_ip_addr: String = "127.0.0.1"
## Server port, used for local addresses. Hosted addresses (like Codespaces) are served on the normal HTTPS port instead.
@export var port: int = 8080
## Leave empty to build the URL from main_ip_addr. Set it only to force an exact URL (turns off auto ws/wss).
@export var signaling_url: String = ""
## Leave empty to build the URL from main_ip_addr. Set it only to force an exact URL.
@export var turn_credentials_endpoint: String = ""
@export var turn_credentials_ttl_seconds: int = 86400
@export var turn_credentials_refresh_seconds: int = 300
## Leave empty to auto-pick: "turn:<main_ip_addr>:3478" for local addresses, none for hosted ones.
@export var turn_server_url: String = ""
@export var turn_username: String = "demo"
@export var turn_password: String = "demo"
@export var ice_servers: Array = [
  {"urls": ["stun:stun.l.google.com:19302"]}
]
@export var debug_logs_enabled: bool = true
@export var debug_log_to_console: bool = false
@export var debug_log_to_file: bool = true
@export var debug_log_file_path: String = "user://multiplayer_manager_debug.log"
@export var debug_packet_drop_chance: float = 0.0
## Sends TURN / ICE diagnostics to the signaling server so they show up in its console too (no passwords are sent).
@export var send_diagnostics_to_server: bool = true

var _socket: WebSocketPeer = WebSocketPeer.new()
var _turn_http_request: HTTPRequest = HTTPRequest.new()
var _signal_connected: bool = false
var _pending_role: String = ""
var _pending_room_code: String = ""
var _pending_join_after_check: bool = false
var _join_result_ready: bool = false
var _join_result_success: bool = false
var _turn_credentials_ready: bool = false
var _turn_credentials_request_in_flight: bool = false
var _last_turn_credentials_fetch_unix: int = 0
var _mesh_ready: bool = false
var _queued_signal_messages: Array = []
var _pending_remote_ice_candidates: Dictionary = {}
var _remote_description_ready_by_peer: Dictionary = {}

@export var join_timeout_seconds: float = 12.0
@export var ack_retry_interval_seconds: float = 0.2
@export var ack_max_retry_attempts: int = 120
@export var ack_max_pending_seconds: float = 30.0

# peer_id -> WebRTCPeerConnection
var _webrtc_peers: Dictionary = {}

# peer_id -> Array[Dictionary{route: String, payload: Dictionary}]
var _pending_peer_messages: Dictionary = {}

var _client_message_subscribers: Array[Callable] = []
var _host_message_subscribers: Array[Callable] = []
var _started_hosting_subscribers: Array[Callable] = []
var _join_room_subscribers: Array[Callable] = []
var _peer_join_room_subscribers: Array[Callable] = []
var _peer_leave_room_subscribers: Array[Callable] = []
var _host_left_subscribers: Array[Callable] = []
var _host_left_notified: bool = false
var _disconnected_subscribers: Array[Callable] = []

# Whether we're currently using wss:// / https:// (auto-picked, and flipped once if the first try can't connect).
var _use_secure: bool = false
var _scheme_fallback_tried: bool = false

# receiving peer id -> next message id to use when sending that peer an acknowledged message.
# Each receiver puts messages back in order using its OWN count from the sender, so ids must be counted per receiver.
var _next_transport_message_id_by_peer: Dictionary = {}
var _pending_ack_messages: Dictionary = {}
var _seen_transport_message_ids: Dictionary = {}
var _expected_next_message_ids_by_peer: Dictionary = {}
var _ordered_incoming_messages: Dictionary = {}
var _webrtc_reconnect_cooldown: float = 0.0
# Proxies (Cloudflare tunnels, Codespaces, ...) close a WebSocket that is quiet for ~100s. Once WebRTC is up, signaling
# goes quiet, so we send a tiny message regularly to keep it open (otherwise the host's room closes after ~100s).
var signaling_keepalive_seconds: float = 25.0
var _signaling_keepalive_timer: float = 0.0
var _webrtc_reconnect_interval: float = 2.5
var _last_logged_peer_state: Dictionary = {}
# Events that get copied to the signaling server's log (see _forward_to_server). Never includes TURN usernames or passwords.
const _SERVER_LOG_EVENTS := [
  "turn_credentials_updated",
  "turn_credentials_request_failed",
  "turn_credentials_invalid_response",
  "turn_credentials_http_error",
  "turn_credentials_parse_error",
  "turn_credentials_missing_ice_servers",
  "ice_config_used",
  "ice_candidate_summary",
  "peer_state_change",
  "webrtc_initialize_failed",
  "webrtc_environment",
  "add_peer_failed",
  "create_offer_failed",
  "set_remote_description_failed",
  "set_local_description_failed",
  "session_description_created",
  "setting_remote_offer",
  "setting_remote_answer",
  "signal_payload_missing_peer",
  "webrtc_peer_reconnect_attempt"
]
# peer_id -> last WebRTC connection state name we reported, so we only log changes.
var _last_reported_peer_state: Dictionary = {}
# Bumped every time we leave a room, so slow async work (like fetching TURN credentials) can tell it's out of date.
var _session_id: int = 0
# peer_id -> true if WE send the WebRTC offer to that peer (so a reconnect doesn't make both sides offer at once).
var _we_offer_to_peer: Dictionary = {}
# Peer ids currently in the room with us (never includes our own id).
var _room_peer_ids: Array[int] = []


## Adds the TURN HTTP request node and logs startup.
func _ready() -> void:
  set_process(true)
  add_child(_turn_http_request)
  _turn_http_request.timeout = 5.0
  _use_secure = not _is_local_address(_parse_address()["host"])
  _debug_log("ready", {
    "signaling_url": _get_signaling_url()
  })


## Per-frame loop: polls the signaling socket and handles its messages, notices if the socket was lost,
## polls every WebRTC peer, and flushes queued messages / ack retries.
func _process(_delta: float) -> void:
  if _signal_connected:
    _socket.poll()

    # Read everything that arrived first, even if the socket just closed.
    while _signal_connected and _socket.get_available_packet_count() > 0:
      var packet: String = _socket.get_packet().get_string_from_utf8()
      _handle_server_message(packet)

    # A message above may have reset the connection, so check again before looking at the socket.
    if _signal_connected and _socket.get_ready_state() == WebSocketPeer.STATE_CLOSED:
      _on_signaling_lost()

    if _signal_connected and _socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
      _signaling_keepalive_timer += _delta
      if _signaling_keepalive_timer >= signaling_keepalive_seconds:
        _signaling_keepalive_timer = 0.0
        _send_signal({"type": "keepalive"})

  _update_webrtc_reconnects(_delta)

  for remote_peer_id in _webrtc_peers.keys():
    var rtc: WebRTCPeerConnection = _webrtc_peers[remote_peer_id]
    rtc.poll()

    var state_name := _get_peer_connection_state_name(int(remote_peer_id))
    if str(_last_reported_peer_state.get(remote_peer_id, "")) != state_name:
      _last_reported_peer_state[remote_peer_id] = state_name
      _debug_log("peer_state_change", {
        "remote_peer_id": remote_peer_id,
        "state": state_name
      })

  _flush_pending_peer_messages()
  _retry_pending_ack_messages()


## Splits main_ip_addr into {host, port}. Accepts a bare host ("127.0.0.1"), a host with a port ("10.0.0.5:9000"),
## or a full URL ("https://example.com/"). port is 0 if none was given.
func _parse_address() -> Dictionary:
  var address := main_ip_addr.strip_edges()

  var scheme_end := address.find("://")
  if scheme_end != -1:
    address = address.substr(scheme_end + 3)

  var path_start := address.find("/")
  if path_start != -1:
    address = address.substr(0, path_start)

  var host := address
  var explicit_port := 0
  var colon := address.rfind(":")
  if colon != -1 and address.count(":") == 1:
    host = address.substr(0, colon)
    explicit_port = int(address.substr(colon + 1))

  return {"host": host, "port": explicit_port}


## Returns true for addresses on your own machine or network (localhost, 127.x, 10.x, 192.168.x, 172.16-31.x, *.local).
## Those are plain ws:// / http://. Anything else is treated as a hosted address, which uses wss:// / https://.
func _is_local_address(host: String) -> bool:
  var h := host.to_lower()
  if h == "localhost" or h == "::1" or h.ends_with(".local"):
    return true
  if h.begins_with("127.") or h.begins_with("10.") or h.begins_with("192.168."):
    return true
  if h.begins_with("172."):
    var parts := h.split(".")
    if parts.size() > 1:
      var second := int(parts[1])
      return second >= 16 and second <= 31
  return false


## ":port" to add to a URL, or "" for none. An explicit port in main_ip_addr always wins. Hosted wss:// addresses use
## the normal HTTPS port, so they get none. Everything else uses the port variable.
func _port_suffix() -> String:
  var explicit_port := int(_parse_address()["port"])
  if explicit_port != 0:
    return ":%d" % explicit_port
  if _use_secure and not _is_local_address(_parse_address()["host"]):
    return ""
  return ":%d" % port


## The WebSocket URL to connect to. signaling_url wins if you set it. Otherwise it's built from main_ip_addr:
## local address -> ws://host:port, hosted address -> wss://host. If the first try can't connect, the other one
## (ws <-> wss) is tried once automatically.
func _get_signaling_url() -> String:
  if not signaling_url.strip_edges().is_empty():
    return signaling_url.strip_edges()
  return "%s://%s%s" % ["wss" if _use_secure else "ws", _parse_address()["host"], _port_suffix()]


## The URL for fetching TURN credentials. turn_credentials_endpoint wins if you set it. Otherwise it's built from
## main_ip_addr with the same http / https choice as the signaling connection.
func _get_turn_credentials_endpoint() -> String:
  if not turn_credentials_endpoint.strip_edges().is_empty():
    return turn_credentials_endpoint.strip_edges()
  return "%s://%s%s/turn-credentials" % ["https" if _use_secure else "http", _parse_address()["host"], _port_suffix()]


## The self-hosted TURN server to fall back on. turn_server_url wins if you set it. Otherwise local addresses get
## "turn:host:3478" and hosted addresses get none (a hosted server like Codespaces doesn't expose a TURN port).
func _get_turn_server_url() -> String:
  if not turn_server_url.strip_edges().is_empty():
    return turn_server_url.strip_edges()
  var host: String = _parse_address()["host"]
  if _is_local_address(host):
    return "turn:%s:3478" % host
  return ""


## Picks ws:// vs wss:// from main_ip_addr (local -> ws, hosted -> wss), unless we're already connected.
## Called at the start of start_as_host() / start_as_client(), so changing main_ip_addr between rooms works.
func _pick_scheme_from_address() -> void:
  if _signal_connected:
    return
  _use_secure = not _is_local_address(_parse_address()["host"])
  _scheme_fallback_tried = false


## The signaling socket closed without us asking it to (server went down, network dropped, or the connection attempt failed).
## The server drops us from our room when that happens, and reconnecting would only give us a new peer id with no room,
## so instead we reset (which tells the subscribe_to_disconnected() listeners), ready for the next start_as_host() / start_as_client().
func _on_signaling_lost() -> void:
  _debug_log("signaling_lost", {
    "room_code": current_room_code,
    "was_host": is_host,
    # 1000 = closed on purpose, 1001 = going away, 1006 = dropped with no goodbye (network / proxy / sleep)
    "close_code": _socket.get_close_code(),
    "close_reason": _socket.get_close_reason()
  })
  _signal_connected = false

  # We never got a welcome from the server, so this attempt never really connected. If the URL was auto-picked,
  # try the other scheme (ws <-> wss) once before giving up.
  if own_peer_id == 0 and _pending_role != "" and signaling_url.strip_edges().is_empty() and not _scheme_fallback_tried:
    _scheme_fallback_tried = true
    _use_secure = not _use_secure
    _debug_log("signaling_scheme_fallback", {
      "trying_url": _get_signaling_url()
    })
    _socket = WebSocketPeer.new()
    if _connect_signaling():
      return

  if not (is_host or is_client or own_peer_id != 0):
    return

  disconnect_from_room("signaling_closed")


## Every few seconds, recreates any WebRTC peer connection that is failed, disconnected or closed.
func _update_webrtc_reconnects(_delta: float) -> void:
  _webrtc_reconnect_cooldown -= _delta
  if _webrtc_reconnect_cooldown > 0.0:
    return

  _webrtc_reconnect_cooldown = _webrtc_reconnect_interval

  if own_peer_id == 0 or not _signal_connected:
    return

  var peers_to_retry: Array = []
  for remote_peer_id in _webrtc_peers.keys():
    var rtc: WebRTCPeerConnection = _webrtc_peers[remote_peer_id]
    var state := rtc.get_connection_state()
    if state == WebRTCPeerConnection.STATE_CONNECTED:
      continue
    if state in [WebRTCPeerConnection.STATE_FAILED, WebRTCPeerConnection.STATE_DISCONNECTED, WebRTCPeerConnection.STATE_CLOSED]:
      peers_to_retry.append(int(remote_peer_id))

  for remote_peer_id in peers_to_retry:
    _debug_log("webrtc_peer_reconnect_attempt", {
      "remote_peer_id": remote_peer_id,
      "is_host": is_host,
      "host_peer_id": host_peer_id,
      "room_code": current_room_code
    })
    _remove_webrtc_peer(remote_peer_id)
    # Only the side that made the offer last time makes it again. If both sides offered, they'd collide.
    _ensure_peer_connection(remote_peer_id, bool(_we_offer_to_peer.get(remote_peer_id, false)))


## Becomes the host: connects to the signaling server and asks it to create a room.
##
## Doesn't return anything. Listen with subscribe_to_started_hosting() to find out when the room exists.
## Once it does, current_room_code holds the code others use to join, and host_peer_id == own_peer_id.
func start_as_host():
  _pick_scheme_from_address()
  _mesh_ready = false
  is_host = true
  is_client = false
  _pending_role = "host"
  _pending_room_code = ""
  _debug_log("start_as_host", {
    "own_peer_id": own_peer_id
  })
  if not _connect_signaling():
    _debug_log("start_as_host_connect_failed")
    # Don't stay stuck as a half-started host: tell listeners and reset.
    disconnect_from_room("signaling_closed")
    return

  _send_pending_role_handshake()

## Becomes a client: checks that the room code exists, then joins it.
##
## The code is trimmed and uppercased first. Awaits until the join succeeds, fails, or
## join_timeout_seconds passes, so call it with `await`.
##
## Returns true if the room was joined. Returns false (with a push_warning explaining why) if the code
## is empty, the code doesn't exist, the server can't be reached, the server reports an error, or it times out.
## On success, subscribers from subscribe_to_join_room() fire before this returns.
func start_as_client(room_code: String) -> bool:
  var normalized_room_code := room_code.strip_edges().to_upper()
  if normalized_room_code.is_empty():
    _debug_log("start_as_client_empty_code")
    push_warning("Join failed: room code is empty.")
    return false

  _pick_scheme_from_address()
  _join_result_ready = false
  _join_result_success = false
  _mesh_ready = false

  is_client = true
  is_host = false
  _pending_role = "client"
  _pending_room_code = normalized_room_code
  _pending_join_after_check = true
  _debug_log("start_as_client", {
    "room_code": normalized_room_code,
    "own_peer_id": own_peer_id
  })

  var connected := _connect_signaling()
  if not connected:
    _debug_log("start_as_client_connect_failed")
    _complete_join_attempt(false, "Join failed: could not connect to signaling server.")
    return false

  _send_pending_role_handshake()

  var timeout_timer := get_tree().create_timer(join_timeout_seconds)

  while not _join_result_ready and timeout_timer.time_left > 0.0:
    await get_tree().process_frame

  if not _join_result_ready:
    _complete_join_attempt(false, "Join failed: timed out waiting for server response.")

  var joined := _join_result_success

  # A failed join must not leave us connected to the signaling server: that would keep a peer id with no room.
  # Drop the connection so own_peer_id goes back to 0 (a new id is handed out the next time we connect).
  if not joined and own_peer_id != 0:
    disconnect_from_room("join_failed")

  return joined


## Leaves the current room and resets everything, so you can call start_as_host() or start_as_client() again.
##
## If you're the host, closing your signaling connection ends the room: the signaling server tells the clients you
## left, and their subscribe_to_host_left() callbacks fire. If you're a client, you just leave and the others see
## you go through their subscribe_to_peer_leave_room() callbacks.
##
## Everything tied to the old room is cleared: peer connections, queued and unacknowledged messages, room code,
## host / client role, and your peer id (the server gives you a new one next time).
## Your subscriptions are kept, so you don't need to subscribe again for the next room.
## If a start_as_client() call is still waiting for a response, it finishes and returns false.
##
## Once everything is reset, two things fire, in this order:
##   1. subscribe_to_peer_leave_room() callbacks, once for every peer that was still in the room with you, so things
##      like "remove other players" work the same as when a peer leaves normally. Their info has "reason": "we_disconnected".
##   2. subscribe_to_disconnected() callbacks, once, with the details of the room you just left.
## The disconnected callbacks only fire if you were actually in a room (or connecting to one), so calling this when
## nothing is going on does nothing.
##
## reason is what the disconnected callbacks are told. Calling this yourself keeps the default "we_disconnected".
## The manager passes "room_closed" or "signaling_closed" when it kicks you out.
func disconnect_from_room(reason: String = "we_disconnected") -> void:
  _debug_log("disconnect_from_room", {
    "reason": reason,
    "was_host": is_host,
    "was_client": is_client,
    "room_code": current_room_code,
    "own_peer_id": own_peer_id
  })

  # Remember who was in the room (and the room details) so we can tell subscribers after the reset.
  var leaving_peer_ids: Array[int] = _room_peer_ids.duplicate()
  var left_room_code := current_room_code
  var left_host_peer_id := host_peer_id
  var left_own_peer_id := own_peer_id
  var was_host_of_room := is_host
  var was_in_session := is_host or is_client or own_peer_id != 0 or _signal_connected

  # Unblock a start_as_client() that's still waiting on the server.
  if _pending_role == "client" and not _join_result_ready:
    _complete_join_attempt(false)

  # Tear down every peer connection (removes it from the mesh first, then closes it).
  for remote_peer_id in _webrtc_peers.keys():
    _remove_webrtc_peer(int(remote_peer_id))

  if multiplayer.multiplayer_peer != null:
    multiplayer.multiplayer_peer = null
  peer = WebRTCMultiplayerPeer.new()

  # Close signaling. The server treats this as us leaving (and ends the room if we were the host).
  if _socket.get_ready_state() != WebSocketPeer.STATE_CLOSED:
    _socket.close(1000, "left room")
    _socket.poll()
  _socket = WebSocketPeer.new()
  _signal_connected = false

  # Reset role and room state.
  is_host = false
  is_client = false
  own_peer_id = 0
  host_peer_id = 0
  current_room_code = ""
  _pending_role = ""
  _pending_room_code = ""
  _pending_join_after_check = false
  _join_result_ready = false
  _join_result_success = false
  _mesh_ready = false
  _host_left_notified = false

  # Clear messaging state.
  _webrtc_peers.clear()
  _room_peer_ids.clear()
  _queued_signal_messages.clear()
  _pending_remote_ice_candidates.clear()
  _remote_description_ready_by_peer.clear()
  _pending_peer_messages.clear()
  _pending_ack_messages.clear()
  _seen_transport_message_ids.clear()
  _expected_next_message_ids_by_peer.clear()
  _ordered_incoming_messages.clear()
  _last_logged_peer_state.clear()
  _we_offer_to_peer.clear()
  _last_reported_peer_state.clear()
  _session_id += 1
  _next_transport_message_id_by_peer.clear()
  _webrtc_reconnect_cooldown = 0.0

  # Everyone who was in the room is now gone from our point of view. This runs after the reset so a callback
  # can safely call start_as_host() / start_as_client() straight away.
  for leaving_peer_id in leaving_peer_ids:
    _notify_subscribers(_peer_leave_room_subscribers, {
      "left_peer_id": leaving_peer_id,
      "room_code": left_room_code,
      "host_peer_id": left_host_peer_id,
      "own_peer_id": left_own_peer_id,
      "reason": "we_disconnected"
    })

  if was_in_session:
    var disconnected_info := {
      "reason": reason,
      "room_code": left_room_code,
      "was_host": was_host_of_room,
      "host_peer_id": left_host_peer_id,
      "own_peer_id": left_own_peer_id
    }
    _debug_log("disconnected", disconnected_info)
    _notify_subscribers(_disconnected_subscribers, disconnected_info)


## HOST ONLY: register a callback for messages that clients send with send_to_host().
##
## Callback signature: callback(from_peer_id: int, payload: Dictionary)
##   - from_peer_id is the peer id of the client who sent it. It is filled in automatically
##     (from the RPC sender), so clients don't need to put their own id in the payload.
##   - payload is exactly what the client passed to send_to_host(). Internal transport fields
##     (__msg_id__, __ack_required__, __ack__) are removed.
##
## Never fires on a client. Callbacks can't be unsubscribed, and subscribing the same callable twice calls it twice.
func subscribe_to_client_messages(callback: Callable) -> void:
  _client_message_subscribers.append(callback)
  _debug_log("subscribed_client_messages", {
    "count": _client_message_subscribers.size()
  })


## CLIENT ONLY: register a callback for messages that the host sends with send_to_client() or send_to_all_clients().
##
## Callback signature: callback(from_peer_id: int, payload: Dictionary)
##   - from_peer_id is the host's peer id (same as host_peer_id). It is filled in automatically.
##     Messages claiming to come from anyone other than the host are dropped.
##   - payload is exactly what the host passed in. Internal transport fields are removed.
##
## Never fires on the host. Callbacks can't be unsubscribed, and subscribing the same callable twice calls it twice.
func subscribe_to_host_messages(callback: Callable) -> void:
  _host_message_subscribers.append(callback)
  _debug_log("subscribed_host_messages", {
    "count": _host_message_subscribers.size()
  })


## Register a callback for when your room has been created and you are the host.
##
## Callback signature: callback(info: Dictionary)
##   info = {
##     "room_code": String,     # the code others use to join
##     "host_peer_id": int,     # your own peer id
##     "own_peer_id": int       # your own peer id
##   }
func subscribe_to_started_hosting(callback: Callable) -> void:
  _started_hosting_subscribers.append(callback)
  _debug_log("subscribed_started_hosting", {
    "count": _started_hosting_subscribers.size()
  })


## Register a callback for when you successfully join someone's room as a client.
##
## Callback signature: callback(info: Dictionary)
##   info = {
##     "room_code": String,
##     "host_peer_id": int,     # the host's peer id
##     "own_peer_id": int,      # your peer id
##     "peers": Array           # peer ids already in the room, as reported by the signaling server
##   }
##
## Fires before the per-peer callbacks from subscribe_to_peer_join_room() for those existing peers.
func subscribe_to_join_room(callback: Callable) -> void:
  _join_room_subscribers.append(callback)


## Register a callback for when a peer is in the room with you.
##
## Fires in two situations:
##   - Someone new joins the room while you're in it (you are an existing peer).
##   - You join a room: it fires once for each peer already in it (you are the new peer).
## It never fires for your own peer id.
##
## Callback signature: callback(info: Dictionary)
##   info = {
##     "joined_peer_id": int,   # the peer that joined / is already in the room
##     "room_code": String,
##     "host_peer_id": int,
##     "own_peer_id": int
##   }
##
## The peer is registered so send_to_host() / send_to_client() work for it right away,
## but its WebRTC connection may still be connecting. Messages are queued and sent once it's up.
##
## If replay_existing is true (the default), the callback is also called right away, once for each peer already
## in the room. This matters when you subscribe AFTER joining (for example when a game scene is created once the
## join has finished). Without it you'd miss the peers that were already there. Pass false to only hear about
## peers that join from now on.
func subscribe_to_peer_join_room(callback: Callable, replay_existing: bool = true) -> void:
  _peer_join_room_subscribers.append(callback)

  if not replay_existing:
    return

  for existing_peer_id in _room_peer_ids.duplicate():
    if callback.is_valid():
      callback.call(_make_peer_join_info(existing_peer_id))


## Returns the peer ids currently in the room with you (not including your own id).
## Includes the host if you're a client.
func get_room_peer_ids() -> Array[int]:
  return _room_peer_ids.duplicate()


## Returns the peer ids of the players whose connection is actually up right now, sorted from lowest to highest.
## Unlike get_room_peer_ids(), this leaves out peers that are in the room but still connecting (or whose connection dropped).
## Includes your own id by default, as long as you're in a room. Pass include_self = false to get only the others.
## Returns an empty array if you're not in a room.
func get_connected_players(include_self: bool = true) -> Array[int]:
  var connected: Array[int] = []

  if own_peer_id == 0 or not (is_host or is_client):
    return connected

  if include_self:
    connected.append(own_peer_id)

  for room_peer_id in _room_peer_ids:
    if not _webrtc_peers.has(room_peer_id):
      continue

    var rtc: WebRTCPeerConnection = _webrtc_peers[room_peer_id]
    if rtc.get_connection_state() == WebRTCPeerConnection.STATE_CONNECTED and _is_rpc_target_available(room_peer_id):
      connected.append(room_peer_id)

  connected.sort()
  return connected


## Builds the info dictionary passed to peer-join callbacks.
func _make_peer_join_info(joined_peer_id: int) -> Dictionary:
  return {
    "joined_peer_id": joined_peer_id,
    "room_code": current_room_code,
    "host_peer_id": host_peer_id,
    "own_peer_id": own_peer_id
  }


## Register a callback for when a peer leaves the room.
##
## Callback signature: callback(info: Dictionary)
##   info = {
##     "left_peer_id": int,     # the peer that left
##     "room_code": String,
##     "host_peer_id": int,     # still the old host id at this point, even if the host is the one who left
##     "own_peer_id": int
##   }
##
## If the host is the peer that left, subscribe_to_host_left() callbacks fire right after these.
##
## It also fires, once per remaining peer, when YOU leave the room (disconnect_from_room(), or being kicked out), just before subscribe_to_disconnected().
## In that case info has an extra "reason": "we_disconnected", and the callbacks fire after your state is reset.
func subscribe_to_peer_leave_room(callback: Callable) -> void:
  _peer_leave_room_subscribers.append(callback)


## Register a callback for when you're no longer in a room, however that happened. Use it to send the player back to the menu.
##
## Callback signature: callback(info: Dictionary)
##   info = {
##     "reason": String,        # "we_disconnected": you called disconnect_from_room() yourself
##                              # "room_closed": the host left and the server closed the room
##                              # "signaling_closed": the connection to the signaling server was lost or failed
##                              # "webrtc_unavailable": WebRTC doesn't work in this build (e.g. the extension is missing)
##     "room_code": String,     # may be empty if you hadn't joined a room yet
##     "was_host": bool,
##     "host_peer_id": int,
##     "own_peer_id": int
##   }
## These values are from the room you just left, since the manager has already cleared its own copies.
##
## This fires after everything is reset and after the peer-leave callbacks, so you can immediately call
## start_as_host() or start_as_client() again from inside it. It fires once per room, including when you call
## disconnect_from_room() yourself (reason "we_disconnected").
## When the host leaves, subscribe_to_host_left() callbacks fire first, then the peer-leave callbacks, then these with reason "room_closed".
func subscribe_to_disconnected(callback: Callable) -> void:
  _disconnected_subscribers.append(callback)


## Register a callback for when the host leaves the room. Fires at most once per room.
##
## Callback signature: callback(info: Dictionary)
##   info = {
##     "left_host_peer_id": int,
##     "own_peer_id": int,
##     "room_code": String,
##     "reason": String         # currently always "peer_left"
##   }
##
## On clients, host_peer_id is reset to 0 after this fires, so send_to_host() will return false.
func subscribe_to_host_left(callback: Callable) -> void:
  _host_left_subscribers.append(callback)


## Notifies host-left subscribers, only once per room.
func _notify_host_left(left_host_peer_id: int, reason: String = "peer_left") -> void:
  if _host_left_notified:
    return

  _host_left_notified = true
  var info := {
    "left_host_peer_id": left_host_peer_id,
    "own_peer_id": own_peer_id,
    "room_code": current_room_code,
    "reason": reason
  }
  _notify_subscribers(_host_left_subscribers, info)
  _debug_log("host_left", info)


## CLIENT ONLY: sends a payload to the host.
##
## The host's subscribe_to_client_messages() callback gets (your_peer_id, payload). Your peer id is
## attached automatically, so you don't need to add it to the payload.
##
## If require_ack is false, it's sent once with no confirmation. If it's true, the message is given an id, resent every
## ack_retry_interval_seconds until the host acknowledges it (up to ack_max_retry_attempts or ack_max_pending_seconds),
## and the host receives it in order with duplicates dropped. There's no callback if it finally gives up.
## Your original payload dictionary is not modified.
##
## Returns true if the message was accepted: sent right away, or queued until the connection is ready.
## It does NOT mean it was delivered. Returns false (and nothing is sent) if you're not connected to signaling yet,
## you are the host, or the host isn't known or isn't in the WebRTC mesh.
func send_to_host(payload: Dictionary, require_ack: bool = false) -> bool:
  if own_peer_id == 0 or not _signal_connected:
    _debug_log("send_to_host_blocked", {
      "reason": "not_ready",
      "own_peer_id": own_peer_id,
      "signal_connected": _signal_connected
    })
    return false

  if is_host:
    _debug_log("send_to_host_blocked", {
      "reason": "called_from_host"
    })
    return false

  if host_peer_id == 0 or not _webrtc_peers.has(host_peer_id):
    _debug_log("send_to_host_blocked", {
      "reason": "host_not_registered",
      "host_peer_id": host_peer_id,
      "known_webrtc_peers": _webrtc_peers.keys()
    })
    return false

  if not _has_mesh_peer(host_peer_id):
    _debug_log("send_to_host_blocked", {
      "reason": "host_missing_in_mesh",
      "host_peer_id": host_peer_id
    })
    _drop_stale_peer_reference(host_peer_id)
    return false

  var final_payload := payload
  if require_ack:
    final_payload = _wrap_transport_message(payload, true, host_peer_id)
    _register_pending_ack(host_peer_id, "to_host", final_payload)

  _send_or_queue_peer_message(host_peer_id, "to_host", final_payload)
  _debug_log("send_to_host_accepted", {
    "host_peer_id": host_peer_id,
    "payload_type": str(payload.get("type", "")),
    "require_ack": require_ack
  })
  return true


## HOST ONLY: sends a payload to one client.
##
## That client's subscribe_to_host_messages() callback gets (host_peer_id, payload). The host's peer id is
## attached automatically, so you don't need to add it to the payload.
##
## If require_ack is false, it's sent once with no confirmation. If it's true, the message is given an id, resent every
## ack_retry_interval_seconds until the client acknowledges it (up to ack_max_retry_attempts or ack_max_pending_seconds),
## and the client receives it in order with duplicates dropped. There's no callback if it finally gives up.
## Your original payload dictionary is not modified.
##
## Returns true if the message was accepted: sent right away, or queued until the connection is ready.
## It does NOT mean it was delivered. Returns false (and nothing is sent) if you're not connected to signaling yet,
## you aren't the host, client_peer_id is your own id, or that peer isn't known or isn't in the WebRTC mesh.
func send_to_client(client_peer_id: int, payload: Dictionary, require_ack: bool = false) -> bool:
  if own_peer_id == 0 or not _signal_connected:
    _debug_log("send_to_client_blocked", {
      "reason": "not_ready",
      "target_peer_id": client_peer_id
    })
    return false

  if not is_host:
    _debug_log("send_to_client_blocked", {
      "reason": "caller_not_host",
      "target_peer_id": client_peer_id
    })
    return false

  if client_peer_id == own_peer_id or not _webrtc_peers.has(client_peer_id):
    _debug_log("send_to_client_blocked", {
      "reason": "target_not_registered",
      "target_peer_id": client_peer_id,
      "known_webrtc_peers": _webrtc_peers.keys()
    })
    return false

  if not _has_mesh_peer(client_peer_id):
    _debug_log("send_to_client_blocked", {
      "reason": "target_missing_in_mesh",
      "target_peer_id": client_peer_id
    })
    _drop_stale_peer_reference(client_peer_id)
    return false

  var final_payload := payload
  if require_ack:
    final_payload = _wrap_transport_message(payload, true, client_peer_id)
    _register_pending_ack(client_peer_id, "to_client", final_payload)

  _send_or_queue_peer_message(client_peer_id, "to_client", final_payload)
  _debug_log("send_to_client_accepted", {
    "target_peer_id": client_peer_id,
    "payload_type": str(payload.get("type", "")),
    "require_ack": require_ack
  })
  return true


## HOST ONLY: sends a payload to every client in the room, except yourself.
##
## Each client's subscribe_to_host_messages() callback gets (host_peer_id, payload). The host's peer id is
## attached automatically. The host does not receive its own broadcast.
##
## require_ack works per client: each client's copy gets its own message id and is retried until that client acknowledges it.
## Peers that have dropped out of the WebRTC mesh are skipped and cleaned up.
##
## Returns true if the message was sent or queued to at least one client. Returns false if you aren't the host, aren't
## connected to signaling yet, or there was nobody to send to.
func send_to_all_clients(payload: Dictionary, require_ack: bool = false) -> bool:
  if own_peer_id == 0 or not _signal_connected:
    _debug_log("send_to_all_clients_blocked", {
      "reason": "not_ready",
      "own_peer_id": own_peer_id,
      "signal_connected": _signal_connected,
      "payload_type": str(payload.get("type", ""))
    })
    return false

  if not is_host:
    _debug_log("send_to_all_clients_blocked", {
      "reason": "caller_not_host",
      "payload_type": str(payload.get("type", ""))
    })
    return false

  var sent_any := false
  var stale_peer_ids: Array[int] = []
  for remote_peer_id in _webrtc_peers.keys():
    var target_peer_id := int(remote_peer_id)
    if target_peer_id == own_peer_id:
      continue

    if not _has_mesh_peer(target_peer_id):
      _debug_log("send_to_all_clients_skip", {
        "reason": "target_missing_in_mesh",
        "target_peer_id": target_peer_id
      })
      stale_peer_ids.append(target_peer_id)
      continue

    var final_payload := payload
    if require_ack:
      final_payload = _wrap_transport_message(payload, true, target_peer_id)
      _register_pending_ack(target_peer_id, "to_client", final_payload)

    _send_or_queue_peer_message(target_peer_id, "to_client", final_payload)
    sent_any = true

  for stale_id in stale_peer_ids:
    _drop_stale_peer_reference(stale_id)

  _debug_log("send_to_all_clients_done", {
    "sent_any": sent_any,
    "targets": _webrtc_peers.keys(),
    "payload_type": str(payload.get("type", "")),
    "require_ack": require_ack
  })

  return sent_any


## Returns true if the SceneMultiplayer peer exists and is connected.
func _is_multiplayer_connected() -> bool:
  if multiplayer.multiplayer_peer == null:
    return false

  return multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


## Returns true if the given peer is registered in the WebRTC mesh.
func _has_mesh_peer(remote_peer_id: int) -> bool:
  if peer == null:
    return false

  if peer.has_method("has_peer"):
    return bool(peer.call("has_peer", remote_peer_id))

  return _webrtc_peers.has(remote_peer_id)


## Returns true if the given peer is currently reachable through SceneMultiplayer, so RPCs can be sent to it.
func _is_rpc_target_available(remote_peer_id: int) -> bool:
  if multiplayer.multiplayer_peer == null:
    return false

  if multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
    return false

  var known_scene_peers: PackedInt32Array = multiplayer.get_peers()
  return known_scene_peers.has(remote_peer_id)


## Closes and forgets a peer connection that is no longer in the mesh, and clears its queued messages.
func _drop_stale_peer_reference(remote_peer_id: int) -> void:
  if not _webrtc_peers.has(remote_peer_id):
    return

  var rtc: WebRTCPeerConnection = _webrtc_peers[remote_peer_id]
  rtc.close()
  _webrtc_peers.erase(remote_peer_id)
  _pending_peer_messages.erase(remote_peer_id)
  _debug_log("dropped_stale_peer", {
    "peer_id": remote_peer_id
  })


## Returns the next outgoing message id for one receiving peer (1, 2, 3, ... separately for each peer).
func _generate_transport_message_id(target_peer_id: int) -> int:
  var message_id := int(_next_transport_message_id_by_peer.get(target_peer_id, 1))
  _next_transport_message_id_by_peer[target_peer_id] = message_id + 1
  return message_id


## Returns a copy of the payload with transport fields added:
##   __msg_id__ (used for acks, ordering and duplicate detection) and __ack_required__.
## The id counts up separately for each receiving peer (target_peer_id), because each receiver delivers the messages
## it gets in order and would wait forever for an id that was sent to someone else.
## These fields are removed again before subscribers see the payload.
func _wrap_transport_message(payload: Dictionary, require_ack: bool, target_peer_id: int) -> Dictionary:
  var wrapped := payload.duplicate(true)
  wrapped["__msg_id__"] = _generate_transport_message_id(target_peer_id)
  wrapped["__ack_required__"] = require_ack
  return wrapped


## Returns a copy of the payload with the internal transport fields removed (__msg_id__, __ack_required__, __ack__).
## This is what subscribers receive.
func _strip_transport_metadata(payload: Dictionary) -> Dictionary:
  var cleaned := payload.duplicate(true)
  cleaned.erase("__msg_id__")
  cleaned.erase("__ack_required__")
  cleaned.erase("__ack__")
  return cleaned


## Key for the pending-ack table. Message ids repeat across peers (each peer has its own count), so the key
## has to include which peer the message went to.
func _pending_ack_key(target_peer_id: int, message_id: int) -> String:
  return "%d:%d" % [target_peer_id, message_id]


## Tracks an outgoing message so it can be resent until the other side acknowledges it.
func _register_pending_ack(target_peer_id: int, route: String, payload: Dictionary) -> void:
  var message_id := int(payload.get("__msg_id__", -1))
  if message_id < 0:
    return

  var now_msec := Time.get_ticks_msec()

  _pending_ack_messages[_pending_ack_key(target_peer_id, message_id)] = {
    "target_peer_id": target_peer_id,
    "route": route,
    "payload": payload,
    "retries": 0,
    "created_at_msec": now_msec,
    "next_retry_at_msec": now_msec + int(max(0.05, ack_retry_interval_seconds) * 1000.0)
  }


## Records a received message id for a peer. Returns true if it was already seen (a duplicate).
func _mark_message_seen(from_peer_id: int, message_id: int) -> bool:
  if message_id < 0:
    return false

  if not _seen_transport_message_ids.has(from_peer_id):
    _seen_transport_message_ids[from_peer_id] = []

  var seen_ids: Array = _seen_transport_message_ids[from_peer_id]
  if seen_ids.has(message_id):
    return true

  seen_ids.append(message_id)
  if seen_ids.size() > 200:
    seen_ids = seen_ids.slice(seen_ids.size() - 200, seen_ids.size())
  _seen_transport_message_ids[from_peer_id] = seen_ids
  return false


## Strips transport metadata and hands the payload to the given subscribers.
func _deliver_incoming_payload(sender_peer_id: int, payload: Dictionary, subscribers: Array[Callable]) -> void:
  var cleaned_payload := _strip_transport_metadata(payload)
  _debug_log("rpc_payload_delivered", {
    "from_peer_id": sender_peer_id,
    "payload_type": str(cleaned_payload.get("type", "")),
    "message_id": int(payload.get("__msg_id__", -1))
  })
  _notify_peer_message_subscribers(subscribers, sender_peer_id, cleaned_payload)


## Delivers messages from a peer in message-id order, holding back early ones until the gap fills.
## Returns false if the message was older than expected and got dropped.
func _queue_ordered_transport_message(sender_peer_id: int, message_id: int, payload: Dictionary, subscribers: Array[Callable]) -> bool:
  if message_id < 0:
    _deliver_incoming_payload(sender_peer_id, payload, subscribers)
    return true

  var expected_id := int(_expected_next_message_ids_by_peer.get(sender_peer_id, 1))
  if message_id < expected_id:
    _debug_log("rpc_message_older_than_expected_dropped", {
      "peer_id": sender_peer_id,
      "message_id": message_id,
      "expected_id": expected_id,
      "payload_type": str(payload.get("type", ""))
    })
    return false

  if not _ordered_incoming_messages.has(sender_peer_id):
    _ordered_incoming_messages[sender_peer_id] = {}

  var pending: Dictionary = _ordered_incoming_messages[sender_peer_id]
  pending[message_id] = payload
  _ordered_incoming_messages[sender_peer_id] = pending

  while pending.has(expected_id):
    var next_payload: Dictionary = pending.get(expected_id, {})
    pending.erase(expected_id)
    _deliver_incoming_payload(sender_peer_id, next_payload, subscribers)
    expected_id += 1

  _expected_next_message_ids_by_peer[sender_peer_id] = expected_id
  if pending.is_empty():
    _ordered_incoming_messages.erase(sender_peer_id)
  else:
    _ordered_incoming_messages[sender_peer_id] = pending

  return true


## Stops retrying a message once its acknowledgement arrives.
func _handle_ack_received(remote_peer_id: int, message_id: int) -> void:
  _pending_ack_messages.erase(_pending_ack_key(remote_peer_id, message_id))
  _debug_log("ack_received", {
    "peer_id": remote_peer_id,
    "message_id": message_id
  })


## Resends unacknowledged messages on a timer, giving up after the max attempts or max pending time.
func _retry_pending_ack_messages() -> void:
  if _pending_ack_messages.is_empty():
    return

  var now_msec := Time.get_ticks_msec()

  var pending_keys: Array = _pending_ack_messages.keys()
  for pending_key in pending_keys:
    var pending: Dictionary = _pending_ack_messages.get(pending_key, {})
    if pending.is_empty():
      _pending_ack_messages.erase(pending_key)
      continue

    var target_peer_id := int(pending.get("target_peer_id", 0))
    var route := str(pending.get("route", "to_client"))
    var payload: Dictionary = pending.get("payload", {})
    var message_id := int(payload.get("__msg_id__", -1))
    var retries := int(pending.get("retries", 0))
    var created_at_msec := int(pending.get("created_at_msec", now_msec))
    var next_retry_at_msec := int(pending.get("next_retry_at_msec", 0))

    if ack_max_pending_seconds > 0.0 and (now_msec - created_at_msec) > int(ack_max_pending_seconds * 1000.0):
      _pending_ack_messages.erase(pending_key)
      _debug_log("ack_pending_timeout", {
        "message_id": message_id,
        "target_peer_id": target_peer_id,
        "payload_type": str(payload.get("type", ""))
      })
      continue

    if target_peer_id == 0 or not _has_mesh_peer(target_peer_id):
      continue

    if now_msec < next_retry_at_msec:
      continue

    if retries >= ack_max_retry_attempts:
      _pending_ack_messages.erase(pending_key)
      _debug_log("ack_retry_exhausted", {
        "message_id": message_id,
        "target_peer_id": target_peer_id,
        "payload_type": str(payload.get("type", ""))
      })
      continue

    var sent_immediately := _send_or_queue_peer_message(target_peer_id, route, payload)
    if sent_immediately:
      pending["retries"] = retries + 1

    pending["next_retry_at_msec"] = now_msec + int(max(0.05, ack_retry_interval_seconds) * 1000.0)
    _pending_ack_messages[pending_key] = pending


## Forgets everything message-related about a peer that has really left the room: its id counters, ordering and
## duplicate tracking, and any messages still waiting for its acknowledgement. NOT used when a connection is just being
## rebuilt, because then both sides keep counting from where they were.
func _forget_peer_transport_state(remote_peer_id: int) -> void:
  _next_transport_message_id_by_peer.erase(remote_peer_id)
  _expected_next_message_ids_by_peer.erase(remote_peer_id)
  _seen_transport_message_ids.erase(remote_peer_id)
  _ordered_incoming_messages.erase(remote_peer_id)

  for pending_key in _pending_ack_messages.keys():
    var pending: Dictionary = _pending_ack_messages[pending_key]
    if int(pending.get("target_peer_id", 0)) == remote_peer_id:
      _pending_ack_messages.erase(pending_key)


## Sends a message right away if the peer is connected, otherwise queues it to be sent later.
## Returns true only if it was sent immediately.
func _send_or_queue_peer_message(target_peer_id: int, route: String, payload: Dictionary) -> bool:
  if _is_peer_connected(target_peer_id):
    _debug_log("send_immediate", {
      "target_peer_id": target_peer_id,
      "route": route,
      "payload_type": str(payload.get("type", ""))
    })
    if _send_routed_peer_message(target_peer_id, route, payload):
      return true

  if not _pending_peer_messages.has(target_peer_id):
    _pending_peer_messages[target_peer_id] = []

  var queue: Array = _pending_peer_messages[target_peer_id]
  var payload_message_id := int(payload.get("__msg_id__", -1))
  if payload_message_id >= 0:
    for item in queue:
      var queued_route := str(item.get("route", ""))
      var queued_payload: Dictionary = item.get("payload", {})
      var queued_message_id := int(queued_payload.get("__msg_id__", -1))
      if queued_route == route and queued_message_id == payload_message_id:
        return false

  queue.append({
    "route": route,
    "payload": payload
  })
  _pending_peer_messages[target_peer_id] = queue
  _debug_log("message_queued", {
    "target_peer_id": target_peer_id,
    "route": route,
    "payload_type": str(payload.get("type", "")),
    "queue_size": queue.size(),
    "connection_state": _get_peer_connection_state_name(target_peer_id)
  })
  return false


## Sends a message over RPC to a peer, using the host or client route.
## Returns false if the message was dropped or deferred.
func _send_routed_peer_message(target_peer_id: int, route: String, payload: Dictionary) -> bool:
  if not _has_mesh_peer(target_peer_id):
    _debug_log("send_routed_dropped", {
      "reason": "target_missing_in_mesh",
      "target_peer_id": target_peer_id,
      "route": route,
      "payload_type": str(payload.get("type", ""))
    })
    _drop_stale_peer_reference(target_peer_id)
    return false

  if not _is_rpc_target_available(target_peer_id):
    _debug_log("send_routed_deferred", {
      "reason": "target_missing_in_scene_multiplayer",
      "target_peer_id": target_peer_id,
      "route": route,
      "payload_type": str(payload.get("type", ""))
    })
    return false

  if debug_packet_drop_chance > 0.0 && randf() < debug_packet_drop_chance:
    _debug_log("send_routed_dropped_debug", {
      "target_peer_id": target_peer_id,
      "route": route,
      "payload_type": str(payload.get("type", "")),
      "drop_chance": debug_packet_drop_chance
    })
    return false

  _debug_log("send_routed", {
    "target_peer_id": target_peer_id,
    "route": route,
    "payload_type": str(payload.get("type", ""))
  })
  if route == "to_host":
    _rpc_receive_from_client.rpc_id(target_peer_id, payload)
  else:
    _rpc_receive_from_host.rpc_id(target_peer_id, payload)

  return true


## Returns true if the peer's WebRTC connection is up and it is reachable via RPC.
func _is_peer_connected(remote_peer_id: int) -> bool:
  if not _webrtc_peers.has(remote_peer_id):
    _debug_log("peer_connected_check_missing", {
      "remote_peer_id": remote_peer_id
    })
    return false

  var rtc: WebRTCPeerConnection = _webrtc_peers[remote_peer_id]
  var state := rtc.get_connection_state()
  var state_name := _get_peer_connection_state_name(remote_peer_id)
  var connected := state == WebRTCPeerConnection.STATE_CONNECTED and _is_rpc_target_available(remote_peer_id)

  var last_state: String = str(_last_logged_peer_state.get(remote_peer_id, ""))
  if state_name != last_state and state != WebRTCPeerConnection.STATE_CONNECTED:
    _debug_log("peer_connection_state", {
      "remote_peer_id": remote_peer_id,
      "state": state_name,
      "rpc_target_available": _is_rpc_target_available(remote_peer_id)
    })
    _last_logged_peer_state[remote_peer_id] = state_name

  if state == WebRTCPeerConnection.STATE_CONNECTED:
    _last_logged_peer_state.erase(remote_peer_id)

  return connected


## Sends queued messages for every peer that is now connected, and drops queues for peers that no longer exist.
func _flush_pending_peer_messages() -> void:
  if _pending_peer_messages.is_empty():
    return

  var peer_ids: Array = _pending_peer_messages.keys()
  for raw_peer_id in peer_ids:
    var peer_id := int(raw_peer_id)

    if not _webrtc_peers.has(peer_id):
      _debug_log("flush_drop_missing_peer", {
        "peer_id": peer_id
      })
      _pending_peer_messages.erase(peer_id)
      continue

    if not _has_mesh_peer(peer_id):
      _debug_log("flush_drop_missing_mesh_peer", {
        "peer_id": peer_id
      })
      _drop_stale_peer_reference(peer_id)
      continue

    if not _is_peer_connected(peer_id):
      continue

    var queue: Array = _pending_peer_messages.get(peer_id, [])
    _debug_log("flush_sending_queue", {
      "peer_id": peer_id,
      "queue_size": queue.size()
    })
    var remaining_queue: Array = []
    for item in queue:
      var route := str(item.get("route", "to_client"))
      var msg_payload: Dictionary = item.get("payload", {})
      var sent := _send_routed_peer_message(peer_id, route, msg_payload)
      if not sent:
        remaining_queue.append(item)

    if remaining_queue.is_empty():
      _pending_peer_messages.erase(peer_id)
    else:
      _pending_peer_messages[peer_id] = remaining_queue
      _debug_log("flush_retained_queue", {
        "peer_id": peer_id,
        "remaining_queue_size": remaining_queue.size()
      })


## Opens the WebSocket to the signaling server. Returns false if it fails to start connecting.
func _connect_signaling() -> bool:
  if _signal_connected and _socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
    return true

  if _signal_connected and _socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
    _socket.close()
    _signal_connected = false

  var err := _socket.connect_to_url(_get_signaling_url())
  if err != OK:
    _debug_log("connect_signaling_failed", {
      "error": error_string(err)
    })
    push_error("Failed to connect to signaling server: %s" % error_string(err))
    return false

  _signal_connected = true
  _debug_log("connect_signaling_started")
  return true


## Sends a JSON message to the signaling server, if the socket is open.
func _send_signal(payload: Dictionary) -> void:
  if not _signal_connected:
    return

  if _socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
    return

  _socket.send_text(JSON.stringify(payload))


## Sends the first message for the pending role: create_room for a host, check_room for a client.
func _send_pending_role_handshake() -> void:
  if _socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
    return

  if own_peer_id == 0:
    return

  if _pending_role == "host":
    _send_signal({"type": "create_room"})
  elif _pending_role == "client" and _pending_join_after_check:
    _send_signal({"type": "check_room", "room": _pending_room_code})


## Handles one JSON message from the signaling server. Message types:
##   - welcome: the server assigns us own_peer_id. We then fetch TURN credentials before sending the create / join request.
##   - room_check_result: whether the room code we asked about exists (client join step 1).
##   - room_created: we're the host. Sets up the mesh and fires the started-hosting subscribers.
##   - room_joined: we're a client. Sets up the mesh, fires the join-room subscribers, then the peer-join subscribers for each existing peer.
##   - peer_joined: someone new joined. Creates a connection (and the offer) and fires the peer-join subscribers.
##   - peer_left: fires the peer-leave subscribers, and the host-left subscribers if it was the host, then removes the connection.
##   - signal: a WebRTC offer / answer / ICE candidate from another peer. Queued if the mesh isn't ready yet.
##   - error: fails a pending join, or logs a warning.
func _handle_server_message(raw_message: String) -> void:
  var data: Variant = JSON.parse_string(raw_message)
  if typeof(data) != TYPE_DICTIONARY:
    return

  var msg: Dictionary = data
  var msg_type: String = str(msg.get("type", ""))
  _debug_log("server_message", {
    "type": msg_type,
    "payload": msg
  })

  match msg_type:
    "welcome":
      _scheme_fallback_tried = false
      own_peer_id = int(msg.get("peer_id", 0))

      # Get TURN credentials before creating or joining a room, so every peer connection is built with them.
      # Without them only STUN is used, and players on different networks (strict routers, mobile data) can't connect.
      # Nothing else arrives from the server until we send the handshake below, so waiting here is safe.
      var session_at_welcome := _session_id
      await _refresh_turn_credentials_if_needed()
      if session_at_welcome != _session_id:
        return # we left / reset while waiting

      # If WebRTC doesn't work in this build, no peer connection can ever form. Stop here with a clear error
      # instead of joining a room and never connecting to anyone.
      if not _check_webrtc_available():
        push_error("WebRTC is not working in this build: it can't create peer connections (is the WebRTC extension included in the export?).")
        _socket.poll() # push out the diagnostics message before we close the connection
        disconnect_from_room("webrtc_unavailable")
        return

      _send_pending_role_handshake()
    "room_check_result":
      var checked_code := str(msg.get("room", ""))
      var exists := bool(msg.get("exists", false))
      if _pending_role == "client" and _pending_join_after_check and checked_code == _pending_room_code:
        if exists:
          _pending_join_after_check = false
          _send_signal({"type": "join_room", "room": _pending_room_code})
        else:
          _complete_join_attempt(false, "Join failed: room code '%s' does not exist." % _pending_room_code)
    "room_created":
      host_peer_id = own_peer_id
      _host_left_notified = false
      current_room_code = str(msg.get("room", ""))
      _setup_webrtc_mesh()
      _debug_log("room_created", {
        "room_code": current_room_code,
        "own_peer_id": own_peer_id
      })
      var started_hosting_info := {
        "room_code": current_room_code,
        "host_peer_id": host_peer_id,
        "own_peer_id": own_peer_id
      }
      _notify_subscribers(_started_hosting_subscribers, started_hosting_info)
      print("Created room code: %s as host id %d" % [current_room_code, own_peer_id])
    "room_joined":
      host_peer_id = int(msg.get("host_id", 0))
      _host_left_notified = false
      current_room_code = str(msg.get("room", ""))
      _setup_webrtc_mesh()
      _debug_log("room_joined", {
        "room_code": current_room_code,
        "host_peer_id": host_peer_id,
        "own_peer_id": own_peer_id
      })
      var peers: Array = msg.get("peers", [])
      for p in peers:
        var remote_id := int(p)
        if remote_id != own_peer_id:
          # Existing peers will offer to this newly joined peer on peer_joined.
          _ensure_peer_connection(remote_id, false)
      var joined_info := {
        "room_code": current_room_code,
        "host_peer_id": host_peer_id,
        "own_peer_id": own_peer_id,
        "peers": peers
      }
      _notify_subscribers(_join_room_subscribers, joined_info)

      # Fire the peer-join subscription for every peer already in the room,
      # so the newly joined peer sees them the same way existing peers see it.
      for p in peers:
        var existing_peer_id := int(p)
        if existing_peer_id == 0 or existing_peer_id == own_peer_id:
          continue
        if not _room_peer_ids.has(existing_peer_id):
          _room_peer_ids.append(existing_peer_id)
        _notify_subscribers(_peer_join_room_subscribers, _make_peer_join_info(existing_peer_id))

      _complete_join_attempt(true)
      print("Joined room code: %s as client id %d" % [current_room_code, own_peer_id])
    "peer_joined":
      var joined_peer_id := int(msg.get("peer_id", 0))
      if joined_peer_id != 0 and joined_peer_id != own_peer_id:
        # Register the peer before notifying subscribers so any immediate
        # send_to_client/send_to_all_clients call can route or queue to it.
        _ensure_peer_connection(joined_peer_id, true)
        _debug_log("peer_joined", {
          "joined_peer_id": joined_peer_id
        })
        if not _room_peer_ids.has(joined_peer_id):
          _room_peer_ids.append(joined_peer_id)
        _notify_subscribers(_peer_join_room_subscribers, _make_peer_join_info(joined_peer_id))
    "peer_left":
      var left_peer_id := int(msg.get("peer_id", 0))
      var was_host := left_peer_id != 0 and left_peer_id == host_peer_id
      _debug_log("peer_left", {
        "left_peer_id": left_peer_id
      })
      var peer_leave_info := {
        "left_peer_id": left_peer_id,
        "room_code": current_room_code,
        "host_peer_id": host_peer_id,
        "own_peer_id": own_peer_id
      }
      _notify_subscribers(_peer_leave_room_subscribers, peer_leave_info)

      if was_host:
        _notify_host_left(left_peer_id)
        if is_client:
          host_peer_id = 0

      _room_peer_ids.erase(left_peer_id)
      _forget_peer_transport_state(left_peer_id)
      _remove_webrtc_peer(left_peer_id)
    "signal":
      if not _mesh_ready:
        _queued_signal_messages.append(msg.duplicate(true))
      else:
        _handle_signal_payload(msg)
    "room_closed":
      # The host left and the server closed the room. We've already been removed from it on the server.
      _debug_log("room_closed", {
        "room_code": current_room_code,
        "reason": str(msg.get("reason", ""))
      })
      disconnect_from_room("room_closed")
    "error":
      var error_message := str(msg.get("message", "Unknown error"))

      # A server that doesn't know our diagnostics messages answers each one with this. It has nothing to do with
      # joining, so don't let it fail a join that's in progress.
      if error_message.begins_with("Unknown message type"):
        push_warning("Signaling server error: %s" % error_message)
        return

      if _pending_role == "client" and not _join_result_ready:
        _complete_join_attempt(false, "Join failed: %s" % error_message)
      push_warning("Signaling server error: %s" % error_message)


## Finishes a join attempt with a success or failure result, and warns on failure.
func _complete_join_attempt(success: bool, warning_message: String = "") -> void:
  _join_result_ready = true
  _join_result_success = success
  _pending_join_after_check = false

  if success:
    _pending_role = ""
    return

  is_client = false
  _pending_role = ""

  if warning_message != "":
    push_warning(warning_message)


## Resets all peer connections and creates a fresh WebRTC mesh for this peer id.
func _setup_webrtc_mesh() -> void:
  for remote_peer_id in _webrtc_peers.keys():
    var old_rtc: WebRTCPeerConnection = _webrtc_peers[remote_peer_id]
    old_rtc.close()
  _webrtc_peers.clear()
  _we_offer_to_peer.clear()
  _last_reported_peer_state.clear()
  _room_peer_ids.clear()
  _pending_peer_messages.clear()
  _pending_remote_ice_candidates.clear()
  _remote_description_ready_by_peer.clear()

  if multiplayer.multiplayer_peer != null:
    multiplayer.multiplayer_peer = null

  peer = WebRTCMultiplayerPeer.new()
  peer.create_mesh(own_peer_id)
  multiplayer.multiplayer_peer = peer
  _mesh_ready = true
  _flush_queued_signal_messages()


## Checks that WebRTC really works in this build, by doing the same two things a real room does: create a mesh peer
## and add a connection to it (which creates its data channels). A build that is missing the WebRTC extension can pass
## a plain initialize() and still fail here, which is why initialize() alone isn't enough.
## Logs the result with the OS, Godot version, whether this is an exported build and which GDExtensions loaded
## (all sent to the server's log). Returns true if WebRTC is usable.
func _check_webrtc_available() -> bool:
  var test_rtc := WebRTCPeerConnection.new()
  var init_err := test_rtc.initialize(_build_ice_config())

  var mesh_err: int = ERR_UNCONFIGURED
  var add_err: int = ERR_UNCONFIGURED
  var test_mesh := WebRTCMultiplayerPeer.new()
  if init_err == OK:
    mesh_err = test_mesh.create_mesh(1)
    if mesh_err == OK:
      add_err = test_mesh.add_peer(test_rtc, 2)
      if add_err == OK:
        test_mesh.remove_peer(2)

  test_mesh.close()
  if init_err == OK:
    test_rtc.close()

  var ok := init_err == OK and mesh_err == OK and add_err == OK
  var failure := ""
  if init_err != OK:
    failure = "initialize: %s" % error_string(init_err)
  elif mesh_err != OK:
    failure = "create_mesh: %s" % error_string(mesh_err)
  elif add_err != OK:
    failure = "add_peer: %s" % error_string(add_err)

  _debug_log("webrtc_environment", {
    "ok": ok,
    "error": failure,
    "os": OS.get_name(),
    "godot": str(Engine.get_version_info().get("string", "")),
    "exported_build": not OS.has_feature("editor"),
    "loaded_extensions": Array(GDExtensionManager.get_loaded_extensions())
  })
  return ok


## Adds the ttl query parameter to the TURN credentials URL.
func _append_ttl_to_turn_endpoint(base_url: String, ttl: int) -> String:
  if base_url.find("?") == -1:
    return "%s?ttl=%d" % [base_url, ttl]
  return "%s&ttl=%d" % [base_url, ttl]


## Fetches TURN/ICE server credentials from the credentials endpoint when missing, stale, or forced.
## If a request is already running, waits for it instead of sending another.
func _refresh_turn_credentials_if_needed(force: bool = false) -> void:
  var endpoint := _get_turn_credentials_endpoint()
  if endpoint.is_empty():
    return

  var now := int(Time.get_unix_time_from_system())
  var should_refresh := force

  if not should_refresh:
    if not _turn_credentials_ready:
      should_refresh = true
    elif (now - _last_turn_credentials_fetch_unix) >= turn_credentials_refresh_seconds:
      should_refresh = true

  if not should_refresh:
    return

  if _turn_credentials_request_in_flight:
    while _turn_credentials_request_in_flight:
      await get_tree().process_frame
    return

  _turn_credentials_request_in_flight = true

  var request_url := _append_ttl_to_turn_endpoint(endpoint, max(60, turn_credentials_ttl_seconds))
  var req_err := _turn_http_request.request(
    request_url,
    PackedStringArray(["Accept: application/json"]),
    HTTPClient.METHOD_GET
  )
  if req_err != OK:
    _turn_credentials_request_in_flight = false
    _debug_log("turn_credentials_request_failed", {
      "error": error_string(req_err)
    })
    return

  var response: Array = await _turn_http_request.request_completed
  _turn_credentials_request_in_flight = false

  if response.size() < 4:
    _debug_log("turn_credentials_invalid_response", {
      "reason": "missing_response_fields"
    })
    return

  var response_code := int(response[1])
  var body_bytes: PackedByteArray = response[3]
  var body_text := body_bytes.get_string_from_utf8()

  if response_code < 200 or response_code >= 300:
    _debug_log("turn_credentials_http_error", {
      "response_code": response_code,
      "response_body": body_text
    })
    return

  var parsed: Variant = JSON.parse_string(body_text)
  if typeof(parsed) != TYPE_DICTIONARY:
    _debug_log("turn_credentials_parse_error", {
      "response_body": body_text
    })
    return

  var payload: Dictionary = parsed
  var received_ice_servers: Variant = payload.get("iceServers", [])
  if typeof(received_ice_servers) != TYPE_ARRAY or received_ice_servers.is_empty():
    _debug_log("turn_credentials_missing_ice_servers", {
      "payload": payload
    })
    return

  ice_servers = received_ice_servers
  _turn_credentials_ready = true
  _last_turn_credentials_fetch_unix = now
  _debug_log("turn_credentials_updated", {
    "ice_server_count": ice_servers.size(),
    "ttl_seconds": turn_credentials_ttl_seconds
  })


## Processes signaling messages that arrived before the mesh was ready.
func _flush_queued_signal_messages() -> void:
  if not _mesh_ready or _queued_signal_messages.is_empty():
    return

  var queued_messages := _queued_signal_messages.duplicate(true)
  _queued_signal_messages.clear()
  for queued_msg in queued_messages:
    if typeof(queued_msg) == TYPE_DICTIONARY:
      _handle_signal_payload(queued_msg)


## Holds an ICE candidate that arrived before the remote description was set.
func _queue_remote_ice_candidate(from_peer_id: int, payload: Dictionary) -> void:
  if not _pending_remote_ice_candidates.has(from_peer_id):
    _pending_remote_ice_candidates[from_peer_id] = []

  var pending_candidates: Array = _pending_remote_ice_candidates[from_peer_id]
  pending_candidates.append(payload.duplicate(true))
  _pending_remote_ice_candidates[from_peer_id] = pending_candidates
  _debug_log("ice_candidate_queued", {
    "from_peer_id": from_peer_id,
    "queued_count": pending_candidates.size()
  })


## Applies held ICE candidates for a peer once its remote description is set.
func _flush_pending_remote_ice_candidates(from_peer_id: int) -> void:
  if not _pending_remote_ice_candidates.has(from_peer_id):
    return

  var rtc: WebRTCPeerConnection = _webrtc_peers.get(from_peer_id, null)
  if rtc == null:
    return

  var pending_candidates: Array = _pending_remote_ice_candidates.get(from_peer_id, [])
  _pending_remote_ice_candidates.erase(from_peer_id)
  for candidate in pending_candidates:
    rtc.add_ice_candidate(
      str(candidate.get("media", "")),
      int(candidate.get("index", 0)),
      str(candidate.get("name", ""))
    )


## Builds the ICE server config (STUN/TURN) for new peer connections, with a public STUN fallback.
func _build_ice_config() -> Dictionary:
  var config: Dictionary = {"iceServers": []}

  var configured_servers: Array = []
  if not ice_servers.is_empty():
    configured_servers = ice_servers.duplicate(true)

  var fallback_turn_url := _get_turn_server_url()
  if not _turn_credentials_ready and not fallback_turn_url.is_empty():
    configured_servers.push_back({
      "urls": [fallback_turn_url],
      "username": turn_username,
      "credential": turn_password
    })

  for entry in configured_servers:
    if typeof(entry) != TYPE_DICTIONARY:
      continue

    var normalized_entry: Dictionary = {}
    var urls: Variant = entry.get("urls", [])
    if typeof(urls) == TYPE_ARRAY:
      normalized_entry["urls"] = urls
    elif typeof(urls) == TYPE_STRING:
      normalized_entry["urls"] = [urls]

    if entry.has("username"):
      normalized_entry["username"] = str(entry.get("username", ""))
    if entry.has("credential"):
      normalized_entry["credential"] = str(entry.get("credential", ""))
    if entry.has("password"):
      normalized_entry["credential"] = str(entry.get("password", ""))

    if normalized_entry.has("urls"):
      config["iceServers"].append(normalized_entry)

  if config["iceServers"].is_empty():
    config["iceServers"] = [{"urls": ["stun:stun.l.google.com:19302"]}]

  return config


## Creates a WebRTC connection for a peer and adds it to the mesh, if it doesn't exist yet.
## If create_offer is true, starts the offer for this peer.
func _ensure_peer_connection(remote_peer_id: int, create_offer: bool = false) -> void:
  if not _mesh_ready:
    _debug_log("peer_connection_deferred", {
      "remote_peer_id": remote_peer_id,
      "reason": "mesh_not_ready"
    })
    return

  if _webrtc_peers.has(remote_peer_id):
    return

  var rtc := WebRTCPeerConnection.new()
  var config := _build_ice_config()

  var init_err := rtc.initialize(config)
  if init_err != OK:
    _debug_log("webrtc_initialize_failed", {
      "remote_peer_id": remote_peer_id,
      "error": error_string(init_err)
    })
    push_error("Failed to initialize WebRTC peer %d" % remote_peer_id)
    return

  var ice_summary: Array = []
  for ice_server in config["iceServers"]:
    ice_summary.append({
      "urls": ice_server.get("urls", []),
      "has_credentials": ice_server.has("username")
    })
  _debug_log("ice_config_used", {
    "remote_peer_id": remote_peer_id,
    "servers": ice_summary
  })

  rtc.session_description_created.connect(_on_session_description_created.bind(remote_peer_id))
  rtc.ice_candidate_created.connect(_on_ice_candidate_created.bind(remote_peer_id))

  var add_err := peer.add_peer(rtc, remote_peer_id)
  if add_err != OK:
    _debug_log("add_peer_failed", {
      "remote_peer_id": remote_peer_id,
      "error": error_string(add_err)
    })
    push_error("Failed to add peer %d to multiplayer mesh" % remote_peer_id)
    rtc.close()
    return

  _webrtc_peers[remote_peer_id] = rtc
  _remote_description_ready_by_peer[remote_peer_id] = false
  _we_offer_to_peer[remote_peer_id] = create_offer
  _debug_log("peer_connection_added", {
    "remote_peer_id": remote_peer_id,
    "create_offer": create_offer
  })

  if create_offer:
    var offer_err := rtc.create_offer()
    if offer_err != OK:
      _debug_log("create_offer_failed", {
        "remote_peer_id": remote_peer_id,
        "error": error_string(offer_err)
      })


## Removes a peer from the mesh, closes its connection, and clears its queued state.
func _remove_webrtc_peer(remote_peer_id: int) -> void:
  if not _webrtc_peers.has(remote_peer_id):
    return

  var rtc: WebRTCPeerConnection = _webrtc_peers[remote_peer_id]

  # Remove from multiplayer mesh before closing; closing first can auto-drop
  # internal peer state and make remove_peer() fail with peer_map warnings.
  if peer != null:
    if peer.has_method("has_peer"):
      var has_remote_peer := bool(peer.call("has_peer", remote_peer_id))
      if has_remote_peer:
        peer.remove_peer(remote_peer_id)
    else:
      peer.remove_peer(remote_peer_id)

  rtc.close()
  _webrtc_peers.erase(remote_peer_id)
  _last_reported_peer_state.erase(remote_peer_id)
  _pending_peer_messages.erase(remote_peer_id)
  _pending_remote_ice_candidates.erase(remote_peer_id)
  _remote_description_ready_by_peer.erase(remote_peer_id)


## Handles a WebRTC signal (offer, answer or ICE candidate) from another peer.
func _handle_signal_payload(msg: Dictionary) -> void:
  var from_peer_id := int(msg.get("from_peer", 0))
  var payload: Dictionary = msg.get("data", {})
  var signal_type: String = str(payload.get("type", ""))

  _debug_log("signal_payload_received", {
    "from_peer_id": from_peer_id,
    "signal_type": signal_type,
    "payload_keys": payload.keys()
  })

  if signal_type == "offer":
    # The other side is starting over (a reconnect). A connection that already finished negotiating can't take a
    # second offer, so rebuild ours first.
    if _webrtc_peers.has(from_peer_id) and bool(_remote_description_ready_by_peer.get(from_peer_id, false)):
      _remove_webrtc_peer(from_peer_id)
    _ensure_peer_connection(from_peer_id, false)

  if not _webrtc_peers.has(from_peer_id):
    _debug_log("signal_payload_missing_peer", {
      "from_peer_id": from_peer_id,
      "signal_type": signal_type
    })
    return

  var rtc: WebRTCPeerConnection = _webrtc_peers[from_peer_id]

  match signal_type:
    "offer":
      _debug_log("setting_remote_offer", {
        "from_peer_id": from_peer_id,
        "sdp_length": str(payload.get("sdp", "")).length()
      })
      var offer_set_err := rtc.set_remote_description("offer", str(payload.get("sdp", "")))
      if offer_set_err != OK:
        _debug_log("set_remote_description_failed", {
          "from_peer_id": from_peer_id,
          "type": "offer",
          "error": error_string(offer_set_err)
        })
      _remote_description_ready_by_peer[from_peer_id] = true
      _flush_pending_remote_ice_candidates(from_peer_id)
    "answer":
      _debug_log("setting_remote_answer", {
        "from_peer_id": from_peer_id,
        "sdp_length": str(payload.get("sdp", "")).length()
      })
      var answer_set_err := rtc.set_remote_description("answer", str(payload.get("sdp", "")))
      if answer_set_err != OK:
        _debug_log("set_remote_description_failed", {
          "from_peer_id": from_peer_id,
          "type": "answer",
          "error": error_string(answer_set_err)
        })
      _remote_description_ready_by_peer[from_peer_id] = true
      _flush_pending_remote_ice_candidates(from_peer_id)
    "ice":
      if not bool(_remote_description_ready_by_peer.get(from_peer_id, false)):
        _queue_remote_ice_candidate(from_peer_id, payload)
        return
      _debug_log("adding_ice_candidate", {
        "from_peer_id": from_peer_id,
        "candidate_name": str(payload.get("name", "")),
        "media": str(payload.get("media", "")),
        "index": int(payload.get("index", 0))
      })
      rtc.add_ice_candidate(
        str(payload.get("media", "")),
        int(payload.get("index", 0)),
        str(payload.get("name", ""))
      )
    "custom":
      push_warning("Received legacy signaling custom payload; gameplay messages should use WebRTC RPC.")


## Sets the local description and sends it (offer or answer) to the remote peer via signaling.
func _on_session_description_created(type: String, sdp: String, remote_peer_id: int) -> void:
  if not _webrtc_peers.has(remote_peer_id):
    _debug_log("session_description_missing_peer", {
      "remote_peer_id": remote_peer_id,
      "type": type
    })
    return

  var rtc: WebRTCPeerConnection = _webrtc_peers[remote_peer_id]
  var local_desc_err := rtc.set_local_description(type, sdp)
  if local_desc_err != OK:
    _debug_log("set_local_description_failed", {
      "remote_peer_id": remote_peer_id,
      "type": type,
      "error": error_string(local_desc_err)
    })
  _debug_log("session_description_created", {
    "remote_peer_id": remote_peer_id,
    "type": type,
    "sdp_length": sdp.length()
  })

  _send_signal({
    "type": "signal",
    "to_peer": remote_peer_id,
    "data": {
      "type": type,
      "sdp": sdp
    }
  })


## Sends a newly found ICE candidate to the remote peer via signaling.
func _on_ice_candidate_created(media: String, index: int, candidate_name: String, remote_peer_id: int) -> void:
  # candidate_name looks like "candidate:... typ relay ...". host = local network, srflx = STUN, relay = TURN.
  var candidate_type := "unknown"
  var typ_index := candidate_name.find(" typ ")
  if typ_index != -1:
    candidate_type = candidate_name.substr(typ_index + 5).get_slice(" ", 0)
  _debug_log("ice_candidate_summary", {
    "remote_peer_id": remote_peer_id,
    "type": candidate_type
  })
  _debug_log("ice_candidate_created", {
    "remote_peer_id": remote_peer_id,
    "media": media,
    "index": index,
    "candidate_name": candidate_name
  })
  _send_signal({
    "type": "signal",
    "to_peer": remote_peer_id,
    "data": {
      "type": "ice",
      "media": media,
      "index": index,
      "name": candidate_name
    }
  })


## RPC target on the host for messages sent by send_to_host(). Ignored if we aren't the host.
##
## Handles acknowledgements (stops retrying that message), drops duplicates, sends an ack back if the sender asked for one,
## puts acked messages back in send order, then calls the client-message subscribers with (sender_peer_id, payload).
@rpc("any_peer", "call_remote", "reliable")
func _rpc_receive_from_client(payload: Dictionary) -> void:
  if not is_host:
    _debug_log("rpc_from_client_dropped", {
      "reason": "not_host"
    })
    return

  var sender_peer_id := multiplayer.get_remote_sender_id()
  var ack_required := bool(payload.get("__ack_required__", false))
  var message_id := int(payload.get("__msg_id__", -1))

  if bool(payload.get("__ack__", false)):
    _handle_ack_received(sender_peer_id, int(payload.get("__msg_id__", -1)))
    return

  if message_id >= 0 and _mark_message_seen(sender_peer_id, message_id):
    _debug_log("rpc_message_duplicate_dropped", {
      "peer_id": sender_peer_id,
      "message_id": message_id,
      "payload_type": str(payload.get("type", ""))
    })
    return

  if ack_required and message_id >= 0:
    _send_ack_to_peer(sender_peer_id, "to_client", message_id)

  if message_id >= 0:
    if not _queue_ordered_transport_message(sender_peer_id, message_id, payload, _client_message_subscribers):
      return
  else:
    _deliver_incoming_payload(sender_peer_id, payload, _client_message_subscribers)

  _debug_log("rpc_from_client_received", {
    "from_peer_id": sender_peer_id,
    "payload_type": str(payload.get("type", "")),
    "ack_required": ack_required,
    "message_id": message_id
  })


## RPC target on clients for messages sent by send_to_client() / send_to_all_clients(). Ignored if we aren't a client.
##
## Drops anything not sent by the host. Handles acknowledgements, drops duplicates, sends an ack back if requested,
## puts acked messages back in send order, then calls the host-message subscribers with (host_peer_id, payload).
@rpc("any_peer", "call_remote", "reliable")
func _rpc_receive_from_host(payload: Dictionary) -> void:
  if not is_client:
    _debug_log("rpc_from_host_dropped", {
      "reason": "not_client"
    })
    return

  var sender_peer_id := multiplayer.get_remote_sender_id()
  if host_peer_id != 0 and sender_peer_id != host_peer_id:
    _debug_log("rpc_from_host_dropped", {
      "reason": "sender_not_host",
      "sender_peer_id": sender_peer_id,
      "host_peer_id": host_peer_id
    })
    return

  var ack_required := bool(payload.get("__ack_required__", false))
  var message_id := int(payload.get("__msg_id__", -1))

  if bool(payload.get("__ack__", false)):
    _handle_ack_received(sender_peer_id, int(payload.get("__msg_id__", -1)))
    return

  if message_id >= 0 and _mark_message_seen(sender_peer_id, message_id):
    _debug_log("rpc_message_duplicate_dropped", {
      "peer_id": sender_peer_id,
      "message_id": message_id,
      "payload_type": str(payload.get("type", ""))
    })
    return

  if ack_required and message_id >= 0:
    _send_ack_to_peer(sender_peer_id, "to_host", message_id)

  if message_id >= 0:
    if not _queue_ordered_transport_message(sender_peer_id, message_id, payload, _host_message_subscribers):
      return
  else:
    _deliver_incoming_payload(sender_peer_id, payload, _host_message_subscribers)

  _debug_log("rpc_from_host_received", {
    "from_peer_id": sender_peer_id,
    "payload_type": str(payload.get("type", "")),
    "ack_required": ack_required,
    "message_id": message_id
  })


## Sends an acknowledgement for a received message back to its sender.
func _send_ack_to_peer(target_peer_id: int, route: String, message_id: int) -> void:
  var ack_payload := {
    "__ack__": true,
    "__msg_id__": message_id
  }
  _send_or_queue_peer_message(target_peer_id, route, ack_payload)


## Calls each valid subscriber with (from_peer_id, payload).
func _notify_peer_message_subscribers(subscribers: Array[Callable], from_peer_id: int, payload: Dictionary) -> void:
  _debug_log("notify_peer_message_subscribers", {
    "count": subscribers.size(),
    "from_peer_id": from_peer_id,
    "payload_type": str(payload.get("type", ""))
  })
  for callback in subscribers:
    if callback.is_valid():
      callback.call(from_peer_id, payload)


## Calls each valid subscriber with the given info dictionary.
func _notify_subscribers(subscribers: Array[Callable], message: Dictionary) -> void:
  for callback in subscribers:
    if callback.is_valid():
      callback.call(message)


## Returns a readable name for a peer's WebRTC connection state, for logging.
func _get_peer_connection_state_name(remote_peer_id: int) -> String:
  if not _webrtc_peers.has(remote_peer_id):
    return "missing"

  var rtc: WebRTCPeerConnection = _webrtc_peers[remote_peer_id]
  var state := rtc.get_connection_state()

  match state:
    WebRTCPeerConnection.STATE_NEW:
      return "new"
    WebRTCPeerConnection.STATE_CONNECTING:
      return "connecting"
    WebRTCPeerConnection.STATE_CONNECTED:
      return "connected"
    WebRTCPeerConnection.STATE_DISCONNECTED:
      return "disconnected"
    WebRTCPeerConnection.STATE_FAILED:
      return "failed"
    WebRTCPeerConnection.STATE_CLOSED:
      return "closed"
    _:
      return "unknown"


## Appends a line to the debug log file, if file logging is on.
func _write_debug_line_to_file(line: String) -> void:
  if not debug_log_to_file:
    return

  var file := FileAccess.open(debug_log_file_path, FileAccess.READ_WRITE)
  if file == null:
    file = FileAccess.open(debug_log_file_path, FileAccess.WRITE)

  if file == null:
    return

  file.seek_end()
  file.store_line(line)
  file.flush()


## Returns true if the event is on the list of events worth logging.
func _should_log_event(event: String) -> bool:
  var important_events := [
    "ready",
    "start_as_host",
    "start_as_client",
    "disconnect_from_room",
    "disconnected",
    "signaling_lost",
    "signaling_scheme_fallback",
    "room_closed",
    "connect_signaling_started",
    "connect_signaling_failed",
    "room_created",
    "room_joined",
    "peer_joined",
    "peer_left",
    "peer_connection_added",
    "session_description_created",
    "signal_payload_received",
    "setting_remote_offer",
    "setting_remote_answer",
    "adding_ice_candidate",
    "webrtc_peer_reconnect_attempt",
    "signaling_socket_closed",
    "peer_connection_state",
    "rpc_message_duplicate_dropped",
    "ack_retry_exhausted",
    "dropped_stale_peer",
    "ice_config_used",
    "ice_candidate_summary",
    "peer_state_change",
    "webrtc_environment",
    "create_offer_failed",
    "set_remote_description_failed",
    "set_local_description_failed",
    "signal_payload_missing_peer",
    "webrtc_initialize_failed",
    "turn_credentials_updated",
    "turn_credentials_request_failed",
    "turn_credentials_invalid_response",
    "turn_credentials_http_error",
    "turn_credentials_parse_error",
    "turn_credentials_missing_ice_servers",
    "send_routed_dropped_debug",
    "send_to_host_blocked",
    "send_to_client_blocked",
    "send_routed_deferred",
    "send_routed_dropped"
  ]

  if important_events.has(event):
    return true

  return false


## Copies TURN / ICE diagnostic events to the signaling server's log, so you can see what each player's connection
## is doing without asking them for their log file. Only events in _SERVER_LOG_EVENTS are sent, and only while the
## signaling connection is open. The server adds our peer id and room. Long text values are cut short.
func _forward_to_server(event: String, details: Dictionary) -> void:
  if not send_diagnostics_to_server:
    return
  if not _SERVER_LOG_EVENTS.has(event):
    return

  var trimmed := {}
  for key in details.keys():
    var value: Variant = details[key]
    if typeof(value) == TYPE_STRING and str(value).length() > 300:
      value = str(value).substr(0, 300) + "..."
    trimmed[key] = value

  _send_signal({
    "type": "log",
    "event": event,
    "details": trimmed
  })


## Logs an event and its details to the console and/or file, if debug logging is on and the event is allowed.
func _debug_log(event: String, details: Dictionary = {}) -> void:
  _forward_to_server(event, details)

  if not debug_logs_enabled:
    return

  if not _should_log_event(event):
    return

  var line := "[%s] [multiplayer_manager] %s %s" % [Time.get_datetime_string_from_system(), event, details]
  if debug_log_to_console:
    print(line)

  _write_debug_line_to_file(line)
