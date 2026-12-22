extends CharacterBody3D

@export var walk_speed: float = 5.2
@export var run_speed: float = 8.8
@export var jump_velocity: float = 7.2
@export var gravity: float = 20.0
@export var rotation_speed: float = 10.0

var _yaw: float = 0.0
var _pitch: float = -0.32
var _is_running: bool = false
var _coyote_timer: float = 0.0
var _jump_queued: bool = false

var touch_hud: CanvasLayer = null

@onready var camera_pivot: Node3D = $CameraPivot
@onready var spring_arm: SpringArm3D = $CameraPivot/SpringArm3D
@onready var camera: Camera3D = $CameraPivot/SpringArm3D/Camera3D
@onready var visual: Node3D = $Visual
@onready var blob_shadow: MeshInstance3D = $BlobShadow


func _ready() -> void:
	GraphicsSettings.preset_changed.connect(_on_preset_changed)
	_on_preset_changed(GraphicsSettings.current_preset)


func connect_hud(hud: CanvasLayer) -> void:
	touch_hud = hud
	touch_hud.jump_requested.connect(_on_jump_requested)
	touch_hud.run_toggled.connect(func(running: bool): _is_running = running)
	touch_hud.camera_look.connect(_on_camera_look)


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


func _physics_process(delta: float) -> void:
	# Gravity & coyote time
	if is_on_floor():
		_coyote_timer = 0.12
	else:
		_coyote_timer = max(0.0, _coyote_timer - delta)
		velocity.y -= gravity * delta

	# Jump (touch button or keyboard space)
	if Input.is_action_just_pressed("ui_accept"):
		_jump_queued = true

	if _jump_queued:
		_jump_queued = false
		if _coyote_timer > 0.0:
			velocity.y = jump_velocity
			_coyote_timer = 0.0

	# Movement input (touch joystick + optional keyboard fallback)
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

	# Convert 2D joystick vector to camera-relative 3D direction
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

	# Keep player from falling forever if they walk off deep ocean
	if global_position.y < -4.0:
		global_position = Vector3(0.0, 6.0, 12.0)
		velocity = Vector3.ZERO
