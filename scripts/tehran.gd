extends "res://scripts/level.gd"
## "Tehran Rooftops". Stub: the map builder replaces this file's contents.

func build() -> void:
	screen_fx = false
	extent = Vector2(64, 48)
	objective = "CLEAR THE ROOFTOPS"
	player_spawn = Vector3(6.0, 0.05, 42.0)
	var we := WorldEnvironment.new()
	environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.55, 0.45, 0.38)
	environment.ambient_light_color = Color(0.8, 0.75, 0.7)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	we.environment = environment
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 40, 0)
	add_child(sun)
	Fx.box(self, Vector3(64, 0.2, 48), Vector3(32, -0.1, 24), Fx.mat(Color(0.4, 0.35, 0.3)))
	_collide(Vector3(64, 0.2, 48), Vector3(32, -0.1, 24), false)
	floors = [{"rect": Rect2(0, 0, 64, 48), "y": 0.0}]
	droid_spawns = [[Vector3(32, 0, 24), [Vector3(28, 0, 24), Vector3(36, 0, 24)]]]
