extends SceneTree

func _initialize() -> void:
    var script := GDScript.new()
    script.source_code = FileAccess.get_file_as_string("res://scripts/aircraft.gd")
    var parse_result: Error = script.reload()
    if parse_result != OK:
        printerr("AIRCRAFT SCRIPT PARSE FAILED: %s" % error_string(parse_result))
        quit(1)
        return
    print("AIRCRAFT SCRIPT PARSE: passed")
    quit(0)
