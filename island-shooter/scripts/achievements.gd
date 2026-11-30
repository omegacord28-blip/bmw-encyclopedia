class_name Achievements
extends RefCounted
## Achievement list. Unlocks are stored in Game.ach (persisted with the settings).

const LIST := [
	["first_blood", "Перша кров", "Ліквідуйте першого найманця"],
	["veteran", "Ветеран", "Ліквідуйте 50 найманців (за весь час)"],
	["sniper", "Снайпер", "5 пострілів у голову за одну місію"],
	["silent", "Тихий мисливець", "5 тихих ліквідацій ножем (за весь час)"],
	["demolition", "Підривник", "Підірвіть 10 бочок із пальним (за весь час)"],
	["boat", "Морський вовк", "Знищіть патрульний катер"],
	["jeep_kill", "Засідка", "Знищіть патрульний джип"],
	["masts", "Зв'язок перервано", "Знищіть усі 3 радіомачти"],
	["escape", "Втеча", "Пройдіть місію 1"],
	["rescue", "Визволитель", "Пройдіть місію 2"],
	["defender", "Захисник", "Пройдіть місію 3"],
	["heli", "ППО", "Збийте вертоліт найманців"],
]

static func title(id: String) -> String:
	for a in LIST:
		if a[0] == id:
			return a[1]
	return id
