extends Resource
class_name PlaneSpec

@export var display_name: String = "Учебный винтовой"
@export var mass_kg: float = 850.0
@export var max_thrust_n: float = 3300.0
@export var wing_area_m2: float = 17.0
@export var stall_speed_ms: float = 34.0
@export var max_speed_ms: float = 95.0
@export var maneuverability: float = 1.0
@export var critical_aoa_deg: float = 16.0
@export var drag_coefficient: float = 0.035
@export var jet_airbrake: bool = false

@export var max_positive_g: float = 4.0
@export var max_negative_g: float = 1.5
