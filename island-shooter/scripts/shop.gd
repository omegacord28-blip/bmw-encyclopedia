class_name Shop
extends RefCounted
## Arsenal: permanent purchases paid with money earned in missions.

const WEAPONS := [
	["rifle", "Автомат «Шершень»", 300],
	["shotgun", "Дробовик «Бурелом»", 400],
	["sniper", "Снайперська «Орлиця»", 600],
	["rpg", "РПГ «Грім»", 900],
]
const MODS := [
	["suppressor", "Глушник", 400],
	["extmag", "Розширений магазин", 350],
	["scope", "Оптичний приціл", 450],
]
## id, name, description per level, prices per level
const SKILLS := [
	["health", "Витривалість", "+15 до максимального здоров'я", [300, 600, 900]],
	["armor", "Бронежилет", "+25 броні на старті місії", [250, 500, 750]],
	["stealth", "Тиха хода", "кроки чути ближче (−25% / −45% / −60%)", [300, 500, 700]],
	["reload", "Швидкі руки", "перезарядка швидша (−15% / −28% / −40%)", [300, 550, 800]],
	["grenades", "Підривник", "+1 граната на старті", [200, 400, 600]],
]

static func skill(id: String) -> int:
	return int(Game.skills.get(id, 0))

static func max_health() -> float:
	return 100.0 + 15.0 * skill("health")

static func noise_mult() -> float:
	return [1.0, 0.75, 0.55, 0.4][skill("stealth")]

static func reload_mult() -> float:
	return [1.0, 0.85, 0.72, 0.6][skill("reload")]

static func buy(price: int) -> bool:
	if Game.money < price:
		return false
	Game.money -= price
	Game.save_settings()
	return true

## Applies bought gear and skills to a freshly started mission.
static func equip(p: Player) -> void:
	p.max_health = max_health()
	p.health = p.max_health
	p.armor = minf(100.0, p.armor + 25.0 * skill("armor"))
	p.weapons.add_grenades(skill("grenades"))
	for m in MODS:
		if Game.owned.has(m[0]):
			p.weapons.mods[m[0]] = true
	for id in Game.loadout:
		if Game.owned.has(id) and not (id in p.weapons.slots) and p.weapons.slots.has(""):
			var d: Dictionary = WeaponDefs.DEFS[id]
			p.weapons.give_weapon(id, int(d["start_reserve"]))
	p.weapons._select(1)
