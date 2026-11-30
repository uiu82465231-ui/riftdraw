class_name Sfx
extends RefCounted
## Short UI / battle sounds. Presentation only: it is fed from sim events after they happened and
## never touches the sim, command timing or the Chain clock.
##
## Sounds live in res://assets/sfx/<name>.wav (see assets/CREDITS.md). Missing files are skipped,
## so a sound can be replaced by dropping in a new .wav with the same name.
## Browsers start audio only after a user gesture: Godot's web export resumes the AudioContext on
## the first click/key, and every sound here is triggered by (or after) such a gesture.

const DIR := "res://assets/sfx/"
const SETTINGS := "user://riftdraw_settings.cfg"
const VOICES := 10
const MIN_GAP := 0.07   # the same sound at most ~14x/s (4x speed bursts don't pile up)
const VOLUME := {"ui_click": -10.0, "card_play": -6.0, "trap_set": -8.0, "trap_trigger": -3.0,
	"breaker": -4.0, "brace": -6.0, "chain_open": -7.0, "chain_link": -9.0, "chain_resolve": -8.0,
	"tower_break": -2.0, "base_open": -3.0, "victory": -4.0, "defeat": -4.0, "hit": -14.0}

static var muted: bool = false
static var _loaded_settings: bool = false
static var _bus: Node = null
static var _players: Array = []
static var _next: int = 0
static var _streams: Dictionary = {}
static var _last: Dictionary = {}
static var played: Array = []   # names actually started (tests / debug); capped


static func _ensure() -> bool:
	if not _loaded_settings:
		_loaded_settings = true
		var cf := ConfigFile.new()
		if cf.load(SETTINGS) == OK:
			muted = bool(cf.get_value("audio", "muted", false))
		AudioServer.set_bus_mute(0, muted)
	if _bus != null and is_instance_valid(_bus):
		return true
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return false
	_bus = Node.new()
	_bus.name = "SfxBus"
	_bus.process_mode = Node.PROCESS_MODE_ALWAYS
	tree.root.add_child.call_deferred(_bus)
	_players.clear()
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		_bus.add_child(p)
		_players.append(p)
	return true


static func _stream(sound: String) -> AudioStream:
	if not _streams.has(sound):
		var path := DIR + sound + ".wav"
		_streams[sound] = load(path) if ResourceLoader.exists(path) else null
	return _streams[sound]


static func play(sound: String, pitch: float = 1.0) -> void:
	if not _ensure():
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_last.get(sound, -10.0)) < MIN_GAP:
		return
	_last[sound] = now
	played.append(sound)
	if played.size() > 200:
		played = played.slice(100)
	if muted:
		return
	var st := _stream(sound)
	if st == null:
		return
	var p: AudioStreamPlayer = _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = st
	p.volume_db = float(VOLUME.get(sound, -6.0))
	p.pitch_scale = pitch
	if p.is_inside_tree():
		p.play()


static func set_muted(m: bool) -> void:
	_ensure()
	muted = m
	AudioServer.set_bus_mute(0, m)
	var cf := ConfigFile.new()
	cf.load(SETTINGS)
	cf.set_value("audio", "muted", m)
	cf.save(SETTINGS)


## Silence anything still ringing (leaving a match, Retry, Rematch).
static func stop_all() -> void:
	for p in _players:
		if is_instance_valid(p):
			(p as AudioStreamPlayer).stop()
