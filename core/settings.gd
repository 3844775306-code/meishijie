extends Node
## 各平台公用的声音、可读性与操作设置。
## 落 user://settings.json，主菜单和暂停菜单共用同一份。

var settings_path := ""
const SFX_BUS := &"SFX"
const MUSIC_BUS := &"Music"
const STREET_BUS := &"Street"
const CHANNELS := {&"master": &"Master", &"sfx": SFX_BUS, &"music": MUSIC_BUS, &"street": STREET_BUS}
var music_volume := 0.57
var street_volume := 0.55
var low_motion := false
var strong_contrast := false
var left_handed := false
var text_step := 0
const HUD_SCALES := [0.85, 1.0, 1.15, 1.3]
var hud_step := 1

signal changed

var master_volume := 0.85
var sfx_volume := 0.9
var fullscreen := false
## 桌面上也想看摇杆时打开（截图与网页版触摸调试用）
var force_stick := false
var _background := false


func _ready() -> void:
	settings_path = SaveManager.data_root + "settings.json"
	for bus in [SFX_BUS, MUSIC_BUS, STREET_BUS]:
		_ensure_bus(bus)
	load_settings()
	apply()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		_background = true
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_APPLICATION_RESUMED:
		_background = false
	else:
		return
	# 只静音游戏总线，不改变玩家存下的值。
	_mix(&"master")


func _ensure_bus(bus: StringName) -> void:
	if AudioServer.get_bus_index(bus) != -1:
		return
	var idx := AudioServer.bus_count
	AudioServer.add_bus(idx)
	AudioServer.set_bus_name(idx, bus)
	AudioServer.set_bus_send(idx, &"Master")


func load_settings() -> void:
	if not FileAccess.file_exists(settings_path):
		return
	var f := FileAccess.open(settings_path, FileAccess.READ)
	if f == null:
		return
	var raw := f.get_as_text()
	f.close()
	var d = JSON.parse_string(raw)
	if typeof(d) != TYPE_DICTIONARY:
		return
	master_volume = clampf(float(d.get("master", master_volume)), 0.0, 1.0)
	sfx_volume = clampf(float(d.get("sfx", sfx_volume)), 0.0, 1.0)
	music_volume = clampf(float(d.get("music", music_volume)), 0.0, 1.0)
	street_volume = clampf(float(d.get("street", street_volume)), 0.0, 1.0)
	hud_step = clampi(int(d.get("hud_step", 1)), 0, HUD_SCALES.size() - 1)
	text_step = clampi(int(d.get("text_step", 0)), 0, 2)
	for option in [&"left_handed", &"strong_contrast", &"low_motion"]:
		set(option, bool(d.get(option, false)))
	fullscreen = bool(d.get("fullscreen", fullscreen))
	force_stick = bool(d.get("force_stick", force_stick))


func save_settings() -> void:
	var f := FileAccess.open(settings_path, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"master": master_volume,
		"sfx": sfx_volume,
		"music": music_volume,
		"street": street_volume,
		"low_motion": low_motion,
		"left_handed": left_handed,
		"strong_contrast": strong_contrast,
		"text_step": text_step,
		"hud_step": hud_step,
		"fullscreen": fullscreen,
		"force_stick": force_stick,
	}, "\t"))
	f.close()


## 把设置真正落到引擎上（每次改都调，不等到保存）
func apply() -> void:
	for key in CHANNELS:
		_mix(key)
	if not DisplayServer.get_name().begins_with("headless"):
		var want := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
		if DisplayServer.window_get_mode() != want:
			DisplayServer.window_set_mode(want)
	changed.emit()


func _mix(key: StringName, trim_db := 0.0) -> void:
	var idx := AudioServer.get_bus_index(CHANNELS[key])
	var value: float = get(String(key) + "_volume")
	if idx >= 0:
		AudioServer.set_bus_mute(idx, value <= 0.0 or (key == &"master" and _background))
		AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(value, 0.0001)) + trim_db)


func set_level(key: StringName, v: float) -> void:
	if not CHANNELS.has(key):
		return
	set(String(key) + "_volume", clampf(v, 0, 1))
	_mix(key)
	save_settings()


func set_master(v: float) -> void:
	set_level(&"master", v)


func set_sfx(v: float) -> void:
	set_level(&"sfx", v)


func preference(key: StringName, value: Variant) -> void:
	if key == &"text_step":
		text_step = clampi(int(value), 0, 2)
	elif key == &"hud_step":
		hud_step = clampi(int(value), 0, HUD_SCALES.size() - 1)
	elif key in [&"force_stick", &"left_handed", &"strong_contrast", &"low_motion"]:
		set(key, bool(value))
	else:
		return
	save_settings()
	changed.emit()


func set_fullscreen(on: bool) -> void:
	fullscreen = on
	apply()
	save_settings()


func set_force_stick(on: bool) -> void:
	preference(&"force_stick", on)
