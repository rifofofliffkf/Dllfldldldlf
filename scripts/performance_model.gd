extends RefCounted
class_name PerformanceModel
## Flight-performance equations from section 11. SI units, angles in degrees.

const G0: float = 9.80665

static func stall_speed_ms(mass_kg: float, density_kg_m3: float, wing_area_m2: float, cl_max: float, load_factor: float = 1.0) -> float:
    var weight_n: float = maxf(mass_kg, 0.1) * G0
    var rho: float = maxf(density_kg_m3, 0.05)
    var area: float = maxf(wing_area_m2, 0.1)
    var coefficient: float = maxf(cl_max, 0.1)
    var n: float = maxf(absf(load_factor), 0.1)
    return sqrt(2.0 * weight_n * n / (rho * area * coefficient))

static func coordinated_turn_load_factor(bank_deg: float) -> float:
    var cosine: float = maxf(cos(deg_to_rad(bank_deg)), 0.05)
    return 1.0 / cosine

static func coordinated_turn_rate_rad_s(gravity_ms2: float, true_airspeed_ms: float, bank_deg: float) -> float:
    var speed: float = maxf(true_airspeed_ms, 0.1)
    return gravity_ms2 * tan(deg_to_rad(bank_deg)) / speed

static func coordinated_turn_radius_m(true_airspeed_ms: float, gravity_ms2: float, bank_deg: float) -> float:
    var denominator: float = maxf(absf(gravity_ms2 * tan(deg_to_rad(bank_deg))), 1.0e-5)
    return true_airspeed_ms * true_airspeed_ms / denominator

static func climb_rate_ms(true_airspeed_ms: float, thrust_n: float, drag_n: float, weight_n: float) -> float:
    return true_airspeed_ms * (thrust_n - drag_n) / maxf(weight_n, 1.0)

static func induced_drag_factor(oswald_efficiency: float, aspect_ratio: float) -> float:
    return 1.0 / (PI * clampf(oswald_efficiency, 0.1, 1.0) * maxf(aspect_ratio, 0.1))

static func maximum_lift_to_drag(cd0: float, induced_factor: float) -> float:
    return 1.0 / maxf(2.0 * sqrt(maxf(cd0, 1.0e-5) * maxf(induced_factor, 1.0e-5)), 1.0e-5)

static func optimum_lift_coefficient(cd0: float, induced_factor: float) -> float:
    return sqrt(maxf(cd0, 1.0e-5) / maxf(induced_factor, 1.0e-5))

static func best_glide_speed_ms(mass_kg: float, density_kg_m3: float, wing_area_m2: float, cd0: float, induced_factor: float) -> float:
    var weight_n: float = maxf(mass_kg, 0.1) * G0
    var rho: float = maxf(density_kg_m3, 0.05)
    var area: float = maxf(wing_area_m2, 0.1)
    var ratio: float = sqrt(maxf(induced_factor, 1.0e-5) / maxf(cd0, 1.0e-5))
    return sqrt((2.0 * weight_n / (rho * area)) * ratio)

static func breguet_jet_range_m(initial_mass_kg: float, final_mass_kg: float, true_airspeed_ms: float, lift_to_drag: float, tsfc_kg_per_ns: float) -> float:
    if final_mass_kg <= 0.0 or final_mass_kg >= initial_mass_kg:
        return 0.0
    var c_t: float = maxf(tsfc_kg_per_ns * G0, 1.0e-10)
    return (maxf(true_airspeed_ms, 0.0) / c_t) * maxf(lift_to_drag, 0.0) * log(initial_mass_kg / final_mass_kg)

static func breguet_prop_range_m(initial_mass_kg: float, final_mass_kg: float, propeller_efficiency: float, lift_to_drag: float, bsfc_kg_per_j: float) -> float:
    if final_mass_kg <= 0.0 or final_mass_kg >= initial_mass_kg:
        return 0.0
    var c_p: float = maxf(bsfc_kg_per_j * G0, 1.0e-10)
    return (clampf(propeller_efficiency, 0.0, 1.0) / c_p) * maxf(lift_to_drag, 0.0) * log(initial_mass_kg / final_mass_kg)

static func propeller_endurance_s(propeller_efficiency: float, true_airspeed_ms: float, lift_to_drag: float, bsfc_kg_per_j: float, initial_mass_kg: float, final_mass_kg: float) -> float:
    if final_mass_kg <= 0.0 or final_mass_kg >= initial_mass_kg:
        return 0.0
    var c_p: float = maxf(bsfc_kg_per_j * G0, 1.0e-10)
    return (clampf(propeller_efficiency, 0.0, 1.0) / (c_p * maxf(true_airspeed_ms, 0.1))) * maxf(lift_to_drag, 0.0) * log(initial_mass_kg / final_mass_kg)
