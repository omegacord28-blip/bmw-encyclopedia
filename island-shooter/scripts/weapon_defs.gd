class_name WeaponDefs
extends RefCounted

const DEFS := {
	"knife": {"name": "Ніж", "kind": "melee", "dmg": 55.0, "rate": 0.55, "range": 2.4, "mag": 0, "noise": 3.0},
	"pistol": {"name": "Пістолет «Скат»", "kind": "gun", "mag": 12, "start_reserve": 36, "max_reserve": 96,
		"dmg": 24.0, "rate": 0.26, "auto": false, "spread": 1.2, "spread_ads": 0.3, "pellets": 1,
		"kick": 1.3, "reload": 1.4, "range": 140.0, "ads_fov": 62.0, "noise": 55.0, "pickup_ammo": 24},
	"rifle": {"name": "Автомат «Шершень»", "kind": "gun", "mag": 30, "start_reserve": 90, "max_reserve": 210,
		"dmg": 19.0, "rate": 0.095, "auto": true, "spread": 2.2, "spread_ads": 0.6, "pellets": 1,
		"kick": 0.9, "reload": 2.0, "range": 220.0, "ads_fov": 55.0, "noise": 85.0, "pickup_ammo": 60},
	"shotgun": {"name": "Дробовик «Бурелом»", "kind": "gun", "mag": 6, "start_reserve": 24, "max_reserve": 48,
		"dmg": 11.0, "rate": 0.85, "auto": false, "spread": 5.5, "spread_ads": 4.2, "pellets": 9,
		"kick": 4.0, "reload": 2.4, "range": 50.0, "ads_fov": 65.0, "noise": 95.0, "pickup_ammo": 12},
	"rpg": {"name": "РПГ «Грім»", "kind": "launcher", "mag": 1, "start_reserve": 3, "max_reserve": 6,
		"dmg": 170.0, "rate": 1.0, "auto": false, "spread": 1.0, "spread_ads": 0.2, "pellets": 1,
		"kick": 6.0, "reload": 2.8, "range": 300.0, "ads_fov": 50.0, "noise": 110.0, "pickup_ammo": 2},
	"mg": {"name": "Кулемет", "kind": "gun", "mag": 100, "start_reserve": 0, "max_reserve": 0,
		"dmg": 10.0, "rate": 0.09, "auto": true, "spread": 3.0, "spread_ads": 1.0, "pellets": 1,
		"kick": 1.0, "reload": 4.0, "range": 200.0, "ads_fov": 55.0, "noise": 100.0, "pickup_ammo": 0},
	"sniper": {"name": "Снайперська «Орлиця»", "kind": "gun", "mag": 5, "start_reserve": 15, "max_reserve": 30,
		"dmg": 110.0, "rate": 1.25, "auto": false, "spread": 4.0, "spread_ads": 0.0, "pellets": 1,
		"kick": 3.5, "reload": 2.6, "range": 600.0, "ads_fov": 14.0, "noise": 100.0, "scope": true, "pickup_ammo": 10},
}

static func _vb(root: Node3D, pos: Vector3, size: Vector3, color: Color, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = MeshLib.mat(color, 0.6)
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	return mi

static func _vc(root: Node3D, pos: Vector3, radius: float, length: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = length
	cm.radial_segments = 8
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = MeshLib.mat(color, 0.4)
	mi.position = pos
	mi.rotation = Vector3(PI / 2.0, 0, 0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	return mi

## Builds a weapon model that points along -Z with a "Muzzle" marker at the tip.
## If res://models/wpn_<id>.glb exists it is used instead (give it a Marker3D called "Muzzle").
static func build_model(id: String) -> Node3D:
	var root := Node3D.new()
	root.name = id
	var muzzle := Marker3D.new()
	muzzle.name = "Muzzle"
	var ext := Assets.try_scene("wpn_" + id)
	if ext != null:
		root.add_child(ext)
		var m := ext.find_child("Muzzle", true, false)
		if m:
			return root
	var metal := Color(0.16, 0.17, 0.19)
	var steel := Color(0.55, 0.58, 0.62)
	var wood := Color(0.42, 0.27, 0.14)
	var olive := Color(0.25, 0.30, 0.18)
	var skin := Color(0.80, 0.60, 0.46)
	match id:
		"knife":
			_vb(root, Vector3(0, 0, -0.2), Vector3(0.012, 0.04, 0.26), steel)
			_vb(root, Vector3(0, -0.005, -0.02), Vector3(0.03, 0.035, 0.13), Color(0.1, 0.1, 0.1))
			_vb(root, Vector3(0.0, -0.05, 0.02), Vector3(0.07, 0.06, 0.1), skin)
			muzzle.position = Vector3(0, 0, -0.34)
		"pistol":
			_vb(root, Vector3(0, 0, -0.1), Vector3(0.05, 0.055, 0.2), metal)
			_vb(root, Vector3(0, -0.075, -0.02), Vector3(0.045, 0.11, 0.06), Color(0.1, 0.1, 0.11), Vector3(-0.2, 0, 0))
			_vb(root, Vector3(0, -0.1, -0.01), Vector3(0.035, 0.1, 0.045), Color(0.25, 0.25, 0.27), Vector3(-0.2, 0, 0)).name = "Mag"
			_vb(root, Vector3(0.0, -0.1, 0.0), Vector3(0.07, 0.07, 0.09), skin)
			_vb(root, Vector3(0, 0.035, -0.1), Vector3(0.012, 0.015, 0.012), steel)
			muzzle.position = Vector3(0, 0.0, -0.215)
		"rifle":
			_vb(root, Vector3(0, 0, -0.25), Vector3(0.06, 0.09, 0.55), metal)
			_vb(root, Vector3(0, -0.01, 0.15), Vector3(0.05, 0.08, 0.22), wood)
			_vb(root, Vector3(0, -0.11, -0.2), Vector3(0.04, 0.14, 0.07), Color(0.2, 0.2, 0.2), Vector3(0.25, 0, 0)).name = "Mag"
			_vb(root, Vector3(0, 0.015, -0.66), Vector3(0.025, 0.025, 0.3), steel)
			_vb(root, Vector3(0, -0.005, -0.5), Vector3(0.07, 0.07, 0.25), wood)
			_vb(root, Vector3(0, 0.065, -0.35), Vector3(0.015, 0.04, 0.02), metal)
			_vb(root, Vector3(0.0, -0.08, -0.5), Vector3(0.07, 0.06, 0.1), skin)
			muzzle.position = Vector3(0, 0.015, -0.82)
		"shotgun":
			_vb(root, Vector3(0, 0.02, -0.4), Vector3(0.04, 0.04, 0.7), steel)
			_vb(root, Vector3(0, -0.025, -0.32), Vector3(0.035, 0.035, 0.55), metal)
			_vb(root, Vector3(0, -0.025, -0.35), Vector3(0.06, 0.06, 0.2), wood).name = "Pump"
			_vb(root, Vector3(0, 0, -0.05), Vector3(0.06, 0.09, 0.28), metal)
			_vb(root, Vector3(0, -0.02, 0.2), Vector3(0.05, 0.1, 0.3), wood)
			_vb(root, Vector3(0.0, -0.08, -0.35), Vector3(0.07, 0.06, 0.1), skin)
			muzzle.position = Vector3(0, 0.02, -0.76)
		"rpg":
			_vc(root, Vector3(0, 0.02, -0.25), 0.055, 1.0, olive)
			_vc(root, Vector3(0, 0.02, -0.83), 0.075, 0.2, Color(0.35, 0.38, 0.3))
			_vb(root, Vector3(0, -0.1, -0.15), Vector3(0.05, 0.14, 0.06), metal)
			_vb(root, Vector3(0, -0.1, -0.45), Vector3(0.05, 0.12, 0.05), metal)
			_vb(root, Vector3(0.07, 0.09, -0.35), Vector3(0.02, 0.05, 0.12), metal)
			_vb(root, Vector3(0.0, -0.08, -0.5), Vector3(0.07, 0.06, 0.1), skin)
			muzzle.position = Vector3(0, 0.02, -0.95)
		"mg":
			_vb(root, Vector3(0, 0, -0.3), Vector3(0.09, 0.12, 0.7), metal)
			_vb(root, Vector3(0, 0.02, -0.95), Vector3(0.045, 0.045, 0.7), steel)
			_vb(root, Vector3(0, -0.1, -0.15), Vector3(0.14, 0.12, 0.18), Color(0.25, 0.3, 0.18))
			_vb(root, Vector3(0, -0.02, 0.18), Vector3(0.06, 0.1, 0.25), metal)
			for sx in [-0.08, 0.08]:
				_vb(root, Vector3(sx, -0.18, -0.85), Vector3(0.02, 0.3, 0.02), steel, Vector3(0, 0, sx * 3.0))
			muzzle.position = Vector3(0, 0.02, -1.32)
		"sniper":
			_vb(root, Vector3(0, 0, -0.2), Vector3(0.055, 0.08, 0.5), metal)
			_vb(root, Vector3(0, 0.01, -0.8), Vector3(0.025, 0.025, 0.65), steel)
			_vb(root, Vector3(0, -0.02, 0.15), Vector3(0.05, 0.1, 0.3), olive)
			_vc(root, Vector3(0, 0.085, -0.2), 0.03, 0.3, Color(0.08, 0.08, 0.09))
			_vb(root, Vector3(0.05, 0.03, -0.05), Vector3(0.03, 0.02, 0.05), steel)
			_vb(root, Vector3(0, -0.07, -0.18), Vector3(0.04, 0.07, 0.09), Color(0.15, 0.15, 0.16)).name = "Mag"
			_vb(root, Vector3(0.0, -0.08, -0.4), Vector3(0.07, 0.06, 0.1), skin)
			muzzle.position = Vector3(0, 0.01, -1.13)
	root.add_child(muzzle)
	return root

const MODS := {
	"suppressor": {"name": "Глушник", "short": "глушник", "for": ["pistol", "rifle"]},
	"extmag": {"name": "Розширений магазин", "short": "магазин+", "for": ["pistol", "rifle"]},
	"scope": {"name": "Оптичний приціл", "short": "оптика", "for": ["rifle"]},
}

## Weapon stats with the player's attachments applied.
static func with_mods(id: String, mods: Dictionary) -> Dictionary:
	var d: Dictionary = DEFS[id].duplicate()
	var tags: Array[String] = []
	if mods.has("suppressor") and id in ["pistol", "rifle"]:
		d["noise"] = d["noise"] * 0.2
		d["dmg"] = d["dmg"] * 0.9
		tags.append("глушник")
	if mods.has("extmag") and id in ["pistol", "rifle"]:
		d["mag"] = 18 if id == "pistol" else 45
		tags.append("магазин+")
	if mods.has("scope") and id == "rifle":
		d["ads_fov"] = 30.0
		d["spread_ads"] = 0.3
		tags.append("оптика")
	if not tags.is_empty():
		d["name"] = "%s [%s]" % [d["name"], ", ".join(tags)]
	d["suppressed"] = tags.has("глушник")
	return d
