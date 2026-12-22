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

@onready var joystick_area: Control = $JoystickArea
@onready var joystick_base: Control = $JoystickArea/Base
@onready var joystick_knob: Control = $JoystickArea/Base/Knob
@onready var camera_area: Control = $CameraSwipeArea

@onready var btn_jump: Button = $Buttons/JumpButton
@onready var btn_run: Button = $Buttons/RunButton
@onready var btn_interact: Button = $Buttons/InteractButton

@onready var perf_label: Label = $TopBar/PerfLabel
@onready var gfx_button: Button = $TopBar/GfxButton
@onready var toast_label: Label = $ToastLabel


func _ready() -> void:
	_joystick_center = joystick_base.position + joystick_base.size * 0.5
	_reset_knob()

	btn_jump.pressed.connect(func(): jump_requested.emit())
	btn_interact.pressed.connect(func():
		interact_requested.emit()
		show_toast("Interact ready (gathering coming in Step 2)")
	)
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


func _process(delta: float) -> void:
	_fps_timer += delta
	if _fps_timer >= 0.4:
		_fps_timer = 0.0
		var fps := Engine.get_frames_per_second()
		var mem_mb := OS.get_static_memory_usage() / (1024.0 * 1024.0)
		var dc := Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		perf_label.text = "FPS: %d | Draw: %d | Mem: %.0f MB" % [fps, int(dc), mem_mb]

	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0:
			toast_label.visible = false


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
	for btn in [btn_jump, btn_run, btn_interact, gfx_button]:
		if btn.get_global_rect().has_point(pos):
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
