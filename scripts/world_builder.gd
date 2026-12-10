extends Node3D
class_name WorldBuilder

const GRID := 181
const HALF_SIZE := 8500.0
const MAIN_RUNWAY_Y := 35.0
const SMALL_RUNWAY_Y := 47.0

func build_world() -> void:
    _build_ocean()
    _build_island()
    _build_runways()
    _build_trees()
    _build_airfield_buildings()
    _build_sky()

func _build_ocean() -> void:
    var ocean := MeshInstance3D.new()
    var mesh := PlaneMesh.new()
    mesh.size = Vector2(24000, 24000)
    ocean.mesh = mesh
    ocean.position.y = -3.0
    var mat := StandardMaterial3D.new()
    mat.albedo_color = Color(0.055, 0.30, 0.48)
    mat.roughness = 0.28
    mat.metallic = 0.08
    ocean.material_override = mat
    add_child(ocean)

func _height(x: float, z: float) -> float:
    var main_radius := Vector2(x, z).length()
    var main_height := 18.0 + 38.0 * exp(-pow(main_radius / 2850.0, 2.0))
    main_height += 68.0 * exp(-pow(Vector2(x + 1600.0, z + 1300.0).length() / 980.0, 2.0))
    main_height += 54.0 * exp(-pow(Vector2(x - 1450.0, z - 1450.0).length() / 900.0, 2.0))
    main_height += 42.0 * exp(-pow(Vector2(x + 450.0, z - 2550.0).length() / 820.0, 2.0))
    var main_coast := 1.0 - smoothstep(3300.0, 4200.0, main_radius)
    var height := lerpf(-5.0, main_height, main_coast)

    # Satellite islands: center X, center Z, coastline radius, peak elevation.
    var islands: Array[Vector4] = [
        Vector4(-5350.0, -1700.0, 1450.0, 105.0),
        Vector4(5200.0, 1700.0, 1650.0, 135.0),
        Vector4(-2450.0, 5850.0, 1120.0, 82.0),
        Vector4(4300.0, -5650.0, 1320.0, 96.0),
        Vector4(250.0, -6900.0, 900.0, 72.0)
    ]
    for island: Vector4 in islands:
        var distance: float = Vector2(x - island.x, z - island.y).length()
        var coast: float = 1.0 - smoothstep(island.z * 0.72, island.z, distance)
        if coast > 0.0:
            var peak: float = island.w * exp(-pow(distance / (island.z * 0.48), 2.0))
            var island_height: float = lerpf(-5.0, 12.0 + peak, coast)
            height = maxf(height, island_height)

    # Flatten safe runway aprons while keeping the rest of the terrain irregular.
    var main_flat_x := 1.0 - smoothstep(55.0, 250.0, absf(x))
    var main_flat_z := 1.0 - smoothstep(900.0, 1220.0, absf(z))
    height = lerpf(height, MAIN_RUNWAY_Y - 1.0, main_flat_x * main_flat_z)

    var small_flat_x := 1.0 - smoothstep(42.0, 175.0, absf(x - 2200.0))
    var small_flat_z := 1.0 - smoothstep(380.0, 520.0, absf(z + 650.0))
    height = lerpf(height, SMALL_RUNWAY_Y - 1.0, small_flat_x * small_flat_z)
    return height

func _terrain_color(height: float) -> Color:
    if height < 0.0:
        return Color(0.055, 0.30, 0.48)
    if height < 16.0:
        return Color(0.66, 0.59, 0.39)
    if height < 42.0:
        return Color(0.30, 0.48, 0.25)
    if height < 85.0:
        return Color(0.22, 0.39, 0.20)
    if height < 125.0:
        return Color(0.39, 0.45, 0.29)
    return Color(0.52, 0.52, 0.43)

func _build_island() -> void:
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    var step := HALF_SIZE * 2.0 / float(GRID - 1)
    for zi in range(GRID - 1):
        for xi in range(GRID - 1):
            var x0 := -HALF_SIZE + float(xi) * step
            var z0 := -HALF_SIZE + float(zi) * step
            var p00 := Vector3(x0, _height(x0, z0), z0)
            var p10 := Vector3(x0 + step, _height(x0 + step, z0), z0)
            var p01 := Vector3(x0, _height(x0, z0 + step), z0 + step)
            var p11 := Vector3(x0 + step, _height(x0 + step, z0 + step), z0 + step)
            _add_vertex(st, p00)
            _add_vertex(st, p01)
            _add_vertex(st, p10)
            _add_vertex(st, p10)
            _add_vertex(st, p01)
            _add_vertex(st, p11)
    st.generate_normals()
    var terrain_mesh := st.commit()
    var terrain := MeshInstance3D.new()
    terrain.mesh = terrain_mesh
    var terrain_mat := StandardMaterial3D.new()
    terrain_mat.vertex_color_use_as_albedo = true
    terrain_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
    terrain_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    terrain_mat.roughness = 1.0
    terrain.material_override = terrain_mat
    add_child(terrain)

    var body := StaticBody3D.new()
    body.name = "IslandCollision"
    var ground_material := PhysicsMaterial.new()
    ground_material.friction = 0.75
    ground_material.rough = true
    body.physics_material_override = ground_material
    var collision := CollisionShape3D.new()
    collision.shape = terrain_mesh.create_trimesh_shape()
    body.add_child(collision)
    add_child(body)

func _add_vertex(st: SurfaceTool, point: Vector3) -> void:
    st.set_color(_terrain_color(point.y))
    st.add_vertex(point)

func _build_runways() -> void:
    _make_runway(Vector3(0, MAIN_RUNWAY_Y, 0), Vector2(90, 1800), "Основной аэродром")
    _make_runway(Vector3(2200, SMALL_RUNWAY_Y, -650), Vector2(72, 760), "Горный аэродром")

func _make_runway(center: Vector3, size: Vector2, label_text: String) -> void:
    var runway_body := StaticBody3D.new()
    runway_body.name = "RunwayCollision"
    var runway_material := PhysicsMaterial.new()
    runway_material.friction = 0.75
    runway_material.rough = true
    runway_body.physics_material_override = runway_material
    runway_body.position = center
    var shape := CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(size.x, 1.2, size.y)
    shape.shape = box
    runway_body.add_child(shape)
    add_child(runway_body)

    var surface := MeshInstance3D.new()
    var mesh := BoxMesh.new()
    mesh.size = Vector3(size.x, 0.7, size.y)
    surface.mesh = mesh
    surface.position = center
    var mat := StandardMaterial3D.new()
    mat.albedo_color = Color(0.13, 0.15, 0.17)
    mat.roughness = 0.96
    surface.material_override = mat
    add_child(surface)

    for i in range(8):
        var dash := MeshInstance3D.new()
        var dash_mesh := BoxMesh.new()
        dash_mesh.size = Vector3(2.0, 0.1, 14.0)
        dash.mesh = dash_mesh
        dash.position = center + Vector3(0, 0.47, -size.y * 0.38 + float(i) * size.y * 0.105)
        dash.material_override = StandardMaterial3D.new()
        dash.material_override.albedo_color = Color(1, 1, 1)
        add_child(dash)

    var label := Label3D.new()
    label.text = label_text
    label.position = center + Vector3(0, 8, -size.y * 0.58)
    label.font_size = 44
    label.modulate = Color(1.0, 0.96, 0.78)
    add_child(label)

func _build_trees() -> void:
    var tree_mesh := CylinderMesh.new()
    tree_mesh.bottom_radius = 3.8
    tree_mesh.top_radius = 0.0
    tree_mesh.height = 11.0
    tree_mesh.radial_segments = 5
    var tree_mat := StandardMaterial3D.new()
    tree_mat.albedo_color = Color(0.12, 0.30, 0.14)
    tree_mesh.material = tree_mat
    var mm := MultiMesh.new()
    mm.transform_format = MultiMesh.TRANSFORM_3D
    mm.mesh = tree_mesh
    var transforms: Array[Transform3D] = []
    var rng := RandomNumberGenerator.new()
    rng.seed = 73421
    for i in range(900):
        var x := rng.randf_range(-8200, 8200)
        var z := rng.randf_range(-8200, 8200)
        if (absf(x) < 170 and absf(z) < 1050) or (absf(x - 2200) < 150 and absf(z + 650) < 480):
            continue
        var y := _height(x, z)
        if y < 25.0:
            continue
        var s := rng.randf_range(0.75, 1.45)
        transforms.append(Transform3D(Basis().scaled(Vector3(s, s, s)), Vector3(x, y + 5.0 * s, z)))
    mm.instance_count = transforms.size()
    for i in range(transforms.size()):
        mm.set_instance_transform(i, transforms[i])
    var forest := MultiMeshInstance3D.new()
    forest.multimesh = mm
    add_child(forest)

func _build_airfield_buildings() -> void:
    _building(Vector3(150, MAIN_RUNWAY_Y + 12, -120), Vector3(36, 24, 28), Color(0.70, 0.72, 0.68))
    _building(Vector3(2320, SMALL_RUNWAY_Y + 8, -900), Vector3(24, 16, 20), Color(0.62, 0.65, 0.59))

func _building(pos: Vector3, size: Vector3, color: Color) -> void:
    var node := MeshInstance3D.new()
    var mesh := BoxMesh.new()
    mesh.size = size
    node.mesh = mesh
    node.position = pos
    var mat := StandardMaterial3D.new()
    mat.albedo_color = color
    node.material_override = mat
    add_child(node)

func _build_sky() -> void:
    var environment := WorldEnvironment.new()
    var env := Environment.new()
    env.background_mode = Environment.BG_SKY
    var sky := Sky.new()
    var sky_mat := ProceduralSkyMaterial.new()
    sky_mat.sky_top_color = Color(0.12, 0.35, 0.67)
    sky_mat.sky_horizon_color = Color(0.62, 0.78, 0.9)
    sky_mat.ground_bottom_color = Color(0.10, 0.17, 0.16)
    sky_mat.ground_horizon_color = Color(0.55, 0.62, 0.60)
    sky.sky_material = sky_mat
    env.sky = sky
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color = Color(0.62, 0.70, 0.78)
    env.ambient_light_energy = 0.7
    environment.environment = env
    add_child(environment)

    var sun := DirectionalLight3D.new()
    sun.rotation_degrees = Vector3(-48, -35, 0)
    sun.light_energy = 1.15
    sun.shadow_enabled = false
    add_child(sun)
