class_name Roadblock
extends Node3D
## A police roadblock: two cruisers parked in a V across the road with a striped barrier between them.
## All solid (static bodies on the world layer), lights flashing. PoliceManager places one ahead of a
## fleeing car at 3+ stars and removes it once it is passed or the chase is over.

var center := Vector2.ZERO
var tangent := Vector2.RIGHT
var width := 7.0

var _bars: Array[Node3D] = []
var _flash := OmniLight3D.new()       # red / blue glow on the road around the cruisers
var _phase := randf()


## `pos` on the road (xz), `y` the road surface there, `tan` unit direction of the road.
func setup(pos: Vector2, y: float, tan: Vector2, road_width: float) -> void:
	name = "Roadblock"
	center = pos
	tangent = tan
	width = road_width
	var nrm := Vector2(-tan.y, tan.x)
	var yaw0 := atan2(-tan.x, -tan.y)
	for k in 2:
		var side := -1.0 if k == 0 else 1.0
		var c := pos + nrm * side * road_width * 0.24
		var car := StaticBody3D.new()
		car.name = "Cruiser%d" % k
		CarModel.add_collision(car, CarModel.POLICE)
		var bar := CarModel.add_body(car, Color(0.06, 0.07, 0.1), CarModel.POLICE)
		CarModel.add_static_wheels(car, CarModel.POLICE)
		_bars.append(bar)
		add_child(car)
		car.global_transform = Transform3D(Basis(Vector3.UP, yaw0 + side * deg_to_rad(62.0)), Vector3(c.x, y + 0.22, c.y))
	_flash.omni_range = 26.0
	_flash.light_energy = 3.0
	_flash.shadow_enabled = false
	_flash.position = Vector3(pos.x, y + 2.6, pos.y)
	_flash.top_level = true
	add_child(_flash)
	# striped barrier across the middle
	var barrier := StaticBody3D.new()
	barrier.name = "Barrier"
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.6, 1.0, 0.3)
	cs.shape = box
	cs.position = Vector3(0.0, 0.5, 0.0)
	barrier.add_child(cs)
	for i in 4:
		CarModel.add_box(barrier, Vector3(0.65, 0.5, 0.12), Vector3(-0.97 + i * 0.65, 0.75, 0.0),
			Color(0.95, 0.95, 0.95) if i % 2 == 0 else Color(0.85, 0.1, 0.08))
	add_child(barrier)
	barrier.global_transform = Transform3D(Basis(Vector3.UP, yaw0), Vector3(pos.x, y + 0.15, pos.y))


func _process(delta: float) -> void:
	_phase += delta * 2.6
	for b in _bars:
		CarModel.flash_bar(b, _phase, true)
	_flash.light_color = Color(1.0, 0.1, 0.05) if fmod(_phase, 1.0) < 0.5 else Color(0.1, 0.25, 1.0)
