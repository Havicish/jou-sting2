extends Node

var UPDATES_PER_SECOND: int = 20
var SMOOTHING_SPEED: float = 15.0

var objects: Array = []
var properties_to_smooth: Array = ["position", "rotation", "velocity"]
var last_update_time: float = 0.0

func _process(delta: float) -> void:
  if Multiplayer.is_client:
    for obj: Node in objects:
      if not obj.has_meta("last_properties"):
        continue
      if not obj.has_meta("smoothing_properties"):
        continue
      var smoothing_properties: Dictionary = obj.get_meta("smoothing_properties")
      var weight: float = 1.0 - exp(-SMOOTHING_SPEED * delta)
      for prop_name: String in properties_to_smooth:
        if not smoothing_properties.has(prop_name) or not (prop_name in obj):
          continue
        var target = smoothing_properties[prop_name]
        if typeof(target) != typeof(obj[prop_name]):
          continue
        if prop_name == "rotation" and target is float:
          obj[prop_name] = lerp_angle(obj[prop_name], target, weight)
        else:
          obj[prop_name] = lerp(obj[prop_name], target, weight)
  elif Multiplayer.is_host:
    last_update_time += delta
    if last_update_time >= 1.0 / UPDATES_PER_SECOND:
      _prune_stale_objects()
      for obj in objects:
        var properties = _get_object_properties(obj)
        var last_properties: Dictionary = obj.get_meta("last_properties", {})
        var smoothing_properties: Dictionary = obj.get_meta("smoothing_properties", {})
        for key in properties.keys():
          if key == "last_properties" or key == "smoothing_properties":
            continue
          last_properties[key] = properties[key]
          smoothing_properties[key] = properties[key]
        obj.set_meta("last_properties", last_properties)
        obj.set_meta("smoothing_properties", smoothing_properties)

        Multiplayer.send_to_all_clients({
          "type": "object_sync",
          "action": "update",
          "network_id": obj.get_meta("network_id"),
          "properties": properties
        }, false)
      last_update_time = 0.0

func _enter_tree() -> void:
  Multiplayer.subscribe_to_host_messages(_on_host_message)
  Multiplayer.subscribe_to_peer_join_room(_on_peer_join)

# Drops objects that were already destroyed (no longer in the arena) so they aren't synced or sent to new peers.
# Synced objects are never added to the scene tree, so "is in the arena" is what means "still alive".
func _prune_stale_objects() -> void:
  for obj in objects.duplicate():
    if not is_instance_valid(obj):
      objects.erase(obj)
    elif not Main.arena.objects.has(obj):
      objects.erase(obj)
      obj.queue_free()

func _on_peer_join(info: Dictionary):
  if not Multiplayer.is_host:
    return

  _prune_stale_objects()
  for obj in objects:
    Multiplayer.send_to_client(info["joined_peer_id"], {
      "type": "object_sync",
      "action": "add",
      "class_name": obj.get_script().get_global_name(),
      "network_id": obj.get_meta("network_id"),
      "properties": _get_object_properties(obj)
    }, true)

func _on_host_message(_host_id: int, data: Dictionary) -> void:
  if not data.has("type"):
    return
  if data["type"] != "object_sync":
    return

  if data["action"] == "add":
    # print(data)
    _host_adding_object(data["class_name"], data["network_id"], data["properties"])
  elif data["action"] == "remove":
    _host_removing_object(data["network_id"])
  elif data["action"] == "update":
    _host_updating_object(data["network_id"], data["properties"])
  
func _host_adding_object(cls_name: String, network_id: int, properties: Dictionary) -> void:
  var classes = ProjectSettings.get_global_class_list()
  var cls = null
  for c in classes:
    if c["class"] == cls_name:
      cls = c
      break
  if not cls:
    print("Class not found: ", cls_name)
    return
  var script = load(cls["path"])
  var old_obj = null
  for obj in objects:
    if obj.get_meta("network_id") == network_id:
      old_obj = obj
      break
  if old_obj:
    return
  var obj = script.new()
  obj.set_meta("network_id", network_id)
  for key in properties.keys():
    if key == "script":
      continue
    if key == "last_properties" or key == "smoothing_properties":
      obj.set_meta(key, properties[key])
      continue
    if key in obj:
      # print("Setting property: ", key, " to value: ", properties[key], " for object: ", obj)
      if properties[key] is String and properties[key] == "Property is an object, cannot sync":
        obj[key] = null
        continue
      obj[key] = properties[key]
  obj.set_meta("network_id", network_id)
  objects.append(obj)
  Main.arena.add_object(obj)

func _host_removing_object(network_id: int) -> void:
  for obj in objects:
    if obj.get_meta("network_id") == network_id:
      objects.erase(obj)
      Main.arena.remove_object(obj)
      obj.queue_free()
      break

func _host_updating_object(network_id: int, properties: Dictionary) -> void:
  for obj in objects:
    if obj.get_meta("network_id") == network_id:
      for key in properties.keys():
        if key == "last_properties" or key == "smoothing_properties":
          obj.set_meta(key, properties[key])
        elif key in properties_to_smooth and obj.has_meta("smoothing_properties"):
          continue # smoothed toward the target in _process
        elif key in obj:
          if properties[key] is String and properties[key] == "Property is an object, cannot sync":
            obj[key] = null
            continue
          obj[key] = properties[key]
      break

func _get_object_properties(obj: Node) -> Dictionary:
  var properties: Dictionary = {"last_properties": {}, "smoothing_properties": {}}
  var add_to_props = func(key) -> void:
    if key.name == "script":
      return
    if bool(key.usage & PROPERTY_USAGE_READ_ONLY):
      return
    if key.name == "multiplayer":
      return
    if key.name.begins_with("metadata/"):
      return
    if typeof(obj.get(key.name)) == TYPE_OBJECT:
      var new_obj = "Property is an object, cannot sync"
      properties[key.name] = new_obj
      properties["last_properties"][key.name] = new_obj
      properties["smoothing_properties"][key.name] = new_obj
      return
    properties[key.name] = obj.get(key.name)
    properties["last_properties"][key.name] = obj.get(key.name)
    properties["smoothing_properties"][key.name] = obj.get(key.name)

  for key in obj.get_property_list():
    add_to_props.call(key)
  for key in obj.get_script().get_script_property_list():
    add_to_props.call(key)
  # print("Properties for object ", obj, ": ", properties, " meow")
  return properties

func add_object(obj: Node) -> void:
  if not Multiplayer.is_host and Multiplayer.own_peer_id != 0:
    return
  if not obj.has_meta("network_id"):
    obj.set_meta("network_id", randi() % 1000000)
  objects.append(obj)
  Main.arena.add_object(obj)
  Multiplayer.send_to_all_clients({
    "type": "object_sync",
    "action": "add",
    "class_name": obj.get_script().get_global_name(),
    "network_id": obj.get_meta("network_id"),
    "properties": _get_object_properties(obj)
  }, true)
  
func remove_object(obj: Node) -> void:
  if not Multiplayer.is_host and Multiplayer.own_peer_id != 0:
    return
  if obj in objects:
    objects.erase(obj)
    Main.arena.remove_object(obj)
    Multiplayer.send_to_all_clients({
      "type": "object_sync",
      "action": "remove",
      "network_id": obj.get_meta("network_id")
    }, true)
    obj.queue_free()
