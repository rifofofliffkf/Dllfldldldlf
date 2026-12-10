extends Node3D
class_name WorldBuilder

const EarthModelScript = preload("res://scripts/earth_model.gd")
const ORIGIN_LATITUDE_DEG: float = 32.0
const ORIGIN_LONGITUDE_DEG: float = -40.0
const GRID := 181
const HALF_SIZE := 8500.0
const MAIN_RUNWAY_Y := 35.0
const SMALL_RUNWAY_Y := 47.0

var sky_environment: Environment
var sky_material: ProceduralSkyMaterial
var sun_light: DirectionalLight3D
var moon_light: DirectionalLight3D
var terrain_noise := FastNoiseLite.new()

func _init() -> void:
    terrain_noise.seed = 3204026
    terrain_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
    terrain_noise.frequency = 0.00062
    terrain_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
    terrain_noise.fractal_octaves = 4
    terrain_noise.fractal_gain = 0.52
    terrain_noise.fractal_lacunarity = 2.0

func get_origin_latitude_deg() -> float:
    return ORIGIN_LATITUDE_DEG

func get_origin_longitude_deg() -> float:
    return ORIGIN_LONGITUDE_DEG

func local_to_geodetic(local_position: Vector3) -> Dictionary:
    return EarthModelScript.local_enu_to_geodetic(
        ORIGIN_LATITUDE_DEG,
        ORIGIN_LONGITUDE_DEG,
        local_position.x,
        -local_position.z,
        local_position.y
    )

## Deterministic procedural terrain height referenced to the WGS84 ellipsoid.
## The fixed analytic island fields below are the terrain seed/model for this world.
func h_terr(latitude_deg: float, longitude_deg: float) -> float:
    var local_position: Vector3 = EarthModelScript.geodetic_to_local_enu(
        ORIGIN_LATITUDE_DEG,
        ORIGIN_LONGITUDE_DEG,
        latitude_deg,
        longitude_deg,
        0.0
    )
    return _height(local_position.x, local_position.z)

func get_terrain_height_local(east_m: float, south_m: float) -> float:
    return _height(east_m, south_m)

func _terrain_surface_normal(east_m: float, south_m: float) -> Vector3:
    const SAMPLE_STEP_M: float = 5.0
    var d_height_d_east: float = (
        _height(east_m + SAMPLE_STEP_M, south_m) - _height(east_m - SAMPLE_STEP_M, south_m)
    ) / (2.0 * SAMPLE_STEP_M)
    var d_height_d_south: float = (
        _height(east_m, south_m + SAMPLE_STEP_M) - _height(east_m, south_m - SAMPLE_STEP_M)
    ) / (2.0 * SAMPLE_STEP_M)
    # Scene axes are east, up, south; the upward normal is (-dH/dE, 1, -dH/dS).
    return Vector3(-d_height_d_east, 1.0, -d_height_d_south).normalized()

func surface_properties(latitude_deg: float, longitude_deg: float) -> Dictionary:
    var local_position: Vector3 = EarthModelScript.geodetic_to_local_enu(
        ORIGIN_LATITUDE_DEG, ORIGIN_LONGITUDE_DEG, latitude_deg, longitude_deg, 0.0
    )
    var east: float = local_position.x
    var south: float = local_position.z
    if absf(east) <= 47.0 and absf(south) <= 900.0:
        return {
            "surface_type": "concrete",
            "height_m": MAIN_RUNWAY_Y + 0.35,
            "friction": 0.82,
            "rolling_resistance": 0.018,
            "surface_normal_world": Vector3.UP
        }
    if absf(east - 2200.0) <= 38.0 and absf(south + 650.0) <= 380.0:
        return {
            "surface_type": "concrete",
            "height_m": SMALL_RUNWAY_Y + 0.35,
            "friction": 0.82,
            "rolling_resistance": 0.018,
            "surface_normal_world": Vector3.UP
        }
    var terrain_height: float = _height(east, south)
    var normal: Vector3 = _terrain_surface_normal(east, south)
    if terrain_height < 0.0:
        return {
            "surface_type": "water",
            "height_m": 0.0,
            "friction": 0.03,
            "rolling_resistance": 0.12,
            "surface_normal_world": Vector3.UP
        }
    if terrain_height < 14.0:
        return {
            "surface_type": "sand",
            "height_m": terrain_height,
            "friction": 0.32,
            "rolling_resistance": 0.16,
            "surface_normal_world": normal
        }
    return {
        "surface_type": "grass",
        "height_m": terrain_height,
        "friction": 0.46,
        "rolling_resistance": 0.075,
        "surface_normal_world": normal
    }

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
    ocean.position.y = 0.0
    var mat := StandardMaterial3D.new()
    mat.albedo_color = Color(0.055, 0.30, 0.48)
    mat.roughness = 0.22
    mat.metallic = 0.10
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
    height += terrain_noise.get_noise_2d(x, z) * 14.0 * main_coast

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
            island_height += terrain_noise.get_noise_2d(x + island.x * 0.31, z + island.y * 0.31) * 8.0 * coast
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
            _add_land_triangle(st, p00, p01, p10)
            _add_land_triangle(st, p10, p01, p11)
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

## Clip terrain at mean sea level so the seabed cannot intersect the ocean plane.
func _add_land_triangle(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
    var polygon: Array[Vector3] = [a, b, c]
    var clipped: Array[Vector3] = []
    for index in range(3):
        var current: Vector3 = polygon[index]
        var previous: Vector3 = polygon[(index + 2) % 3]
        var current_above: bool = current.y >= 0.0
        var previous_above: bool = previous.y >= 0.0
        if current_above:
            if not previous_above:
                clipped.append(_sea_intersection(previous, current))
            if current.y < 0.04:
                current.y = 0.04
            clipped.append(current)
        elif previous_above:
            clipped.append(_sea_intersection(previous, current))
    if clipped.size() < 3:
        return
    for index in range(1, clipped.size() - 1):
        _add_vertex(st, clipped[0])
        _add_vertex(st, clipped[index])
        _add_vertex(st, clipped[index + 1])

func _sea_intersection(a: Vector3, b: Vector3) -> Vector3:
    var denominator: float = b.y - a.y
    var weight: float = 0.0
    if absf(denominator) > 0.000001:
        weight = clampf(-a.y / denominator, 0.0, 1.0)
    var point: Vector3 = a.lerp(b, weight)
    point.y = 0.04
    return point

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
    var environment_node := WorldEnvironment.new()
    sky_environment = Environment.new()
    sky_environment.background_mode = Environment.BG_SKY
    var sky := Sky.new()
    sky_material = ProceduralSkyMaterial.new()
    sky_material.sky_top_color = Color(0.12, 0.35, 0.67)
    sky_material.sky_horizon_color = Color(0.62, 0.78, 0.9)
    sky_material.ground_bottom_color = Color(0.10, 0.17, 0.16)
    sky_material.ground_horizon_color = Color(0.55, 0.62, 0.60)
    sky.sky_material = sky_material
    sky_environment.sky = sky
    sky_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    sky_environment.ambient_light_color = Color(0.62, 0.70, 0.78)
    sky_environment.ambient_light_energy = 0.7
    environment_node.environment = sky_environment
    add_child(environment_node)

    sun_light = DirectionalLight3D.new()
    sun_light.name = "SunLight"
    sun_light.light_energy = 1.15
    sun_light.shadow_enabled = false
    sun_light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_AND_SKY
    add_child(sun_light)

    moon_light = DirectionalLight3D.new()
    moon_light.name = "MoonFill"
    moon_light.rotation_degrees = Vector3(-52.0, 25.0, 0.0)
    moon_light.light_color = Color(0.42, 0.54, 0.82)
    moon_light.light_energy = 0.12
    moon_light.shadow_enabled = false
    # Keep lunar fill lighting on the world, but do not draw a second sky disc.
    moon_light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
    add_child(moon_light)
    update_solar_environment({"elevation_deg": 35.0, "azimuth_deg": 180.0})

func update_solar_environment(solar_state: Dictionary) -> void:
    if sky_environment == null or sky_material == null or sun_light == null:
        return
    var elevation_deg: float = float(solar_state.get("elevation_deg", -90.0))
    var azimuth_rad: float = deg_to_rad(float(solar_state.get("azimuth_deg", 180.0)))
    var elevation_rad: float = deg_to_rad(elevation_deg)
    var horizontal: float = cos(elevation_rad)
    var sun_direction := Vector3(
        horizontal * sin(azimuth_rad),
        sin(elevation_rad),
        -horizontal * cos(azimuth_rad)
    ).normalized()
    var light_up := Vector3.FORWARD if absf(sun_direction.dot(Vector3.DOWN)) > 0.98 else Vector3.UP
    sun_light.look_at(-sun_direction, light_up)

    var daylight: float = smoothstep(-8.0, 8.0, elevation_deg)
    var twilight: float = smoothstep(-18.0, -2.0, elevation_deg)
    sun_light.light_energy = lerpf(0.025, 1.35, daylight)
    sun_light.light_color = Color(0.38, 0.48, 0.72).lerp(
        Color(1.0, 0.97, 0.88),
        smoothstep(-3.0, 25.0, elevation_deg)
    )
    if moon_light != null:
        moon_light.light_energy = 0.12 * (1.0 - daylight)

    sky_material.sky_top_color = Color(0.015, 0.028, 0.075).lerp(Color(0.12, 0.35, 0.67), twilight)
    sky_material.sky_horizon_color = Color(0.035, 0.075, 0.15).lerp(Color(0.62, 0.78, 0.9), twilight)
    sky_material.ground_bottom_color = Color(0.006, 0.012, 0.025).lerp(Color(0.10, 0.17, 0.16), twilight)
    sky_material.ground_horizon_color = Color(0.015, 0.035, 0.07).lerp(Color(0.55, 0.62, 0.60), twilight)
    sky_environment.ambient_light_energy = lerpf(0.16, 0.7, daylight)
    sky_environment.ambient_light_color = Color(0.23, 0.31, 0.52).lerp(Color(0.62, 0.70, 0.78), twilight)
