extends Node3D

const ISLAND_RADIUS: float = 48.0
const GRID_SIZE: int = 64

@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var sun: DirectionalLight3D = $DirectionalLight3D
@onready var player: CharacterBody3D = $Player
@onready var touch_hud: CanvasLayer = $TouchHUD
@onready var grass_multimesh: MultiMeshInstance3D = $GrassMultiMesh
@onready var props_node: Node3D = $Props


func _ready() -> void:
	player.connect_hud(touch_hud)
	GraphicsSettings.preset_changed.connect(_on_preset_changed)

	_build_island_terrain()
	_build_ocean()
	_build_trees_and_rocks()
	_build_grass_multimesh()

	# Place player on the sandy/grassy shore
	var spawn_x := 0.0
	var spawn_z := 16.0
	var spawn_y := _get_height(spawn_x, spawn_z) + 1.5
	player.global_position = Vector3(spawn_x, spawn_y, spawn_z)

	_on_preset_changed(GraphicsSettings.current_preset)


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
	# Smooth island falloff with a central ridge and gentle beach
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
	# Build terrain with 2 surfaces: sand (low elevation) and grass (mid/high elevation)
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

			# Triangle 1
			st.set_uv(uv00); st.add_vertex(p00)
			st.set_uv(uv10); st.add_vertex(p10)
			st.set_uv(uv01); st.add_vertex(p01)
			# Triangle 2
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
	plane.subdivide_width = 1
	plane.subdivide_depth = 1
	ocean.mesh = plane
	ocean.position = Vector3(0.0, 0.0, 0.0)

	var water_mat := StandardMaterial3D.new()
	water_mat.albedo_color = Color(0.07, 0.36, 0.52, 0.88)
	water_mat.roughness = 0.18
	water_mat.metallic = 0.1
	water_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ocean.material_override = water_mat
	add_child(ocean)


func _build_trees_and_rocks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42026

	var bark_mat := _make_pbr_material("bark", 2.0, 0.95)
	var rock_mat := _make_pbr_material("rock", 1.5, 0.9)
	var leaf_mat := StandardMaterial3D.new()
	leaf_mat.albedo_color = Color(0.18, 0.45, 0.16)
	leaf_mat.roughness = 0.85

	# Shared low-poly meshes for performance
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

	# Spawn 18 palm/island trees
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

		props_node.add_child(tree)

	# Spawn 14 rocks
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

		props_node.add_child(rock)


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
