extends SceneTree

const Earth = preload("res://scripts/earth_model.gd")
const Atmosphere = preload("res://scripts/atmosphere_model.gd")
const Clock = preload("res://scripts/simulation_clock.gd")
const Navigation = preload("res://scripts/navigation_model.gd")
const Weather = preload("res://scripts/weather_model.gd")
const FlightDynamics = preload("res://scripts/flight_dynamics.gd")
const PlaneSpecScript = preload("res://scripts/plane_spec.gd")
const Magnetic = preload("res://scripts/magnetic_model.gd")
const LandingGear = preload("res://scripts/landing_gear_model.gd")
const PerformanceMath = preload("res://scripts/performance_model.gd")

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
    _test_navigation()
    _test_weather()
    _test_flight_dynamics()
    _test_magnetic_model()
    _test_landing_gear()
    _test_terrain_penetration_guard()
    _test_horizon_geometry()
    _test_radio_navigation()
    _test_performance_equations()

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


func _test_navigation() -> void:
    var one_degree: Dictionary = Navigation.vincenty_inverse(0.0, 0.0, 0.0, 1.0)
    _expect(bool(one_degree["converged"]), "Vincenty inverse failed to converge")
    _expect(absf(float(one_degree["distance_m"]) - 111319.4908) < 0.02, "Vincenty WGS84 distance mismatch")
    _expect(absf(float(one_degree["initial_bearing_deg"]) - 90.0) < 1.0e-6, "Vincenty bearing mismatch")
    var destination: Dictionary = Navigation.great_circle_destination(32.0, -40.0, 90.0, 10000.0)
    var inverse: Dictionary = Navigation.great_circle_inverse(32.0, -40.0, float(destination["latitude_deg"]), float(destination["longitude_deg"]))
    _expect(absf(float(inverse["distance_m"]) - 10000.0) < 0.01, "Great-circle direct/inverse distance mismatch")
    _expect(absf(Navigation.dme_slant_range_m(3000.0, 4000.0) - 5000.0) < 1.0e-6, "DME slant range mismatch")

func _test_weather() -> void:
    var weather = Weather.new(123456)
    weather.set_preset(Weather.Preset.STORM)
    _expect(weather.qnh_pa < 100000.0 and weather.wind_speed_ms > 15.0, "Storm preset was not applied")
    var wind: Vector3 = weather.update(0.02, 100.0, 55.0, 32.0, 10.0)
    _expect(wind.length() < 100.0, "Weather model produced implausible wind")
    _expect(float(weather.get_atmosphere_settings()["relative_humidity"]) > 0.8, "Storm humidity preset mismatch")

func _test_flight_dynamics() -> void:
    var spec = PlaneSpecScript.new()
    var controls := {"elevator": 0.0, "aileron": 0.0, "rudder": 0.0, "flaps": 0.0, "gear_down": true, "airbrake": false, "throttle": 0.6}
    var state: Dictionary = FlightDynamics.calculate(spec, Vector3(50.0, 0.0, 2.0), Vector3.ZERO, 1.225, 340.0, controls, 1.0, 0.0, 0.0, 1.0 / 60.0, 100.0)
    _expect(float(state["lift_n"]) > 0.0, "Positive alpha must produce lift")
    _expect(float(state["drag_n"]) > 0.0, "Aerodynamic drag must be positive")
    _expect(float(state["engine_thrust_n"]) > 0.0, "Prop engine did not produce thrust")
    _expect((state["force_body"] as Vector3).length() < 100000.0, "Flight dynamics produced unbounded force")
    spec.max_positive_g = 2.0
    var limited: Dictionary = FlightDynamics.calculate(spec, Vector3(100.0, 0.0, 10.0), Vector3.ZERO, 1.225, 340.0, controls, 1.0, 0.0, 0.0, 1.0 / 120.0, 100.0, spec.mass_kg)
    _expect(float(limited["lift_n"]) <= spec.mass_kg * 9.80665 * 2.0 + 1.0, "Positive structural G limit was exceeded")
    var near_ground: Dictionary = FlightDynamics.calculate(spec, Vector3(45.0, 0.0, 8.0), Vector3.ZERO, 1.225, 340.0, controls, 1.0, 0.0, 0.0, 1.0 / 120.0, 0.1, spec.mass_kg)
    _expect(float(near_ground["lift_n"]) <= spec.mass_kg * 9.80665 * 2.0 + 1.0, "Ground effect exceeded structural G limit")
    var stopped: Dictionary = FlightDynamics.calculate(spec, Vector3(40.0, 0.0, 0.0), Vector3.ZERO, 1.225, 340.0, {"throttle": 1.0, "engine_enabled": false}, 1.0, 0.0, 0.0, 1.0 / 120.0, 100.0)
    _expect(float(stopped["engine_thrust_n"]) < 1.0, "Engine produced thrust with fuel supply disabled")

func _test_magnetic_model() -> void:
    var magnetic = Magnetic.new()
    _expect(magnetic.load_coefficients("res://data/WMM.COF"), "WMM coefficient file failed to load")
    var field: Dictionary = magnetic.calculate(32.0, -40.0, 0.0, 2026.0)
    _expect(bool(field.get("valid", false)), "WMM field calculation failed")
    _expect(float(field.get("total_nt", 0.0)) > 20000.0 and float(field.get("total_nt", 0.0)) < 70000.0, "WMM total field outside Earth range")
    _expect(absf(float(field.get("declination_deg", 999.0))) < 45.0, "WMM declination outside plausible range")


func _test_landing_gear() -> void:
    var static_contact: Dictionary = LandingGear.calculate_contact(
        Vector3(0.0, 0.20, 0.0), 0.0, Vector3.ZERO,
        Vector3(0.0, 0.0, -1.0), Vector3.RIGHT,
        0.30, 0.0, 80000.0, 5000.0, 0.8, 0.02, false, 1.0 / 120.0
    )
    _expect(bool(static_contact["contact"]), "Landing gear failed to detect compressed wheel contact")
    _expect(absf(float(static_contact["normal_force_n"]) - 8000.0) < 1.0, "Oleo static spring force mismatch")
    var braking_contact: Dictionary = LandingGear.calculate_contact(
        Vector3(0.0, 0.20, 0.0), 0.0, Vector3(12.0, 0.0, -2.0),
        Vector3(0.0, 0.0, -1.0), Vector3.RIGHT,
        0.30, 0.10, 80000.0, 5000.0, 0.8, 0.02, true, 1.0 / 120.0
    )
    var total_tire_force: float = Vector2(
        float(braking_contact["longitudinal_force_n"]),
        float(braking_contact["lateral_force_n"])
    ).length()
    _expect(total_tire_force <= float(braking_contact["normal_force_n"]) * 0.8 + 0.01, "Tire friction circle was exceeded")
    _expect(absf(LandingGear.radar_altitude(125.0, 37.0) - 88.0) < 1.0e-6, "Radar altitude calculation mismatch")
    var slope_normal := Vector3(-0.2, 0.98, 0.0).normalized()
    var slope_contact: Dictionary = LandingGear.calculate_contact(
        Vector3(0.0, 0.25, 0.0), 0.0, Vector3.ZERO,
        Vector3(0.0, 0.0, -1.0), Vector3.RIGHT,
        0.30, 0.0, 80000.0, 5000.0, 0.8, 0.02, false, 1.0 / 120.0, slope_normal
    )
    var slope_force: Vector3 = slope_contact["force_world"]
    _expect(slope_force.x < 0.0, "Landing gear normal force ignored the terrain slope")
    _expect(slope_force.normalized().dot(slope_normal) > 0.99, "Static tire force on slope was not normal to the surface")


func _test_terrain_penetration_guard() -> void:
    _expect(absf(LandingGear.terrain_penetration_correction(0.20)) < 1.0e-9, "Terrain guard moved an aircraft above the surface")
    _expect(absf(LandingGear.terrain_penetration_correction(-0.005)) < 1.0e-9, "Terrain guard reacted to harmless solver noise")
    _expect(absf(LandingGear.terrain_penetration_correction(-1.25) - 1.31) < 1.0e-6, "Terrain guard did not restore a deeply penetrating aircraft")
    _expect(absf(LandingGear.terrain_penetration_correction(-0.40, 0.10) - 0.50) < 1.0e-6, "Terrain guard skin distance was not applied")

func _test_horizon_geometry() -> void:
    var horizon_2m: float = Earth.horizon_distance_m(2.0, 1.0)
    _expect(horizon_2m > 5000.0 and horizon_2m < 5100.0, "Geometric horizon distance at 2 m is incorrect")
    var refracted_horizon: float = Earth.horizon_distance_m(2.0, 1.13)
    _expect(refracted_horizon > horizon_2m, "Atmospheric refraction should extend the horizon")
    _expect(Earth.horizon_distance_two_heights_m(2.0, 100.0) > refracted_horizon, "Target height did not extend the visible horizon")
    _expect(Earth.horizon_dip_deg(2.0, 1.0) > 0.0, "Horizon dip should be positive above sea level")
    _expect(Earth.atmospheric_refraction_arcmin(0.0) > 20.0, "Near-horizon refraction magnitude is implausible")

func _test_radio_navigation() -> void:
    var vor: Dictionary = Navigation.vor_radial_and_deviation(0.0, 0.0, 0.0, 1.0, 90.0)
    _expect(absf(float(vor["radial_deg"]) - 90.0) < 0.1, "VOR radial calculation mismatch")
    _expect(absf(float(vor["deviation_deg"])) < 0.1, "VOR selected radial deviation mismatch")
    var adf: Dictionary = Navigation.ndb_relative_bearing(0.0, 0.0, 0.0, 0.0, 1.0)
    _expect(absf(float(adf["relative_bearing_deg"]) - 90.0) < 0.1, "NDB relative bearing calculation mismatch")


func _test_performance_equations() -> void:
    var stall: float = PerformanceMath.stall_speed_ms(1000.0, 1.225, 16.0, 1.6)
    _expect(absf(stall - 25.01) < 0.1, "Stall speed equation mismatch")
    var stall_at_two_g: float = PerformanceMath.stall_speed_ms(1000.0, 1.225, 16.0, 1.6, 2.0)
    _expect(absf(stall_at_two_g / stall - sqrt(2.0)) < 1.0e-6, "Stall speed must scale with square root of load factor")
    _expect(absf(PerformanceMath.coordinated_turn_load_factor(60.0) - 2.0) < 1.0e-6, "60-degree bank load factor mismatch")
    _expect(PerformanceMath.coordinated_turn_rate_rad_s(9.80665, 100.0, 30.0) > 0.0, "Coordinated turn rate must be positive")
    _expect(absf(PerformanceMath.coordinated_turn_radius_m(100.0, 9.80665, 60.0) - 588.68) < 1.0, "Coordinated turn radius mismatch")
    _expect(absf(PerformanceMath.maximum_lift_to_drag(0.03, 0.05) - 12.9099) < 0.01, "Maximum L/D equation mismatch")
    _expect(PerformanceMath.best_glide_speed_ms(1000.0, 1.225, 16.0, 0.03, 0.05) > stall, "Best glide speed should be above stall speed")
    _expect(PerformanceMath.breguet_jet_range_m(10000.0, 8000.0, 120.0, 15.0, 1.7e-5) > 0.0, "Jet Breguet range must be positive")
    _expect(PerformanceMath.breguet_prop_range_m(10000.0, 8000.0, 0.82, 14.0, 4.6e-8) > 0.0, "Prop Breguet range must be positive")
