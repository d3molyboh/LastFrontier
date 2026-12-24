# Карточки постройки и башни в нижней полосе (наполняется в 01.7).
extends Control

var main: Node


func setup(p_main: Node) -> void:
	main = p_main
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
