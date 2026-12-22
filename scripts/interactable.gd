extends Node3D

@export_enum("wood", "stone", "food", "water", "boat_part", "campfire", "boat_dock")
var kind: String = "wood"
@export var display_name: String = "Tree"
@export var yield_amount: int = 2
@export var max_uses: int = 3
@export var respawn_seconds: float = 35.0
@export var objective_tag: String = "wood"

var uses_left: int = 3
var _respawn_timer: float = 0.0
var is_available: bool = true


func _ready() -> void:
	uses_left = max_uses
	add_to_group("interactables")


func _process(delta: float) -> void:
	if not is_available and respawn_seconds > 0.0:
		_respawn_timer -= delta
		if _respawn_timer <= 0.0:
			is_available = true
			uses_left = max_uses
			visible = true


func get_prompt() -> String:
	if not is_available:
		return ""
	match kind:
		"wood":
			return "Chop %s (+Wood)" % display_name
		"stone":
			return "Mine %s (+Stone)" % display_name
		"food":
			return "Gather %s (+Food)" % display_name
		"water":
			return "Drink / Collect Water"
		"boat_part":
			return "Collect %s (Boat Part)" % display_name
		"campfire":
			return "Warm up & Rest (+HP)"
		"boat_dock":
			if GameState.boat_parts >= 4 and GameState.wood >= 6:
				return "Build Escape Boat!"
			return "Boat Dock (Need 4 Parts & 6 Wood)"
	return display_name


func interact(player: Node3D) -> String:
	if not is_available:
		return "Depleted"

	match kind:
		"wood":
			var amt := yield_amount * (2 if GameState.has_axe else 1)
			GameState.add_resource("wood", amt)
			_consume_use()
			return "+%d Wood" % amt
		"stone":
			GameState.add_resource("stone", yield_amount)
			_consume_use()
			return "+%d Stone" % yield_amount
		"food":
			GameState.add_resource("food", yield_amount)
			_consume_use()
			return "+%d Food" % yield_amount
		"water":
			GameState.add_resource("water", 1)
			if player.has_method("restore_thirst"):
				player.restore_thirst(35.0)
			return "+1 Water & Thirst restored!"
		"boat_part":
			GameState.add_resource("boat_part", 1)
			is_available = false
			respawn_seconds = -1.0
			visible = false
			return "Found %s! (%d/4 Parts)" % [display_name, GameState.boat_parts]
		"campfire":
			if player.has_method("heal"):
				player.heal(25.0)
			return "Warmed by campfire (+25 HP)"
		"boat_dock":
			var res := GameState.try_craft("boat")
			return res.get("msg", "")
	return ""


func _consume_use() -> void:
	uses_left -= 1
	if uses_left <= 0:
		is_available = false
		_respawn_timer = respawn_seconds
		visible = false
