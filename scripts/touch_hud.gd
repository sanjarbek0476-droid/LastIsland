extends CanvasLayer

signal jump_requested
signal interact_requested
signal run_toggled(is_running: bool)
signal camera_look(delta: Vector2)

var move_vector: Vector2 = Vector2.ZERO
var is_running: bool = false

var _joystick_finger: int = -1
var _joystick_center: Vector2 = Vector2.ZERO
var _joystick_radius: float = 78.0

var _camera_finger: int = -1
var _camera_last_pos: Vector2 = Vector2.ZERO
var _camera_sensitivity: float = 0.0055

var _fps_timer: float = 0.0
var _toast_timer: float = 0.0
var _world: Node3D = null
var _player: Node3D = null

@onready var joystick_area: Control = $JoystickArea
@onready var joystick_base: Control = $JoystickArea/Base
@onready var joystick_knob: Control = $JoystickArea/Base/Knob
@onready var camera_area: Control = $CameraSwipeArea

@onready var btn_jump: Button = $Buttons/JumpButton
@onready var btn_run: Button = $Buttons/RunButton
@onready var btn_interact: Button = $Buttons/InteractButton
@onready var prompt_label: Label = $Buttons/PromptLabel

@onready var perf_label: Label = $TopBar/PerfLabel
@onready var time_label: Label = $TopBar/TimeLabel
@onready var gfx_button: Button = $TopBar/GfxButton
@onready var toast_label: Label = $ToastLabel

@onready var hp_bar: ProgressBar = $SurvivalPanel/HPBar
@onready var hunger_bar: ProgressBar = $SurvivalPanel/HungerBar
@onready var thirst_bar: ProgressBar = $SurvivalPanel/ThirstBar
@onready var inv_label: Label = $SurvivalPanel/InvLabel
@onready var btn_eat: Button = $SurvivalPanel/QuickActions/EatButton
@onready var btn_drink: Button = $SurvivalPanel/QuickActions/DrinkButton
@onready var btn_craft: Button = $SurvivalPanel/QuickActions/CraftButton

@onready var quest_list_label: Label = $QuestPanel/QuestListLabel
@onready var quest_toggle_btn: Button = $QuestPanel/QuestToggleButton
@onready var arrow_label: Label = $ObjectiveMarker/ArrowLabel
@onready var dist_label: Label = $ObjectiveMarker/DistLabel

@onready var craft_modal: PanelContainer = $CraftModal
@onready var craft_axe_btn: Button = $CraftModal/VBox/AxeBtn
@onready var craft_spear_btn: Button = $CraftModal/VBox/SpearBtn
@onready var craft_campfire_btn: Button = $CraftModal/VBox/CampfireBtn
@onready var craft_boat_btn: Button = $CraftModal/VBox/BoatBtn
@onready var craft_close_btn: Button = $CraftModal/VBox/CloseBtn

@onready var tutorial_panel: PanelContainer = $TutorialPanel
@onready var tutorial_close_btn: Button = $TutorialPanel/VBox/StartBtn

@onready var end_panel: PanelContainer = $EndPanel
@onready var end_title: Label = $EndPanel/VBox/EndTitle
@onready var end_reason: Label = $EndPanel/VBox/EndReason
@onready var restart_btn: Button = $EndPanel/VBox/RestartBtn


func _ready() -> void:
	_joystick_center = joystick_base.position + joystick_base.size * 0.5
	_reset_knob()

	btn_jump.pressed.connect(func(): jump_requested.emit())
	btn_interact.pressed.connect(func(): interact_requested.emit())
	btn_run.toggled.connect(func(pressed: bool):
		is_running = pressed
		btn_run.text = "RUN: ON" if is_running else "RUN"
		run_toggled.emit(is_running)
	)
	gfx_button.pressed.connect(func():
		GraphicsSettings.toggle_preset()
		_update_gfx_button()
	)
	_update_gfx_button()
	toast_label.visible = false
	craft_modal.visible = false
	end_panel.visible = false
	tutorial_panel.visible = true

	btn_eat.pressed.connect(func():
		if _player and _player.has_method("eat_food"):
			_player.eat_food()
	)
	btn_drink.pressed.connect(func():
		if _player and _player.has_method("drink_water"):
			_player.drink_water()
	)
	btn_craft.pressed.connect(func():
		craft_modal.visible = not craft_modal.visible
		_refresh_craft_buttons()
	)
	craft_close_btn.pressed.connect(func(): craft_modal.visible = false)
	tutorial_close_btn.pressed.connect(func(): tutorial_panel.visible = false)
	quest_toggle_btn.pressed.connect(func():
		quest_list_label.visible = not quest_list_label.visible
		quest_toggle_btn.text = "QUESTS ▼" if quest_list_label.visible else "QUESTS ▶"
	)

	craft_axe_btn.pressed.connect(func(): _on_craft("axe"))
	craft_spear_btn.pressed.connect(func(): _on_craft("spear"))
	craft_campfire_btn.pressed.connect(func(): _on_craft("campfire"))
	craft_boat_btn.pressed.connect(func(): _on_craft("boat"))
	restart_btn.pressed.connect(func(): get_tree().reload_current_scene())

	GameState.inventory_changed.connect(_refresh_inventory)
	GameState.quest_updated.connect(_refresh_quests)
	GameState.time_updated.connect(_refresh_time)
	GameState.game_ended.connect(_on_game_ended)

	_refresh_inventory()
	_refresh_quests()
	_refresh_time(GameState.day, GameState.time_of_day)


func bind_world(world: Node3D, player: Node3D) -> void:
	_world = world
	_player = player


func _on_craft(item: String) -> void:
	var res := GameState.try_craft(item)
	show_toast(res.get("msg", ""))
	if res.get("ok", false) and item == "campfire" and _world and _world.has_method("spawn_campfire_near_player"):
		_world.spawn_campfire_near_player()
		craft_modal.visible = false
	_refresh_craft_buttons()


func _refresh_craft_buttons() -> void:
	craft_axe_btn.text = "Axe (Done)" if GameState.has_axe else "Craft Axe (2 Wood, 2 Stone)"
	craft_axe_btn.disabled = GameState.has_axe
	craft_spear_btn.text = "Spear (Done)" if GameState.has_spear else "Craft Spear (3 Wood, 1 Stone)"
	craft_spear_btn.disabled = GameState.has_spear
	craft_campfire_btn.text = "Place Campfire (3 Wood, 2 Stone)"
	craft_boat_btn.text = "Build Escape Boat (4 Parts, 6 Wood)"


func _refresh_inventory() -> void:
	inv_label.text = "W:%d  S:%d  Food:%d  Water:%d  Parts:%d/4" % [
		GameState.wood, GameState.stone, GameState.food, GameState.water, GameState.boat_parts
	]


func _refresh_quests() -> void:
	var lines := PackedStringArray()
	var found_active := false
	for q in GameState.get_quest_lines():
		if q["done"]:
			lines.append("[✓] " + q["title"])
		elif not found_active:
			found_active = true
			lines.append("[▶] " + q["title"])
		else:
			lines.append("[ ] " + q["title"])
	quest_list_label.text = "\n".join(lines)


func _refresh_time(day_num: int, hour: float) -> void:
	var h := int(hour)
	var m := int((hour - float(h)) * 60.0)
	time_label.text = "Day %d/%d | %02d:%02d" % [day_num, GameState.MAX_DAYS, h, m]


func update_survival_bars(hp: float, hunger: float, thirst: float) -> void:
	hp_bar.value = hp
	hunger_bar.value = hunger
	thirst_bar.value = thirst


func _on_game_ended(won: bool, reason: String) -> void:
	end_panel.visible = true
	end_title.text = "YOU ESCAPED!" if won else "GAME OVER"
	end_title.modulate = Color(0.45, 1.0, 0.55) if won else Color(1.0, 0.42, 0.42)
	end_reason.text = reason


func _process(delta: float) -> void:
	_fps_timer += delta
	if _fps_timer >= 0.4:
		_fps_timer = 0.0
		var fps := Engine.get_frames_per_second()
		var mem_mb := OS.get_static_memory_usage() / (1024.0 * 1024.0)
		var dc := Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		perf_label.text = "FPS:%d | Draw:%d | %.0fMB" % [fps, int(dc), mem_mb]

	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0:
			toast_label.visible = false

	_update_objective_marker()
	_update_nearby_prompt()


func _update_objective_marker() -> void:
	if not _world or not _player:
		return
	var target: Vector3 = _world.get_objective_world_pos()
	if target == Vector3.ZERO:
		dist_label.text = "Craft item!"
		arrow_label.rotation = 0.0
		return
	var delta_v := target - _player.global_position
	delta_v.y = 0.0
	var dist := delta_v.length()
	dist_label.text = "%dm" % int(round(dist))
	var world_angle := atan2(delta_v.x, delta_v.z)
	var cam_yaw: float = _player.get_camera_yaw() if _player.has_method("get_camera_yaw") else 0.0
	# Point relative to camera forward (-Z in world when yaw=0 -> angle PI)
	var rel := wrapf(world_angle - (cam_yaw + PI), -PI, PI)
	arrow_label.rotation = -rel


func _update_nearby_prompt() -> void:
	if not _player:
		return
	var prompt := ""
	var best_d := 3.6
	for b in get_tree().get_nodes_in_group("boars"):
		if b is Node3D and b.visible:
			var d := _player.global_position.distance_to(b.global_position)
			if d < 3.2:
				prompt = "Attack Boar!"
				best_d = d
	if prompt == "":
		for node in get_tree().get_nodes_in_group("interactables"):
			if node is Node3D and node.get("is_available"):
				var d := _player.global_position.distance_to(node.global_position)
				if d < best_d:
					best_d = d
					prompt = node.get_prompt()
	prompt_label.text = prompt
	prompt_label.visible = (prompt != "")


func show_toast(msg: String, duration: float = 2.0) -> void:
	toast_label.text = msg
	toast_label.visible = true
	_toast_timer = duration


func _update_gfx_button() -> void:
	gfx_button.text = "GFX: " + GraphicsSettings.get_preset_name()


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			if _joystick_finger == -1 and joystick_area.get_global_rect().has_point(touch.position):
				_joystick_finger = touch.index
				_update_joystick(touch.position)
			elif _camera_finger == -1 and camera_area.get_global_rect().has_point(touch.position) and not _is_over_buttons(touch.position):
				_camera_finger = touch.index
				_camera_last_pos = touch.position
		else:
			if touch.index == _joystick_finger:
				_joystick_finger = -1
				move_vector = Vector2.ZERO
				_reset_knob()
			elif touch.index == _camera_finger:
				_camera_finger = -1

	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if drag.index == _joystick_finger:
			_update_joystick(drag.position)
		elif drag.index == _camera_finger:
			var delta_pos := drag.position - _camera_last_pos
			_camera_last_pos = drag.position
			camera_look.emit(delta_pos * _camera_sensitivity)


func _is_over_buttons(pos: Vector2) -> bool:
	for btn in [btn_jump, btn_run, btn_interact, gfx_button, btn_eat, btn_drink, btn_craft, quest_toggle_btn]:
		if btn.visible and btn.get_global_rect().has_point(pos):
			return true
	if craft_modal.visible and craft_modal.get_global_rect().has_point(pos):
		return true
	if tutorial_panel.visible and tutorial_panel.get_global_rect().has_point(pos):
		return true
	if end_panel.visible and end_panel.get_global_rect().has_point(pos):
		return true
	return false


func _update_joystick(global_pos: Vector2) -> void:
	var local_pos := global_pos - joystick_area.global_position
	var offset := local_pos - _joystick_center
	if offset.length() > _joystick_radius:
		offset = offset.normalized() * _joystick_radius
	move_vector = offset / _joystick_radius
	joystick_knob.position = _joystick_center + offset - joystick_knob.size * 0.5


func _reset_knob() -> void:
	joystick_knob.position = _joystick_center - joystick_knob.size * 0.5
