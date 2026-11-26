extends Node

class_name OtherPlayers

var players: Dictionary = {}
var arena: Arena = null

func _init(_arena: Arena) -> void:
  arena = _arena

  Multiplayer.subscribe_to_peer_join_room(_on_peer_join_room)

  wait_for_client_peer_id()

func wait_for_client_peer_id() -> void:
  while Multiplayer.own_peer_id == 0:
    await Engine.get_main_loop().create_timer(0.1).timeout
  Main.other_players.players[Multiplayer.own_peer_id] = Main.player
  Main.player.peer_id = Multiplayer.own_peer_id

func _on_peer_join_room(data: Dictionary) -> void:
  print("Peer joined room: ", data["joined_peer_id"])
  if data.joined_peer_id == data.own_peer_id:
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