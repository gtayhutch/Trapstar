class_name StreetLampLight
extends SpotLight3D
## A single hand-placed street lamp light (the slice's corner lamps). It points
## straight down and turns on with DayNightCycle. Map lamps use StreetLightPool instead.

const SODIUM := Color(1.0, 0.7, 0.42)

@export var on_energy := 4.0
## Lamps don't all switch on at once; this nudges when this one does (0..0.4).
@export_range(0.0, 0.4) var switch_offset := 0.0


func _ready() -> void:
	add_to_group(DayNightCycle.NIGHT_GROUP)
	global_basis = Basis.looking_at(Vector3.DOWN, Vector3.FORWARD)
	light_color = SODIUM
	spot_range = 13.0
	spot_angle = 58.0
	spot_attenuation = 0.8
	spot_angle_attenuation = 1.6
	shadow_enabled = false
	visible = false


func set_night_amount(amount: float) -> void:
	visible = amount > 0.45 + switch_offset
	light_energy = on_energy
