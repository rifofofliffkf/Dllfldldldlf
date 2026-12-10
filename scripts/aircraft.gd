extends RigidBody3D
class_name Aircraft

const FlightDynamicsScript = preload("res://scripts/flight_dynamics.gd")
const AtmosphereModelScript = preload("res://scripts/atmosphere_model.gd")
const EarthModelScript = preload("res://scripts/earth_model.gd")
const WeatherModelScript = preload("res://scripts/weather_model.gd")
const PerformanceModelScript = preload("res://scripts/performance_model.gd")
const LandingGearModelScript = preload("res://scripts/landing_gear_model.gd")

var spec: PlaneSpec
var world_model: Node3D
var weather_model: RefCounted
var magnetic_model: RefCounted
var magnetic_field_ned := Vector3(22000.0, 0.0, 40000.0)
var magnetic_declination_deg: float = 0.0
var magnetic_heading_deg: float = 0.0
var true_heading_deg: float = 0.0
var _magnetic_update_timer: float = 100.0
var throttle: float = 0.0
var pitch_input: float = 0.0
var roll_input: float = 0.0
var yaw_input: float = 0.0
var gear_deployed: bool = true
var flaps: int = 0
var airbrake: bool = false
var wheel_brake: bool = false
var stalled: bool = false
var last_aoa_deg: float = 0.0
var load_factor: float = 1.0
var indicated_airspeed_ms: float = 0.0
var current_stall_speed_ms: float = 0.0
var true_airspeed_ms: float = 0.0
var mach_number: float = 0.0
var density_altitude_m: float = 0.0
var fuel_remaining_kg: float = 0.0
var current_wind_ned := Vector3.ZERO
var gear_normal_force_n: float = 0.0
var gear_surface_type: String = "none"
var _gear_compressions := [0.0, 0.0, 0.0]

var _separated_flow: float = 1.0
var _alpha_previous: float = 0.0
var _engine_thrust_n: float = 0.0
var propeller_rpm_actual: float = 0.0
var radar_altitude_m: float = 0.0
var pressure_altitude_m: float = 0.0
var terrain_warning: bool = false
var terrain_warning_seconds: float = -1.0
var _elevator_actual: float = 0.0
var _aileron_actual: float = 0.0
var _rudder_actual: float = 0.0
var _flap_actual: float = 0.0
var _fuel_mass_burned: float = 0.0

func setup(plane_spec: PlaneSpec) -> void:
    spec = plane_spec
    mass = spec.mass_kg
    fuel_remaining_kg = maxf(spec.fuel_capacity_kg, 0.0)
    gravity_scale = 0.0
    linear_damp = 0.015
    angular_damp = 0.015
    can_sleep = false
    continuous_cd = true
    contact_monitor = true
    max_contacts_reported = 8
    inertia = Vector3(
        maxf(spec.inertia_iy_kgm2, 1.0),
        maxf(spec.inertia_iz_kgm2, 1.0),
        maxf(spec.inertia_ix_kgm2, 1.0)
    )
    var ground_material := PhysicsMaterial.new()
    ground_material.friction = 0.65
    ground_material.bounce = 0.0
    ground_material.rough = true
    physics_material_override = ground_material
    _build_visual()
    var collision := CollisionShape3D.new()
    var shape := BoxShape3D.new()
    shape.size = Vector3(0.9, 0.72, 6.5)
    collision.shape = shape
    collision.position = Vector3(0.0, 0.0, 0.0)
    add_child(collision)

func configure_environment(world: Node3D, weather: RefCounted, magnetic: RefCounted = null) -> void:
    world_model = world
    weather_model = weather
    magnetic_model = magnetic
    _magnetic_update_timer = 100.0

func _physics_process(delta: float) -> void:
    if spec == null:
        return
    var dt: float = clampf(delta, 0.001, 0.05)
    if weather_model == null:
        weather_model = WeatherModelScript.new()

    var latitude_deg: float = 32.0
    var longitude_deg: float = -40.0
    var height_m: float = global_position.y
    var height_agl_m: float = maxf(height_m, 0.0)
    if world_model != null and world_model.has_method("local_to_geodetic"):
        var geo: Dictionary = world_model.call("local_to_geodetic", global_position)
        latitude_deg = float(geo.get("latitude_deg", latitude_deg))
        longitude_deg = float(geo.get("longitude_deg", longitude_deg))
        height_m = float(geo.get("height_m", height_m))
        if world_model.has_method("surface_properties"):
            var surface_at_aircraft: Dictionary = world_model.call("surface_properties", latitude_deg, longitude_deg)
            height_agl_m = maxf(0.0, height_m - float(surface_at_aircraft.get("height_m", height_m)))
        elif world_model.has_method("h_terr"):
            height_agl_m = maxf(0.0, height_m - float(world_model.call("h_terr", latitude_deg, longitude_deg)))

    var weather := weather_model as WeatherModel
    if weather != null:
        current_wind_ned = weather.update(dt, height_agl_m, linear_velocity.length(), latitude_deg, spec.wing_span_m)
    else:
        current_wind_ned = Vector3.ZERO

    # NED (north, east, down) -> game ENU-like axes (east, up, south).
    var wind_world := Vector3(current_wind_ned.y, -current_wind_ned.z, -current_wind_ned.x)
    var air_velocity_world: Vector3 = linear_velocity - wind_world
    var body_velocity_scene: Vector3 = global_basis.inverse() * air_velocity_world
    var velocity_body := Vector3(-body_velocity_scene.z, body_velocity_scene.x, -body_velocity_scene.y)
    true_airspeed_ms = velocity_body.length()

    _magnetic_update_timer += dt
    if magnetic_model != null and _magnetic_update_timer >= 5.0:
        _magnetic_update_timer = 0.0
        var utc: Dictionary = Time.get_datetime_dict_from_system(true)
        var year: int = int(utc.get("year", 2026))
        var year_start: float = Time.get_unix_time_from_datetime_dict({"year": year, "month": 1, "day": 1, "hour": 0, "minute": 0, "second": 0})
        var next_year: float = Time.get_unix_time_from_datetime_dict({"year": year + 1, "month": 1, "day": 1, "hour": 0, "minute": 0, "second": 0})
        var now_utc: float = Time.get_unix_time_from_system()
        var decimal_year: float = float(year) + (now_utc - year_start) / maxf(next_year - year_start, 1.0)
        var magnetic_state: Dictionary = magnetic_model.call("calculate", latitude_deg, longitude_deg, height_m, decimal_year)
        if bool(magnetic_state.get("valid", false)):
            magnetic_field_ned = Vector3(
                float(magnetic_state["north_nt"]),
                float(magnetic_state["east_nt"]),
                float(magnetic_state["down_nt"])
            )
            magnetic_declination_deg = float(magnetic_state["declination_deg"])

    var weather_settings: Dictionary = weather.get_atmosphere_settings() if weather != null else {}
    var qnh: float = float(weather_settings.get("qnh_pa", 101325.0))
    var disa: float = float(weather_settings.get("disa_k", 0.0))
    var humidity: float = float(weather_settings.get("relative_humidity", 0.0))
    var atmosphere: Dictionary = AtmosphereModelScript.calculate(
        height_m, qnh, disa, humidity, true_airspeed_ms, spec.mean_chord_m
    )
    var density: float = float(atmosphere["density_kg_m3"])
    var speed_of_sound: float = float(atmosphere["speed_of_sound_ms"])
    indicated_airspeed_ms = float(atmosphere["calibrated_airspeed_ms"])
    mach_number = float(atmosphere["mach"])
    density_altitude_m = float(atmosphere["density_altitude_m"])
    current_stall_speed_ms = PerformanceModelScript.stall_speed_ms(
        mass, density, spec.wing_area_m2, spec.cl_max, maxf(absf(load_factor), 1.0)
    )
    pressure_altitude_m = float(atmosphere["pressure_altitude_m"])

    var angular_scene: Vector3 = global_basis.inverse() * angular_velocity
    var rates_body := Vector3(-angular_scene.z, angular_scene.x, -angular_scene.y)
    # Convert rates relative to the rotating Earth into the inertial body rates.
    var lat_rad: float = deg_to_rad(latitude_deg)
    var earth_rate_world := Vector3(0.0, EarthModelScript.OMEGA_E * sin(lat_rad), -EarthModelScript.OMEGA_E * cos(lat_rad))
    var earth_rate_scene: Vector3 = global_basis.inverse() * earth_rate_world
    rates_body -= Vector3(-earth_rate_scene.z, earth_rate_scene.x, -earth_rate_scene.y)

    # Smooth actuator travel; command limits and rates are physical, not instant.
    _elevator_actual = move_toward(_elevator_actual, -pitch_input * deg_to_rad(23.0), deg_to_rad(60.0) * dt)
    _aileron_actual = move_toward(_aileron_actual, roll_input * deg_to_rad(20.0), deg_to_rad(90.0) * dt)
    _rudder_actual = move_toward(_rudder_actual, yaw_input * deg_to_rad(16.0), deg_to_rad(60.0) * dt)
    _flap_actual = move_toward(_flap_actual, float(flaps) / 2.0, dt / 2.0)

    var controls := {
        "engine_enabled": fuel_remaining_kg > 0.0 or spec.engine_type == "glider",
        "elevator": _elevator_actual,
        "aileron": _aileron_actual,
        "rudder": _rudder_actual,
        "flaps": _flap_actual,
        "gear_down": gear_deployed,
        "airbrake": airbrake,
        "throttle": throttle
    }
    var aero: Dictionary = FlightDynamicsScript.calculate(
        spec, velocity_body, rates_body, density, speed_of_sound, controls,
        _separated_flow, _alpha_previous, _engine_thrust_n, dt, height_agl_m, mass, propeller_rpm_actual
    )
    _separated_flow = float(aero["separated_flow"])
    _alpha_previous = float(aero["alpha_rad"])
    _engine_thrust_n = float(aero["engine_thrust_n"])
    propeller_rpm_actual = float(aero["propeller_rpm"])
    radar_altitude_m = height_agl_m
    last_aoa_deg = rad_to_deg(_alpha_previous)
    stalled = bool(aero["stall"])
    load_factor = float(aero["lift_n"]) / maxf(mass * 9.80665, 1.0)

    var forward := -global_basis.z.normalized()
    var right := global_basis.x.normalized()
    var aircraft_up := global_basis.y.normalized()
    true_heading_deg = fposmod(rad_to_deg(atan2(forward.x, -forward.z)), 360.0)
    var field_world := Vector3(magnetic_field_ned.y, -magnetic_field_ned.z, -magnetic_field_ned.x)
    var field_scene := global_basis.inverse() * field_world
    var field_body := Vector3(-field_scene.z, field_scene.x, -field_scene.y)
    if field_body.x * field_body.x + field_body.y * field_body.y > 1.0:
        magnetic_heading_deg = fposmod(-rad_to_deg(atan2(field_body.y, field_body.x)), 360.0)
    else:
        magnetic_heading_deg = fposmod(true_heading_deg - magnetic_declination_deg, 360.0)
    var force_body: Vector3 = aero["force_body"]
    var force_world: Vector3 = forward * force_body.x + right * force_body.y - aircraft_up * force_body.z
    apply_central_force(force_world)

    var moment_body: Vector3 = aero["moment_body"]
    var torque_world: Vector3 = forward * moment_body.x + right * moment_body.y - aircraft_up * moment_body.z
    var prop_torque: float = float(aero["propeller_torque_nm"])
    if prop_torque > 0.0:
        torque_world += forward * -prop_torque
    apply_torque(torque_world)

    # WGS84 normal gravity plus local transport/Coriolis terms in NED.
    var gravity: float = EarthModelScript.normal_gravity(latitude_deg, height_m)
    apply_central_force(Vector3.DOWN * mass * gravity)
    var n_radius: float = EarthModelScript.prime_vertical_radius(lat_rad)
    var m_radius: float = EarthModelScript.meridian_radius(lat_rad)
    var velocity_ned := Vector3(-linear_velocity.z, linear_velocity.x, -linear_velocity.y)
    var omega_ie_n := Vector3(EarthModelScript.OMEGA_E * cos(lat_rad), 0.0, -EarthModelScript.OMEGA_E * sin(lat_rad))
    var velocity_east: float = velocity_ned.y
    var velocity_north: float = velocity_ned.x
    var omega_en_n := Vector3(
        velocity_east / maxf(n_radius + height_m, 1.0),
        -velocity_north / maxf(m_radius + height_m, 1.0),
        -velocity_east * tan(lat_rad) / maxf(n_radius + height_m, 1.0)
    )
    var coriolis_ned: Vector3 = -(2.0 * omega_ie_n + omega_en_n).cross(velocity_ned)
    var coriolis_world := Vector3(coriolis_ned.y, -coriolis_ned.z, -coriolis_ned.x)
    apply_central_force(coriolis_world * mass)
    _apply_landing_gear(dt)
    _update_terrain_warning(height_agl_m)

    # Fuel burn follows engine type and power/thrust, and changes total aircraft mass.
    var fuel_flow: float = maxf(float(aero["fuel_flow_kg_s"]), 0.0)
    var burned: float = minf(fuel_remaining_kg, fuel_flow * dt)
    fuel_remaining_kg -= burned
    _fuel_mass_burned += burned
    if spec.fuel_capacity_kg > 0.0:
        var empty_mass: float = clampf(spec.empty_mass_kg, spec.mass_kg * 0.55, spec.mass_kg)
        mass = maxf(empty_mass, spec.mass_kg - _fuel_mass_burned)
    if fuel_remaining_kg <= 0.0 and spec.engine_type != "glider":
        _engine_thrust_n = 0.0

    # A progressive brake force is used in addition to contact friction on the runway.
    if gear_deployed and wheel_brake and height_agl_m < 3.0 and linear_velocity.length() > 0.1:
        var horizontal_velocity := Vector3(linear_velocity.x, 0.0, linear_velocity.z)
        if horizontal_velocity.length_squared() > 0.001:
            apply_central_force(-horizontal_velocity.normalized() * minf(mass * 5.0, horizontal_velocity.length() * mass * 1.5))

func _apply_landing_gear(dt: float) -> void:
    gear_normal_force_n = 0.0
    gear_surface_type = "none"
    if not gear_deployed or world_model == null:
        _gear_compressions = [0.0, 0.0, 0.0]
        return
    if not world_model.has_method("local_to_geodetic") or not world_model.has_method("surface_properties"):
        return

    var wheel_points: Array[Vector3] = [
        Vector3(-2.2, -0.95, 0.3),
        Vector3(2.2, -0.95, 0.3),
        Vector3(0.0, -1.02, -2.75)
    ]
    var forward_world: Vector3 = -global_basis.z.normalized()
    var right_world: Vector3 = global_basis.x.normalized()
    for index in range(wheel_points.size()):
        var wheel_local: Vector3 = wheel_points[index]
        var wheel_world: Vector3 = global_transform * wheel_local
        var geo: Dictionary = world_model.call("local_to_geodetic", wheel_world)
        var surface: Dictionary = world_model.call(
            "surface_properties",
            float(geo.get("latitude_deg", 32.0)),
            float(geo.get("longitude_deg", -40.0))
        )
        var terrain_height: float = float(surface.get("height_m", wheel_world.y))
        var surface_type: String = str(surface.get("surface_type", "grass"))
        var friction: float = float(surface.get("friction", 0.46))
        var rolling_resistance: float = float(surface.get("rolling_resistance", 0.075))
        var surface_normal: Vector3 = surface.get("surface_normal_world", Vector3.UP)
        var offset_world: Vector3 = wheel_world - global_position
        var point_velocity: Vector3 = linear_velocity + angular_velocity.cross(offset_world)
        var main_gear: bool = index < 2
        var wheel_radius: float = 0.34 if main_gear else 0.27
        var spring_rate: float = 105000.0 if main_gear else 65000.0
        var damping: float = 9000.0 if main_gear else 5600.0
        var contact: Dictionary = LandingGearModelScript.calculate_contact(
            wheel_world,
            terrain_height,
            point_velocity,
            forward_world,
            right_world,
            wheel_radius,
            float(_gear_compressions[index]),
            spring_rate,
            damping,
            friction,
            rolling_resistance,
            wheel_brake,
            dt,
            surface_normal
        )
        _gear_compressions[index] = float(contact["compression_m"])
        if bool(contact["contact"]):
            var contact_force: Vector3 = contact["force_world"]
            apply_force(contact_force, offset_world)
            gear_normal_force_n += float(contact["normal_force_n"])
            gear_surface_type = surface_type

func _update_terrain_warning(current_agl_m: float) -> void:
    terrain_warning = false
    terrain_warning_seconds = -1.0
    if world_model == null or not world_model.has_method("local_to_geodetic") or not world_model.has_method("surface_properties"):
        return
    var speed: float = linear_velocity.length()
    if speed < 28.0 or current_agl_m < 40.0:
        return
    var warning_clearance: float = clampf(speed * 0.8, 35.0, 180.0)
    for look_ahead_seconds in [2.0, 4.0, 6.0]:
        var predicted_position: Vector3 = global_position + linear_velocity * look_ahead_seconds
        var predicted_geo: Dictionary = world_model.call("local_to_geodetic", predicted_position)
        var surface: Dictionary = world_model.call(
            "surface_properties",
            float(predicted_geo.get("latitude_deg", 32.0)),
            float(predicted_geo.get("longitude_deg", -40.0))
        )
        var predicted_clearance: float = predicted_position.y - float(surface.get("height_m", 0.0))
        if predicted_clearance < warning_clearance:
            terrain_warning = true
            terrain_warning_seconds = look_ahead_seconds
            return

func _build_visual() -> void:
    var body_mat := StandardMaterial3D.new()
    body_mat.albedo_color = Color(0.86, 0.89, 0.92)
    body_mat.metallic = 0.18
    var accent_mat := StandardMaterial3D.new()
    accent_mat.albedo_color = Color(0.95, 0.32, 0.12)

    var fuselage := MeshInstance3D.new()
    var fuselage_mesh := BoxMesh.new()
    fuselage_mesh.size = Vector3(1.25, 1.15, 7.2)
    fuselage.mesh = fuselage_mesh
    fuselage.material_override = body_mat
    add_child(fuselage)

    var nose := MeshInstance3D.new()
    var nose_mesh := CylinderMesh.new()
    nose_mesh.top_radius = 0.08
    nose_mesh.bottom_radius = 0.58
    nose_mesh.height = 1.3
    nose_mesh.radial_segments = 8
    nose.mesh = nose_mesh
    nose.position = Vector3(0, 0, -4.0)
    nose.rotation.x = PI / 2.0
    nose.material_override = accent_mat
    add_child(nose)

    var wing := MeshInstance3D.new()
    var wing_mesh := BoxMesh.new()
    wing_mesh.size = Vector3(12.5, 0.22, 1.65)
    wing.mesh = wing_mesh
    wing.position = Vector3(0, 0.05, -0.5)
    wing.material_override = accent_mat
    add_child(wing)

    var tail_wing := MeshInstance3D.new()
    var tail_mesh := BoxMesh.new()
    tail_mesh.size = Vector3(4.0, 0.18, 0.85)
    tail_wing.mesh = tail_mesh
    tail_wing.position = Vector3(0, 0.4, 2.85)
    tail_wing.material_override = body_mat
    add_child(tail_wing)

    var fin := MeshInstance3D.new()
    var fin_mesh := BoxMesh.new()
    fin_mesh.size = Vector3(0.18, 1.5, 1.3)
    fin.mesh = fin_mesh
    fin.position = Vector3(0, 0.95, 2.8)
    fin.material_override = accent_mat
    add_child(fin)

    if gear_deployed:
        for x in [-2.2, 2.2]:
            var wheel := MeshInstance3D.new()
            var wheel_mesh := CylinderMesh.new()
            wheel_mesh.top_radius = 0.33
            wheel_mesh.bottom_radius = 0.33
            wheel_mesh.height = 0.18
            wheel.mesh = wheel_mesh
            wheel.position = Vector3(x, -0.95, 0.3)
            wheel.rotation.z = PI / 2.0
            var wheel_mat := StandardMaterial3D.new()
            wheel_mat.albedo_color = Color(0.06, 0.06, 0.07)
            wheel.material_override = wheel_mat
            add_child(wheel)

        var nose_wheel := MeshInstance3D.new()
        var nose_gear_mesh := CylinderMesh.new()
        nose_gear_mesh.top_radius = 0.26
        nose_gear_mesh.bottom_radius = 0.26
        nose_gear_mesh.height = 0.16
        nose_wheel.mesh = nose_gear_mesh
        nose_wheel.position = Vector3(0.0, -1.02, -2.75)
        nose_wheel.rotation.z = PI / 2.0
        nose_wheel.material_override = accent_mat
        add_child(nose_wheel)
