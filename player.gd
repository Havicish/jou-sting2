extends Node

class_name Player

var camera: Camera
var position: Vector2 = Vector2.ZERO
var velocity: Vector2 = Vector2.ZERO
var rotation: float = 0.0
var size: float = 20.0
var max_health: float = 100.0
var health: float = max_health
var color: Color = Color(0, 1, 0)
var speed: float = 1600.0
var drag: float = 0.94
var rotation_speed: float = 6.5
var i_frames: float = 0.0
# Time before this player can be damaged again. Unlike i_frames, network messages never overwrite it,
# so it reliably stops the same hit from being counted many times.
var hit_cooldown: float = 0.0
var arena: Arena
var abilities: Array = []
var wanted_abilities: Array = [AbilDash, AbilDash]
var is_bot: bool = false
var bot_wanted_position: Vector2 = Vector2.ZERO
var is_client: bool = false
var respawn_time: float = 3.0
var last_hit_by: Player = null
var peer_id: int = 0
var other_players: OtherPlayers = null

# Controls
var forward_key = KEY_W
var left_key = KEY_A
var right_key = KEY_D
var ability_keys = [KEY_J, KEY_K, KEY_L, KEY_SEMICOLON, KEY_APOSTROPHE]

func _init(_camera: Camera, _arena: Arena, _other_players: OtherPlayers) -> void:
  camera = _camera
  arena = _arena
  other_players = _other_players

  abilities.append(AbilDash.new(arena, self))
  abilities.append(AbilDash.new(arena, self))

  if Multiplayer.is_client:
    Multiplayer.subscribe_to_host_messages(_on_client_network_update)
  elif Multiplayer.is_host:
    Multiplayer.subscribe_to_client_messages(_on_host_network_update)

func _on_client_network_update(_host_id: int, data: Dictionary) -> void: # clients sided
  if not data.has("type") or not data.has("peer_id"):
    return

  var player = other_players.players.get(data["peer_id"], null)

  if not player:
    return

  if data.has("position"):
    player.position = data["position"]
  if data.has("rotation"):
    player.rotation = data["rotation"]
  if data.has("cooldowns"):
    for i in range(player.abilities.size()):
      player.abilities[i].set_cooldown_remaining_normalized(data["cooldowns"][i])
  if data.has("i_frames"):
    player.i_frames = data["i_frames"]
  if data.has("health"):
    player.health = data["health"]
  if data.has("last_hit_by"):
    var last_hit_by_peer_id = data["last_hit_by"]
    if other_players.players.has(last_hit_by_peer_id):
      player.last_hit_by = other_players.players[last_hit_by_peer_id]
  if data.has("velocity"):
    player.velocity = data["velocity"]
  if data.has("object_to_remove"):
    var network_id = data["object_to_remove"]
    for obj in arena.objects:
      if not "network_id" in obj:
        continue
      if "network_id" in obj and obj.network_id == network_id:
        arena.remove_object(obj)
        break

func _on_host_network_update(from_peer_id: int, data: Dictionary) -> void: # host sided
  if not data.has("type"):
    return

  if data["type"] == "player_movement":
    _on_player_movement(from_peer_id, data)
  if data["type"] == "player_respawn":
    if not other_players.players.has(from_peer_id):
      return

    var respawn_player = other_players.players[from_peer_id]
    respawn_player.position = data["position"]
    respawn_player.velocity = Vector2.ZERO
    respawn_player.health = data["health"]
    respawn_player.i_frames = data["i_frames"]
    respawn_player.respawn_time = 3.0
    respawn_player.last_hit_by = null

    for other_peer_id in other_players.players.keys():
      if other_peer_id == from_peer_id or other_peer_id == Multiplayer.own_peer_id:
        continue
      Multiplayer.send_to_client(other_peer_id, {
        "type": "player_respawn",
        "peer_id": from_peer_id,
        "position": respawn_player.position,
        "health": respawn_player.health,
        "i_frames": respawn_player.i_frames
      }, true)
  if data["type"] == "player_hit":
    var attacker_peer_id = data["attacker_peer_id"]
    var victim_peer_id = data["victim_peer_id"]

    if not other_players.players.has(attacker_peer_id) or not other_players.players.has(victim_peer_id):
      return

    var attacker = other_players.players[attacker_peer_id]
    var victim = other_players.players[victim_peer_id]

    # The attacker's client sends this every frame while touching, so only count one hit per cooldown.
    if victim.hit_cooldown > 0 or victim.health <= 0:
      return
    victim.hit_cooldown = 0.5

    victim.health -= 10
    victim.i_frames = 0.5
    victim.last_hit_by = attacker
    victim.velocity = Vector2.UP.rotated(attacker.rotation) * 1200

    Multiplayer.send_to_all_clients({
      "type": "player_hit",
      "peer_id": victim_peer_id,
      "health": victim.health,
      "i_frames": victim.i_frames,
      "velocity": victim.velocity,
      "last_hit_by": attacker_peer_id
    }, true)

func _on_player_movement(from_peer_id: int, data: Dictionary) -> void: # host sided
  var send_to_clients = {"type": "player_movement", "peer_id": from_peer_id}
  var player = other_players.players[from_peer_id]

  if data.has("position"):
    send_to_clients["position"] = data["position"]
    player.position = data["position"]
  if data.has("rotation"):
    send_to_clients["rotation"] = data["rotation"]
    player.rotation = data["rotation"]
  if data.has("cooldowns"):
    send_to_clients["cooldowns"] = data["cooldowns"]
    for i in range(player.abilities.size()):
      player.abilities[i].set_cooldown_remaining_normalized(data["cooldowns"][i])
  if data.has("i_frames"):
    send_to_clients["i_frames"] = data["i_frames"]
    player.i_frames = data["i_frames"]

  for other_peer_id in other_players.players.keys():
    if other_peer_id == from_peer_id:
      continue
    Multiplayer.send_to_client(other_peer_id, send_to_clients)

func respawn() -> void:
  health = max_health
  respawn_time = 3.0

  position = Vector2(
    randf_range(-arena.size.x / 2, arena.size.x / 2),
    randf_range(-arena.size.y / 2, arena.size.y / 2)
  )

  velocity = Vector2.ZERO
  i_frames = 1.5
  last_hit_by = null

  for idx in range(abilities.size()):
    abilities[idx] = wanted_abilities[idx].new(arena, self)

  var respawn_data = {
    "type": "player_respawn",
    "peer_id": peer_id,
    "position": position,
    "health": health,
    "i_frames": i_frames,
  }
  if Multiplayer.is_host:
    Multiplayer.send_to_all_clients(respawn_data, true)
  elif Multiplayer.is_client:
    Multiplayer.send_to_host(respawn_data, true)

func update(delta: float) -> void:
  var input_vector = Vector2.ZERO

  if is_bot:
    var bot_action = get_bot_action()
    input_vector.y = -bot_action["move"]
    rotation += bot_action["rotate"] * rotation_speed * delta
    for ability in bot_action["abilities"]:
      ability.use()
  elif is_client:
    if Input.is_key_pressed(forward_key):
      input_vector.y -= 1
    if Input.is_key_pressed(left_key):
      input_vector.x -= 1
    if Input.is_key_pressed(right_key):
      input_vector.x += 1

  if input_vector != Vector2.ZERO:
    if input_vector.x != 0:
      rotation += input_vector.x * rotation_speed * delta
    if input_vector.y != 0:
      velocity += Vector2.UP.rotated(rotation) * speed * delta

  velocity *= pow(drag, delta * 60)
  position += velocity * delta

  if not is_bot and camera:
    # camera.rotation += (-rotation - camera.rotation) * 10.5 * delta
    if health <= 0 and last_hit_by:
      camera.position += (last_hit_by.position - camera.position) * 3.5 * delta
    else:
      camera.position += (position - camera.position) * 3.5 * delta

  if is_client:
    for i in range(abilities.size()):
      if Input.is_key_pressed(ability_keys[i]):
        abilities[i].use()

  if is_client or is_bot:
    for other in arena.objects:
      if other == self:
        continue
      if not (other is Player):
        continue
      if other.i_frames > 0 or other.hit_cooldown > 0 or other.health <= 0:
        continue
      var point_position = position + Vector2.UP.rotated(rotation) * size * 4
      if other.position.distance_to(point_position) > other.size * 2.0:
        continue

      velocity = Vector2.UP.rotated(rotation) * -1200
      other.i_frames = 0.5
      other.hit_cooldown = 0.5

      Multiplayer.send_to_host({
        "type": "player_hit",
        "attacker_peer_id": peer_id,
        "victim_peer_id": other.peer_id,
      }, true)

      if Multiplayer.is_host:
        other.health -= 10
        other.i_frames = 0.5
        other.last_hit_by = self
        other.velocity = Vector2.UP.rotated(rotation) * 1200

        Multiplayer.send_to_all_clients({
          "type": "player_hit",
          "peer_id": other.peer_id,
          "health": other.health,
          "i_frames": other.i_frames,
          "velocity": other.velocity,
          "last_hit_by": peer_id
        }, true)

  if is_client:
    i_frames = max(0, i_frames - delta)
  hit_cooldown = max(0, hit_cooldown - delta)

  if health <= 0:
    health = 0
    velocity = Vector2.ZERO
    position = Vector2(arena.size.x + 100, arena.size.y + 100)

    # Only the owner of this player decides when and where it respawns;
    # everyone else waits for the player_respawn message.
    if is_client or is_bot:
      respawn_time -= delta
      if respawn_time <= 0:
        respawn()

  var cooldowns = []
  for ability in abilities:
    cooldowns.append(ability.get_cooldown_remaining_normalized())
  if Multiplayer.is_client and is_client:
    Multiplayer.send_to_host({
      "type": "player_movement",
      "position": position,
      "rotation": rotation,
      "cooldowns": cooldowns,
      "i_frames": i_frames,
    })
  if Multiplayer.is_host and is_client:
    Multiplayer.send_to_all_clients({
      "type": "player_movement",
      "peer_id": peer_id,
      "position": position,
      "rotation": rotation,
      "cooldowns": cooldowns,
      "i_frames": i_frames,
    })

  if Input.is_key_pressed(KEY_BACKSLASH):
    print(Main.other_players.players)
    print(Multiplayer.get_connected_players())

func get_bot_action() -> Dictionary:
  var action = {
    "move": 1.0,
    "rotate": 0.0,
    "abilities": []
  }

  var left_point = position + Vector2.UP.rotated(rotation + PI / 2)
  var right_point = position + Vector2.UP.rotated(rotation - PI / 2)
  var left_distance = left_point.distance_to(bot_wanted_position)
  var right_distance = right_point.distance_to(bot_wanted_position)
  if left_distance < right_distance:
    action["rotate"] = 1.0
  else:
    action["rotate"] = -1.0

  if position.distance_to(bot_wanted_position) < 50:
    # bot_wanted_position = Vector2(randf_range(-arena.size.x / 2, arena.size.x / 2), randf_range(-arena.size.y / 2, arena.size.y / 2))
    for obj in arena.objects:
      if obj is Player and obj != self and obj.is_client:
        bot_wanted_position = obj.position

  for ability in abilities:
    if randf() < 0.001:
      action["abilities"].append(ability)

  return action

func render(canvas) -> void:
  if not canvas:
    return

  if health <= 0:
    if is_client:
      canvas.draw_string(ThemeDB.fallback_font, camera.position, "You Died! Respawning in: " + str(round(respawn_time)) + "s", HORIZONTAL_ALIGNMENT_CENTER, 400, 24, Color(1, 1, 1))
    return

  var draw_color = color.lerp(Color(1, 1, 1), health / 100)

  if i_frames > 0:
    if int(i_frames * 10) % 2 == 0:
      draw_color.a *= 0.5

  canvas.draw_circle(position, size, draw_color)
  var cooldowns_bg_color = draw_color
  cooldowns_bg_color.a *= 0.3
  canvas.draw_circle(position, size * 1.75, cooldowns_bg_color, false, size * 0.5)
  canvas.draw_line(position + Vector2.UP.rotated(rotation) * size, position + Vector2.UP.rotated(rotation) * size * 4, draw_color, 4)

  var abil_draw_color = draw_color
  abil_draw_color.a *= 0.5
  var ability_count = max(1, abilities.size())
  var segment_angle = TAU / ability_count
  for i in range(ability_count):
    var ability = abilities[i]
    var cooldown_ratio = 1 - ability.get_cooldown_remaining_normalized()
    var segment_center = -PI / 2 - (i + 0.5) * segment_angle
    var half_arc = segment_angle * 0.5 * cooldown_ratio
    var angle_start = segment_center - half_arc
    var angle_end = segment_center + half_arc
    canvas.draw_arc(position, size * 1.75, angle_start + rotation, angle_end + rotation, 32, abil_draw_color, 8)

  # draw id above player
  canvas.draw_string(ThemeDB.fallback_font, position + Vector2(-20, -size - 20), "ID: " + str(peer_id), HORIZONTAL_ALIGNMENT_LEFT, 200, 16, Color(1, 1, 1))
