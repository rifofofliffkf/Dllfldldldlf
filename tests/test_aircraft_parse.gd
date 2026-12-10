extends SceneTree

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
    print("AIRCRAFT SCRIPT LOAD: passed")
    quit(0)
