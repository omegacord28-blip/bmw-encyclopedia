class_name WorldMaterials
extends RefCounted
## Shared materials for the streamed world. Textures are the generated detail maps in
## assets/textures (see tools/make_textures.py); they are multiplied by per-vertex colours, so a
## missing texture just means flat colours. Main thread only.

const TEX_DIR := "res://assets/textures/"
const SURFACES := ["ground", "asphalt", "sidewalk", "paint", "water", "lamp_pool", "w0", "w1", "w2", "roof",
		"props", "lamp_head", "parked_body", "parked_trim"]

static var _mats := {}
static var per_pixel := true          # per-pixel lighting (needed for shadows); per-vertex is cheaper
static var night := 0.0               # 0 day .. 1 night: lights up the windows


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
		"w0", "w1", "w2":
			var f: String = ["facade_brick", "facade_glass", "facade_industrial"][int(name.substr(1))]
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
		_mats[name] = _make(name)
		_apply_shading(_mats[name])
	return _mats[name]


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
	for name in ["w0", "w1", "w2"]:
		if _mats.has(name):
			(_mats[name] as StandardMaterial3D).emission_energy_multiplier = f * 2.2
	if _mats.has("lamp_head"):
		(_mats["lamp_head"] as StandardMaterial3D).emission_energy_multiplier = f * 3.0
	if _mats.has("lamp_pool"):
		(_mats["lamp_pool"] as StandardMaterial3D).albedo_color.a = f * 0.55
