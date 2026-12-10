extends RefCounted
class_name EarthModel
## WGS84 geometry, ECEF/NED transforms, gravity and low-precision solar ephemeris.
## Global ECEF values are kept as float64 arrays; Godot scene transforms stay local.

const A: float = 6378137.0
const F: float = 1.0 / 298.257223563
const B: float = A * (1.0 - F)
const E2: float = F * (2.0 - F)
const EP2: float = (A * A - B * B) / (B * B)
const OMEGA_E: float = 7.292115e-5
const GM: float = 3.986004418e14
const J2: float = 1.08262982131e-3
const GAMMA_E: float = 9.7803253359
const GAMMA_P: float = 9.8321849378
const K_G: float = 0.00193185265241
const M_G: float = 0.00344978650684
const MEAN_RADIUS: float = (2.0 * A + B) / 3.0
const GEOPOTENTIAL_RADIUS: float = 6356766.0

static func prime_vertical_radius(latitude_rad: float) -> float:
    var sin_lat: float = sin(latitude_rad)
    return A / sqrt(1.0 - E2 * sin_lat * sin_lat)

static func meridian_radius(latitude_rad: float) -> float:
    var sin_lat: float = sin(latitude_rad)
    return A * (1.0 - E2) / pow(1.0 - E2 * sin_lat * sin_lat, 1.5)

static func geodetic_to_ecef(latitude_deg: float, longitude_deg: float, height_m: float) -> PackedFloat64Array:
    var latitude: float = deg_to_rad(latitude_deg)
    var longitude: float = deg_to_rad(longitude_deg)
    var n_radius: float = prime_vertical_radius(latitude)
    var cos_lat: float = cos(latitude)
    return PackedFloat64Array([
        (n_radius + height_m) * cos_lat * cos(longitude),
        (n_radius + height_m) * cos_lat * sin(longitude),
        (n_radius * (1.0 - E2) + height_m) * sin(latitude)
    ])

static func ecef_to_geodetic(position_ecef: PackedFloat64Array) -> Dictionary:
    assert(position_ecef.size() == 3, "ECEF position must contain x, y and z.")
    var x: float = position_ecef[0]
    var y: float = position_ecef[1]
    var z: float = position_ecef[2]
    var horizontal: float = sqrt(x * x + y * y)
    var longitude: float = atan2(y, x)

    if horizontal < 1.0e-8:
        var latitude_pole: float = PI * 0.5 if z >= 0.0 else -PI * 0.5
        var pole_height: float = absf(z) - B
        return {
            "latitude_deg": rad_to_deg(latitude_pole),
            "longitude_deg": rad_to_deg(longitude),
            "height_m": pole_height
        }

    var theta: float = atan2(z * A, horizontal * B)
    var sin_theta: float = sin(theta)
    var cos_theta: float = cos(theta)
    var latitude: float = atan2(
        z + EP2 * B * sin_theta * sin_theta * sin_theta,
        horizontal - E2 * A * cos_theta * cos_theta * cos_theta
    )
    var height: float = 0.0

    # Bowring's closed-form estimate followed by two stable refinements.
    for _iteration in range(2):
        var sin_lat: float = sin(latitude)
        var n_radius: float = prime_vertical_radius(latitude)
        height = horizontal / maxf(absf(cos(latitude)), 1.0e-15) - n_radius
        latitude = atan2(z, horizontal * (1.0 - E2 * n_radius / (n_radius + height)))

    return {
        "latitude_deg": rad_to_deg(latitude),
        "longitude_deg": rad_to_deg(longitude),
        "height_m": height
    }

## Rows are N, E and D; values are stored row-major.
static func ecef_to_ned_matrix(latitude_deg: float, longitude_deg: float) -> PackedFloat64Array:
    var latitude: float = deg_to_rad(latitude_deg)
    var longitude: float = deg_to_rad(longitude_deg)
    var sp: float = sin(latitude)
    var cp: float = cos(latitude)
    var sl: float = sin(longitude)
    var cl: float = cos(longitude)
    return PackedFloat64Array([
        -sp * cl, -sp * sl, cp,
        -sl, cl, 0.0,
        -cp * cl, -cp * sl, -sp
    ])

static func ecef_delta_to_ned(delta_ecef: PackedFloat64Array, latitude_deg: float, longitude_deg: float) -> PackedFloat64Array:
    var matrix: PackedFloat64Array = ecef_to_ned_matrix(latitude_deg, longitude_deg)
    return PackedFloat64Array([
        matrix[0] * delta_ecef[0] + matrix[1] * delta_ecef[1] + matrix[2] * delta_ecef[2],
        matrix[3] * delta_ecef[0] + matrix[4] * delta_ecef[1] + matrix[5] * delta_ecef[2],
        matrix[6] * delta_ecef[0] + matrix[7] * delta_ecef[1] + matrix[8] * delta_ecef[2]
    ])

## The local render frame is ENU-like: +X east, +Y up, -Z north.
## This first-order geodetic mapping is stable for the current ~17 km island area.
static func local_enu_to_geodetic(origin_lat_deg: float, origin_lon_deg: float, east_m: float, north_m: float, up_m: float = 0.0) -> Dictionary:
    var latitude: float = deg_to_rad(origin_lat_deg)
    var n_radius: float = prime_vertical_radius(latitude)
    var m_radius: float = meridian_radius(latitude)
    var target_latitude: float = latitude + north_m / (m_radius + up_m)
    var cos_lat: float = maxf(absf(cos(latitude)), 1.0e-10)
    var target_longitude: float = deg_to_rad(origin_lon_deg) + east_m / ((n_radius + up_m) * cos_lat)
    return {
        "latitude_deg": rad_to_deg(target_latitude),
        "longitude_deg": rad_to_deg(wrapf(target_longitude, -PI, PI)),
        "height_m": up_m
    }

static func geodetic_to_local_enu(origin_lat_deg: float, origin_lon_deg: float, latitude_deg: float, longitude_deg: float, height_m: float = 0.0) -> Vector3:
    var origin_lat: float = deg_to_rad(origin_lat_deg)
    var target_lat: float = deg_to_rad(latitude_deg)
    var target_lon: float = deg_to_rad(longitude_deg)
    var delta_lon: float = wrapf(target_lon - deg_to_rad(origin_lon_deg), -PI, PI)
    var east: float = delta_lon * (prime_vertical_radius(origin_lat) + height_m) * cos(origin_lat)
    var north: float = (target_lat - origin_lat) * (meridian_radius(origin_lat) + height_m)
    return Vector3(east, height_m, -north)

static func normal_gravity(latitude_deg: float, height_m: float = 0.0) -> float:
    var latitude: float = deg_to_rad(latitude_deg)
    var sin_lat: float = sin(latitude)
    var sin2: float = sin_lat * sin_lat
    var gamma_surface: float = GAMMA_E * (1.0 + K_G * sin2) / sqrt(1.0 - E2 * sin2)
    var height_factor: float = 1.0 - (2.0 / A) * (1.0 + F + M_G - 2.0 * F * sin2) * height_m + 3.0 * height_m * height_m / (A * A)
    return gamma_surface * height_factor

## J2 gravitational attraction plus centrifugal acceleration, in ECEF.
static func effective_gravity_ecef(position_ecef: PackedFloat64Array) -> PackedFloat64Array:
    assert(position_ecef.size() == 3, "ECEF position must contain x, y and z.")
    var x: float = position_ecef[0]
    var y: float = position_ecef[1]
    var z: float = position_ecef[2]
    var radius_sq: float = x * x + y * y + z * z
    var radius: float = sqrt(radius_sq)
    var z_ratio_sq: float = z * z / radius_sq
    var a_over_r_sq: float = (A / radius) * (A / radius)
    var common: float = 1.5 * J2 * a_over_r_sq
    var r3: float = radius_sq * radius
    var gx: float = -GM * x / r3 * (1.0 + common * (1.0 - 5.0 * z_ratio_sq)) + OMEGA_E * OMEGA_E * x
    var gy: float = -GM * y / r3 * (1.0 + common * (1.0 - 5.0 * z_ratio_sq)) + OMEGA_E * OMEGA_E * y
    var gz: float = -GM * z / r3 * (1.0 + common * (3.0 - 5.0 * z_ratio_sq))
    return PackedFloat64Array([gx, gy, gz])

static func julian_date_from_unix(unix_seconds: float) -> float:
    return 2440587.5 + unix_seconds / 86400.0

static func solar_position_from_unix(unix_seconds: float, latitude_deg: float, longitude_deg: float) -> Dictionary:
    var jd: float = julian_date_from_unix(unix_seconds)
    var days_since_j2000: float = jd - 2451545.0
    var mean_longitude: float = deg_to_rad(fposmod(280.460 + 0.9856474 * days_since_j2000, 360.0))
    var mean_anomaly: float = deg_to_rad(fposmod(357.528 + 0.9856003 * days_since_j2000, 360.0))
    var ecliptic_longitude: float = mean_longitude + deg_to_rad(1.915) * sin(mean_anomaly) + deg_to_rad(0.020) * sin(2.0 * mean_anomaly)
    var obliquity: float = deg_to_rad(23.439 - 0.0000004 * days_since_j2000)
    var right_ascension: float = atan2(cos(obliquity) * sin(ecliptic_longitude), cos(ecliptic_longitude))
    var declination: float = asin(clampf(sin(obliquity) * sin(ecliptic_longitude), -1.0, 1.0))
    var gmst_deg: float = fposmod(280.46061837 + 360.98564736629 * days_since_j2000, 360.0)
    var hour_angle: float = deg_to_rad(gmst_deg + longitude_deg) - right_ascension
    var latitude: float = deg_to_rad(latitude_deg)
    var sin_elevation: float = sin(latitude) * sin(declination) + cos(latitude) * cos(declination) * cos(hour_angle)
    var elevation: float = asin(clampf(sin_elevation, -1.0, 1.0))
    var azimuth: float = atan2(
        -sin(hour_angle) * cos(declination),
        cos(latitude) * sin(declination) - sin(latitude) * cos(declination) * cos(hour_angle)
    )
    return {
        "elevation_deg": rad_to_deg(elevation),
        "azimuth_deg": fposmod(rad_to_deg(azimuth), 360.0),
        "declination_deg": rad_to_deg(declination),
        "right_ascension_deg": fposmod(rad_to_deg(right_ascension), 360.0),
        "julian_date": jd
    }


## Section 16.4: geometric / refracted horizon distance and visible dip.
static func horizon_distance_m(eye_height_m: float, refraction_factor: float = 1.13) -> float:
    var height: float = maxf(eye_height_m, 0.0)
    var radius: float = MEAN_RADIUS * clampf(refraction_factor, 1.0, 1.25)
    return sqrt(height * (2.0 * radius + height))

static func horizon_distance_two_heights_m(eye_height_m: float, target_height_m: float, refraction_factor: float = 1.13) -> float:
    return horizon_distance_m(eye_height_m, refraction_factor) + horizon_distance_m(target_height_m, refraction_factor)

static func horizon_dip_deg(eye_height_m: float, refraction_factor: float = 1.13) -> float:
    var height: float = maxf(eye_height_m, 0.0)
    var radius: float = MEAN_RADIUS * clampf(refraction_factor, 1.0, 1.25)
    if height <= 0.0:
        return 0.0
    return rad_to_deg(acos(clampf(radius / (radius + height), -1.0, 1.0)))

static func atmospheric_refraction_arcmin(apparent_altitude_deg: float) -> float:
    var altitude: float = clampf(apparent_altitude_deg, -1.0, 89.9)
    var argument: float = deg_to_rad(altitude + 10.3 / (altitude + 5.11))
    var tangent: float = tan(argument)
    if absf(tangent) < 1.0e-8:
        return 0.0
    return 1.02 / tangent
