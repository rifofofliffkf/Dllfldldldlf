extends Node3D

const WorldScript = preload("res://scripts/world_builder.gd")
const AircraftScript = preload("res://scripts/aircraft.gd")
const FlightOverlayScript = preload("res://scripts/flight_overlay.gd")
const EarthModelScript = preload("res://scripts/earth_model.gd")
const WeatherModelScript = preload("res://scripts/weather_model.gd")
const MagneticModelScript = preload("res://scripts/magnetic_model.gd")
const NavigationModelScript = preload("res://scripts/navigation_model.gd")
const SimulationClockScript = preload("res://scripts/simulation_clock.gd")
const PLANE_FILES := [
    "res://resources/planes/trainer.tres",
    "res://resources/planes/sport.tres",
    "res://resources/planes/jet.tres",
    "res://resources/planes/turboprop.tres",
    "res://resources/planes/bush.tres",
    "res://resources/planes/glider.tres",
    "res://resources/planes/business_jet.tres",
    "res://resources/planes/regional.tres"
]
const SAVE_PATH := "user://aero_island.cfg"
const MAIN_START := Vector3(0, 36.61, 560)
const MAIN_RUNWAY_Y := 35.0

var world: WorldBuilder
var simulation_clock: SimulationClock
var weather_model: RefCounted
var magnetic_model: RefCounted
var navigation_model = NavigationModelScript
var time_label: Label
var aircraft: Aircraft
var camera: Camera3D
var camera_mode := 0
var is_flying := false
var is_paused := false
var selected_plane := 0
var selected_mode := 0
var auto_level := true
var control_scheme := 0
var sensitivity := 1.0
var invert_pitch := false
var mission_elapsed := 0.0
var mission_start_tick := 0.0
var mission_index := 0
var mission_points: Array[Vector3] = []
var mission_markers: Array[Node3D] = []
var day_mode := 0
var wind_level := 0
var throttle_slider: VSlider
var speed_label: Label
var altitude_label: Label
var vertical_label: Label
var heading_label: Label
var throttle_label: Label
var config_label: Label
var warning_label: Label
var status_label: Label
var menu_panel: PanelContainer
var pause_panel: PanelContainer
var hud_root: Control
var ui_root: Control
var buttons: Array[Button] = []
var touches := {}
var axis_touch_id := -1
var throttle_touch_id := -1
var axis_value := Vector2.ZERO
var gyro_enabled := false

func _ready() -> void:
    _load_settings()
    gyro_enabled = control_scheme == 1
    world = WorldScript.new()
    world.name = "IslandWorld"
    add_child(world)
    world.build_world()
    weather_model = WeatherModelScript.new(3204026)
    magnetic_model = MagneticModelScript.new()
    magnetic_model.load_coefficients("res://data/WMM.COF")
    simulation_clock = SimulationClockScript.new()
    simulation_clock.start()
    _update_world_time()
    _create_camera()
    _build_interface()
    _show_menu()

func _process(delta: float) -> void:
    if simulation_clock != null:
        simulation_clock.advance(delta)
        _update_world_time()

    if not is_flying or aircraft == null:
        return
    if is_paused:
        return
    mission_elapsed += delta
    _update_camera(delta)
    _update_hud()
    _update_mission()
    _check_landing_or_crash()
    if control_scheme == 1 and gyro_enabled:
        var gyro := Input.get_gyroscope()
        aircraft.pitch_input = clampf(gyro.x * sensitivity * 1.8, -1.0, 1.0)
        aircraft.roll_input = clampf(-gyro.y * sensitivity * 1.8, -1.0, 1.0)

func _update_world_time() -> void:
    if simulation_clock == null or world == null:
        return
    var solar_state: Dictionary = EarthModelScript.solar_position_from_unix(
        simulation_clock.unix_time_utc,
        world.get_origin_latitude_deg(),
        world.get_origin_longitude_deg()
    )
    world.update_solar_environment(solar_state)
    if time_label != null:
        time_label.text = "МЕСТНОЕ СОЛНЕЧНОЕ: " + simulation_clock.get_local_solar_time_text(world.get_origin_longitude_deg())

func _physics_process(_delta: float) -> void:
    if not is_flying or aircraft == null or is_paused:
        return
    var pitch := Input.get_axis("ui_down", "ui_up")
    var roll := Input.get_axis("ui_left", "ui_right")
    if axis_touch_id == -1:
        if control_scheme == 2:
            aircraft.pitch_input = -pitch * sensitivity
            aircraft.roll_input = roll * sensitivity
        elif control_scheme == 0:
            aircraft.pitch_input = -pitch * sensitivity
            aircraft.roll_input = roll * sensitivity
    if auto_level and control_scheme == 2 and absf(aircraft.roll_input) < 0.03:
        aircraft.roll_input = clampf(-aircraft.rotation.z * 1.8, -0.5, 0.5)
    if throttle_touch_id == -1 and Input.is_key_pressed(KEY_SHIFT):
        aircraft.throttle = minf(1.0, aircraft.throttle + 0.006)
    if throttle_touch_id == -1 and Input.is_key_pressed(KEY_CTRL):
        aircraft.throttle = maxf(0.0, aircraft.throttle - 0.006)

func _input(event: InputEvent) -> void:
    if not is_flying or aircraft == null or is_paused:
        return
    var viewport_size := get_viewport().get_visible_rect().size
    if event is InputEventScreenTouch:
        var touch := event as InputEventScreenTouch
        if touch.pressed:
            if touch.position.x > viewport_size.x * 0.56 and touch.position.x < viewport_size.x - 155.0 and touch.position.y > viewport_size.y * 0.47 and axis_touch_id == -1:
                axis_touch_id = touch.index
                _set_touch_axes(touch.position, viewport_size)
            elif touch.position.x < viewport_size.x * 0.30 and touch.position.y > viewport_size.y * 0.37 and throttle_touch_id == -1:
                throttle_touch_id = touch.index
                _set_touch_throttle(touch.position, viewport_size)
        else:
            if touch.index == axis_touch_id:
                axis_touch_id = -1
                axis_value = Vector2.ZERO
                aircraft.pitch_input = 0.0
                aircraft.roll_input = 0.0
                var overlay := hud_root.get_node_or_null("FlightOverlay") as FlightOverlay
                if overlay != null:
                    overlay.axes = Vector2.ZERO
                    overlay.queue_redraw()
            if touch.index == throttle_touch_id:
                throttle_touch_id = -1
    elif event is InputEventScreenDrag:
        var drag := event as InputEventScreenDrag
        if drag.index == axis_touch_id:
            _set_touch_axes(drag.position, viewport_size)
        elif drag.index == throttle_touch_id:
            _set_touch_throttle(drag.position, viewport_size)
    elif event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
        var motion := event as InputEventMouseMotion
        if motion.position.x > viewport_size.x * 0.56 and motion.position.x < viewport_size.x - 155.0 and motion.position.y > viewport_size.y * 0.47:
            _set_touch_axes(motion.position, viewport_size)

func _set_touch_axes(position: Vector2, viewport_size: Vector2) -> void:
    var center := Vector2(viewport_size.x * 0.80, viewport_size.y * 0.77)
    var radius := minf(viewport_size.x, viewport_size.y) * 0.20
    var v := (position - center) / maxf(radius, 1.0)
    axis_value = Vector2(clampf(v.x, -1.0, 1.0), clampf(v.y, -1.0, 1.0))
    var p := axis_value.y
    if invert_pitch:
        p = -p
    aircraft.pitch_input = -p * sensitivity
    aircraft.roll_input = axis_value.x * sensitivity
    var overlay := hud_root.get_node_or_null("FlightOverlay") as FlightOverlay
    if overlay != null:
        overlay.axes = axis_value
        overlay.queue_redraw()

func _set_touch_throttle(position: Vector2, viewport_size: Vector2) -> void:
    var top := viewport_size.y * 0.43
    var bottom := viewport_size.y * 0.88
    aircraft.throttle = clampf(1.0 - (position.y - top) / (bottom - top), 0.0, 1.0)

func _create_camera() -> void:
    camera = Camera3D.new()
    camera.name = "FlightCamera"
    camera.current = true
    camera.fov = 72.0
    add_child(camera)
    camera.global_position = Vector3(0, 48, 600)
    camera.look_at(Vector3(0, 38, 560), Vector3.UP)

func _build_interface() -> void:
    var canvas := CanvasLayer.new()
    canvas.layer = 10
    add_child(canvas)
    ui_root = Control.new()
    ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    ui_root.mouse_filter = Control.MOUSE_FILTER_PASS
    ui_root.process_mode = Node.PROCESS_MODE_ALWAYS
    canvas.add_child(ui_root)

    menu_panel = PanelContainer.new()
    menu_panel.set_anchors_preset(Control.PRESET_CENTER)
    menu_panel.position = Vector2(-280, -250)
    menu_panel.custom_minimum_size = Vector2(560, 500)
    menu_panel.size = Vector2(560, 500)
    ui_root.add_child(menu_panel)
    var menu_box := VBoxContainer.new()
    menu_box.add_theme_constant_override("separation", 12)
    menu_panel.add_child(menu_box)
    var title := Label.new()
    title.text = "AERO ISLAND"
    title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    title.add_theme_font_size_override("font_size", 34)
    menu_box.add_child(title)
    var subtitle := Label.new()
    subtitle.text = "Офлайн авиасимулятор · версия 0.4"
    subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    menu_box.add_child(subtitle)

    var plane_caption := Label.new()
    plane_caption.text = "Самолёт"
    menu_box.add_child(plane_caption)
    var plane_option := OptionButton.new()
    plane_option.name = "PlaneOption"
    plane_option.add_item("Учебный винтовой", 0)
    plane_option.add_item("Спортивный пилотажный", 1)
    plane_option.add_item("Лёгкий реактивный", 2)
    plane_option.add_item("Двухмоторный турбовинтовой", 3)
    plane_option.add_item("STOL / Бушкрафт", 4)
    plane_option.add_item("Планёр", 5)
    plane_option.add_item("Лёгкий бизнес-джет", 6)
    plane_option.add_item("Региональный авиалайнер", 7)
    plane_option.select(selected_plane)
    plane_option.item_selected.connect(_on_plane_selected)
    menu_box.add_child(plane_option)

    var weather_caption := Label.new()
    weather_caption.text = "Погода (работает офлайн)"
    menu_box.add_child(weather_caption)
    var weather_option := OptionButton.new()
    weather_option.add_item("Штиль", 0)
    weather_option.add_item("Ветер", 1)
    weather_option.add_item("Шторм", 2)
    weather_option.item_selected.connect(_on_weather_selected)
    menu_box.add_child(weather_option)

    var mode_caption := Label.new()
    mode_caption.text = "Режим полёта"
    menu_box.add_child(mode_caption)
    var mode_option := OptionButton.new()
    mode_option.name = "ModeOption"
    mode_option.add_item("Свободный полёт", 0)
    mode_option.select(0)
    selected_mode = 0
    mode_option.item_selected.connect(_on_mode_selected)
    menu_box.add_child(mode_option)

    var settings_button := Button.new()
    settings_button.text = "Настройки управления"
    settings_button.pressed.connect(_show_settings)
    menu_box.add_child(settings_button)

    var start_button := Button.new()
    start_button.text = "НАЧАТЬ ПОЛЁТ"
    start_button.custom_minimum_size = Vector2(0, 54)
    start_button.pressed.connect(_start_flight)
    menu_box.add_child(start_button)

    hud_root = Control.new()
    hud_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    hud_root.mouse_filter = Control.MOUSE_FILTER_PASS
    ui_root.add_child(hud_root)
    var flight_overlay := FlightOverlayScript.new()
    flight_overlay.name = "FlightOverlay"
    hud_root.add_child(flight_overlay)
    _build_hud()

    pause_panel = PanelContainer.new()
    pause_panel.set_anchors_preset(Control.PRESET_CENTER)
    pause_panel.position = Vector2(-190, -150)
    pause_panel.custom_minimum_size = Vector2(380, 300)
    pause_panel.size = Vector2(380, 300)
    pause_panel.hide()
    ui_root.add_child(pause_panel)
    var pause_box := VBoxContainer.new()
    pause_panel.add_child(pause_box)
    var pause_title := Label.new()
    pause_title.text = "ПАУЗА"
    pause_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    pause_title.add_theme_font_size_override("font_size", 28)
    pause_box.add_child(pause_title)
    var resume := Button.new()
    resume.text = "Продолжить"
    resume.pressed.connect(_resume_flight)
    pause_box.add_child(resume)
    var restart := Button.new()
    restart.text = "Перезапустить полёт"
    restart.pressed.connect(_restart_flight)
    pause_box.add_child(restart)
    var back := Button.new()
    back.text = "В меню"
    back.pressed.connect(_return_to_menu)
    pause_box.add_child(back)

func _build_hud() -> void:
    var info := PanelContainer.new()
    info.position = Vector2(16, 16)
    info.custom_minimum_size = Vector2(365, 238)
    info.size = Vector2(365, 238)
    hud_root.add_child(info)
    var info_box := VBoxContainer.new()
    info.add_child(info_box)
    speed_label = _add_hud_label(info_box, "СКОРОСТЬ: 0 км/ч")
    altitude_label = _add_hud_label(info_box, "ВЫСОТА: 0 м")
    vertical_label = _add_hud_label(info_box, "ВЕРТ. СКОРОСТЬ: 0 м/с")
    heading_label = _add_hud_label(info_box, "КУРС MAG: 000° · TRUE: 000°")
    var airdata_label := _add_hud_label(info_box, "MACH: 0.00 · QNH: 1013")
    airdata_label.name = "AirDataLabel"
    var navigation_label := _add_hud_label(info_box, "GPS: -- · ДО ДОМА: --")
    navigation_label.name = "NavigationLabel"
    throttle_label = _add_hud_label(info_box, "ГАЗ: 0%")
    config_label = _add_hud_label(info_box, "ШАССИ: ВЫПУЩЕНЫ · ЗАКРЫЛКИ: 0")
    time_label = _add_hud_label(info_box, "МЕСТНОЕ СОЛНЕЧНОЕ: --:--:--")

    warning_label = Label.new()
    warning_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
    warning_label.position = Vector2(-220, 22)
    warning_label.custom_minimum_size = Vector2(440, 42)
    warning_label.size = Vector2(440, 42)
    warning_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    warning_label.add_theme_font_size_override("font_size", 22)
    warning_label.add_theme_color_override("font_color", Color(1.0, 0.25, 0.12))
    hud_root.add_child(warning_label)

    status_label = Label.new()
    status_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
    status_label.position = Vector2(-260, 66)
    status_label.custom_minimum_size = Vector2(520, 35)
    status_label.size = Vector2(520, 35)
    status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    status_label.add_theme_font_size_override("font_size", 18)
    hud_root.add_child(status_label)

    throttle_slider = VSlider.new()
    throttle_slider.min_value = 0.0
    throttle_slider.max_value = 1.0
    throttle_slider.step = 0.01
    throttle_slider.value = 0.45
    throttle_slider.position = Vector2(28, 330)
    throttle_slider.size = Vector2(54, 240)
    throttle_slider.value_changed.connect(_on_throttle_slider)
    hud_root.add_child(throttle_slider)
    var throttle_caption := Label.new()
    throttle_caption.text = "ГАЗ"
    throttle_caption.position = Vector2(27, 295)
    throttle_caption.size = Vector2(60, 32)
    throttle_caption.add_theme_font_size_override("font_size", 20)
    hud_root.add_child(throttle_caption)

    _add_flight_button("КАМЕРА", Vector2(-142, -184), _cycle_camera)
    _add_flight_button("ШАССИ", Vector2(-142, -132), _toggle_gear)
    _add_flight_button("ЗАКРЫЛКИ", Vector2(-142, -80), _toggle_flaps)
    _add_flight_button("ТОРМОЗ", Vector2(-142, -28), _toggle_brake)
    _add_flight_button("ПАУЗА", Vector2(-142, 24), _pause_flight)

func _add_hud_label(parent: Control, text_value: String) -> Label:
    var label := Label.new()
    label.text = text_value
    label.add_theme_font_size_override("font_size", 18)
    parent.add_child(label)
    return label

func _add_flight_button(text_value: String, offset: Vector2, callback: Callable) -> void:
    var button := Button.new()
    button.text = text_value
    button.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
    button.position = offset
    button.custom_minimum_size = Vector2(132, 46)
    button.size = Vector2(132, 46)
    button.pressed.connect(callback)
    hud_root.add_child(button)
    buttons.append(button)

func _show_menu() -> void:
    if simulation_clock != null:
        simulation_clock.set_paused(false)
    menu_panel.show()
    hud_root.hide()
    pause_panel.hide()
    is_flying = false
    is_paused = false
    if aircraft != null:
        aircraft.queue_free()
        aircraft = null
    for marker in mission_markers:
        marker.queue_free()
    mission_markers.clear()
    camera.current = true

func _start_flight() -> void:
    if aircraft != null:
        aircraft.queue_free()
    var spec := load(PLANE_FILES[selected_plane]) as PlaneSpec
    aircraft = AircraftScript.new()
    aircraft.name = "PlayerAircraft"
    aircraft.setup(spec)
    aircraft.configure_environment(world, weather_model, magnetic_model)
    aircraft.body_entered.connect(_on_aircraft_body_entered)
    add_child(aircraft)
    aircraft.global_position = MAIN_START
    aircraft.rotation = Vector3.ZERO
    aircraft.linear_velocity = Vector3.ZERO
    aircraft.angular_velocity = Vector3.ZERO
    aircraft.throttle = 0.58
    if simulation_clock != null:
        simulation_clock.set_paused(false)
    camera_mode = 0
    is_flying = true
    is_paused = false
    mission_elapsed = 0.0
    mission_start_tick = Time.get_ticks_msec() / 1000.0
    mission_index = 0
    menu_panel.hide()
    pause_panel.hide()
    hud_root.show()
    _setup_mission()
    _update_camera(0.0)
    status_label.text = "Полоса 09 · основной аэродром"
    get_viewport().set_input_as_handled()

func _setup_mission() -> void:
    for marker in mission_markers:
        marker.queue_free()
    mission_markers.clear()
    mission_points.clear()
    if selected_mode == 2:
        mission_points = [Vector3(0, 105, -450), Vector3(650, 180, -1250), Vector3(-700, 225, -2200), Vector3(0, 150, -3100)]
        for point in mission_points:
            _create_ring(point)
    elif selected_mode == 3:
        mission_points = [Vector3(2200, _small_runway_altitude(), -650), Vector3(0, MAIN_RUNWAY_Y + 8, 0)]
        for point in mission_points:
            _create_route_marker(point)

func _small_runway_altitude() -> float:
    return 70.0

func _create_ring(point: Vector3) -> void:
    var marker := MeshInstance3D.new()
    var ring := TorusMesh.new()
    ring.inner_radius = 11.0
    ring.outer_radius = 13.0
    ring.rings = 8
    ring.ring_segments = 12
    marker.mesh = ring
    marker.position = point
    marker.rotation.x = PI / 2.0
    var mat := StandardMaterial3D.new()
    mat.albedo_color = Color(1.0, 0.72, 0.12)
    mat.emission_enabled = true
    mat.emission = Color(0.7, 0.32, 0.02)
    marker.material_override = mat
    add_child(marker)
    mission_markers.append(marker)

func _create_route_marker(point: Vector3) -> void:
    var marker := MeshInstance3D.new()
    var mesh := SphereMesh.new()
    mesh.radius = 10.0
    mesh.height = 20.0
    marker.mesh = mesh
    marker.position = point
    var mat := StandardMaterial3D.new()
    mat.albedo_color = Color(0.12, 0.95, 0.62)
    mat.emission_enabled = true
    mat.emission = Color(0.02, 0.5, 0.25)
    marker.material_override = mat
    add_child(marker)
    mission_markers.append(marker)

func _update_mission() -> void:
    if selected_mode != 2 and selected_mode != 3:
        return
    if mission_index >= mission_points.size():
        return
    if aircraft.global_position.distance_to(mission_points[mission_index]) < 42.0:
        if mission_index < mission_markers.size():
            mission_markers[mission_index].hide()
        mission_index += 1
        if mission_index >= mission_points.size():
            var score_text := "Маршрут завершён" if selected_mode == 3 else "Все кольца пройдены"
            status_label.text = score_text + " · " + _format_time(mission_elapsed)
            _save_record(score_text, mission_elapsed)
        else:
            status_label.text = "Контрольная точка %d / %d" % [mission_index, mission_points.size()]

func _on_aircraft_body_entered(body: Node) -> void:
    if not is_flying or aircraft == null:
        return
    var speed: float = aircraft.linear_velocity.length()
    if body.name == "IslandCollision" and aircraft.global_position.y > MAIN_RUNWAY_Y + 5.0:
        _crash_and_respawn("Столкновение с рельефом · перезапуск")
    elif body.name == "RunwayCollision" and speed > 78.0:
        _crash_and_respawn("Слишком жёсткое касание ВПП · перезапуск")

func _check_landing_or_crash() -> void:
    var p: Vector3 = aircraft.global_position
    var speed: float = aircraft.linear_velocity.length()
    if p.y < 3.0 or (p.y < 15.0 and speed > 45.0):
        _crash_and_respawn("Крушение · самолёт возвращён на ВПП")
        return
    var on_main: bool = absf(p.x) < 58.0 and absf(p.z) < 890.0 and p.y < MAIN_RUNWAY_Y + 4.0
    var on_small: bool = absf(p.x - 2200.0) < 48.0 and absf(p.z + 650.0) < 360.0 and p.y < 56.0
    if on_main or on_small:
        if speed < 2.0 and absf(aircraft.linear_velocity.y) < 1.0 and aircraft.gear_deployed:
            status_label.text = "На ВПП · готов к разбегу"
        elif speed < 55.0 and absf(aircraft.linear_velocity.y) < 5.5 and aircraft.gear_deployed:
            status_label.text = "Мягкая посадка · %d км/ч" % int(speed * 3.6)
            if selected_mode == 1:
                _save_record("Оценка посадки", speed)
        elif speed > 75.0 or absf(aircraft.linear_velocity.y) > 10.0:
            _crash_and_respawn("Жёсткое касание · перезапуск")

func _crash_and_respawn(message: String) -> void:
    status_label.text = message
    aircraft.linear_velocity = Vector3.ZERO
    aircraft.angular_velocity = Vector3.ZERO
    aircraft.global_position = MAIN_START
    aircraft.rotation = Vector3.ZERO
    aircraft.throttle = 0.45
    aircraft.gear_deployed = true
    aircraft.wheel_brake = false
    for marker in mission_markers:
        marker.show()
    mission_index = 0
    mission_elapsed = 0.0

func _update_hud() -> void:
    var altitude: float = aircraft.radar_altitude_m
    speed_label.text = "IAS: %d · TAS: %d км/ч" % [int(aircraft.indicated_airspeed_ms * 3.6), int(aircraft.true_airspeed_ms * 3.6)]
    altitude_label.text = "BARO: %d м · RA: %d м" % [int(aircraft.pressure_altitude_m), int(altitude)]
    vertical_label.text = "ВЕРТ. СКОРОСТЬ: %.1f м/с" % aircraft.linear_velocity.y
    heading_label.text = "КУРС MAG: %03d° · TRUE: %03d°" % [int(aircraft.magnetic_heading_deg), int(aircraft.true_heading_deg)]
    var airdata_label := hud_root.find_child("AirDataLabel", true, false) as Label
    if airdata_label != null:
        airdata_label.text = "MACH: %.2f · QNH: %.0f hPa · G: %.2f" % [aircraft.mach_number, weather_model.qnh_pa / 100.0, aircraft.load_factor]
    var navigation_label := hud_root.find_child("NavigationLabel", true, false) as Label
    if navigation_label != null and world != null and navigation_model != null:
        var current_geo: Dictionary = world.local_to_geodetic(aircraft.global_position)
        var home_geo: Dictionary = world.local_to_geodetic(Vector3(0.0, MAIN_RUNWAY_Y, 0.0))
        var home_leg: Dictionary = navigation_model.vincenty_inverse(float(current_geo["latitude_deg"]), float(current_geo["longitude_deg"]), float(home_geo["latitude_deg"]), float(home_geo["longitude_deg"]))
        navigation_label.text = "GPS: %.4f°, %.4f° · ДО ДОМА: %.1f км" % [float(current_geo["latitude_deg"]), float(current_geo["longitude_deg"]), float(home_leg["distance_m"]) / 1000.0]
    throttle_label.text = "ГАЗ: %d%%" % int(aircraft.throttle * 100.0)
    var gear_text := "ВЫПУЩЕНЫ" if aircraft.gear_deployed else "УБРАНЫ"
    config_label.text = "ШАССИ: %s · ЗАКРЫЛКИ: %d" % [gear_text, aircraft.flaps]
    if aircraft.terrain_warning:
        warning_label.text = "EGPWS: РЕЛЬЕФ ЧЕРЕЗ %.0f с" % aircraft.terrain_warning_seconds
    elif aircraft.stalled:
        warning_label.text = "СВАЛИВАНИЕ!"
    elif aircraft.airbrake:
        warning_label.text = "РЕЖИМ ТОРМОЗНЫХ ЩИТКОВ"
    else:
        warning_label.text = ""

func _update_camera(_delta: float) -> void:
    if aircraft == null:
        return
    var basis: Basis = aircraft.global_basis
    if camera_mode == 0:
        camera.global_position = aircraft.global_position + basis * Vector3(0, 7.0, 22.0)
        camera.look_at(aircraft.global_position + basis * Vector3(0, 1.5, -12.0), Vector3.UP)
    elif camera_mode == 1:
        camera.global_position = aircraft.global_position + basis * Vector3(0, 1.4, -0.3)
        camera.global_basis = basis
    else:
        camera.global_position = aircraft.global_position + Vector3(0, 34, 60)
        camera.look_at(aircraft.global_position, Vector3.UP)

func _cycle_camera() -> void:
    camera_mode = (camera_mode + 1) % 3
    _update_camera(0.0)

func _toggle_gear() -> void:
    aircraft.gear_deployed = not aircraft.gear_deployed
    status_label.text = "Шасси выпущены" if aircraft.gear_deployed else "Шасси убраны"

func _toggle_flaps() -> void:
    aircraft.flaps = (aircraft.flaps + 1) % 2
    status_label.text = "Закрылки: %d" % aircraft.flaps

func _toggle_brake() -> void:
    if aircraft.spec.jet_airbrake:
        aircraft.airbrake = not aircraft.airbrake
        status_label.text = "Тормозные щитки включены" if aircraft.airbrake else "Тормозные щитки убраны"
    else:
        aircraft.wheel_brake = not aircraft.wheel_brake
        status_label.text = "Колёсный тормоз включён" if aircraft.wheel_brake else "Колёсный тормоз выключен"

func _pause_flight() -> void:
    is_paused = true
    if simulation_clock != null:
        simulation_clock.set_paused(true)
    get_tree().paused = true
    pause_panel.show()

func _resume_flight() -> void:
    pause_panel.hide()
    get_tree().paused = false
    is_paused = false
    if simulation_clock != null:
        simulation_clock.set_paused(false)

func _restart_flight() -> void:
    get_tree().paused = false
    is_paused = false
    pause_panel.hide()
    _start_flight()

func _return_to_menu() -> void:
    get_tree().paused = false
    if simulation_clock != null:
        simulation_clock.set_paused(false)
    _show_menu()

func _show_settings() -> void:
    control_scheme = (control_scheme + 1) % 3
    gyro_enabled = control_scheme == 1
    auto_level = control_scheme == 2
    sensitivity = 0.8 if sensitivity >= 1.2 else sensitivity + 0.2
    _save_settings()
    var button := menu_panel.find_child("SettingsInfo", true, false) as Label
    if button == null:
        button = Label.new()
        button.name = "SettingsInfo"
        menu_panel.get_child(0).add_child(button)
    var scheme_names := ["Джойстик", "Гироскоп", "Для новичка"]
    button.text = "Управление: %s · чувствительность: %.1f" % [scheme_names[control_scheme], sensitivity]

func _on_weather_selected(index: int) -> void:
    if weather_model != null:
        weather_model.set_preset(index)

func _on_plane_selected(index: int) -> void:
    selected_plane = index
    _save_settings()

func _on_mode_selected(index: int) -> void:
    selected_mode = index
    _save_settings()

func _on_throttle_slider(value: float) -> void:
    if aircraft != null:
        aircraft.throttle = value

func _save_settings() -> void:
    var cfg := ConfigFile.new()
    cfg.set_value("game", "plane", selected_plane)
    cfg.set_value("game", "mode", selected_mode)
    cfg.set_value("controls", "scheme", control_scheme)
    cfg.set_value("controls", "sensitivity", sensitivity)
    cfg.set_value("controls", "auto_level", auto_level)
    cfg.set_value("controls", "invert_pitch", invert_pitch)
    cfg.save(SAVE_PATH)

func _load_settings() -> void:
    var cfg := ConfigFile.new()
    if cfg.load(SAVE_PATH) == OK:
        selected_plane = clampi(int(cfg.get_value("game", "plane", 0)), 0, 7)
        selected_mode = 0
        control_scheme = clampi(int(cfg.get_value("controls", "scheme", 0)), 0, 2)
        sensitivity = clampf(float(cfg.get_value("controls", "sensitivity", 1.0)), 0.4, 2.0)
        auto_level = bool(cfg.get_value("controls", "auto_level", true))
        invert_pitch = bool(cfg.get_value("controls", "invert_pitch", false))

func _save_record(record_name: String, value: float) -> void:
    var cfg := ConfigFile.new()
    cfg.load(SAVE_PATH)
    var old_value := float(cfg.get_value("records", record_name, 0.0))
    if old_value == 0.0 or value < old_value or record_name == "Оценка посадки":
        cfg.set_value("records", record_name, value)
    cfg.save(SAVE_PATH)

func _format_time(seconds: float) -> String:
    return "%02d:%05.2f" % [int(seconds / 60.0), fmod(seconds, 60.0)]
