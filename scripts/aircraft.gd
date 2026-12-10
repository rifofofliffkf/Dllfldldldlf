extends RigidBody3D
class_name Aircraft

const FlightDynamicsScript = preload("res://scripts/flight_dynamics.gd")
const AtmosphereModelScript = preload("res://scripts/atmosphere_model.gd")
const EarthModelScript = preload("res://scripts/earth_model.gd")
const WeatherModelScript = preload("res://scripts/weather_model.gd")
const PerformanceModelScript = preload("res://scripts/performance_model.gd")
const LandingGearModelScript = preload("res://scripts/landing_gear_model.gd")
const AircraftVisualScript = preload("res://scripts/aircraft_visual.gd")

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
var _terrain_probe_points: Array[Vector3] = []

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
    _add_wing_collision_shapes()
    var collision := CollisionShape3D.new()
    var shape := BoxShape3D.new()
    shape.size = Vector3(0.9, 0.72, 6.5)
    collision.shape = shape
    collision.position = Vector3(0.0, 0.0, 0.0)
    add_child(collision)

func _add_wing_collision_shapes() -> void:
    if spec == null:
        return
    var aircraft_name: String = spec.display_name.to_lower()
    var glider: bool = aircraft_name.contains("планёр")
    var bush: bool = aircraft_name.contains("буш") or aircraft_name.contains("stol")
    var turboprop: bool = aircraft_name.contains("турбовинтовой")
    var jet: bool = aircraft_name.contains("реактивный") and not aircraft_name.contains("бизнес")
    var business: bool = aircraft_name.contains("бизнес")
    var regional: bool = aircraft_name.contains("региональный")
    var sport: bool = aircraft_name.contains("спортивный")

    var semi_span: float = clampf(spec.wing_span_m, 7.0, 28.0) * 0.5
    var scale: float = clampf(pow(maxf(spec.mass_kg, 200.0) / 1000.0, 0.20), 0.84, 1.55)
    var length: float = clampf((6.0 + spec.mean_chord_m * 2.8) * scale, 7.0, 18.0)
    var root_chord: float = clampf(spec.mean_chord_m * 1.30, 0.95, 3.2)
    var tip_chord: float = root_chord * 0.70
    var thickness: float = 0.16
    var wing_y: float = 0.50 if (not glider and not jet and not sport and not business and not regional) else (0.16 if glider else -0.08)
    var sweep_deg: float = 3.0
    if sport:
        sweep_deg = 7.0
    elif jet:
        sweep_deg = 25.0
    elif business:
        sweep_deg = 29.0
    elif regional:
        sweep_deg = 19.0
    elif glider:
        sweep_deg = 1.0
    if glider:
        tip_chord = root_chord * 0.43
        thickness = 0.10
    elif bush:
        tip_chord = root_chord * 0.78
        thickness = 0.21
    elif turboprop:
        tip_chord = root_chord * 0.64
        thickness = 0.20
    elif regional:
        tip_chord = root_chord * 0.52
        thickness = 0.13
    elif jet or business:
        tip_chord = root_chord * 0.48
        thickness = 0.12

    var sweep_offset: float = tan(deg_to_rad(sweep_deg)) * semi_span
    var leading_edge_z: float = -0.42
    var trailing_edge_z: float = maxf(
        leading_edge_z + root_chord,
        leading_edge_z + sweep_offset + tip_chord
    )
    var collision_depth: float = maxf(trailing_edge_z - leading_edge_z + 0.18, 0.5)
    var collision_center_z: float = (leading_edge_z + trailing_edge_z) * 0.5
    var collision_thickness: float = maxf(thickness * 1.8, 0.16)
    var collision_y: float = wing_y + 0.05

    # Probe the underside of the fuselage, both wing panels and tail.
    # These points supplement the engine's collision solver when a thin
    # terrain triangle is crossed at high speed or during a steep attitude.
    _terrain_probe_points.clear()
    for body_x in [-0.34, 0.0, 0.34]:
        for body_z in [-2.95, 0.0, 2.95]:
            _terrain_probe_points.append(Vector3(float(body_x), -0.37, float(body_z)))
    for tail_x in [-1.5, 0.0, 1.5]:
        _terrain_probe_points.append(Vector3(float(tail_x), -0.10, length * 0.35))

    for side in [-1.0, 1.0]:
        for span_fraction_value in [0.28, 0.62, 0.94]:
            var span_fraction: float = float(span_fraction_value)
            var local_chord: float = lerpf(root_chord, tip_chord, span_fraction)
            var local_lower_y: float = wing_y + 0.10 * span_fraction - thickness * (1.0 - 0.18 * span_fraction) - 0.035
            var local_leading_z: float = -0.42 + sweep_offset * span_fraction
            for chord_fraction_value in [0.18, 0.82]:
                var chord_fraction: float = float(chord_fraction_value)
                var local_z: float = local_leading_z + local_chord * chord_fraction
                _terrain_probe_points.append(Vector3(side * semi_span * span_fraction, local_lower_y, local_z))

        var wing_collision := CollisionShape3D.new()
        wing_collision.name = "LeftWingCollision" if side < 0.0 else "RightWingCollision"
        var wing_box := BoxShape3D.new()
        wing_box.size = Vector3(semi_span, collision_thickness, collision_depth)
        wing_collision.shape = wing_box
        wing_collision.position = Vector3(side * semi_span * 0.5, collision_y, collision_center_z)
        add_child(wing_collision)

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

    var ground_support_ratio: float = clampf(
        gear_normal_force_n / maxf(mass * 9.80665, 1.0), 0.0, 1.0
    )
    var ground_contact_blend: float = ground_support_ratio * (1.0 - smoothstep(0.8, 2.8, height_agl_m))
    var moment_body: Vector3 = aero["moment_body"]
    # On the runway, tire contact supplies most of the yaw restraint; avoid
    # allowing low-speed propeller asymmetry to swing the aircraft sideways.
    moment_body.z *= 1.0 - 0.65 * ground_contact_blend
    var torque_world: Vector3 = forward * moment_body.x + right * moment_body.y - aircraft_up * moment_body.z
    var prop_torque: float = float(aero["propeller_torque_nm"])
    if prop_torque > 0.0:
        # The landing gear reacts most propeller roll torque while the wheels
        # are loaded. Fade this assistance smoothly as the aircraft lifts off.
        var prop_torque_scale: float = 1.0 - 0.85 * ground_contact_blend
        torque_world += forward * -prop_torque * prop_torque_scale
    if ground_contact_blend > 0.0:
        var roll_rate: float = angular_velocity.dot(forward)
        var yaw_rate: float = angular_velocity.dot(aircraft_up)
        torque_world -= forward * roll_rate * maxf(spec.inertia_ix_kgm2, 100.0) * 0.8 * ground_contact_blend
        torque_world -= aircraft_up * yaw_rate * maxf(spec.inertia_iz_kgm2, 100.0) * 0.45 * ground_contact_blend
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
    if height_agl_m < 35.0:
        _guard_terrain_clearance()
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

func _guard_terrain_clearance() -> void:
    if world_model == null or not world_model.has_method("local_to_geodetic") or not world_model.has_method("surface_properties"):
        return
    if _terrain_probe_points.is_empty():
        return

    var deepest_clearance: float = 0.0
    var deepest_normal: Vector3 = Vector3.UP
    for local_probe: Vector3 in _terrain_probe_points:
        var probe_world: Vector3 = global_transform * local_probe
        var geo: Dictionary = world_model.call("local_to_geodetic", probe_world)
        var surface: Dictionary = world_model.call(
            "surface_properties",
            float(geo.get("latitude_deg", 32.0)),
            float(geo.get("longitude_deg", -40.0))
        )
        # The ocean is intentionally not a solid terrain surface. Land,
        # beaches and both runways are protected by this analytic guard.
        if str(surface.get("surface_type", "water")) == "water":
            continue

        var surface_height: float = float(surface.get("height_m", probe_world.y))
        var surface_normal: Vector3 = surface.get("surface_normal_world", Vector3.UP)
        if surface_normal.length_squared() < 0.5:
            surface_normal = Vector3.UP
        else:
            surface_normal = surface_normal.normalized()
        var surface_point := Vector3(probe_world.x, surface_height, probe_world.z)
        var clearance: float = (probe_world - surface_point).dot(surface_normal)
        if clearance < deepest_clearance:
            deepest_clearance = clearance
            deepest_normal = surface_normal

    var correction_distance: float = LandingGearModelScript.terrain_penetration_correction(deepest_clearance)
    if correction_distance <= 0.0:
        return

    # Move the entire rigid body clear of the ground and remove only velocity
    # directed into the surface. Tangential motion remains available for sliding.
    global_position += deepest_normal * correction_distance
    var inward_speed: float = linear_velocity.dot(deepest_normal)
    if inward_speed < 0.0:
        linear_velocity -= deepest_normal * inward_speed
    angular_velocity *= 0.78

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
    if spec == null:
        return
    var model: Node3D = AircraftVisualScript.build(spec, gear_deployed)
    model.name = "AircraftVisual"
    add_child(model)

func _get_livery() -> Dictionary:
    var aircraft_name: String = spec.display_name.to_lower()
    if aircraft_name.contains("учеб"):
        return {"base": Color(0.88, 0.88, 0.80), "accent": Color(0.92, 0.28, 0.07), "stripe": Color(0.05, 0.13, 0.24), "pattern": 0}
    if aircraft_name.contains("спортивный"):
        return {"base": Color(0.94, 0.94, 0.91), "accent": Color(0.82, 0.05, 0.08), "stripe": Color(0.04, 0.10, 0.25), "pattern": 1}
    if aircraft_name.contains("реактивный"):
        return {"base": Color(0.34, 0.40, 0.48), "accent": Color(0.98, 0.42, 0.12), "stripe": Color(0.05, 0.76, 0.88), "pattern": 2}
    if aircraft_name.contains("турбовинтовой"):
        return {"base": Color(0.78, 0.83, 0.84), "accent": Color(0.95, 0.66, 0.12), "stripe": Color(0.10, 0.22, 0.38), "pattern": 3}
    if aircraft_name.contains("буш"):
        return {"base": Color(0.32, 0.43, 0.25), "accent": Color(0.94, 0.78, 0.18), "stripe": Color(0.09, 0.16, 0.10), "pattern": 4}
    if aircraft_name.contains("планёр"):
        return {"base": Color(0.93, 0.95, 0.97), "accent": Color(0.10, 0.34, 0.78), "stripe": Color(0.10, 0.72, 0.88), "pattern": 5}
    if aircraft_name.contains("бизнес"):
        return {"base": Color(0.88, 0.90, 0.93), "accent": Color(0.04, 0.13, 0.28), "stripe": Color(0.76, 0.56, 0.18), "pattern": 6}
    if aircraft_name.contains("региональный"):
        return {"base": Color(0.92, 0.95, 0.93), "accent": Color(0.02, 0.43, 0.43), "stripe": Color(0.06, 0.14, 0.23), "pattern": 7}
    return {"base": Color(0.85, 0.88, 0.92), "accent": Color(0.9, 0.3, 0.12), "stripe": Color(0.08, 0.12, 0.2), "pattern": 0}

func _get_livery_texture_size(pattern: int, wing_surface: bool) -> Vector2i:
    # Intentionally different aspect ratios/resolutions for each aircraft.
    # Wing maps use a matching but independently sized canvas.
    match pattern:
        0: # Trainer: long narrow training bands.
            return Vector2i(256, 96) if not wing_surface else Vector2i(256, 128)
        1: # Aerobatic: tall canvas for large crossed chevrons.
            return Vector2i(128, 256) if not wing_surface else Vector2i(192, 256)
        2: # Light jet: broad high-speed swept markings.
            return Vector2i(320, 128) if not wing_surface else Vector2i(320, 160)
        3: # Turboprop: near-square service panels.
            return Vector2i(192, 192) if not wing_surface else Vector2i(256, 160)
        4: # Bush: tall camouflage pattern.
            return Vector2i(160, 256) if not wing_surface else Vector2i(192, 256)
        5: # Glider: very wide minimal pinstripes.
            return Vector2i(384, 96) if not wing_surface else Vector2i(384, 128)
        6: # Business jet: medium-wide premium pinstripes.
            return Vector2i(256, 160) if not wing_surface else Vector2i(320, 160)
        _: # Regional: wide sweeping airline livery.
            return Vector2i(300, 120) if not wing_surface else Vector2i(300, 180)

func _make_livery_texture(base: Color, accent: Color, stripe: Color, pattern: int, wing_surface: bool = false) -> Texture2D:
    # Every aircraft uses its own texture dimensions and graphic language.
    # The image is generated at runtime, so no external texture files are needed.
    var texture_size: Vector2i = _get_livery_texture_size(pattern, wing_surface)
    var texture_width: int = texture_size.x
    var texture_height: int = texture_size.y
    var image := Image.create(texture_width, texture_height, false, Image.FORMAT_RGBA8)

    for y in range(texture_height):
        for x in range(texture_width):
            var u: float = float(x) / float(maxi(texture_width - 1, 1))
            var v: float = float(y) / float(maxi(texture_height - 1, 1))
            var pixel_color: Color = base

            if wing_surface:
                match pattern:
                    0: # Trainer: orange leading edge and two curved navy training bands.
                        if v < 0.10 or v > 0.93:
                            pixel_color = accent
                        elif absf(v - (0.28 + 0.13 * sin(u * TAU))) < 0.045:
                            pixel_color = stripe
                        elif absf(v - (0.40 + 0.13 * sin(u * TAU))) < 0.022:
                            pixel_color = accent
                    1: # Aerobatic: broad red V-chevron with a narrow navy echo.
                        if absf(v - (0.14 + 0.72 * absf(u - 0.5))) < 0.065:
                            pixel_color = accent
                        elif absf(v - (0.25 + 0.72 * absf(u - 0.5))) < 0.028:
                            pixel_color = stripe
                    2: # Jet: swept cyan bands and sharply colored wingtips.
                        if u < 0.075 or u > 0.925:
                            pixel_color = accent
                        elif absf(v - (0.16 + 0.50 * u)) < 0.050:
                            pixel_color = stripe
                        elif absf(v - (0.28 + 0.50 * u)) < 0.026:
                            pixel_color = accent
                    3: # Turboprop: blocky amber panels and dark leading edge.
                        if v < 0.12:
                            pixel_color = stripe
                        elif (u > 0.68 and v > 0.18 and v < 0.82) or (u < 0.18 and v > 0.42):
                            pixel_color = accent
                        elif absf(v - 0.88) < 0.025:
                            pixel_color = stripe
                    4: # Bush: repeated diagonal warning slashes with dark tips.
                        if u < 0.10 or u > 0.90:
                            pixel_color = stripe
                        elif fposmod(u * 5.5 + v * 2.2, 1.0) < 0.25:
                            pixel_color = accent
                    5: # Glider: one broad blue center stripe and a fine cyan line.
                        if absf(v - 0.48) < 0.085:
                            pixel_color = accent
                        elif absf(v - 0.62) < 0.020:
                            pixel_color = stripe
                        elif u < 0.045 or u > 0.955:
                            pixel_color = stripe
                    6: # Business jet: two thin gold swept pinstripes.
                        if absf(v - (0.22 + 0.28 * u)) < 0.020:
                            pixel_color = accent
                        elif absf(v - (0.31 + 0.28 * u)) < 0.014:
                            pixel_color = stripe
                        elif u > 0.88 and v < 0.76:
                            pixel_color = stripe
                    _: # Regional: wide teal swoosh with a navy trailing edge.
                        if absf(v - (0.20 + 0.46 * u + 0.04 * sin(u * PI))) < 0.095:
                            pixel_color = accent
                        elif absf(v - (0.34 + 0.46 * u + 0.04 * sin(u * PI))) < 0.030:
                            pixel_color = stripe
                        elif v > 0.90:
                            pixel_color = stripe
            else:
                match pattern:
                    0: # Trainer: two gently curved stripes around the fuselage.
                        if absf(v - 0.25 - 0.025 * sin(u * TAU * 2.0)) < 0.055:
                            pixel_color = accent
                        elif absf(v - 0.72) < 0.025:
                            pixel_color = stripe
                    1: # Aerobatic: red arrowhead with a dark lower pinstripe.
                        if absf(u - (0.22 + 0.58 * v)) < 0.055 and v < 0.80:
                            pixel_color = accent
                        elif absf(u - (0.31 + 0.58 * v)) < 0.025 and v < 0.80:
                            pixel_color = stripe
                    2: # Jet: several long diagonal speed streaks.
                        if fposmod(u * 1.25 + v * 2.0, 0.72) < 0.055:
                            pixel_color = stripe
                        elif v > 0.88:
                            pixel_color = accent
                    3: # Turboprop: rectangular cabin and engine service panels.
                        if u > 0.70 and v > 0.18 and v < 0.78:
                            pixel_color = accent
                        elif v < 0.16 or absf(u - 0.18) < 0.025:
                            pixel_color = stripe
                    4: # Bush: irregular two-tone camouflage islands.
                        if sin(u * TAU * 5.0 + sin(v * TAU * 3.0)) * sin(v * TAU * 4.0 + u * TAU * 2.0) > 0.46:
                            pixel_color = accent
                        elif cos(u * TAU * 3.0 - v * TAU * 5.0) > 0.78:
                            pixel_color = stripe
                    5: # Glider: clean long centerline and narrow accent stripe.
                        if absf(v - 0.48) < 0.085:
                            pixel_color = accent
                        elif absf(v - 0.61) < 0.020:
                            pixel_color = stripe
                    6: # Business jet: thin gold belt and dark belly band.
                        if absf(v - 0.28) < 0.022:
                            pixel_color = stripe
                        elif absf(v - 0.36) < 0.014:
                            pixel_color = accent
                        elif v > 0.82:
                            pixel_color = stripe
                    _: # Regional: curved teal airline band and dark tail block.
                        if absf(v - (0.28 + 0.12 * sin(u * PI))) < 0.075:
                            pixel_color = accent
                        elif absf(v - (0.39 + 0.12 * sin(u * PI))) < 0.030:
                            pixel_color = stripe
                        elif u > 0.88:
                            pixel_color = stripe

            image.set_pixel(x, y, pixel_color)

    return ImageTexture.create_from_image(image)

func _add_engine_nacelle(x: float, y: float, z: float, radius: float, length: float, material: Material, with_propeller: bool, prop_material: Material) -> void:
    var nacelle := MeshInstance3D.new()
    var nacelle_mesh := CylinderMesh.new()
    nacelle_mesh.top_radius = radius * 0.90
    nacelle_mesh.bottom_radius = radius
    nacelle_mesh.height = length
    nacelle_mesh.radial_segments = 14
    nacelle.mesh = nacelle_mesh
    nacelle.position = Vector3(x, y, z)
    nacelle.rotation.x = PI / 2.0
    nacelle.material_override = material
    add_child(nacelle)
    if with_propeller:
        _add_propeller(x, y, z - length * 0.55, radius * 2.2, prop_material)

func _add_propeller(x: float, y: float, z: float, radius: float, material: Material) -> void:
    for blade_angle in [25.0, 115.0]:
        var blade := MeshInstance3D.new()
        var blade_mesh := BoxMesh.new()
        blade_mesh.size = Vector3(0.14, radius * 2.0, 0.10)
        blade.mesh = blade_mesh
        blade.position = Vector3(x, y, z)
        blade.rotation.z = deg_to_rad(blade_angle)
        blade.material_override = material
        add_child(blade)
    var hub := MeshInstance3D.new()
    var hub_mesh := SphereMesh.new()
    hub_mesh.radius = 0.16
    hub_mesh.height = 0.30
    hub.mesh = hub_mesh
    hub.position = Vector3(x, y, z - 0.06)
    hub.material_override = material
    add_child(hub)

func _add_navigation_light(position: Vector3, color: Color) -> void:
    var light_mesh := MeshInstance3D.new()
    var sphere := SphereMesh.new()
    sphere.radius = 0.095
    sphere.height = 0.19
    light_mesh.mesh = sphere
    light_mesh.position = position
    var light_material := StandardMaterial3D.new()
    light_material.albedo_color = color
    light_material.emission_enabled = true
    light_material.emission = color * 2.0
    light_mesh.material_override = light_material
    add_child(light_mesh)
