extends SceneTree

const Earth = preload("res://scripts/earth_model.gd")
const Atmosphere = preload("res://scripts/atmosphere_model.gd")
const Clock = preload("res://scripts/simulation_clock.gd")

var failures: int = 0

func _initialize() -> void:
    _run_tests()
    if failures == 0:
        print("ENVIRONMENT TESTS: all passed")
        quit(0)
    else:
        printerr("ENVIRONMENT TESTS: %d failure(s)" % failures)
        quit(1)

func _run_tests() -> void:
    _test_wgs84_round_trip()
    _test_local_archipelago_projection()
    _test_normal_gravity()
    _test_effective_gravity()
    _test_standard_atmosphere()
    _test_humid_air()
    _test_accelerated_clock()
    _test_solar_ephemeris()

func _expect(condition: bool, message: String) -> void:
    if not condition:
        failures += 1
        printerr("TEST FAILURE: " + message)

func _test_wgs84_round_trip() -> void:
    var original_lat: float = 32.0
    var original_lon: float = -40.0
    var original_height: float = 1437.25
    var ecef: PackedFloat64Array = Earth.geodetic_to_ecef(original_lat, original_lon, original_height)
    var restored: Dictionary = Earth.ecef_to_geodetic(ecef)
    _expect(absf(float(restored["latitude_deg"]) - original_lat) < 1.0e-9, "WGS84 latitude round-trip failed")
    _expect(absf(float(restored["longitude_deg"]) - original_lon) < 1.0e-9, "WGS84 longitude round-trip failed")
    _expect(absf(float(restored["height_m"]) - original_height) < 1.0e-3, "WGS84 height round-trip exceeded 1 mm")

    var pole_ecef: PackedFloat64Array = Earth.geodetic_to_ecef(90.0, -40.0, 100.0)
    var pole_geo: Dictionary = Earth.ecef_to_geodetic(pole_ecef)
    _expect(absf(float(pole_geo["latitude_deg"]) - 90.0) < 1.0e-8, "WGS84 north pole conversion failed")

func _test_local_archipelago_projection() -> void:
    var point: Dictionary = Earth.local_enu_to_geodetic(32.0, -40.0, 4200.0, 3100.0, 250.0)
    var restored: Vector3 = Earth.geodetic_to_local_enu(
        32.0, -40.0,
        float(point["latitude_deg"]),
        float(point["longitude_deg"]),
        float(point["height_m"])
    )
    _expect(restored.distance_to(Vector3(4200.0, 250.0, -3100.0)) < 0.25, "WGS84 local island projection exceeded 25 cm")

func _test_normal_gravity() -> void:
    _expect(absf(Earth.normal_gravity(0.0) - 9.7803253359) < 1.0e-8, "Equatorial normal gravity mismatch")
    _expect(absf(Earth.normal_gravity(45.0) - 9.80620) < 3.0e-6, "45-degree normal gravity mismatch")
    _expect(absf(Earth.normal_gravity(90.0) - 9.8321849378) < 1.0e-8, "Polar normal gravity mismatch")
    var above_sea: float = Earth.normal_gravity(32.0, 10000.0)
    _expect(above_sea < Earth.normal_gravity(32.0), "Gravity must decrease with altitude")

func _test_effective_gravity() -> void:
    var ecef: PackedFloat64Array = Earth.geodetic_to_ecef(0.0, 0.0, 0.0)
    var gravity: PackedFloat64Array = Earth.effective_gravity_ecef(ecef)
    var magnitude: float = sqrt(gravity[0] * gravity[0] + gravity[1] * gravity[1] + gravity[2] * gravity[2])
    _expect(absf(magnitude - 9.7803) < 0.002, "J2 plus centrifugal gravity does not match equatorial magnitude")

func _test_standard_atmosphere() -> void:
    var sea_level: Dictionary = Atmosphere.calculate(0.0, 101325.0, 0.0, 0.0)
    _expect(absf(float(sea_level["temperature_k"]) - 288.15) < 1.0e-8, "ISA sea-level temperature mismatch")
    _expect(absf(float(sea_level["pressure_pa"]) - 101325.0) < 1.0e-4, "ISA sea-level pressure mismatch")
    _expect(absf(float(sea_level["density_kg_m3"]) - 1.225) < 0.001, "ISA sea-level density mismatch")

    var geometric_11km: float = Atmosphere.GEOPOTENTIAL_RADIUS * 11000.0 / (Atmosphere.GEOPOTENTIAL_RADIUS - 11000.0)
    var tropopause: Dictionary = Atmosphere.calculate(geometric_11km, 101325.0, 0.0, 0.0)
    _expect(absf(float(tropopause["temperature_k"]) - 216.65) < 0.01, "ISA 11 km temperature mismatch")
    _expect(absf(float(tropopause["pressure_pa"]) - 22632.06) < 1.0, "ISA 11 km pressure mismatch")

func _test_humid_air() -> void:
    var dry: Dictionary = Atmosphere.calculate(0.0, 101325.0, 0.0, 0.0)
    var humid: Dictionary = Atmosphere.calculate(0.0, 101325.0, 0.0, 1.0)
    _expect(float(humid["density_kg_m3"]) < float(dry["density_kg_m3"]), "Water vapour must reduce air density at equal pressure and temperature")
    var air_data: Dictionary = Atmosphere.calculate(2000.0, 100800.0, 8.0, 0.65, 72.0, 1.5)
    _expect(float(air_data["mach"]) > 0.0, "Mach calculation failed")
    _expect(float(air_data["dynamic_pressure_pa"]) > 0.0, "Dynamic pressure calculation failed")
    _expect(float(air_data["reynolds_number"]) > 0.0, "Reynolds number calculation failed")

func _test_accelerated_clock() -> void:
    var clock = Clock.new()
    clock.start(86400.0)
    clock.advance(2700.0)
    _expect(absf(clock.unix_time_utc - 172800.0) < 0.01, "24 in-game hours must equal 45 real minutes")
    var local_time: Dictionary = clock.get_local_solar_datetime(-40.0)
    _expect(int(local_time["hour"]) == 21 and int(local_time["minute"]) == 20, "Solar time at 40 W must be UTC minus 2 h 40 min")

func _test_solar_ephemeris() -> void:
    var solar: Dictionary = Earth.solar_position_from_unix(1742472000.0, 32.0, -40.0)
    var elevation: float = float(solar["elevation_deg"])
    var azimuth: float = float(solar["azimuth_deg"])
    _expect(elevation >= -90.0 and elevation <= 90.0, "Solar elevation out of range")
    _expect(azimuth >= 0.0 and azimuth < 360.0, "Solar azimuth out of range")
