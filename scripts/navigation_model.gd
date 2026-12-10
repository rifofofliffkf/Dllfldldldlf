extends RefCounted
class_name NavigationModel
## Geodesy and simple radio-navigation calculations (SI units, angles in degrees).

const Earth = preload("res://scripts/earth_model.gd")
const R1: float = 6371008.77
const WGS84_A: float = 6378137.0
const WGS84_F: float = 1.0 / 298.257223563
const WGS84_B: float = WGS84_A * (1.0 - WGS84_F)

static func great_circle_inverse(lat1_deg: float, lon1_deg: float, lat2_deg: float, lon2_deg: float) -> Dictionary:
    var p1: float = deg_to_rad(lat1_deg)
    var p2: float = deg_to_rad(lat2_deg)
    var dp: float = p2 - p1
    var dl: float = wrapf(deg_to_rad(lon2_deg - lon1_deg), -PI, PI)
    var a: float = pow(sin(dp * 0.5), 2.0) + cos(p1) * cos(p2) * pow(sin(dl * 0.5), 2.0)
    var central: float = 2.0 * atan2(sqrt(maxf(a, 0.0)), sqrt(maxf(1.0 - a, 0.0)))
    var bearing: float = atan2(sin(dl) * cos(p2), cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dl))
    return {"distance_m": R1 * central, "initial_bearing_deg": fposmod(rad_to_deg(bearing), 360.0), "central_angle_rad": central}

static func great_circle_destination(lat_deg: float, lon_deg: float, bearing_deg: float, distance_m: float) -> Dictionary:
    var p1: float = deg_to_rad(lat_deg)
    var l1: float = deg_to_rad(lon_deg)
    var bearing: float = deg_to_rad(bearing_deg)
    var delta: float = distance_m / R1
    var p2: float = asin(clampf(sin(p1) * cos(delta) + cos(p1) * sin(delta) * cos(bearing), -1.0, 1.0))
    var l2: float = l1 + atan2(sin(bearing) * sin(delta) * cos(p1), cos(delta) - sin(p1) * sin(p2))
    return {"latitude_deg": rad_to_deg(p2), "longitude_deg": rad_to_deg(wrapf(l2, -PI, PI))}

static func cross_track_error_m(start_lat: float, start_lon: float, end_lat: float, end_lon: float, lat: float, lon: float) -> float:
    var to_point: Dictionary = great_circle_inverse(start_lat, start_lon, lat, lon)
    var route: Dictionary = great_circle_inverse(start_lat, start_lon, end_lat, end_lon)
    var d13: float = float(to_point["distance_m"]) / R1
    var theta13: float = deg_to_rad(float(to_point["initial_bearing_deg"]))
    var theta12: float = deg_to_rad(float(route["initial_bearing_deg"]))
    return R1 * asin(clampf(sin(d13) * sin(theta13 - theta12), -1.0, 1.0))

static func rhumb_inverse(lat1_deg: float, lon1_deg: float, lat2_deg: float, lon2_deg: float) -> Dictionary:
    var p1: float = deg_to_rad(clampf(lat1_deg, -89.999999, 89.999999))
    var p2: float = deg_to_rad(clampf(lat2_deg, -89.999999, 89.999999))
    var dp: float = p2 - p1
    var dl: float = wrapf(deg_to_rad(lon2_deg - lon1_deg), -PI, PI)
    var psi1: float = log(tan(PI * 0.25 + p1 * 0.5))
    var psi2: float = log(tan(PI * 0.25 + p2 * 0.5))
    var dpsi: float = psi2 - psi1
    var q: float = dp / dpsi if absf(dpsi) > 1.0e-12 else cos(p1)
    var distance: float = R1 * sqrt(dp * dp + q * q * dl * dl)
    var bearing: float = atan2(dl, dpsi)
    return {"distance_m": distance, "initial_bearing_deg": fposmod(rad_to_deg(bearing), 360.0)}

static func vincenty_inverse(lat1_deg: float, lon1_deg: float, lat2_deg: float, lon2_deg: float) -> Dictionary:
    var phi1: float = deg_to_rad(lat1_deg)
    var phi2: float = deg_to_rad(lat2_deg)
    var l: float = wrapf(deg_to_rad(lon2_deg - lon1_deg), -PI, PI)
    var u1: float = atan((1.0 - WGS84_F) * tan(phi1))
    var u2: float = atan((1.0 - WGS84_F) * tan(phi2))
    var sin_u1: float = sin(u1)
    var cos_u1: float = cos(u1)
    var sin_u2: float = sin(u2)
    var cos_u2: float = cos(u2)
    var lam: float = l
    var sin_sigma: float = 0.0
    var cos_sigma: float = 1.0
    var sigma: float = 0.0
    var sin_alpha: float = 0.0
    var cos_sq_alpha: float = 0.0
    var cos_2sigma_m: float = 0.0
    var converged: bool = false

    for _iteration in range(100):
        var sin_lam: float = sin(lam)
        var cos_lam: float = cos(lam)
        var x: float = cos_u2 * sin_lam
        var y: float = cos_u1 * sin_u2 - sin_u1 * cos_u2 * cos_lam
        sin_sigma = sqrt(x * x + y * y)
        if sin_sigma < 1.0e-15:
            return {"distance_m": 0.0, "initial_bearing_deg": 0.0, "final_bearing_deg": 0.0, "converged": true}
        cos_sigma = sin_u1 * sin_u2 + cos_u1 * cos_u2 * cos_lam
        sigma = atan2(sin_sigma, cos_sigma)
        sin_alpha = cos_u1 * cos_u2 * sin_lam / sin_sigma
        cos_sq_alpha = 1.0 - sin_alpha * sin_alpha
        cos_2sigma_m = 0.0 if cos_sq_alpha < 1.0e-15 else cos_sigma - 2.0 * sin_u1 * sin_u2 / cos_sq_alpha
        var c: float = (WGS84_F / 16.0) * cos_sq_alpha * (4.0 + WGS84_F * (4.0 - 3.0 * cos_sq_alpha))
        var previous_lam: float = lam
        lam = l + (1.0 - c) * WGS84_F * sin_alpha * (
            sigma + c * sin_sigma * (cos_2sigma_m + c * cos_sigma * (-1.0 + 2.0 * cos_2sigma_m * cos_2sigma_m))
        )
        if absf(lam - previous_lam) < 1.0e-12:
            converged = true
            break

    if not converged:
        var fallback: Dictionary = great_circle_inverse(lat1_deg, lon1_deg, lat2_deg, lon2_deg)
        fallback["converged"] = false
        return fallback

    var u_sq: float = cos_sq_alpha * (WGS84_A * WGS84_A - WGS84_B * WGS84_B) / (WGS84_B * WGS84_B)
    var a_coeff: float = 1.0 + u_sq / 16384.0 * (4096.0 + u_sq * (-768.0 + u_sq * (320.0 - 175.0 * u_sq)))
    var b_coeff: float = u_sq / 1024.0 * (256.0 + u_sq * (-128.0 + u_sq * (74.0 - 47.0 * u_sq)))
    var delta_sigma: float = b_coeff * sin_sigma * (
        cos_2sigma_m + b_coeff / 4.0 * (
            cos_sigma * (-1.0 + 2.0 * cos_2sigma_m * cos_2sigma_m)
            - b_coeff / 6.0 * cos_2sigma_m * (-3.0 + 4.0 * sin_sigma * sin_sigma) * (-3.0 + 4.0 * cos_2sigma_m * cos_2sigma_m)
        )
    )
    var distance: float = WGS84_B * a_coeff * (sigma - delta_sigma)
    var initial: float = atan2(cos_u2 * sin(lam), cos_u1 * sin_u2 - sin_u1 * cos_u2 * cos(lam))
    var final: float = atan2(cos_u1 * sin(lam), -sin_u1 * cos_u2 + cos_u1 * sin_u2 * cos(lam))
    return {
        "distance_m": distance,
        "initial_bearing_deg": fposmod(rad_to_deg(initial), 360.0),
        "final_bearing_deg": fposmod(rad_to_deg(final), 360.0),
        "converged": true
    }

static func wind_correction(true_airspeed_ms: float, wind_from_deg: float, wind_speed_ms: float, desired_track_deg: float) -> Dictionary:
    var tas: float = maxf(true_airspeed_ms, 0.1)
    var relative_from: float = deg_to_rad(wrapf(wind_from_deg - desired_track_deg, -180.0, 180.0))
    var ratio: float = clampf(wind_speed_ms * sin(relative_from) / tas, -1.0, 1.0)
    var wca: float = asin(ratio)
    var ground_speed: float = tas * cos(wca) - wind_speed_ms * cos(relative_from)
    return {
        "wind_correction_deg": rad_to_deg(wca),
        "ground_speed_ms": maxf(0.0, ground_speed),
        "heading_deg": fposmod(desired_track_deg + rad_to_deg(wca), 360.0)
    }

static func dme_slant_range_m(ground_distance_m: float, altitude_difference_m: float) -> float:
    return sqrt(ground_distance_m * ground_distance_m + altitude_difference_m * altitude_difference_m)

static func ils_glideslope_error_m(distance_along_track_m: float, aircraft_height_above_threshold_m: float, glideslope_deg: float = 3.0) -> float:
    var desired_height: float = maxf(distance_along_track_m, 0.0) * tan(deg_to_rad(glideslope_deg))
    return aircraft_height_above_threshold_m - desired_height


## Radio-navigation observables for conventional VOR and ADF instruments.
static func vor_radial_and_deviation(
    station_lat_deg: float,
    station_lon_deg: float,
    aircraft_lat_deg: float,
    aircraft_lon_deg: float,
    selected_radial_deg: float
) -> Dictionary:
    var station_to_aircraft: Dictionary = great_circle_inverse(
        station_lat_deg, station_lon_deg, aircraft_lat_deg, aircraft_lon_deg
    )
    var radial: float = float(station_to_aircraft["initial_bearing_deg"])
    var deviation: float = wrapf(radial - selected_radial_deg, -180.0, 180.0)
    return {
        "radial_deg": radial,
        "selected_radial_deg": fposmod(selected_radial_deg, 360.0),
        "deviation_deg": deviation,
        "distance_m": float(station_to_aircraft["distance_m"]),
        "to_from": "FROM" if absf(deviation) <= 90.0 else "TO"
    }

static func ndb_relative_bearing(
    aircraft_lat_deg: float,
    aircraft_lon_deg: float,
    true_heading_deg: float,
    station_lat_deg: float,
    station_lon_deg: float
) -> Dictionary:
    var bearing: Dictionary = great_circle_inverse(
        aircraft_lat_deg, aircraft_lon_deg, station_lat_deg, station_lon_deg
    )
    var absolute_bearing: float = float(bearing["initial_bearing_deg"])
    return {
        "bearing_to_station_deg": absolute_bearing,
        "relative_bearing_deg": wrapf(absolute_bearing - true_heading_deg, -180.0, 180.0),
        "distance_m": float(bearing["distance_m"])
    }
