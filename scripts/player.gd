extends CharacterBody3D

@export var walk_speed: float = 5.2
@export var run_speed: float = 8.8
@export var jump_velocity: float = 7.2
@export var gravity: float = 20.0
@export var rotation_speed: float = 10.0

var health: float = 100.0
var hunger: float = 100.0
var thirst: float = 100.0
var max_stat: float = 100.0

var _yaw: float = 0.0
var _pitch: float = -0.32
var _is_running: bool = false
var _coyote_timer: float = 0.0
var _jump_queued: bool = false
var _interact_cooldown: float = 0.0

var touch_hud: CanvasLayer = null

@onready var camera_pivot: Node3D = $CameraPivot
@onready var spring_arm: SpringArm3D = $CameraPivot/SpringArm3D
@onready var camera: Camera3D = $CameraPivot/SpringArm3D/Camera3D
@onready var visual: Node3D = $Visual
@onready var blob_shadow: MeshInstance3D = $BlobShadow


func _ready() -> void:
	add_to_group("players")
	GraphicsSettings.preset_changed.connect(_on_preset_changed)
	_on_preset_changed(GraphicsSettings.current_preset)


func connect_hud(hud: CanvasLayer) -> void:
	touch_hud = hud
	touch_hud.jump_requested.connect(_on_jump_requested)
	touch_hud.run_toggled.connect(func(running: bool): _is_running = running)
	touch_hud.camera_look.connect(_on_camera_look)
	touch_hud.interact_requested.connect(_on_interact_requested)


func reset_stats() -> void:
	health = max_stat
	hunger = max_stat
	thirst = max_stat
	_emit_stats()


func _emit_stats() -> void:
	if touch_hud and touch_hud.has_method("update_survival_bars"):
		touch_hud.update_survival_bars(health, hunger, thirst)


func take_damage(amount: float) -> void:
	if GameState.is_game_over:
		return
	health = maxf(0.0, health - amount)
	_emit_stats()
	if touch_hud:
		touch_hud.show_toast("Hit! -%d HP" % int(amount), 1.3)
	if health <= 0.0:
		GameState.trigger_game_over(false, "You succumbed to the island.")


func heal(amount: float) -> void:
	health = minf(max_stat, health + amount)
	_emit_stats()


func restore_thirst(amount: float) -> void:
	thirst = minf(max_stat, thirst + amount)
	GameState.mark_water_consumed()
	_emit_stats()


func eat_food() -> void:
	if GameState.food <= 0:
		if touch_hud:
			touch_hud.show_toast("No food! Gather berries or hunt boars.")
		return
	GameState.food -= 1
	hunger = minf(max_stat, hunger + 35.0)
	health = minf(max_stat, health + 10.0)
	GameState.mark_food_consumed()
	GameState.inventory_changed.emit()
	_emit_stats()
	if touch_hud:
		touch_hud.show_toast("Ate food (+35 Hunger, +10 HP)")


func drink_water() -> void:
	if GameState.water <= 0:
		if touch_hud:
			touch_hud.show_toast("No water! Find the freshwater spring.")
		return
	GameState.water -= 1
	thirst = minf(max_stat, thirst + 40.0)
	GameState.mark_water_consumed()
	GameState.inventory_changed.emit()
	_emit_stats()
	if touch_hud:
		touch_hud.show_toast("Drank water (+40 Thirst)")


func _on_preset_changed(preset: GraphicsSettings.QualityPreset) -> void:
	if camera:
		camera.far = 75.0 if preset == GraphicsSettings.QualityPreset.LOW else 105.0
	if blob_shadow:
		blob_shadow.visible = (preset == GraphicsSettings.QualityPreset.LOW)


func _on_jump_requested() -> void:
	_jump_queued = true


func _on_camera_look(delta: Vector2) -> void:
	_yaw -= delta.x
	_pitch = clamp(_pitch - delta.y, -1.15, 0.35)
	camera_pivot.rotation = Vector3(_pitch, _yaw, 0.0)


func _on_interact_requested() -> void:
	if _interact_cooldown > 0.0 or GameState.is_game_over:
		return
	_interact_cooldown = 0.35

	# 1. Check nearby boars first for melee attack
	var best_boar: Node3D = null
	var best_boar_d := 3.2
	for b in get_tree().get_nodes_in_group("boars"):
		if b is Node3D and b.visible:
			var d := global_position.distance_to(b.global_position)
			if d < best_boar_d:
				best_boar_d = d
				best_boar = b

	if best_boar and best_boar.has_method("take_damage"):
		var dmg := 25.0 if GameState.has_spear else (15.0 if GameState.has_axe else 10.0)
		var msg: String = best_boar.take_damage(dmg)
		if touch_hud and msg != "":
			touch_hud.show_toast(msg)
		return

	# 2. Check nearest interactable within 3.6m
	var best_inter: Node3D = null
	var best_d := 3.6
	for node in get_tree().get_nodes_in_group("interactables"):
		if node is Node3D and node.get("is_available"):
			var d := global_position.distance_to(node.global_position)
			if d < best_d:
				best_d = d
				best_inter = node

	if best_inter and best_inter.has_method("interact"):
		var msg: String = best_inter.interact(self)
		if touch_hud and msg != "":
			touch_hud.show_toast(msg)
	elif touch_hud:
		touch_hud.show_toast("Nothing nearby to interact with", 1.1)


func get_camera_yaw() -> float:
	return _yaw


func _physics_process(delta: float) -> void:
	if GameState.is_game_over:
		return

	_interact_cooldown = maxf(0.0, _interact_cooldown - delta)

	# Survival drain (slow enough to feel fair, fast enough to matter over 10 days)
	var drain_mul := 1.45 if _is_running else 1.0
	hunger = maxf(0.0, hunger - 0.55 * drain_mul * delta)
	thirst = maxf(0.0, thirst - 0.75 * drain_mul * delta)
	if hunger <= 0.0 or thirst <= 0.0:
		health = maxf(0.0, health - 2.2 * delta)
		if health <= 0.0:
			var reason := "You starved." if hunger <= 0.0 else "You died of dehydration."
			GameState.trigger_game_over(false, reason)
	_emit_stats()

	# Gravity & coyote time
	if is_on_floor():
		_coyote_timer = 0.12
	else:
		_coyote_timer = max(0.0, _coyote_timer - delta)
		velocity.y -= gravity * delta

	if Input.is_action_just_pressed("ui_accept"):
		_jump_queued = true

	if _jump_queued:
		_jump_queued = false
		if _coyote_timer > 0.0:
			velocity.y = jump_velocity
			_coyote_timer = 0.0

	var input_vec := Vector2.ZERO
	if touch_hud:
		input_vec = touch_hud.move_vector

	if input_vec.length_squared() < 0.01:
		var kx := Input.get_axis("ui_left", "ui_right")
		var ky := Input.get_axis("ui_up", "ui_down")
		input_vec = Vector2(kx, ky)
		if input_vec.length() > 1.0:
			input_vec = input_vec.normalized()

	var running := _is_running or Input.is_key_pressed(KEY_SHIFT)
	var speed := run_speed if running else walk_speed

	var cam_basis := Basis(Vector3.UP, _yaw)
	var forward := -cam_basis.z
	var right := cam_basis.x
	var move_dir := (right * input_vec.x) + (forward * -input_vec.y)

	if move_dir.length_squared() > 0.001:
		var move_norm := move_dir.normalized()
		var mag := clampf(input_vec.length(), 0.0, 1.0)
		velocity.x = move_norm.x * speed * mag
		velocity.z = move_norm.z * speed * mag

		var target_angle := atan2(move_norm.x, move_norm.z)
		visual.rotation.y = lerp_angle(visual.rotation.y, target_angle, rotation_speed * delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, speed * 10.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, speed * 10.0 * delta)

	move_and_slide()

	if global_position.y < -4.0:
		global_position = Vector3(0.0, 6.0, 12.0)
		velocity = Vector3.ZERO
