extends Node3D
## Entry scene. Placeholder world until gameplay scenes exist.


func _ready() -> void:
	print("Trapstar %s" % ProjectSettings.get_setting("application/config/version"))
