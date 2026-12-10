extends Resource
class_name PlaneSpec

@export var display_name: String = "Учебный винтовой"
@export var mass_kg: float = 1043.0
@export var empty_mass_kg: float = 740.0
@export var fuel_capacity_kg: float = 170.0
@export var max_thrust_n: float = 3300.0
@export var max_power_w: float = 134000.0
@export var engine_spool_time_s: float = 1.8
@export var engine_type: String = "prop" # prop, turboprop, jet, glider
@export var propeller_diameter_m: float = 1.9
@export var propeller_rpm: float = 2700.0
@export var propeller_efficiency: float = 0.78
@export var propeller_count: int = 1
@export var propeller_cp0: float = 0.05
@export var propeller_cp1: float = 0.04
@export var propeller_cp2: float = -0.005
@export var propeller_inertia_kgm2: float = 0.42
@export var propeller_rotation_direction: float = 1.0
@export var propeller_ct0: float = 0.14
@export var propeller_ct1: float = -0.12
@export var propeller_ct2: float = -0.02
@export var p_factor_coefficient: float = 0.025
@export var bsfc_kg_per_j: float = 4.6e-8
@export var tsfc_kg_per_ns: float = 1.7e-5
@export var jet_mach_loss: float = 0.25
@export var jet_mach_gain: float = 0.06

@export var wing_area_m2: float = 16.17
@export var wing_span_m: float = 10.97
@export var mean_chord_m: float = 1.494
@export var stall_speed_ms: float = 31.0
@export var max_speed_ms: float = 75.0
@export var maneuverability: float = 1.0
@export var critical_aoa_deg: float = 15.0
@export var cl_max: float = 1.6
@export var cl0: float = 0.31
@export var cl_de: float = 0.43
@export var cl_q: float = 3.9
@export var cl_alpha_dot: float = 0.0
@export var cl_flap: float = 0.25
@export var cd0: float = 0.031
@export var oswald_efficiency: float = 0.75
@export var ground_effect_lift_gain: float = 0.15
@export var critical_mach: float = 0.72
@export var drag_coefficient: float = 0.031
@export var gear_drag_increment: float = 0.018
@export var flap_drag_increment: float = 0.055
@export var airbrake_drag_increment: float = 0.65

@export var cy_beta: float = -0.31
@export var cy_p: float = 0.0
@export var cy_r: float = 0.20
@export var cy_da: float = 0.0
@export var cy_dr: float = 0.187
@export var cl_beta: float = -0.089
@export var cl_p: float = -0.47
@export var cl_r: float = 0.096
@export var cl_da: float = 0.178
@export var cl_dr: float = 0.0147
@export var cm0: float = 0.0
@export var cm_alpha: float = -0.89
@export var cm_q: float = -12.4
@export var cm_alpha_dot: float = 0.0
@export var cm_de: float = -1.28
@export var cm_flap: float = -0.08
@export var cn_beta: float = 0.065
@export var cn_p: float = -0.03
@export var cn_r: float = -0.099
@export var cn_da: float = -0.053
@export var cn_dr: float = -0.0657

# Moments of inertia about the conventional forward/right/down body axes.
@export var inertia_ix_kgm2: float = 1285.0
@export var inertia_iy_kgm2: float = 1825.0
@export var inertia_iz_kgm2: float = 2667.0
@export var inertia_ixz_kgm2: float = 0.0

@export var jet_airbrake: bool = false
@export var max_positive_g: float = 4.0
@export var max_negative_g: float = 1.5
