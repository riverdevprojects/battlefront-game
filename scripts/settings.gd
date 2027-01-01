extends Node
## Autoload: the player's options, kept between launches in user://settings.cfg.

const PATH := "user://settings.cfg"
const DEFAULTS := {"sensitivity": 1.0, "ads_sensitivity": 1.0, "invert_y": false, "fov": 75.0,
	"volume": 1.0, "lighter": true, "show_fps": false, "fullscreen": false, "name": "Player", "address": "",
	"pad_sensitivity": 1.0, "pad_ads_sensitivity": 1.0, "pad_invert_y": false, "pad_deadzone": 0.15}

var values := DEFAULTS.duplicate()

func _ready() -> void:
	var file := ConfigFile.new()
	if file.load(PATH) == OK:
		for key in DEFAULTS:
			var v: Variant = file.get_value("settings", key, DEFAULTS[key])
			if typeof(v) == typeof(DEFAULTS[key]):
				values[key] = v
	apply()

func get_value(key: String) -> Variant:
	return values[key]

func set_value(key: String, value: Variant) -> void:
	values[key] = value
	apply()
	save()

func reset(keys: Array) -> void:
	for key in keys:
		values[key] = DEFAULTS[key]
	apply()
	save()

func save() -> void:
	var file := ConfigFile.new()
	for key in values:
		file.set_value("settings", key, values[key])
	file.save(PATH)

func apply() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(0.0001, values.volume)))
	if DisplayServer.get_name() != "headless":
		var want := DisplayServer.WINDOW_MODE_FULLSCREEN if values.fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
		var now := DisplayServer.window_get_mode()
		if (now == DisplayServer.WINDOW_MODE_FULLSCREEN) != values.fullscreen:
			DisplayServer.window_set_mode(want)
