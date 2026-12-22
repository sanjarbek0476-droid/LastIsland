extends Node3D

const ISLAND_RADIUS: float = 48.0
const GRID_SIZE: int = 64
const BOAR_SCENE := preload("res://scenes/boar.tscn")
const INTERACTABLE_SCRIPT := preload("res://scripts/interactable.gd")

@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var sun: DirectionalLight3D = $DirectionalLight3D
@onready var player: CharacterBody3D = $Player
@onready var touch_hud: CanvasLayer = $TouchHUD
@onready var grass_multimesh: MultiMeshInstance3D = $GrassMultiMesh
@onready var props_node: Node3D = $Props


func _ready() -> void:
	GameState.reset_game()
	player.connect_hud(touch_hud)
	player.reset_stats()
	if touch_hud.has_method("bind_world"):
		touch_hud.bind_world(self, player)

	GraphicsSettings.preset_changed.connect(_on_preset_changed)

	_build_island_terrain()
	_build_ocean()
	_build_trees_and_rocks()
	_build_survival_landmarks()
	_build_grass_multimesh()
	_spawn_boars()

	# Place player on the sandy/grassy shore facing the island
	var spawn_x := 0.0
	var spawn_z := 18.0
	var spawn_y := _get_height(spawn_x, spawn_z) + 1.5
	player.global_position = Vector3(spawn_x, spawn_y, spawn_z)

	_on_preset_changed(GraphicsSettings.current_preset)
	_update_day_night_visuals(GameState.time_of_day)


func _process(delta: float) -> void:
	if GameState.is_game_over:
		return
	GameState.advance_time(delta)
	_update_day_night_visuals(GameState.time_of_day)


func _update_day_night_visuals(hour: float) -> void:
	# 6:00 sunrise, 12:00 noon, 18:00 sunset, 0:00 midnight
	var day_t := (hour - 6.0) / 24.0
	var sun_angle := day_t * TAU
	sun.rotation.x = -sin(sun_angle) * 1.15 - 0.15
	sun.rotation.y = cos(sun_angle) * 0.6

	var sun_height := sin(sun_angle) # > 0 during day, < 0 at night
	var env := world_env.environment
	var sky_mat := env.sky.sky_material as ProceduralSkyMaterial if env and env.sky else null

	if sun_height > 0.1:
		# Day / Golden hour
		var noon_f := clampf(sun_height, 0.0, 1.0)
		sun.light_energy = lerpf(0.55, 1.15, noon_f)
		sun.light_color = Color(1.0, 0.72, 0.45).lerp(Color(1.0, 0.96, 0.88), noon_f)
		if env:
			env.ambient_light_energy = lerpf(0.38, 0.60, noon_f)
			env.fog_light_color = Color(0.75, 0.62, 0.55).lerp(Color(0.69, 0.83, 0.92), noon_f)
		if sky_mat:
			sky_mat.sky_top_color = Color(0.20, 0.36, 0.60).lerp(Color(0.24, 0.54, 0.84), noon_f)
			sky_mat.sky_horizon_color = Color(0.88, 0.62, 0.45).lerp(Color(0.68, 0.83, 0.93), noon_f)
	else:
		# Dusk / Night
		var night_f := clampf(-sun_height * 2.0, 0.0, 1.0)
		sun.light_energy = lerpf(0.35, 0.18, night_f)
		sun.light_color = Color(0.45, 0.58, 0.85)
		if env:
			env.ambient_light_energy = lerpf(0.35, 0.22, night_f)
			env.fog_light_color = Color(0.10, 0.15, 0.26)
		if sky_mat:
			sky_mat.sky_top_color = Color(0.04, 0.07, 0.16)
			sky_mat.sky_horizon_color = Color(0.12, 0.17, 0.28)


func _on_preset_changed(preset: GraphicsSettings.QualityPreset) -> void:
	var is_low := (preset == GraphicsSettings.QualityPreset.LOW)
	sun.shadow_enabled = not is_low
	if not is_low:
		sun.directional_shadow_max_distance = 38.0

	var env := world_env.environment
	if env:
		env.fog_enabled = true
		env.fog_depth_begin = 22.0 if is_low else 32.0
		env.fog_depth_end = 68.0 if is_low else 96.0

	if grass_multimesh and grass_multimesh.multimesh:
		var total := grass_multimesh.multimesh.instance_count
		grass_multimesh.multimesh.visible_instance_count = int(total * 0.5) if is_low else total


func _get_height(x: float, z: float) -> float:
	var dist := Vector2(x, z).length()
	var norm_d := clampf(dist / ISLAND_RADIUS, 0.0, 1.2)
	var base := (1.0 - smoothstep(0.15, 0.95, norm_d)) * 7.5
	var ridge := sin(x * 0.11) * cos(z * 0.11) * 1.4 + sin((x + z) * 0.06) * 1.1
	var beach_flat := smoothstep(0.55, 0.85, norm_d)
	var h := base + ridge * (1.0 - beach_flat * 0.7) - 1.2
	if norm_d > 1.0:
		h -= (norm_d - 1.0) * 10.0
	return h


func _make_pbr_material(folder: String, uv_scale: float, roughness_mul: float = 1.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	var albedo_path := "res://assets/textures/%s/albedo.jpg" % folder
	var normal_path := "res://assets/textures/%s/normal.jpg" % folder
	var rough_path := "res://assets/textures/%s/roughness.jpg" % folder

	if ResourceLoader.exists(albedo_path):
		mat.albedo_texture = load(albedo_path)
	if ResourceLoader.exists(normal_path):
		mat.normal_enabled = true
		mat.normal_texture = load(normal_path)
		mat.normal_scale = 0.7
	if ResourceLoader.exists(rough_path):
		mat.roughness_texture = load(rough_path)
		mat.roughness = roughness_mul
	mat.uv1_scale = Vector3(uv_scale, uv_scale, uv_scale)
	return mat


func _build_island_terrain() -> void:
	var st_sand := SurfaceTool.new()
	var st_grass := SurfaceTool.new()
	st_sand.begin(Mesh.PRIMITIVE_TRIANGLES)
	st_grass.begin(Mesh.PRIMITIVE_TRIANGLES)

	var step := (ISLAND_RADIUS * 2.2) / float(GRID_SIZE)
	var half := (ISLAND_RADIUS * 2.2) * 0.5

	for gx in range(GRID_SIZE):
		for gz in range(GRID_SIZE):
			var x0 := -half + gx * step
			var z0 := -half + gz * step
			var x1 := x0 + step
			var z1 := z0 + step

			var p00 := Vector3(x0, _get_height(x0, z0), z0)
			var p10 := Vector3(x1, _get_height(x1, z0), z0)
			var p01 := Vector3(x0, _get_height(x0, z1), z1)
			var p11 := Vector3(x1, _get_height(x1, z1), z1)

			var avg_y := (p00.y + p10.y + p01.y + p11.y) * 0.25
			var st := st_grass if avg_y > 1.35 else st_sand

			var uv00 := Vector2(x0, z0) * 0.08
			var uv10 := Vector2(x1, z0) * 0.08
			var uv01 := Vector2(x0, z1) * 0.08
			var uv11 := Vector2(x1, z1) * 0.08

			st.set_uv(uv00); st.add_vertex(p00)
			st.set_uv(uv10); st.add_vertex(p10)
			st.set_uv(uv01); st.add_vertex(p01)
			st.set_uv(uv10); st.add_vertex(p10)
			st.set_uv(uv11); st.add_vertex(p11)
			st.set_uv(uv01); st.add_vertex(p01)

	st_sand.generate_normals()
	st_grass.generate_normals()

	var array_mesh := ArrayMesh.new()
	st_sand.commit(array_mesh)
	st_grass.commit(array_mesh)

	array_mesh.surface_set_material(0, _make_pbr_material("sand", 1.0, 0.9))
	array_mesh.surface_set_material(1, _make_pbr_material("grass", 1.0, 0.95))

	var terrain_body := StaticBody3D.new()
	terrain_body.name = "IslandTerrain"
	var mesh_inst := MeshInstance3D.new()
	mesh_inst.mesh = array_mesh
	terrain_body.add_child(mesh_inst)

	var col := CollisionShape3D.new()
	col.shape = array_mesh.create_trimesh_shape()
	terrain_body.add_child(col)
	add_child(terrain_body)


func _build_ocean() -> void:
	var ocean := MeshInstance3D.new()
	ocean.name = "Ocean"
	var plane := PlaneMesh.new()
	plane.size = Vector2(360.0, 360.0)
	ocean.mesh = plane
	ocean.position = Vector3(0.0, 0.0, 0.0)

	var water_mat := StandardMaterial3D.new()
	water_mat.albedo_color = Color(0.07, 0.36, 0.52, 0.88)
	water_mat.roughness = 0.18
	water_mat.metallic = 0.1
	water_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ocean.material_override = water_mat
	add_child(ocean)


func _attach_interactable(node: Node3D, kind: String, dname: String, yield_amt: int, uses: int, tag: String) -> void:
	node.set_script(INTERACTABLE_SCRIPT)
	node.set("kind", kind)
	node.set("display_name", dname)
	node.set("yield_amount", yield_amt)
	node.set("max_uses", uses)
	node.set("objective_tag", tag)


func _build_trees_and_rocks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42026

	var bark_mat := _make_pbr_material("bark", 2.0, 0.95)
	var rock_mat := _make_pbr_material("rock", 1.5, 0.9)
	var leaf_mat := StandardMaterial3D.new()
	leaf_mat.albedo_color = Color(0.18, 0.45, 0.16)
	leaf_mat.roughness = 0.85

	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.22
	trunk_mesh.bottom_radius = 0.36
	trunk_mesh.height = 4.2
	trunk_mesh.radial_segments = 7
	trunk_mesh.rings = 1

	var canopy_mesh := SphereMesh.new()
	canopy_mesh.radius = 1.85
	canopy_mesh.height = 1.4
	canopy_mesh.radial_segments = 8
	canopy_mesh.rings = 4

	var rock_mesh := SphereMesh.new()
	rock_mesh.radius = 1.1
	rock_mesh.height = 1.5
	rock_mesh.radial_segments = 7
	rock_mesh.rings = 4

	for i in range(18):
		var angle := rng.randf_range(0.0, TAU)
		var dist := rng.randf_range(6.0, 30.0)
		var x := cos(angle) * dist
		var z := sin(angle) * dist
		var y := _get_height(x, z)
		if y < 1.5:
			continue

		var tree := StaticBody3D.new()
		tree.position = Vector3(x, y, z)
		tree.rotation.y = rng.randf_range(0.0, TAU)
		var s := rng.randf_range(0.85, 1.25)
		tree.scale = Vector3(s, s, s)

		var trunk := MeshInstance3D.new()
		trunk.mesh = trunk_mesh
		trunk.material_override = bark_mat
		trunk.position.y = 2.0
		trunk.visibility_range_end = 75.0
		tree.add_child(trunk)

		var canopy := MeshInstance3D.new()
		canopy.mesh = canopy_mesh
		canopy.material_override = leaf_mat
		canopy.position.y = 4.2
		canopy.visibility_range_end = 75.0
		tree.add_child(canopy)

		var col := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.35
		cyl.height = 4.0
		col.shape = cyl
		col.position.y = 2.0
		tree.add_child(col)

		_attach_interactable(tree, "wood", "Palm Tree", 2, 3, "wood")
		props_node.add_child(tree)

	for i in range(14):
		var angle := rng.randf_range(0.0, TAU)
		var dist := rng.randf_range(4.0, 34.0)
		var x := cos(angle) * dist
		var z := sin(angle) * dist
		var y := _get_height(x, z)
		if y < 0.3:
			continue

		var rock := StaticBody3D.new()
		rock.position = Vector3(x, y + 0.25, z)
		rock.rotation = Vector3(rng.randf_range(-0.2, 0.2), rng.randf_range(0.0, TAU), rng.randf_range(-0.2, 0.2))
		var rs := rng.randf_range(0.7, 1.6)
		rock.scale = Vector3(rs * 1.2, rs * 0.75, rs)

		var r_mesh := MeshInstance3D.new()
		r_mesh.mesh = rock_mesh
		r_mesh.material_override = rock_mat
		r_mesh.visibility_range_end = 65.0
		rock.add_child(r_mesh)

		var col := CollisionShape3D.new()
		var sph := SphereShape3D.new()
		sph.radius = 1.0
		col.shape = sph
		rock.add_child(col)

		_attach_interactable(rock, "stone", "Boulder", 2, 3, "stone")
		props_node.add_child(rock)


func _build_survival_landmarks() -> void:
	# 1. Berry Bushes (Food)
	var bush_mat := StandardMaterial3D.new()
	bush_mat.albedo_color = Color(0.16, 0.48, 0.22)
	var berry_mat := StandardMaterial3D.new()
	berry_mat.albedo_color = Color(0.85, 0.16, 0.20)
	var bush_coords := [Vector2(-10, 10), Vector2(12, 8), Vector2(-14, -12), Vector2(16, -10), Vector2(4, -18), Vector2(-6, 22)]
	for c in bush_coords:
		var y := _get_height(c.x, c.y)
		if y < 0.8:
			continue
		var bush := Node3D.new()
		bush.position = Vector3(c.x, y + 0.45, c.y)
		var m := MeshInstance3D.new()
		var sph := SphereMesh.new()
		sph.radius = 0.7
		sph.height = 0.9
		m.mesh = sph
		m.material_override = bush_mat
		bush.add_child(m)

		var bm := MeshInstance3D.new()
		var bsph := SphereMesh.new()
		bsph.radius = 0.18
		bsph.height = 0.36
		bm.mesh = bsph
		bm.material_override = berry_mat
		bm.position = Vector3(0.35, 0.25, 0.35)
		bush.add_child(bm)

		_attach_interactable(bush, "food", "Berry Bush", 2, 2, "food")
		props_node.add_child(bush)

	# 2. Freshwater Spring (Water)
	var spring := Node3D.new()
	var sy := _get_height(-4.0, -4.0)
	spring.position = Vector3(-4.0, sy + 0.1, -4.0)
	var pool := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 2.4
	cyl.bottom_radius = 2.6
	cyl.height = 0.25
	pool.mesh = cyl
	var water_mat := StandardMaterial3D.new()
	water_mat.albedo_color = Color(0.18, 0.68, 0.88)
	water_mat.roughness = 0.15
	pool.material_override = water_mat
	spring.add_child(pool)
	_attach_interactable(spring, "water", "Freshwater Spring", 1, 999, "water")
	props_node.add_child(spring)

	# 3. 4 Boat Parts around the island
	var part_names := ["Boat Hull Planks", "Mast & Sail", "Boat Rudder", "Rope & Rigging"]
	var part_coords := [Vector2(-24, 6), Vector2(24, 4), Vector2(6, -24), Vector2(-16, -20)]
	var part_mat := StandardMaterial3D.new()
	part_mat.albedo_color = Color(0.95, 0.72, 0.22)
	part_mat.emission_enabled = true
	part_mat.emission = Color(0.95, 0.68, 0.15)
	part_mat.emission_energy_multiplier = 0.6

	for i in range(4):
		var c: Vector2 = part_coords[i]
		var py := _get_height(c.x, c.y)
		var part := Node3D.new()
		part.position = Vector3(c.x, py + 0.55, c.y)
		var crate := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(1.0, 0.8, 1.0)
		crate.mesh = box
		crate.material_override = part_mat
		part.add_child(crate)
		_attach_interactable(part, "boat_part", part_names[i], 1, 1, "boat_part")
		props_node.add_child(part)

	# 4. Boat Dock on the southern shore
	var dock := Node3D.new()
	var dy := _get_height(0.0, 32.0)
	dock.position = Vector3(0.0, maxf(dy, 0.3) + 0.2, 32.0)
	var dock_mesh := MeshInstance3D.new()
	var dbox := BoxMesh.new()
	dbox.size = Vector3(3.2, 0.4, 5.0)
	dock_mesh.mesh = dbox
	dock_mesh.material_override = _make_pbr_material("bark", 1.5, 0.9)
	dock.add_child(dock_mesh)
	_attach_interactable(dock, "boat_dock", "Shore Boat Dock", 1, 999, "boat_dock")
	props_node.add_child(dock)


func spawn_campfire_near_player() -> void:
	var forward := -player.global_transform.basis.z
	var pos := player.global_position + forward * 2.2
	pos.y = _get_height(pos.x, pos.z) + 0.15

	var cf := Node3D.new()
	cf.position = pos
	var log_mat := _make_pbr_material("bark", 1.0, 0.95)
	var base := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.5
	cyl.bottom_radius = 0.6
	cyl.height = 0.25
	base.mesh = cyl
	base.material_override = log_mat
	cf.add_child(base)

	var flame := MeshInstance3D.new()
	var fsph := SphereMesh.new()
	fsph.radius = 0.3
	fsph.height = 0.6
	flame.mesh = fsph
	var fmat := StandardMaterial3D.new()
	fmat.albedo_color = Color(1.0, 0.45, 0.1)
	fmat.emission_enabled = true
	fmat.emission = Color(1.0, 0.5, 0.1)
	fmat.emission_energy_multiplier = 2.0
	flame.material_override = fmat
	flame.position.y = 0.35
	cf.add_child(flame)

	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.62, 0.25)
	light.light_energy = 2.2
	light.omni_range = 10.0
	light.position.y = 0.7
	cf.add_child(light)

	_attach_interactable(cf, "campfire", "Campfire", 1, 999, "campfire")
	props_node.add_child(cf)


func _spawn_boars() -> void:
	var boar_coords := [Vector2(-14, -4), Vector2(15, -14), Vector2(2, -20)]
	for c in boar_coords:
		var boar := BOAR_SCENE.instantiate()
		var by := _get_height(c.x, c.y) + 1.0
		boar.position = Vector3(c.x, by, c.y)
		add_child(boar)


func get_objective_world_pos() -> Vector3:
	var tag := GameState.get_current_objective_tag()
	if tag == "boar":
		var best_b: Node3D = null
		var best_bd := 9999.0
		for b in get_tree().get_nodes_in_group("boars"):
			if b is Node3D and b.visible:
				var d := player.global_position.distance_to(b.global_position)
				if d < best_bd:
					best_bd = d
					best_b = b
		if best_b:
			return best_b.global_position

	var best_node: Node3D = null
	var best_d := 9999.0
	for node in get_tree().get_nodes_in_group("interactables"):
		if node is Node3D and node.get("is_available") and node.get("objective_tag") == tag:
			var d := player.global_position.distance_to(node.global_position)
			if d < best_d:
				best_d = d
				best_node = node
	if best_node:
		return best_node.global_position
	return Vector3.ZERO


func _build_grass_multimesh() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1337

	var blade_mesh := BoxMesh.new()
	blade_mesh.size = Vector3(0.22, 0.55, 0.08)

	var grass_mat := StandardMaterial3D.new()
	grass_mat.albedo_color = Color(0.24, 0.52, 0.19)
	grass_mat.roughness = 0.9

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = blade_mesh
	mm.instance_count = 320

	var placed := 0
	var attempts := 0
	while placed < 320 and attempts < 1200:
		attempts += 1
		var angle := rng.randf_range(0.0, TAU)
		var dist := rng.randf_range(2.0, 32.0)
		var x := cos(angle) * dist
		var z := sin(angle) * dist
		var y := _get_height(x, z)
		if y < 1.45:
			continue

		var t := Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)), Vector3(x, y + 0.22, z))
		var sc := rng.randf_range(0.8, 1.35)
		t = t.scaled_local(Vector3(sc, sc, sc))
		mm.set_instance_transform(placed, t)
		placed += 1

	mm.instance_count = placed
	grass_multimesh.multimesh = mm
	grass_multimesh.material_override = grass_mat
	grass_multimesh.visibility_range_end = 45.0
