extends RefCounted
class_name MagneticModel
## NOAA WMM-2025 spherical-harmonic geomagnetic field, degree/order 12.
## WMM.COF is a small offline coefficient file; altitude is WGS84 ellipsoid height.

const MAX_ORDER: int = 12
const REFERENCE_RADIUS_M: float = 6371200.0
const WGS84_A: float = 6378137.0
const WGS84_F: float = 1.0 / 298.257223563
const WGS84_E2: float = WGS84_F * (2.0 - WGS84_F)

var epoch: float = 2025.0
var coefficients: Array[Dictionary] = []
var is_loaded: bool = false

func load_coefficients(path: String = "res://data/WMM.COF") -> bool:
    coefficients.clear()
    var file := FileAccess.open(path, FileAccess.READ)
    if file == null:
        is_loaded = false
        return false
    var header: PackedStringArray = file.get_line().strip_edges().split(" ", false)
    if header.size() > 0:
        epoch = float(header[0])
    while not file.eof_reached():
        var line: String = file.get_line().strip_edges()
        if line.is_empty():
            continue
        var fields: PackedStringArray = line.split(" ", false)
        if fields.size() < 6:
            continue
        var n: int = int(fields[0])
        var m: int = int(fields[1])
        if n < 1 or n > MAX_ORDER:
            break
        coefficients.append({
            "n": n, "m": m,
            "g": float(fields[2]), "h": float(fields[3]),
            "dg": float(fields[4]), "dh": float(fields[5])
        })
    file.close()
    is_loaded = coefficients.size() == 90
    return is_loaded

static func _factorial_ratio(numerator_n: int, denominator_n: int) -> float:
    var value: float = 1.0
    for i in range(numerator_n + 1, denominator_n + 1):
        value /= float(i)
    return value

func calculate(latitude_deg: float, longitude_deg: float, height_m: float, decimal_year: float) -> Dictionary:
    if not is_loaded:
        return {"valid": false, "error": "WMM coefficients are not loaded."}
    var latitude: float = deg_to_rad(clampf(latitude_deg, -90.0, 90.0))
    var longitude: float = deg_to_rad(wrapf(longitude_deg, -180.0, 180.0))
    var sin_lat: float = sin(latitude)
    var cos_lat: float = cos(latitude)
    var n_radius: float = WGS84_A / sqrt(1.0 - WGS84_E2 * sin_lat * sin_lat)
    var x_ecef: float = (n_radius + height_m) * cos_lat
    var z_ecef: float = (n_radius * (1.0 - WGS84_E2) + height_m) * sin_lat
    var radius: float = sqrt(x_ecef * x_ecef + z_ecef * z_ecef)
    var geocentric_lat: float = atan2(z_ecef, x_ecef)
    var colatitude: float = PI * 0.5 - geocentric_lat
    var sin_theta: float = maxf(absf(sin(colatitude)), 1.0e-10)
    var cos_theta: float = cos(colatitude)
    var delta: float = latitude - geocentric_lat

    var p: Array = []
    var dp: Array = []
    for row_index in range(MAX_ORDER + 1):
        var row: Array = []
        var drow: Array = []
        row.resize(MAX_ORDER + 1)
        drow.resize(MAX_ORDER + 1)
        for col_index in range(MAX_ORDER + 1):
            row[col_index] = 0.0
            drow[col_index] = 0.0
        p.append(row)
        dp.append(drow)
    p[0][0] = 1.0

    # Unnormalized associated Legendre functions and theta derivatives.
    for n in range(1, MAX_ORDER + 1):
        for m in range(0, n + 1):
            if n == m:
                var multiplier: float = float(2 * n - 1)
                p[n][m] = multiplier * sin_theta * float(p[n - 1][m - 1])
                dp[n][m] = multiplier * (cos_theta * float(p[n - 1][m - 1]) + sin_theta * float(dp[n - 1][m - 1]))
            elif n == 1 and m == 0:
                p[n][m] = cos_theta
                dp[n][m] = -sin_theta
            else:
                var a: float = float(2 * n - 1) / float(n - m)
                var b: float = float(n + m - 1) / float(n - m)
                p[n][m] = cos_theta * a * float(p[n - 1][m]) - b * float(p[n - 2][m])
                dp[n][m] = -sin_theta * a * float(p[n - 1][m]) + cos_theta * a * float(dp[n - 1][m]) - b * float(dp[n - 2][m])

    var br: float = 0.0
    var bt: float = 0.0
    var bp: float = 0.0
    var altitude_scale: float = REFERENCE_RADIUS_M / maxf(radius, 1.0)
    var dt_year: float = decimal_year - epoch
    for coefficient in coefficients:
        var n: int = int(coefficient["n"])
        var m: int = int(coefficient["m"])
        var norm: float = sqrt((2.0 if m > 0 else 1.0) * _factorial_ratio(n - m, n + m))
        var legendre: float = float(p[n][m]) * norm
        var derivative: float = float(dp[n][m]) * norm
        var g: float = float(coefficient["g"]) + dt_year * float(coefficient["dg"])
        var h: float = float(coefficient["h"]) + dt_year * float(coefficient["dh"])
        var cos_m_lon: float = cos(float(m) * longitude)
        var sin_m_lon: float = sin(float(m) * longitude)
        var harmonic: float = g * cos_m_lon + h * sin_m_lon
        var longitude_derivative: float = g * sin_m_lon - h * cos_m_lon
        var radial_scale: float = pow(altitude_scale, n + 2)
        br += float(n + 1) * radial_scale * harmonic * legendre
        bt -= radial_scale * harmonic * derivative
        if m > 0:
            bp += radial_scale * float(m) * longitude_derivative * legendre / sin_theta

    # Convert geocentric spherical components to geodetic north/east/down.
    var north: float = -bt * cos(delta) - br * sin(delta)
    var east: float = bp
    var down: float = bt * sin(delta) - br * cos(delta)
    var horizontal: float = sqrt(north * north + east * east)
    var total: float = sqrt(horizontal * horizontal + down * down)
    var declination: float = rad_to_deg(atan2(east, north))
    var inclination: float = rad_to_deg(atan2(down, horizontal))
    return {
        "valid": true,
        "within_validity_period": decimal_year >= epoch and decimal_year < epoch + 5.0,
        "north_nt": north,
        "east_nt": east,
        "down_nt": down,
        "horizontal_nt": horizontal,
        "total_nt": total,
        "declination_deg": declination,
        "inclination_deg": inclination,
        "decimal_year": decimal_year
    }

static func magnetic_heading(true_heading_deg: float, declination_deg: float) -> float:
    return fposmod(true_heading_deg - declination_deg, 360.0)

static func compass_heading_from_body_field(field_body: Vector3) -> float:
    return fposmod(rad_to_deg(atan2(field_body.y, field_body.x)), 360.0)
