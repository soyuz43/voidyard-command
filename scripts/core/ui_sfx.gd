extends Node

signal sound_fired(kind: String)

const UI_BUS_NAME := "UI"
const MIX_RATE := 44100.0
const BUFFER_LENGTH := 0.32
const MAX_VOICES := 6
const MIN_INTERVAL_MS := {
	"hover": 500,
	"deny": 320,
	"validation_error": 400,
	"validation_clear": 400,
	"place_heavy": 120,
	"place_medium": 120,
	"place_light": 120,
	"connect": 160
}
const SOUND_SPECS := {
	"hover": {"start_hz": 920.0, "end_hz": 1080.0, "duration": 0.035, "decay": 92.0, "noise": 0.07, "gain": 0.07, "harmonic": 0.08},
	"place_light": {"start_hz": 280.0, "end_hz": 190.0, "duration": 0.085, "decay": 48.0, "noise": 0.22, "gain": 0.24, "harmonic": 0.24},
	"place_medium": {"start_hz": 165.0, "end_hz": 105.0, "duration": 0.115, "decay": 34.0, "noise": 0.18, "gain": 0.30, "harmonic": 0.34},
	"place_heavy": {"start_hz": 96.0, "end_hz": 60.0, "duration": 0.165, "decay": 24.0, "noise": 0.14, "gain": 0.40, "harmonic": 0.44},
	"connect": {"start_hz": 430.0, "end_hz": 760.0, "duration": 0.14, "decay": 30.0, "noise": 0.05, "gain": 0.26, "harmonic": 0.16},
	"deny": {"start_hz": 205.0, "end_hz": 150.0, "duration": 0.14, "decay": 26.0, "noise": 0.015, "gain": 0.20, "harmonic": 0.22},
	"validation_error": {"start_hz": 245.0, "end_hz": 168.0, "duration": 0.16, "decay": 22.0, "noise": 0.02, "gain": 0.21, "harmonic": 0.25},
	"validation_clear": {"start_hz": 390.0, "end_hz": 640.0, "duration": 0.15, "decay": 22.0, "noise": 0.02, "gain": 0.18, "harmonic": 0.20}
}

var enabled: bool = true
var last_event: String = ""
var master_volume_db: float = -6.0

var _sample_cache: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _next_voice: int = 0
var _last_fire_ms: Dictionary = {}
var _event_counts: Dictionary = {}
var _suppressed_counts: Dictionary = {}
var _pending_audio: Array[Dictionary] = []

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_ui_bus()
	enabled = RosterStore.get_ui_sound_enabled()
	master_volume_db = clampf(RosterStore.get_ui_sound_volume_db(), -40.0, 0.0)
	_build_samples()
	_build_players()
	_apply_bus_state()

func _ensure_ui_bus() -> void:
	if AudioServer.get_bus_index(UI_BUS_NAME) >= 0:
		return
	AudioServer.add_bus()
	var index := AudioServer.bus_count - 1
	AudioServer.set_bus_name(index, UI_BUS_NAME)
	AudioServer.set_bus_send(index, "Master")

func _build_players() -> void:
	for voice_index in range(MAX_VOICES):
		var player := AudioStreamPlayer.new()
		player.name = "UiSfxVoice%d" % voice_index
		player.bus = UI_BUS_NAME
		player.process_mode = Node.PROCESS_MODE_ALWAYS
		var generator := AudioStreamGenerator.new()
		generator.mix_rate = MIX_RATE
		generator.buffer_length = BUFFER_LENGTH
		player.stream = generator
		add_child(player)
		_players.append(player)

func _build_samples() -> void:
	_sample_cache.clear()
	for kind in SOUND_SPECS.keys():
		var spec: Dictionary = SOUND_SPECS[kind]
		_sample_cache[kind] = _synthesize(spec, str(kind))

func _process(delta: float) -> void:
	if _pending_audio.is_empty():
		return
	var kept: Array[Dictionary] = []
	for raw_pending in _pending_audio:
		var pending: Dictionary = raw_pending
		pending["age"] = float(pending.get("age", 0.0)) + delta
		var player = pending.get("player", null)
		if not (player is AudioStreamPlayer) or not is_instance_valid(player) or not (player as AudioStreamPlayer).playing:
			if float(pending.get("age", 0.0)) < 0.25:
				kept.append(pending)
			continue
		var playback := (player as AudioStreamPlayer).get_stream_playback() as AudioStreamGeneratorPlayback
		if playback == null:
			if float(pending.get("age", 0.0)) < 0.25:
				kept.append(pending)
			continue
		var frames: PackedVector2Array = pending.get("frames", PackedVector2Array())
		var offset := int(pending.get("offset", 0))
		while offset < frames.size() and playback.get_frames_available() > 0:
			playback.push_frame(frames[offset])
			offset += 1
		if offset < frames.size() and float(pending.get("age", 0.0)) < 0.5:
			pending["offset"] = offset
			kept.append(pending)
	_pending_audio = kept

func _synthesize(spec: Dictionary, kind: String) -> PackedVector2Array:
	var duration := maxf(float(spec.get("duration", 0.1)), 0.01)
	var frame_count := maxi(int(ceil(duration * MIX_RATE)), 1)
	var start_hz := float(spec.get("start_hz", 440.0))
	var end_hz := float(spec.get("end_hz", start_hz))
	var decay := maxf(float(spec.get("decay", 25.0)), 1.0)
	var noise := clampf(float(spec.get("noise", 0.0)), 0.0, 0.5)
	var gain := clampf(float(spec.get("gain", 0.2)), 0.0, 0.8)
	var harmonic := clampf(float(spec.get("harmonic", 0.2)), 0.0, 0.8)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(kind) & 0x7fffffff
	var frames := PackedVector2Array()
	frames.resize(frame_count)
	for frame_index in range(frame_count):
		var time := float(frame_index) / MIX_RATE
		var normalized_time := time / duration
		var frequency := lerpf(start_hz, end_hz, normalized_time)
		var phase := TAU * (start_hz * time + 0.5 * (end_hz - start_hz) * time * normalized_time)
		var attack := clampf(time / 0.004, 0.0, 1.0)
		var envelope := attack * exp(-time * decay)
		var sample := sin(phase) + harmonic * sin(phase * 2.01)
		if noise > 0.0:
			sample += rng.randf_range(-1.0, 1.0) * noise * exp(-time * decay * 2.0)
		sample = clampf(sample * gain * envelope, -1.0, 1.0)
		frames[frame_index] = Vector2(sample, sample)
	return frames

func play_event(kind: String, force: bool = false) -> bool:
	if not SOUND_SPECS.has(kind):
		return false
	if not enabled:
		_suppressed_counts[kind] = int(_suppressed_counts.get(kind, 0)) + 1
		return false
	var now := Time.get_ticks_msec()
	var min_interval := int(MIN_INTERVAL_MS.get(kind, 35))
	if not force and now - int(_last_fire_ms.get(kind, -1000000)) < min_interval:
		_suppressed_counts[kind] = int(_suppressed_counts.get(kind, 0)) + 1
		return false
	_last_fire_ms[kind] = now
	last_event = kind
	_event_counts[kind] = int(_event_counts.get(kind, 0)) + 1
	_play_samples(kind)
	sound_fired.emit(kind)
	return true

func _play_samples(kind: String) -> void:
	if _players.is_empty():
		return
	var frames: PackedVector2Array = _sample_cache.get(kind, PackedVector2Array())
	if frames.is_empty():
		return
	var player := _players[_next_voice % _players.size()]
	_next_voice = (_next_voice + 1) % _players.size()
	for index in range(_pending_audio.size() - 1, -1, -1):
		if _pending_audio[index].get("player", null) == player:
			_pending_audio.remove_at(index)
	player.stop()
	player.play()
	var playback := player.get_stream_playback() as AudioStreamGeneratorPlayback
	var offset := 0
	if playback == null:
		_pending_audio.append({"player": player, "frames": frames, "offset": 0, "age": 0.0})
		return
	while offset < frames.size() and playback.get_frames_available() > 0:
		playback.push_frame(frames[offset])
		offset += 1
	if offset < frames.size():
		_pending_audio.append({"player": player, "frames": frames, "offset": offset, "age": 0.0})

func play_place(weight: String) -> bool:
	match weight:
		"heavy":
			return play_event("place_heavy")
		"light":
			return play_event("place_light")
	return play_event("place_medium")

func play_connect() -> bool:
	return play_event("connect")

func play_deny() -> bool:
	return play_event("deny")

func play_hover() -> bool:
	return play_event("hover")

func play_validation_changed(errors_now: bool) -> bool:
	return play_event("validation_error" if errors_now else "validation_clear")

func set_enabled(value: bool) -> void:
	enabled = value
	RosterStore.set_ui_sound_enabled(value)
	_apply_bus_state()
	if not enabled:
		for player in _players:
			player.stop()
		_pending_audio.clear()

func set_master_volume_db(value: float) -> void:
	master_volume_db = clampf(value, -40.0, 0.0)
	RosterStore.set_ui_sound_volume_db(master_volume_db)
	_apply_bus_state()

func _apply_bus_state() -> void:
	var index := AudioServer.get_bus_index(UI_BUS_NAME)
	if index < 0:
		return
	AudioServer.set_bus_volume_db(index, master_volume_db)
	AudioServer.set_bus_mute(index, not enabled)

func get_event_counts() -> Dictionary:
	return _event_counts.duplicate(true)

func get_suppressed_counts() -> Dictionary:
	return _suppressed_counts.duplicate(true)

func reset_telemetry() -> void:
	last_event = ""
	_event_counts.clear()
	_suppressed_counts.clear()
	_last_fire_ms.clear()
