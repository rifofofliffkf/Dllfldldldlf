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
    stalled = false
    var forward := -global_basis.z.normalized()
    var up := global_basis.y.normalized()

    apply_central_force(forward * spec.max_thrust_n * throttle)
    if speed > 0.1:
        var drag_factor := spec.drag_coefficient
        if airbrake and spec.jet_airbrake:
            drag_factor *= 2.8
        apply_central_force(-velocity.normalized() * 0.5 * AIR_DENSITY * speed * speed * drag_factor * spec.wing_area_m2)

        var vel_dir := velocity.normalized()
        var aoa := atan2(forward.dot(Vector3.UP) - vel_dir.dot(Vector3.UP), maxf(0.15, forward.dot(vel_dir)))
        last_aoa_deg = rad_to_deg(aoa)
        var critical := deg_to_rad(spec.critical_aoa_deg)
        var cl := clampf(0.68 + aoa * 3.7 + float(flaps) * 0.22, -0.25, 1.55)
        stalled = speed > 8.0 and (absf(aoa) > critical or speed < spec.stall_speed_ms * 0.78)
        if absf(aoa) > critical:
            cl *= clampf(1.0 - (absf(aoa) - critical) * 2.5, 0.18, 1.0)
        if speed < spec.stall_speed_ms:
            cl *= clampf(speed / spec.stall_speed_ms, 0.25, 1.0)
        var lift := 0.5 * AIR_DENSITY * speed * speed * spec.wing_area_m2 * cl
        apply_central_force(up * lift)

    var authority := clampf(speed / maxf(spec.stall_speed_ms, 1.0), 0.25, 1.4)
    var torque_scale := 1800.0 * spec.maneuverability * authority
    apply_torque(global_basis.x * pitch_input * torque_scale)
    apply_torque(global_basis.z * -roll_input * torque_scale * 1.15)
    apply_torque(global_basis.y * yaw_input * torque_scale * 0.38)

    if gear_deployed and wheel_brake and global_position.y < 42.0 and speed > 0.1:
        apply_central_force(-velocity.normalized() * minf(mass * 5.0, speed * mass * 1.8))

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
