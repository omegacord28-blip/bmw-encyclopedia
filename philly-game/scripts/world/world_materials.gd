class_name WorldMaterials
extends RefCounted
## Shared materials for the streamed world. Textures are the generated detail maps in
## assets/textures (see tools/make_textures.py); they are multiplied by per-vertex colours, so a
## missing texture just means flat colours. Main thread only.

const TEX_DIR := "res://assets/textures/"
const SURFACES := ["ground", "lawn", "asphalt", "sidewalk", "paint", "water", "lamp_pool", "w0", "w1", "w2", "w3", "roof",
		"trim", "props", "lamp_head", "parked_body", "parked_trim"]

## How a soaked surface looks: [colour multiplier, roughness, specular]
const WET_LOOK := {
	"asphalt": [Color(0.60, 0.62, 0.68), 0.30, 0.8], "sidewalk": [Color(0.72, 0.74, 0.78), 0.50, 0.5],
	"ground": [Color(0.78, 0.82, 0.80), 0.85, 0.2], "lawn": [Color(0.78, 0.82, 0.80), 0.85, 0.2],
	"roof": [Color(0.78, 0.80, 0.84), 0.55, 0.4],
	"paint": [Color(0.85, 0.86, 0.9), 0.5, 0.4],
}

static var _mats := {}
static var _dry := {}                 # name -> [roughness, specular] of the dry look
static var per_pixel := true          # per-pixel lighting (needed for shadows); per-vertex is cheaper
static var night := 0.0               # 0 day .. 1 night: lights up the windows
static var wet := 0.0                 # 0 dry .. 1 soaked (rain)


static func _tex(file: String) -> Texture2D:
	var path := TEX_DIR + file
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


static func _make(name: String) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED      # OSM footprints have no guaranteed winding
	m.roughness = 1.0
	m.metallic_specular = 0.1
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	match name:
		"ground":
			m.albedo_texture = _tex("ground.png")
		"asphalt":
			m.albedo_texture = _tex("asphalt.png")
			m.roughness = 0.9
			m.metallic_specular = 0.25
		"sidewalk":
			m.albedo_texture = _tex("sidewalk.png")
		"lawn":
			m.albedo_texture = _tex("lawn.png")
		"paint":
			m.roughness = 0.75
		"parked_body":
			m.roughness = 0.4
			m.metallic_specular = 0.6
		"parked_trim":
			m.vertex_color_use_as_albedo = false
			m.albedo_texture = CarModel.trim_texture()
			m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
			m.roughness = 0.5
		"lamp_head":
			m.emission_enabled = true
			m.emission = Color(1.0, 0.82, 0.5)
			m.emission_energy_multiplier = 0.0
		"lamp_pool":     # soft warm light spot on the road, visible only at night
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.albedo_color = Color(1.0, 0.86, 0.55, 0.0)
		"water":
			m.albedo_texture = _tex("water.png")
			m.roughness = 0.12
			m.metallic_specular = 0.8
		"roof":
			m.albedo_texture = _tex("roof.png")
		"w0", "w1", "w2", "w3":
			var f: String = ["facade_brick", "facade_glass", "facade_industrial", "facade_house"][int(name.substr(1))]
			m.albedo_texture = _tex(f + ".png")
			var emit := _tex(f + "_emit.png")
			if emit != null:
				m.emission_enabled = true
				m.emission_texture = emit
				m.emission_energy_multiplier = 0.0
			if name == "w1":
				m.roughness = 0.35
				m.metallic_specular = 0.7
	return m


static func get_mat(name: String) -> StandardMaterial3D:
	if not _mats.has(name):
		var m := _make(name)
		_mats[name] = m
		_dry[name] = [m.roughness, m.metallic_specular]
		_apply_shading(m)
		_apply_wet(m, name)
	return _mats[name]


static func _apply_wet(m: StandardMaterial3D, name: String) -> void:
	if not WET_LOOK.has(name):
		return
	var look: Array = WET_LOOK[name]
	var dry: Array = _dry[name]
	m.albedo_color = Color.WHITE.lerp(look[0], wet)
	m.roughness = lerpf(dry[0], look[1], wet)
	m.metallic_specular = lerpf(dry[1], look[2], wet)


## 0 = dry, 1 = soaked: roads and ground darken and turn glossy.
static func set_wet(f: float) -> void:
	if absf(f - wet) < 0.01 and not (f == 0.0 and wet != 0.0):
		return
	wet = f
	for name: String in WET_LOOK:
		if _mats.has(name):
			_apply_wet(_mats[name], name)


static func _apply_shading(m: StandardMaterial3D) -> void:
	if m.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
		return
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL if per_pixel else BaseMaterial3D.SHADING_MODE_PER_VERTEX


static func set_per_pixel(on: bool) -> void:
	per_pixel = on
	for m: StandardMaterial3D in _mats.values():
		_apply_shading(m)


## 0 = day, 1 = full night: facade windows glow.
static func set_night(f: float) -> void:
	if absf(f - night) < 0.01:
		return
	night = f
	for name in ["w0", "w1", "w2", "w3"]:
		if _mats.has(name):
			(_mats[name] as StandardMaterial3D).emission_energy_multiplier = f * 2.2
	if _mats.has("lamp_head"):
		(_mats["lamp_head"] as StandardMaterial3D).emission_energy_multiplier = f * 3.0
	if _mats.has("lamp_pool"):
		(_mats["lamp_pool"] as StandardMaterial3D).albedo_color.a = f * 0.55
