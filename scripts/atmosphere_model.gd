extends RefCounted
class_name AtmosphereModel
## Offline US Standard Atmosphere 1976 with QNH, dISA and moist-air density.

const G0: float = 9.80665
const R_D: float = 287.05287
const R_V: float = 461.495
const GAMMA: float = 1.4
const T0: float = 288.15
const P0: float = 101325.0
const RHO0: float = 1.225
const MU_REF: float = 1.716e-5
const T_REF: float = 273.15
const SUTHERLAND: float = 110.4
const GEOPOTENTIAL_RADIUS: float = 6356766.0

const LAYER_BASE_M := [0.0, 11000.0, 20000.0, 32000.0, 47000.0, 51000.0, 71000.0, 84852.0]
const LAYER_TOP_M := [11000.0, 20000.0, 32000.0, 47000.0, 51000.0, 71000.0, 84852.0, 86000.0]
const LAYER_TEMPERATURE_K := [288.15, 216.65, 216.65, 228.65, 270.65, 270.65, 214.65, 186.946]
const LAYER_LAPSE_K_PER_M := [-0.0065, 0.0, 0.0010, 0.0028, 0.0, -0.0028, -0.0020, 0.0]

static func geopotential_height(geometric_height_m: float) -> float:
    return GEOPOTENTIAL_RADIUS * geometric_height_m / (GEOPOTENTIAL_RADIUS + geometric_height_m)

static func _pressure_for_layer(base_pressure_pa: float, base_temperature_k: float, lapse_rate: float, delta_height_m: float) -> float:
    if absf(lapse_rate) < 1.0e-12:
        return base_pressure_pa * exp(-G0 * delta_height_m / (R_D * base_temperature_k))
    var temperature: float = base_temperature_k + lapse_rate * delta_height_m
    return base_pressure_pa * pow(base_temperature_k / temperature, G0 / (R_D * lapse_rate))

static func _temperature_pressure_at_height(geopotential_m: float, qnh_pa: float, disa_k: float) -> Dictionary:
    var target_height: float = clampf(geopotential_m, -1000.0, 86000.0)
    var pressure_at_base: float = qnh_pa
    for layer_index in range(LAYER_BASE_M.size()):
        var base_height: float = LAYER_BASE_M[layer_index]
        var top_height: float = LAYER_TOP_M[layer_index]
        var base_temperature: float = LAYER_TEMPERATURE_K[layer_index] + disa_k
        var lapse_rate: float = LAYER_LAPSE_K_PER_M[layer_index]
        if target_height <= top_height:
            var delta_height: float = target_height - base_height
            var temperature: float = base_temperature + lapse_rate * delta_height
            var pressure: float = _pressure_for_layer(pressure_at_base, base_temperature, lapse_rate, delta_height)
            return {"temperature_k": temperature, "pressure_pa": pressure}
        pressure_at_base = _pressure_for_layer(pressure_at_base, base_temperature, lapse_rate, top_height - base_height)
    return {"temperature_k": 186.946 + disa_k, "pressure_pa": pressure_at_base}

static func calculate(
    geometric_height_m: float,
    qnh_pa: float = 101325.0,
    disa_k: float = 0.0,
    relative_humidity: float = 0.0,
    true_airspeed_ms: float = 0.0,
    mean_chord_m: float = 1.5
) -> Dictionary:
    var geopotential_m: float = geopotential_height(geometric_height_m)
    var state: Dictionary = _temperature_pressure_at_height(geopotential_m, maxf(qnh_pa, 10000.0), disa_k)
    var temperature: float = maxf(float(state["temperature_k"]), 120.0)
    var pressure: float = maxf(float(state["pressure_pa"]), 0.01)
    var temperature_c: float = temperature - 273.15
    var humidity: float = clampf(relative_humidity, 0.0, 1.0)
    var saturation_vapor_pressure: float = 611.2 * exp(17.62 * temperature_c / (243.12 + temperature_c))
    var vapor_pressure: float = minf(humidity * saturation_vapor_pressure, pressure * 0.95)
    var virtual_temperature: float = temperature / maxf(1.0 - (vapor_pressure / pressure) * (1.0 - 0.62198), 0.5)
    var density: float = pressure / (R_D * virtual_temperature)
    var speed_of_sound: float = sqrt(GAMMA * R_D * temperature)
    var viscosity: float = MU_REF * pow(temperature / T_REF, 1.5) * (T_REF + SUTHERLAND) / (temperature + SUTHERLAND)
    var tas: float = maxf(true_airspeed_ms, 0.0)
    var mach: float = tas / speed_of_sound
    var dynamic_pressure: float = 0.5 * density * tas * tas
    var reynolds: float = density * tas * maxf(mean_chord_m, 0.01) / viscosity
    var eas: float = tas * sqrt(density / RHO0)

    var impact_pressure: float = pressure * (pow(1.0 + 0.2 * mach * mach, 3.5) - 1.0)
    var cas: float = 0.0
    if impact_pressure >= 0.0:
        cas = 340.294 * sqrt(maxf(0.0, 5.0 * (pow(impact_pressure / P0 + 1.0, 2.0 / 7.0) - 1.0)))

    var safe_pressure_ratio: float = maxf(pressure / maxf(qnh_pa, 10000.0), 0.001)
    var pressure_altitude: float = (T0 / 0.0065) * (1.0 - pow(safe_pressure_ratio, 0.190263))
    var density_altitude: float = (T0 / 0.0065) * (1.0 - pow(maxf(density / RHO0, 0.001), 0.234969))

    return {
        "geopotential_height_m": geopotential_m,
        "temperature_k": temperature,
        "temperature_c": temperature_c,
        "pressure_pa": pressure,
        "density_kg_m3": density,
        "virtual_temperature_k": virtual_temperature,
        "vapor_pressure_pa": vapor_pressure,
        "relative_humidity": humidity,
        "speed_of_sound_ms": speed_of_sound,
        "dynamic_viscosity_pa_s": viscosity,
        "true_airspeed_ms": tas,
        "mach": mach,
        "dynamic_pressure_pa": dynamic_pressure,
        "reynolds_number": reynolds,
        "equivalent_airspeed_ms": eas,
        "calibrated_airspeed_ms": cas,
        "pressure_altitude_m": pressure_altitude,
        "density_altitude_m": density_altitude
    }
