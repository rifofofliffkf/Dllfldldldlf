extends SceneTree

const PlaneSpecScript = preload("res://scripts/plane_spec.gd")

func _initialize() -> void:
    var aircraft_script: Script = load("res://scripts/aircraft.gd") as Script
    if aircraft_script == null:
        printerr("AIRCRAFT SCRIPT LOAD FAILED")
        quit(1)
        return
    if aircraft_script.get_instance_base_type() != "RigidBody3D":
        printerr("AIRCRAFT SCRIPT BASE TYPE MISMATCH")
        quit(1)
        return

    var aircraft: Node = (aircraft_script as GDScript).new()
    aircraft.call("setup", PlaneSpecScript.new())
    var left_wing: CollisionShape3D = aircraft.get_node_or_null("LeftWingCollision") as CollisionShape3D
    var right_wing: CollisionShape3D = aircraft.get_node_or_null("RightWingCollision") as CollisionShape3D
    if left_wing == null or right_wing == null:
        printerr("WING COLLISION SHAPES MISSING")
        aircraft.free()
        quit(1)
        return
    if left_wing.position.x >= 0.0 or right_wing.position.x <= 0.0:
        printerr("WING COLLISION SHAPES HAVE INVALID SIDE POSITIONS")
        aircraft.free()
        quit(1)
        return
    aircraft.free()
    print("AIRCRAFT SCRIPT LOAD AND WING COLLISION: passed")
    quit(0)
