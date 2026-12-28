extends Node
## 音乐只用一个播放器。界面和营业共享一条时间线，切店或重开不会叠播。
const DAY := "res://assets/audio/lunch.ogg"
const NIGHT := "res://assets/audio/lanterns.ogg"
var player := AudioStreamPlayer.new()
var section := &"off"
var track := ""
var offset := 0.0
var unlocked := not OS.has_feature("web")
var _window_active := true
var _duck := 0.0
var _fade := 0.0
var _damp := 0.0
var _suspended := false


func _ready() -> void:
	name = "Music"
	process_mode = Node.PROCESS_MODE_ALWAYS
	player.bus = Settings.MUSIC_BUS
	add_child(player)


func _input(event: InputEvent) -> void:
	if not unlocked and event.is_pressed() and (event is InputEventKey or event is InputEventMouseButton or event is InputEventScreenTouch or event is InputEventJoypadButton):
		unlocked = true
		_begin()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_window_active = false
	elif what == NOTIFICATION_APPLICATION_RESUMED or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_window_active = true


func home() -> void:
	select(&"home", NIGHT)


func service(day: int, elapsed: float) -> void:
	select(&"live", NIGHT if day >= 19 and day <= 24 else DAY, elapsed, true)


func evening() -> void:
	select(&"shop", NIGHT)


func select(phase: StringName, path: String, elapsed := 0.0, restart := false) -> void:
	var keep := track == path and not restart and player.playing
	section = phase
	track = path
	offset = maxf(0, elapsed)
	_suspended = false
	if keep:
		player.stream_paused = false
	elif unlocked:
		_begin()


func _begin() -> void:
	if track.is_empty():
		return
	player.stop()
	var recording := load(track) as AudioStreamOggVorbis
	if not recording:
		return
	recording.loop = true
	player.stream = recording
	player.volume_db = -52.0
	_fade = 0.0
	player.play(fmod(offset, maxf(0.1, recording.get_length())))


func quiet_for_cue() -> void:
	_duck = 0.72


func _process(delta: float) -> void:
	if section == &"off":
		return
	var blocked := not _window_active or (section == &"live" and (get_tree().paused or (Net.is_client() and Net.inputs_locked())))
	if blocked != _suspended:
		player.stream_paused = blocked
		_suspended = blocked
	if blocked or not unlocked:
		return
	_fade = minf(_fade + delta * 1.8, 1.0)
	_duck = maxf(_duck - delta, 0)
	var damp := minf(1, _duck / 0.44)
	var base := -3.0 if section == &"live" else -6.0
	player.volume_db = lerpf(-52, base, sqrt(_fade)) - damp * 4.5
	# 环境声原有开关店渐变由主场景控制，另用独立通道给提示音留位。
	if not is_equal_approx(_damp, damp):
		_damp = damp
		Settings._mix(&"street", -3.0 * damp)
