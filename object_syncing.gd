extends Node

class SyncObject:
  var network_id: int
  var peer_id: int # The peer_id of the player that owns this object, if applicable
  var who_knows: Array = [] # List of peer_ids that know about this object
  var custom_props: Dictionary = {}

var objects: Array = []

func _process(delta: float) -> void:
  pass

func _enter_tree() -> void:
  Multiplayer.subscribe_to_client_messages(_on_client_message)
  Multiplayer.subscribe_to_host_messages(_on_host_message)

func _on_client_message(peer_id: int, message: Dictionary) -> void:
  pass

func _on_host_message(peer_id: int, message: Dictionary) -> void:
  pass