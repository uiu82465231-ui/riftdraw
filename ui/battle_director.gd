class_name BattleDirector
extends Control
## Base for scripted overlays on top of the real BattleScreen (Tutorial, Challenge).
## Directors never change rules: they explain, highlight, and may hold back UI commands.

var glow_card_id: String = ""
var force_highlight := Vector2i(-1, -1)


## "" = forward the command to the sim; otherwise the toast shown instead.
func filter_command(_cmd: Dictionary) -> String:
	return ""


func filter_select(_card_id: String) -> String:
	return ""


## Called after the sim accepted a player command.
func on_command_ok(_cmd: Dictionary) -> void:
	pass


func on_event(_e: Dictionary) -> void:
	pass


func telemetry_extra() -> Dictionary:
	return {"mode": "director"}
