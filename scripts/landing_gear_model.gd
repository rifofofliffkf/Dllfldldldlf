extends RefCounted
class_name LandingGearModel
## Semi-empirical oleo-strut and tire contact model. SI units throughout.

static func magic_formula(slip: float, normal_load_n: float, friction: float) -> float:
    var b: float = 10.0
    var c: float = 1.9
    var e: float = 0.97
    var x: float = b * clampf(slip, -2.0, 2.0)
    return friction * normal_load_n * sin(c * atan(x - e * (x - atan(x))))

static func surface_coefficients(surface_type: String) -> Dictionary:
    match surface_type:
        "concrete", "asphalt":
            return {"mu": 0.82, "c_rr": 0.018}
        "wet_runway":
            return {"mu": 0.42, "c_rr": 0.024}
        "grass":
            return {"mu": 0.46, "c_rr": 0.075}
        "gravel":
            return {"mu": 0.48, "c_rr": 0.095}
        "sand":
            return {"mu": 0.32, "c_rr": 0.16}
        "snow":
            return {"mu": 0.20, "c_rr": 0.12}
        "ice":
            return {"mu": 0.08, "c_rr": 0.035}
        "water":
            return {"mu": 0.03, "c_rr": 0.12}
        _:
            return {"mu": 0.45, "c_rr": 0.08}

static func calculate_contact(
    wheel_center_world: Vector3,
    terrain_height_m: float,
    point_velocity_world: Vector3,
    forward_world: Vector3,
    right_world: Vector3,
    wheel_radius_m: float,
    previous_compression_m: float,
    spring_rate_n_m: float,
    damping_n_s_m: float,
    friction_coefficient: float,
    rolling_resistance: float,
    brake_active: bool,
    delta: float,
    surface_normal_world: Vector3 = Vector3.UP
) -> Dictionary:
    var dt: float = maxf(delta, 1.0e-4)
    var surface_normal: Vector3 = surface_normal_world.normalized()
    var surface_point := Vector3(wheel_center_world.x, terrain_height_m, wheel_center_world.z)
    var wheel_clearance: float = (wheel_center_world - surface_point).dot(surface_normal)
    var compression: float = clampf(wheel_radius_m - wheel_clearance, 0.0, 0.45)
    if compression <= 0.0:
        return {
            "compression_m": 0.0,
            "normal_force_n": 0.0,
            "force_world": Vector3.ZERO,
            "contact": false
        }

    var compression_rate: float = 0.0 if previous_compression_m <= 0.0 else clampf((compression - previous_compression_m) / dt, -0.65, 0.65)
    var normal_force: float = maxf(0.0, spring_rate_n_m * compression + damping_n_s_m * compression_rate)
    if normal_force <= 0.0:
        return {
            "compression_m": compression,
            "normal_force_n": 0.0,
            "force_world": Vector3.ZERO,
            "contact": true
        }

    var forward: Vector3 = forward_world - surface_normal * forward_world.dot(surface_normal)
    if forward.length_squared() < 1.0e-8:
        forward = surface_normal.cross(right_world)
    forward = forward.normalized()
    var right: Vector3 = right_world - surface_normal * right_world.dot(surface_normal)
    if right.length_squared() < 1.0e-8:
        right = forward.cross(surface_normal)
    right = right.normalized()
    var longitudinal_speed: float = point_velocity_world.dot(forward)
    var lateral_speed: float = point_velocity_world.dot(right)
    var longitudinal_slip: float = 0.0
    if brake_active:
        longitudinal_slip = -clampf(longitudinal_speed / maxf(absf(longitudinal_speed), 2.0), -1.0, 1.0)
    var lateral_slip: float = lateral_speed / maxf(absf(longitudinal_speed), 3.0)
    var mu: float = clampf(friction_coefficient, 0.01, 1.2)
    var longitudinal_force: float
    if brake_active:
        longitudinal_force = magic_formula(longitudinal_slip, normal_force, mu)
    else:
        longitudinal_force = -signf(longitudinal_speed) * rolling_resistance * normal_force
    var lateral_force: float = -magic_formula(lateral_slip, normal_force, mu)
    var friction_limit: float = mu * normal_force
    var friction_magnitude: float = Vector2(longitudinal_force, lateral_force).length()
    if friction_magnitude > friction_limit and friction_magnitude > 0.0:
        var scale: float = friction_limit / friction_magnitude
        longitudinal_force *= scale
        lateral_force *= scale

    var total_force := surface_normal * normal_force + forward * longitudinal_force + right * lateral_force
    return {
        "compression_m": compression,
        "normal_force_n": normal_force,
        "longitudinal_force_n": longitudinal_force,
        "lateral_force_n": lateral_force,
        "force_world": total_force,
        "contact": true,
        "surface_normal_world": surface_normal
    }

static func terrain_penetration_correction(clearance_m: float, skin_m: float = 0.06) -> float:
    # Ignore sub-centimetre solver noise; otherwise restore a small safety gap.
    if clearance_m >= -0.015:
        return 0.0
    return -clearance_m + maxf(skin_m, 0.0)

static func radar_altitude(aircraft_height_m: float, terrain_height_m: float) -> float:
    return maxf(0.0, aircraft_height_m - terrain_height_m)
