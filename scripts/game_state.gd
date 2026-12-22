extends Node

signal stats_changed
signal inventory_changed
signal quest_updated
signal time_updated(day: int, time_of_day: float)
signal game_ended(won: bool, reason: String)
signal objective_changed

const MAX_DAYS: int = 10
const DAY_LENGTH_SECONDS: float = 120.0 # 2 minutes per in-game day

var day: int = 1
var time_of_day: float = 8.0 # 0.0 - 24.0
var is_game_over: bool = false

# Shared resources / boat progress (ready for ENet host-authoritative sync)
var wood: int = 0
var stone: int = 0
var food: int = 1
var water: int = 1
var boat_parts: int = 0

var has_axe: bool = false
var has_spear: bool = false
var campfire_built: bool = false
var boat_built: bool = false

# Quest flags
var q_collect_resources: bool = false
var q_craft_axe: bool = false
var q_make_campfire: bool = false
var q_find_food_water: bool = false
var q_survive_boar: bool = false
var q_find_boat_parts: bool = false
var q_build_boat: bool = false

var _ate_or_drank_food: bool = false
var _drank_water: bool = false


func is_authority() -> bool:
	if multiplayer.has_multiplayer_peer():
		return multiplayer.is_server()
	return true


func reset_game() -> void:
	day = 1
	time_of_day = 8.0
	is_game_over = false
	wood = 0
	stone = 0
	food = 1
	water = 1
	boat_parts = 0
	has_axe = false
	has_spear = false
	campfire_built = false
	boat_built = false
	q_collect_resources = false
	q_craft_axe = false
	q_make_campfire = false
	q_find_food_water = false
	q_survive_boar = false
	q_find_boat_parts = false
	q_build_boat = false
	_ate_or_drank_food = false
	_drank_water = false
	stats_changed.emit()
	inventory_changed.emit()
	quest_updated.emit()
	objective_changed.emit()
	time_updated.emit(day, time_of_day)


func advance_time(delta: float) -> void:
	if is_game_over or not is_authority():
		return
	var hours_per_sec := 24.0 / DAY_LENGTH_SECONDS
	time_of_day += delta * hours_per_sec
	if time_of_day >= 24.0:
		time_of_day -= 24.0
		day += 1
		if day > MAX_DAYS and not boat_built:
			trigger_game_over(false, "10 days passed before you could escape the island.")
			return
	time_updated.emit(day, time_of_day)


func add_resource(res_type: String, amount: int) -> void:
	if is_game_over or not is_authority():
		return
	match res_type:
		"wood":
			wood += amount
		"stone":
			stone += amount
		"food":
			food += amount
			_ate_or_drank_food = true
		"water":
			water += amount
			_drank_water = true
		"boat_part":
			boat_parts = clampi(boat_parts + amount, 0, 4)

	_evaluate_quests()
	inventory_changed.emit()


func mark_food_consumed() -> void:
	_ate_or_drank_food = true
	_evaluate_quests()


func mark_water_consumed() -> void:
	_drank_water = true
	_evaluate_quests()


func mark_boar_survived() -> void:
	if not q_survive_boar:
		q_survive_boar = true
		_evaluate_quests()


func try_craft(item: String) -> Dictionary:
	if is_game_over:
		return {"ok": false, "msg": "Game is over"}
	match item:
		"axe":
			if has_axe:
				return {"ok": false, "msg": "Axe already crafted!"}
			if wood >= 2 and stone >= 2:
				wood -= 2
				stone -= 2
				has_axe = true
				q_craft_axe = true
				_evaluate_quests()
				inventory_changed.emit()
				return {"ok": true, "msg": "Crafted Axe! (2x Wood gathering)"}
			return {"ok": false, "msg": "Need 2 Wood & 2 Stone"}
		"spear":
			if has_spear:
				return {"ok": false, "msg": "Spear already crafted!"}
			if wood >= 3 and stone >= 1:
				wood -= 3
				stone -= 1
				has_spear = true
				inventory_changed.emit()
				return {"ok": true, "msg": "Crafted Spear! (Strong vs Boars)"}
			return {"ok": false, "msg": "Need 3 Wood & 1 Stone"}
		"campfire":
			if wood >= 3 and stone >= 2:
				wood -= 3
				stone -= 2
				campfire_built = true
				q_make_campfire = true
				_evaluate_quests()
				inventory_changed.emit()
				return {"ok": true, "msg": "Built Campfire!"}
			return {"ok": false, "msg": "Need 3 Wood & 2 Stone"}
		"boat":
			if boat_parts < 4:
				return {"ok": false, "msg": "Find all 4 Boat Parts first (%d/4)" % boat_parts}
			if wood < 6:
				return {"ok": false, "msg": "Need 6 Wood to assemble the boat"}
			wood -= 6
			boat_built = true
			q_build_boat = true
			_evaluate_quests()
			inventory_changed.emit()
			trigger_game_over(true, "You built the boat and escaped Last Island on Day %d!" % day)
			return {"ok": true, "msg": "Boat built! Escaping..."}
	return {"ok": false, "msg": "Unknown item"}


func _evaluate_quests() -> void:
	if wood >= 4 and stone >= 3:
		q_collect_resources = true
	if _ate_or_drank_food and _drank_water:
		q_find_food_water = true
	if boat_parts >= 4:
		q_find_boat_parts = true
	quest_updated.emit()
	objective_changed.emit()


func get_current_objective_tag() -> String:
	if not q_collect_resources:
		return "wood" if wood < 4 else "stone"
	if not q_craft_axe:
		return "craft_axe"
	if not q_make_campfire:
		return "craft_campfire"
	if not q_find_food_water:
		return "water" if not _drank_water else "food"
	if not q_survive_boar:
		return "boar"
	if not q_find_boat_parts:
		return "boat_part"
	return "boat_dock"


func get_quest_lines() -> Array[Dictionary]:
	return [
		{"title": "Collect 4 Wood & 3 Stone (%d/4, %d/3)" % [mini(wood, 4), mini(stone, 3)], "done": q_collect_resources},
		{"title": "Craft an Axe (2W, 2S)", "done": q_craft_axe},
		{"title": "Make a Campfire (3W, 2S)", "done": q_make_campfire},
		{"title": "Find Food & Water", "done": q_find_food_water},
		{"title": "Survive / Defeat a Boar", "done": q_survive_boar},
		{"title": "Find 4 Boat Parts (%d/4)" % boat_parts, "done": q_find_boat_parts},
		{"title": "Build Boat at Dock (4 Parts, 6W)", "done": q_build_boat},
	]


func trigger_game_over(won: bool, reason: String) -> void:
	if is_game_over:
		return
	is_game_over = true
	game_ended.emit(won, reason)
