extends RefCounted
class_name FlightDynamics
## Aerodynamic coefficient, propulsive and rigid-body load model.
## Aircraft body convention follows the flight model: x forward, y right, z down.

static func _lift_slope(aspect_ratio: float, mach: float) -> float:
    var a0: float = 2.0 * PI
    var ratio: float = a0 / maxf(PI * aspect_ratio, 0.01)
    var incompressible: float = a0 / (sqrt(1.0 + ratio * ratio) + ratio)
    if mach < 0.70:
        return incompressible / sqrt(maxf(1.0 - mach * mach, 0.15))
    if mach < 0.80:
        var pg: float = incompressible / sqrt(1.0 - 0.70 * 0.70)
        return lerpf(pg, pg * 1.16, (mach - 0.70) / 0.10)
    if mach <= 1.20:
        var subsonic: float = incompressible / sqrt(1.0 - 0.80 * 0.80)
        var supersonic: float = 4.0 / sqrt(maxf(1.20 * 1.20 - 1.0, 0.01))
        return lerpf(subsonic, supersonic, (mach - 0.80) / 0.40)
    return 4.0 / sqrt(maxf(mach * mach - 1.0, 0.01))

static func _magic_formula(slip: float, normal_force: float, friction: float) -> float:
    var b: float = 10.0
    var c: float = 1.9
    var e: float = 0.97
    var x: float = b * slip
    return friction * normal_force * sin(c * atan(x - e * (x - atan(x))))

static func calculate(
    spec: PlaneSpec,
    velocity_body: Vector3,
    rates_body: Vector3,
    density: float,
    speed_of_sound: float,
    controls: Dictionary,
    separated_flow_state: float,
    alpha_dot_previous: float,
    engine_thrust_previous: float,
    dt: float,
    height_agl_m: float,
    current_mass_kg: float = -1.0,
    propeller_rpm_previous: float = -1.0
) -> Dictionary:
    var u: float = velocity_body.x
    var v: float = velocity_body.y
    var w: float = velocity_body.z
    var speed: float = maxf(velocity_body.length(), 0.0)
    var safe_speed: float = maxf(speed, 1.0)
    var alpha: float = atan2(w, u)
    var beta: float = asin(clampf(v / safe_speed, -1.0, 1.0))
    var mach: float = speed / maxf(speed_of_sound, 1.0)
    var qbar: float = 0.5 * maxf(density, 0.05) * speed * speed
    var wing_area: float = maxf(spec.wing_area_m2, 0.1)
    var span: float = maxf(spec.wing_span_m, 1.0)
    var chord: float = maxf(spec.mean_chord_m, 0.1)
    var aspect_ratio: float = span * span / wing_area

    var de: float = clampf(float(controls.get("elevator", 0.0)), deg_to_rad(-28.0), deg_to_rad(23.0))
    var da: float = clampf(float(controls.get("aileron", 0.0)), deg_to_rad(-20.0), deg_to_rad(20.0))
    var dr: float = clampf(float(controls.get("rudder", 0.0)), deg_to_rad(-16.0), deg_to_rad(16.0))
    var flap_ratio: float = clampf(float(controls.get("flaps", 0.0)), 0.0, 1.0)
    var gear_down: bool = bool(controls.get("gear_down", true))
    var airbrake: bool = bool(controls.get("airbrake", false))

    var p_hat: float = rates_body.x * span / (2.0 * safe_speed)
    var q_hat: float = rates_body.y * chord / (2.0 * safe_speed)
    var r_hat: float = rates_body.z * span / (2.0 * safe_speed)
    var alpha_dot: float = 0.0
    if dt > 1.0e-5:
        alpha_dot = (alpha - alpha_dot_previous) / dt
    var alpha_dot_hat: float = alpha_dot * chord / (2.0 * safe_speed)
    var cla: float = _lift_slope(aspect_ratio, mach)
    var cl0: float = spec.cl0
    var cl_lin: float = cl0 + cla * alpha + spec.cl_de * de + spec.cl_q * q_hat + spec.cl_alpha_dot * alpha_dot_hat
    var alpha_star: float = deg_to_rad(spec.critical_aoa_deg)
    var delayed_alpha: float = absf(alpha - 0.055 * alpha_dot)
    var separation_target: float = 0.5 * (1.0 - tanh(7.0 * (delayed_alpha - alpha_star)))
    var tau_separation: float = 0.16
    var separation: float = clampf(
        separation_target + (separated_flow_state - separation_target) * exp(-maxf(dt, 0.0) / tau_separation),
        0.0, 1.0
    )
    var cn90: float = 1.1 + 0.018 * aspect_ratio
    var cl_flat_plate: float = cn90 * sin(alpha) * cos(alpha)
    var cl: float = cl_lin * pow((1.0 + sqrt(separation)) * 0.5, 2.0) + cl_flat_plate * (1.0 - separation)
    cl += spec.cl_flap * flap_ratio
    cl = clampf(cl, -1.8, maxf(spec.cl_max, 0.8) * 1.15)
    var aircraft_mass: float = maxf(spec.mass_kg if current_mass_kg <= 0.0 else current_mass_kg, 1.0)
    var positive_cl_limit: float = aircraft_mass * 9.80665 * maxf(spec.max_positive_g, 0.1) / maxf(qbar * wing_area, 1.0)
    var negative_cl_limit: float = aircraft_mass * 9.80665 * maxf(spec.max_negative_g, 0.1) / maxf(qbar * wing_area, 1.0)
    cl = clampf(cl, -negative_cl_limit, positive_cl_limit)

    var oswald: float = clampf(spec.oswald_efficiency, 0.45, 0.95)
    var induced_factor: float = 1.0 / (PI * oswald * aspect_ratio)
    var ground_phi: float = pow(16.0 * maxf(height_agl_m, 0.0) / span, 2.0)
    ground_phi /= 1.0 + ground_phi
    var cl_ground: float = cl * (1.0 + (1.0 - ground_phi) * clampf(spec.ground_effect_lift_gain, 0.0, 0.3))
    cl_ground = clampf(cl_ground, -negative_cl_limit, positive_cl_limit)
    var induced_drag: float = cl * cl * induced_factor * ground_phi
    var mcrit: float = clampf(spec.critical_mach - 0.08 * maxf(cl, 0.0), 0.48, 0.92)
    var wave_drag: float = 20.0 * pow(maxf(mach - mcrit, 0.0), 4.0)
    var stall_drag: float = cn90 * (1.0 - separation) * sin(alpha) * sin(alpha)
    var gear_drag: float = spec.gear_drag_increment if gear_down else 0.0
    var flap_drag: float = spec.flap_drag_increment * flap_ratio * flap_ratio
    var brake_drag: float = spec.airbrake_drag_increment if airbrake else 0.0
    var flat_plate_cd: float = cn90 * sin(alpha) * sin(alpha)
    var overspeed_limit: float = maxf(spec.max_speed_ms, spec.stall_speed_ms * 1.5)
    var overspeed_ratio: float = maxf(speed / maxf(overspeed_limit, 1.0) - 1.0, 0.0)
    var overspeed_drag: float = minf(2.5, 6.0 * overspeed_ratio * overspeed_ratio)
    var cd: float = maxf(0.012, spec.cd0 + induced_drag + wave_drag + stall_drag + gear_drag + flap_drag + brake_drag + overspeed_drag)
    var cy: float = spec.cy_beta * beta + spec.cy_p * p_hat + spec.cy_r * r_hat + spec.cy_da * da + spec.cy_dr * dr

    # Wind-axis -> body-axis rotation from section 3.7.
    var ca: float = cos(alpha)
    var sa: float = sin(alpha)
    var cb: float = cos(beta)
    var sb: float = sin(beta)
    var drag: float = qbar * wing_area * cd
    var side: float = qbar * wing_area * cy
    var lift: float = qbar * wing_area * cl_ground
    var force_body := Vector3(
        ca * cb * (-drag) - ca * sb * side + (-sa) * (-lift),
        sb * (-drag) + cb * side,
        sa * cb * (-drag) - sa * sb * side + ca * (-lift)
    )

    var cl_roll: float = spec.cl_beta * beta + spec.cl_p * p_hat + spec.cl_r * r_hat + spec.cl_da * da + spec.cl_dr * dr
    var cm_pitch: float = spec.cm0 + spec.cm_alpha * alpha + spec.cm_q * q_hat + spec.cm_alpha_dot * alpha_dot_hat + spec.cm_de * de + spec.cm_flap * flap_ratio
    var cn_yaw: float = spec.cn_beta * beta + spec.cn_p * p_hat + spec.cn_r * r_hat + spec.cn_da * da + spec.cn_dr * dr
    var moment_body := Vector3(
        qbar * wing_area * span * cl_roll,
        qbar * wing_area * chord * cm_pitch,
        qbar * wing_area * span * cn_yaw
    )

    var rho_ratio: float = clampf(density / 1.225, 0.04, 1.25)
    var thrust_command: float = 0.0
    var shaft_power: float = 0.0
    var propeller_rpm: float = 0.0
    var prop_torque: float = 0.0
    var throttle: float = clampf(float(controls.get("throttle", 0.0)), 0.0, 1.0)
    if not bool(controls.get("engine_enabled", true)):
        throttle = 0.0

    if spec.engine_type == "jet":
        thrust_command = spec.max_thrust_n * throttle * pow(rho_ratio, 0.7) * maxf(0.15, 1.0 - spec.jet_mach_loss * mach + spec.jet_mach_gain * mach * mach)
    elif spec.engine_type == "glider":
        thrust_command = 0.0
    else:
        var target_rpm: float = spec.propeller_rpm * sqrt(throttle)
        var rpm_previous: float = target_rpm if propeller_rpm_previous < 0.0 else maxf(propeller_rpm_previous, 0.0)
        propeller_rpm = rpm_previous + (target_rpm - rpm_previous) * (1.0 - exp(-maxf(dt, 0.0) / 1.6))
        var engine_power_available: float = spec.max_power_w * throttle * clampf((rho_ratio - 0.12) / 0.88, 0.08, 1.08)
        var diameter: float = maxf(spec.propeller_diameter_m, 0.5)
        var propeller_count: float = float(maxi(spec.propeller_count, 1))
        var revolutions_per_second: float = maxf(propeller_rpm / 60.0, 0.0)
        var advance_ratio: float = maxf(u, 0.0) / maxf(revolutions_per_second * diameter, 0.1)
        var ct: float = maxf(
            0.015,
            spec.propeller_ct0 + spec.propeller_ct1 * advance_ratio + spec.propeller_ct2 * advance_ratio * advance_ratio
        )
        var cp: float = maxf(
            0.012,
            spec.propeller_cp0 + spec.propeller_cp1 * advance_ratio + spec.propeller_cp2 * advance_ratio * advance_ratio
        )
        var propeller_power_demand: float = maxf(density, 0.05) * pow(revolutions_per_second, 3.0) * pow(diameter, 5.0) * cp * propeller_count
        var propeller_power_fraction: float = clampf(engine_power_available / maxf(propeller_power_demand, 1.0), 0.0, 1.0)
        shaft_power = minf(engine_power_available, propeller_power_demand)
        var disk_area: float = PI * pow(diameter * 0.5, 2.0) * propeller_count
        var static_thrust: float = pow(maxf(2.0 * density * disk_area * shaft_power * shaft_power, 0.0), 1.0 / 3.0) * pow(0.72, 2.0 / 3.0)
        var coefficient_thrust: float = maxf(density, 0.05) * revolutions_per_second * revolutions_per_second * pow(diameter, 4.0) * ct * propeller_count * propeller_power_fraction
        var prop_efficiency: float = clampf(advance_ratio * ct / cp, 0.0, minf(spec.propeller_efficiency, 0.86))
        thrust_command = minf(spec.max_thrust_n * throttle, minf(static_thrust, coefficient_thrust))
        if speed > 7.0:
            thrust_command = minf(thrust_command, prop_efficiency * shaft_power / maxf(speed, 9.0))
        var torque_coefficient: float = cp / TAU
        prop_torque = density * revolutions_per_second * revolutions_per_second * pow(diameter, 5.0) * torque_coefficient * propeller_count * propeller_power_fraction
    var default_spool_time: float = 0.65 if spec.engine_type == "jet" else 1.8
    var engine_tau: float = maxf(spec.engine_spool_time_s, 0.15) if spec.engine_spool_time_s > 0.0 else default_spool_time
    var engine_thrust: float = engine_thrust_previous + (thrust_command - engine_thrust_previous) * (1.0 - exp(-maxf(dt, 0.0) / engine_tau))
    var thrust_force_body := Vector3(engine_thrust, 0.0, 0.0)
    var total_force_body: Vector3 = force_body + thrust_force_body

    var fuel_flow: float = 0.0
    if spec.engine_type == "jet":
        fuel_flow = engine_thrust * spec.tsfc_kg_per_ns
    elif spec.engine_type != "glider":
        fuel_flow = shaft_power * spec.bsfc_kg_per_j
    if spec.engine_type == "prop" or spec.engine_type == "turboprop":
        var prop_omega: float = propeller_rpm * TAU / 60.0
        var rotor_momentum: float = spec.propeller_inertia_kgm2 * prop_omega * spec.propeller_rotation_direction
        moment_body -= rates_body.cross(Vector3(rotor_momentum, 0.0, 0.0))
        moment_body.z += spec.p_factor_coefficient * engine_thrust * sin(alpha) * maxf(spec.propeller_diameter_m, 0.5)

    return {
        "force_body": total_force_body,
        "aero_force_body": force_body,
        "moment_body": moment_body,
        "lift_n": lift,
        "drag_n": drag,
        "side_force_n": side,
        "cl": cl_ground,
        "cl_base": cl,
        "cd": cd,
        "cy": cy,
        "alpha_rad": alpha,
        "beta_rad": beta,
        "mach": mach,
        "dynamic_pressure_pa": qbar,
        "separated_flow": separation,
        "alpha_dot": alpha_dot,
        "engine_thrust_n": engine_thrust,
        "fuel_flow_kg_s": fuel_flow,
        "propeller_torque_nm": prop_torque,
        "propeller_rpm": propeller_rpm,
        "stall": separation < 0.45 or absf(alpha) > alpha_star
    }
