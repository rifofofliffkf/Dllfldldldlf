extends RefCounted
class_name SimulationClock
## Simulated UTC advances 32x: 24 in-game hours per 45 real minutes.

const REAL_SECONDS_PER_GAME_DAY: float = 2700.0
const GAME_SECONDS_PER_REAL_SECOND: float = 86400.0 / REAL_SECONDS_PER_GAME_DAY

var unix_time_utc: float = 0.0
var is_started: bool = false
var is_paused: bool = false

func start(start_unix_utc: float = -1.0) -> void:
    if start_unix_utc >= 0.0:
        unix_time_utc = start_unix_utc
    else:
        unix_time_utc = Time.get_unix_time_from_system()
    is_started = true
    is_paused = false

func advance(real_delta_seconds: float) -> void:
    if not is_started or is_paused:
        return
    if real_delta_seconds <= 0.0:
        return
    unix_time_utc += real_delta_seconds * GAME_SECONDS_PER_REAL_SECOND

func set_paused(paused: bool) -> void:
    is_paused = paused

func get_julian_date() -> float:
    return EarthModel.julian_date_from_unix(unix_time_utc)

func get_utc_datetime() -> Dictionary:
    return Time.get_datetime_dict_from_unix_time(int(floor(unix_time_utc)))

## Local mean solar time follows longitude as specified in section 16.5.
func get_local_solar_datetime(longitude_deg: float) -> Dictionary:
    var local_unix: float = unix_time_utc + longitude_deg * 240.0
    return Time.get_datetime_dict_from_unix_time(int(floor(local_unix)))

func get_local_solar_time_text(longitude_deg: float, include_date: bool = false) -> String:
    var value: Dictionary = get_local_solar_datetime(longitude_deg)
    var time_text: String = "%02d:%02d:%02d" % [int(value["hour"]), int(value["minute"]), int(value["second"])]
    if not include_date:
        return time_text
    return "%04d-%02d-%02d %s" % [int(value["year"]), int(value["month"]), int(value["day"]), time_text]

func get_decimal_year() -> float:
    var value: Dictionary = get_utc_datetime()
    var year: int = int(value["year"])
    var start_unix: float = Time.get_unix_time_from_datetime_dict({"year": year, "month": 1, "day": 1, "hour": 0, "minute": 0, "second": 0})
    var next_unix: float = Time.get_unix_time_from_datetime_dict({"year": year + 1, "month": 1, "day": 1, "hour": 0, "minute": 0, "second": 0})
    return float(year) + (unix_time_utc - start_unix) / (next_unix - start_unix)
