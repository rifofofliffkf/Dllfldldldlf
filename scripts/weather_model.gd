extends RefCounted
class_name WeatherModel
## Deterministic, fully offline weather with slow synoptic drift and Dryden-like turbulence.

enum Preset { CALM, BREEZY, STORM }

var preset: int = Preset.CALM
var qnh_pa: float = 101325.0
var disa_k: float = 0.0
var relative_humidity: float = 0.62
var wind_from_deg: float = 270.0
var wind_speed_ms: float = 3.0
var gust_speed_ms: float = 1.0
var visibility_m: float = 30000.0
var cloud_fraction: float = 0.25

var _rng := RandomNumberGenerator.new()
var _drift_timer: float = 0.0
var _elapsed: float = 0.0
var _gust_state := Vector3.ZERO
var _dryden_u: float = 0.0
var _dryden_v1: float = 0.0
var _dryden_v2: float = 0.0
var _dryden_w1: float = 0.0
var _dryden_w2: float = 0.0
var _last_wind_ned := Vector3.ZERO

func _init(seed_value: int = 3204026) -> void:
    _rng.seed = seed_value
    set_preset(Preset.CALM)

func set_preset(value: int) -> void:
    preset = clampi(value, Preset.CALM, Preset.STORM)
    match preset:
        Preset.CALM:
            qnh_pa = 101650.0
            disa_k = 2.0
            relative_humidity = 0.58
            wind_from_deg = 255.0
            wind_speed_ms = 2.5
            gust_speed_ms = 0.8
            visibility_m = 30000.0
            cloud_fraction = 0.18
        Preset.BREEZY:
            qnh_pa = 100850.0
            disa_k = 7.0
            relative_humidity = 0.72
            wind_from_deg = 300.0
            wind_speed_ms = 9.0
            gust_speed_ms = 4.0
            visibility_m = 18000.0
            cloud_fraction = 0.48
        Preset.STORM:
            qnh_pa = 99300.0
            disa_k = 3.0
            relative_humidity = 0.91
            wind_from_deg = 325.0
            wind_speed_ms = 19.0
            gust_speed_ms = 10.0
            visibility_m = 6500.0
            cloud_fraction = 0.92
    _gust_state = Vector3.ZERO
    _dryden_u = 0.0
    _dryden_v1 = 0.0
    _dryden_v2 = 0.0
    _dryden_w1 = 0.0
    _dryden_w2 = 0.0

func update(real_dt: float, altitude_agl_m: float, true_airspeed_ms: float, latitude_deg: float, wing_span_m: float = 10.0) -> Vector3:
    var dt: float = clampf(real_dt, 0.0, 0.1)
    if dt <= 0.0:
        return _last_wind_ned
    _elapsed += dt
    _drift_timer += dt

    # Synoptic weather changes slowly and remains deterministic for a fixed seed.
    while _drift_timer >= 1.0:
        _drift_timer -= 1.0
        qnh_pa = clampf(qnh_pa + _rng.randfn(0.0, 0.035), 96000.0, 104500.0)
        disa_k = clampf(disa_k + _rng.randfn(0.0, 0.006), -25.0, 25.0)
        wind_speed_ms = maxf(0.0, wind_speed_ms + _rng.randfn(0.0, 0.018))
        wind_from_deg = fposmod(wind_from_deg + _rng.randfn(0.0, 0.045), 360.0)

    var height: float = maxf(2.0, altitude_agl_m)
    var profile_ratio: float = pow(height / 10.0, 0.14)
    var mean_speed: float = wind_speed_ms * clampf(profile_ratio, 0.25, 2.6)
    var ekman_turn: float = clampf(height / 1000.0, 0.0, 1.0) * 22.0
    if latitude_deg < 0.0:
        ekman_turn = -ekman_turn
    var wind_to_deg: float = deg_to_rad(wind_from_deg + 180.0 + ekman_turn)
    var mean_north: float = mean_speed * cos(wind_to_deg)
    var mean_east: float = mean_speed * sin(wind_to_deg)

    # Smooth gust envelope plus a stochastic gust component.
    var gust_tau: float = 1.8 if preset != Preset.STORM else 0.8
    var gust_alpha: float = exp(-dt / gust_tau)
    _gust_state.x = gust_alpha * _gust_state.x + (1.0 - gust_alpha) * _rng.randfn(0.0, gust_speed_ms * 0.55)
    _gust_state.y = gust_alpha * _gust_state.y + (1.0 - gust_alpha) * _rng.randfn(0.0, gust_speed_ms * 0.35)
    _gust_state.z = gust_alpha * _gust_state.z + (1.0 - gust_alpha) * _rng.randfn(0.0, gust_speed_ms * 0.12)

    # Dryden scale lengths and intensities. The high-altitude branch is blended
    # with the low-altitude branch between 304.8 and 609.6 m.
    var h_ft: float = maxf(height / 0.3048, 10.0)
    var low_blend: float = 1.0 - smoothstep(1000.0, 2000.0, h_ft)
    var denom: float = 0.177 + 0.000823 * h_ft
    var low_lw_ft: float = clampf(h_ft, 10.0, 1000.0)
    var low_lu_ft: float = h_ft / pow(denom, 1.2)
    var high_length_ft: float = 1750.0
    var lu: float = lerpf(high_length_ft, maxf(low_lu_ft, 10.0), low_blend) * 0.3048
    var lv: float = lerpf(high_length_ft, maxf(low_lu_ft, 10.0), low_blend) * 0.3048
    var lw: float = lerpf(high_length_ft, low_lw_ft, low_blend) * 0.3048
    var w20: float = maxf(wind_speed_ms, 0.5)
    var sigma_w: float = lerpf(w20, 0.1 * w20, low_blend)
    var sigma_u: float = lerpf(w20, sigma_w / pow(denom, 0.4), low_blend)
    var sigma_v: float = lerpf(w20, sigma_w / pow(denom, 0.4), low_blend)
    var speed: float = maxf(true_airspeed_ms, 1.0)

    var au: float = exp(-speed * dt / maxf(lu, 1.0))
    var av: float = exp(-speed * dt / maxf(lv, 1.0))
    var aw: float = exp(-speed * dt / maxf(lw, 1.0))
    _dryden_u = au * _dryden_u + sigma_u * sqrt(maxf(0.0, 1.0 - au * au)) * _rng.randfn(0.0, 1.0)
    _dryden_v1 = av * _dryden_v1 + sigma_v * sqrt(maxf(0.0, 1.0 - av * av)) * _rng.randfn(0.0, 1.0)
    _dryden_v2 = av * _dryden_v2 + (1.0 - av) * _dryden_v1
    _dryden_w1 = aw * _dryden_w1 + sigma_w * sqrt(maxf(0.0, 1.0 - aw * aw)) * _rng.randfn(0.0, 1.0)
    _dryden_w2 = aw * _dryden_w2 + (1.0 - aw) * _dryden_w1

    var turbulence_ned := Vector3(_dryden_u, _dryden_v2, _dryden_w2)
    # Local thermal activity is weak and smoothly decays with height.
    var thermal_up: float = 0.0
    if preset != Preset.STORM:
        thermal_up = 0.45 * exp(-height / 1800.0) * sin(_elapsed * 0.19)
    var gust_ned := Vector3(_gust_state.x, _gust_state.y, _gust_state.z)
    _last_wind_ned = Vector3(mean_north, mean_east, 0.0) + gust_ned + turbulence_ned + Vector3(0.0, 0.0, -thermal_up)
    return _last_wind_ned

func get_atmosphere_settings() -> Dictionary:
    return {
        "qnh_pa": qnh_pa,
        "disa_k": disa_k,
        "relative_humidity": relative_humidity,
        "visibility_m": visibility_m,
        "cloud_fraction": cloud_fraction,
        "wind_from_deg": wind_from_deg,
        "wind_speed_ms": wind_speed_ms,
        "gust_speed_ms": gust_speed_ms
    }

func preset_name() -> String:
    match preset:
        Preset.CALM:
            return "Штиль"
        Preset.BREEZY:
            return "Ветер"
        _:
            return "Шторм"
