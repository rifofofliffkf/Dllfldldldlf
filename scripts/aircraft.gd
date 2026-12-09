extends RigidBody3D
class_name Aircraft

var spec: PlaneSpec
var throttle: float = 0.0
var pitch_input: float = 0.0
var roll_input: float = 0.0
var yaw_input: float = 0.0
var gear_deployed: bool = true
var flaps: int = 0
var airbrake: bool = false
var wheel_brake: bool = false
var stalled: bool = false
var last_aoa_deg: float = 0.0

const AIR_DENSITY := 1.225
const GRAVITY := 9.81
const INDUCED_DRAG_FACTOR := 0.045
const HARD_OVERSPEED_FACTOR := 1.12
const OVERSPEED_BRAKE_G := 12.0

func setup(plane_spec: PlaneSpec) -> void:
    spec = plane_spec
    mass = spec.mass_kg
    linear_damp = 0.025
    angular_damp = 0.8
    can_sleep = false
    var ground_material := PhysicsMaterial.new()
    ground_material.friction = 0.02
    ground_material.bounce = 0.0
    ground_material.rough = true
    physics_material_override = ground_material
    continuous_cd = true
    contact_monitor = true
    max_contacts_reported = 4
    _build_visual()
    var collision := CollisionShape3D.new()
    var shape := BoxShape3D.new()
    shape.size = Vector3(5.8, 1.5, 7.8)
    collision.shape = shape
    add_child(collision)

func _physics_process(_delta: float) -> void:
    if spec == null:
        return

    var velocity := linear_velocity
    var speed := velocity.length()
    var forward := -global_basis.z.normalized()
    var aircraft_up := global_basis.y.normalized()

    stalled = false
    if speed > 0.1:
        var velocity_direction := velocity / speed
        var angle_denominator := maxf(0.15, forward.dot(velocity_direction))
        var aoa := atan2(
            forward.dot(Vector3.UP) - velocity_direction.dot(Vector3.UP),
            angle_denominator
        )
        last_aoa_deg = rad_to_deg(aoa)

        var critical_aoa := deg_to_rad(spec.critical_aoa_deg)
        var cl := clampf(0.28 + aoa * 3.4 + float(flaps) * 0.30, -0.65, 1.45)
        stalled = speed > 8.0 and (
            absf(aoa) > critical_aoa or speed < spec.stall_speed_ms * 0.78
        )

        if absf(aoa) > critical_aoa:
            var stall_severity := absf(aoa) - critical_aoa
            cl *= clampf(1.0 - stall_severity * 2.0, 0.20, 1.0)

        if speed < spec.stall_speed_ms:
            cl *= clampf(speed / spec.stall_speed_ms, 0.0, 1.0)

        var dynamic_pressure := 0.5 * AIR_DENSITY * speed * speed
        var lift_force := dynamic_pressure * spec.wing_area_m2 * cl
        var positive_limit := mass * GRAVITY * spec.max_positive_g
        var negative_limit := mass * GRAVITY * spec.max_negative_g
        lift_force = clampf(lift_force, -negative_limit, positive_limit)

        # Lift must be perpendicular to airflow. Applying it along the aircraft's
        # raw up vector lets a steeply pitched aircraft gain energy from lift.
        var lift_direction := aircraft_up - velocity_direction * aircraft_up.dot(velocity_direction)
        if lift_direction.length_squared() > 0.0001:
            lift_direction = lift_direction.normalized()
            apply_central_force(lift_direction * lift_force)

        var drag_coefficient := spec.drag_coefficient + INDUCED_DRAG_FACTOR * cl * cl
        if airbrake and spec.jet_airbrake:
            drag_coefficient *= 2.8
        var drag_force := dynamic_pressure * spec.wing_area_m2 * drag_coefficient
        apply_central_force(-velocity_direction * drag_force)

        # Strong, smooth overspeed drag prevents a dive from accelerating without limit.
        var overspeed_ratio := maxf(0.0, speed / maxf(spec.max_speed_ms, 1.0) - 1.0)
        if overspeed_ratio > 0.0:
            var overspeed_force := mass * GRAVITY * OVERSPEED_BRAKE_G * overspeed_ratio
            apply_central_force(-velocity_direction * overspeed_force)

    apply_central_force(forward * spec.max_thrust_n * throttle)

    var authority := clampf(speed / maxf(spec.stall_speed_ms, 1.0), 0.25, 1.2)
    var torque_scale := 1800.0 * spec.maneuverability * authority
    apply_torque(global_basis.x * pitch_input * torque_scale)
    apply_torque(global_basis.z * -roll_input * torque_scale * 1.15)
    apply_torque(global_basis.y * yaw_input * torque_scale * 0.38)

    if gear_deployed and wheel_brake and global_position.y < 42.0 and speed > 0.1:
        apply_central_force(-velocity.normalized() * minf(mass * 5.0, speed * mass * 1.8))

    # A final safety ceiling protects against numerical spikes and extreme dives.
    var hard_speed_limit := spec.max_speed_ms * HARD_OVERSPEED_FACTOR
    if linear_velocity.length() > hard_speed_limit:
        linear_velocity = linear_velocity.normalized() * hard_speed_limit

func _build_visual() -> void:
    var body_mat := StandardMaterial3D.new()
    body_mat.albedo_color = Color(0.86, 0.89, 0.92)
    body_mat.metallic = 0.18
    var accent_mat := StandardMaterial3D.new()
    accent_mat.albedo_color = Color(0.95, 0.32, 0.12)

    var fuselage := MeshInstance3D.new()
    var fuselage_mesh := BoxMesh.new()
    fuselage_mesh.size = Vector3(1.25, 1.15, 7.2)
    fuselage.mesh = fuselage_mesh
    fuselage.material_override = body_mat
    add_child(fuselage)

    var nose := MeshInstance3D.new()
    var nose_mesh := CylinderMesh.new()
    nose_mesh.top_radius = 0.08
    nose_mesh.bottom_radius = 0.58
    nose_mesh.height = 1.3
    nose_mesh.radial_segments = 8
    nose.mesh = nose_mesh
    nose.position = Vector3(0, 0, -4.0)
    nose.rotation.x = PI / 2.0
    nose.material_override = accent_mat
    add_child(nose)

    var wing := MeshInstance3D.new()
    var wing_mesh := BoxMesh.new()
    wing_mesh.size = Vector3(12.5, 0.22, 1.65)
    wing.mesh = wing_mesh
    wing.position = Vector3(0, 0.05, -0.5)
    wing.material_override = accent_mat
    add_child(wing)

    var tail_wing := MeshInstance3D.new()
    var tail_mesh := BoxMesh.new()
    tail_mesh.size = Vector3(4.0, 0.18, 0.85)
    tail_wing.mesh = tail_mesh
    tail_wing.position = Vector3(0, 0.4, 2.85)
    tail_wing.material_override = body_mat
    add_child(tail_wing)

    var fin := MeshInstance3D.new()
    var fin_mesh := BoxMesh.new()
    fin_mesh.size = Vector3(0.18, 1.5, 1.3)
    fin.mesh = fin_mesh
    fin.position = Vector3(0, 0.95, 2.8)
    fin.material_override = accent_mat
    add_child(fin)

    if gear_deployed:
        for x in [-2.2, 2.2]:
            var wheel := MeshInstance3D.new()
            var wheel_mesh := CylinderMesh.new()
            wheel_mesh.top_radius = 0.33
            wheel_mesh.bottom_radius = 0.33
            wheel_mesh.height = 0.18
            wheel.mesh = wheel_mesh
            wheel.position = Vector3(x, -0.95, 0.3)
            wheel.rotation.z = PI / 2.0
            wheel.material_override = StandardMaterial3D.new()
            wheel.material_override.albedo_color = Color(0.06, 0.06, 0.07)
            add_child(wheel)
