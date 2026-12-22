extends CharacterBody3D

enum State { WANDER, CHASE, ATTACK, DEAD }

@export var max_hp: float = 45.0
@export var walk_speed: float = 2.4
@export var chase_speed: float = 5.4
@export var detect_range: float = 11.5
@export var attack_range: float = 2.1
@export var attack_damage: float = 14.0

var hp: float = 45.0
var state: State = State.WANDER
var _wander_dir: Vector3 = Vector3.FORWARD
var _state_timer: float = 0.0
var _attack_cooldown: float = 0.0
var _respawn_timer: float = 0.0
var _spawn_pos: Vector3 = Vector3.ZERO
var _gravity: float = 20.0

@onready var visual: Node3D = $Visual


func _ready() -> void:
	hp = max_hp
	_spawn_pos = global_position
	add_to_group("boars")
	_pick_wander_dir()


func _physics_process(delta: float) -> void:
	if state == State.DEAD:
		_respawn_timer -= delta
		if _respawn_timer <= 0.0:
			hp = max_hp
			state = State.WANDER
			global_position = _spawn_pos
			visible = true
			$CollisionShape3D.disabled = false
		return

	if not is_on_floor():
		velocity.y -= _gravity * delta

	_attack_cooldown = max(0.0, _attack_cooldown - delta)
	var target := _find_nearest_player()

	match state:
		State.WANDER:
			_state_timer -= delta
			if _state_timer <= 0.0:
				_pick_wander_dir()
			velocity.x = _wander_dir.x * walk_speed
			velocity.z = _wander_dir.z * walk_speed
			_face_dir(_wander_dir, delta)
			if target and global_position.distance_to(target.global_position) < detect_range:
				state = State.CHASE

		State.CHASE:
			if not target or global_position.distance_to(target.global_position) > detect_range * 1.45:
				state = State.WANDER
				_pick_wander_dir()
			else:
				var to_player := target.global_position - global_position
				to_player.y = 0.0
				var dist := to_player.length()
				if dist <= attack_range:
					state = State.ATTACK
				elif dist > 0.01:
					var dir := to_player / dist
					velocity.x = dir.x * chase_speed
					velocity.z = dir.z * chase_speed
					_face_dir(dir, delta)

		State.ATTACK:
			velocity.x = 0.0
			velocity.z = 0.0
			if not target:
				state = State.WANDER
			else:
				var dist := global_position.distance_to(target.global_position)
				if dist > attack_range * 1.25:
					state = State.CHASE
				elif _attack_cooldown <= 0.0:
					_attack_cooldown = 1.35
					if target.has_method("take_damage"):
						target.take_damage(attack_damage)
						GameState.mark_boar_survived()

	move_and_slide()


func take_damage(amount: float) -> String:
	if state == State.DEAD:
		return ""
	hp -= amount
	state = State.CHASE
	GameState.mark_boar_survived()
	if hp <= 0.0:
		state = State.DEAD
		visible = false
		$CollisionShape3D.disabled = true
		_respawn_timer = 45.0
		GameState.add_resource("food", 2)
		return "Boar defeated! (+2 Food)"
	return "Hit Boar! (HP: %d)" % int(ceil(hp))


func _find_nearest_player() -> Node3D:
	var best: Node3D = null
	var best_d := 9999.0
	for p in get_tree().get_nodes_in_group("players"):
		if p is Node3D:
			var d := global_position.distance_to(p.global_position)
			if d < best_d:
				best_d = d
				best = p
	return best


func _pick_wander_dir() -> void:
	_state_timer = randf_range(2.0, 4.5)
	var angle := randf_range(0.0, TAU)
	_wander_dir = Vector3(cos(angle), 0.0, sin(angle))


func _face_dir(dir: Vector3, delta: float) -> void:
	if dir.length_squared() > 0.001:
		var target_y := atan2(dir.x, dir.z)
		visual.rotation.y = lerp_angle(visual.rotation.y, target_y, 8.0 * delta)
