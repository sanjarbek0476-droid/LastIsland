extends Node

enum QualityPreset { LOW, MEDIUM }

signal preset_changed(new_preset: QualityPreset)

var current_preset: QualityPreset = QualityPreset.LOW


func _ready() -> void:
	# Default to LOW on mobile to guarantee 30+ FPS on 3 GB RAM phones.
	apply_preset(QualityPreset.LOW)


func toggle_preset() -> void:
	if current_preset == QualityPreset.LOW:
		apply_preset(QualityPreset.MEDIUM)
	else:
		apply_preset(QualityPreset.LOW)


func get_preset_name() -> String:
	return "LOW" if current_preset == QualityPreset.LOW else "MEDIUM"


func apply_preset(preset: QualityPreset) -> void:
	current_preset = preset
	var vp := get_viewport()
	if vp:
		if preset == QualityPreset.LOW:
			vp.scaling_3d_scale = 0.75
			vp.msaa_3d = Viewport.MSAA_DISABLED
		else:
			vp.scaling_3d_scale = 0.90
			vp.msaa_3d = Viewport.MSAA_DISABLED
	preset_changed.emit(current_preset)
