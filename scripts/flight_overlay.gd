extends Control
class_name FlightOverlay

var axes := Vector2.ZERO

func _ready() -> void:
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _draw() -> void:
    var center := Vector2(size.x * 0.78, size.y * 0.76)
    var radius := minf(size.y * 0.17, 128.0)
    var outer := Color(0.05, 0.08, 0.12, 0.27)
    var line := Color(0.92, 0.96, 1.0, 0.55)
    draw_circle(center, radius, outer)
    draw_arc(center, radius, 0.0, TAU, 48, line, 3.0, true)
    draw_arc(center, radius * 0.54, 0.0, TAU, 36, Color(0.9, 0.95, 1.0, 0.22), 2.0, true)
    draw_line(center + Vector2(-radius, 0), center + Vector2(radius, 0), Color(0.9, 0.95, 1.0, 0.15), 2.0)
    draw_line(center + Vector2(0, -radius), center + Vector2(0, radius), Color(0.9, 0.95, 1.0, 0.15), 2.0)
    draw_circle(center + Vector2(axes.x, -axes.y) * radius * 0.72, radius * 0.23, Color(0.95, 0.48, 0.18, 0.78))
