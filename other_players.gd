extends Node

class_name OtherPlayers

var players: Dictionary = {}
var arena: Arena = null

func _init(_arena: Arena) -> void:
  arena = _arena

  Multiplayer.subscribe_to_peer_join_room(_on_peer_join_room)
  Multiplayer.subscribe_to_peer_leave_room(_on_peer_leave_room)
  Multiplayer.subscribe_to_host_left(_on_host_left)
  Multiplayer.subscribe_to_disconnected(_on_disconnected)

  wait_for_client_peer_id()

func wait_for_client_peer_id() -> void:
  while Multiplayer.own_peer_id == 0:
    await Engine.get_main_loop().create_timer(0.1).timeout
  Main.other_players.players[Multiplayer.own_peer_id] = Main.player
  Main.player.peer_id = Multiplayer.own_peer_id

func _on_peer_join_room(data: Dictionary) -> void:
  print("Peer joined room: ", data["joined_peer_id"])
  if data["joined_peer_id"] == data["own_peer_id"]:
    return

  var new_player = Player.new(null, arena, self)
  new_player.is_client = false
  new_player.is_bot = false
  new_player.peer_id = data["joined_peer_id"]
  players[data["joined_peer_id"]] = new_player
  arena.add_object(new_player)

  if Multiplayer.is_host:
    Multiplayer.send_to_client(data["joined_peer_id"], {
      "type": "player_movement",
      "peer_id": data["joined_peer_id"],
      "position": Vector2.ZERO,
      "rotation": 0,
    })

func _on_peer_leave_room(data: Dictionary) -> void:
  print("Peer left room: ", data["left_peer_id"])
  if players.has(data["left_peer_id"]):
    var player = players[data["left_peer_id"]]
    arena.remove_object(player)
    players.erase(data["left_peer_id"])
    player.queue_free()

func _on_host_left(info: Dictionary) -> void:
  print("Host left the room.")
  print(info)
  Multiplayer.disconnect_from_room()
  Main.player.peer_id = 0

func _on_disconnected(info: Dictionary) -> void:
  print("Disconnected from room.")
  print(info)
  # Forget any peer id we were holding for the main player; wait_for_client_peer_id() registers the next one.
  for peer_id in players.keys():
    if players[peer_id] == Main.player:
      players.erase(peer_id)
  for player in players.values():
    if player.is_client:
      continue
    arena.remove_object(player)
    player.queue_free()
    players.erase(player.peer_id)
  Main.player.peer_id = 0
  wait_for_client_peer_id()
