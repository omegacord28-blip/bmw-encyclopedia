package snowrush

import com.badlogic.gdx.Preferences

/** One tunable part of the player's machine. Level 0 is stock, [MAX] is fully tuned. */
enum class Part(val label: String, val desc: String) {
    ENGINE("ДВИГУН", "РОЗГІН І МАКС. ШВИДКІСТЬ"),
    TURBO("ТУРБО", "ДОВШЕ ТРИМАЄ ПРИСКОРЕННЯ"),
    GRIP("ЗЧЕПЛЕННЯ", "КРАЩЕ НА ЛЬОДІ Й У ПОВОРОТАХ"),
    FRAME("РАМА", "МІЦНІШЕ ПРИЗЕМЛЕННЯ, ШВИДШІ ТРЮКИ");

    companion object {
        const val MAX = 5
        val PRICES = intArrayOf(150, 300, 500, 800, 1200)
    }
}

/** Multipliers applied on top of the vehicle's own handling (all 1 when stock). */
class Upgrades(
    val accel: Float = 1f, val vmax: Float = 1f, val turboUse: Float = 1f,
    val grip: Float = 1f, val crashTol: Float = 1f, val trick: Float = 1f,
) {
    companion object {
        val STOCK = Upgrades()
        fun of(engine: Int, turbo: Int, grip: Int, frame: Int) = Upgrades(
            accel = 1f + 0.03f * engine, vmax = 1f + 0.012f * engine,
            turboUse = 1f - 0.09f * turbo,
            grip = 1f + 0.035f * grip,
            crashTol = 1f + 0.05f * frame, trick = 1f + 0.025f * frame,
        )
    }
}

enum class Achievement(val title: String, val desc: String, val reward: Int) {
    FIRST_WIN("ПЕРША ПЕРЕМОГА", "ВИГРАЙ БУДЬ-ЯКУ ГОНКУ", 200),
    PODIUM("НА П'ЄДЕСТАЛІ", "ФІНІШУЙ У ТРІЙЦІ", 100),
    CLEAN("БЕЗ ПАДІНЬ", "ПРОЇДЬ ГОНКУ БЕЗ ЖОДНОГО ПАДІННЯ", 150),
    TRICKS_1K("ТРЮКАЧ", "1000 ОЧОК ТРЮКІВ ЗА ГОНКУ", 150),
    TRICKS_5K("КОРОЛЬ ПОВІТРЯ", "5000 ОЧОК ТРЮКІВ ЗА ГОНКУ", 400),
    DOUBLE("ПОДВІЙНЕ", "ПОДВІЙНЕ САЛЬТО, БОЧКА АБО ГВИНТ", 200),
    COMBO5("КОМБО x5", "ДОВЕДИ КОМБО ДО x5", 300),
    SPEED("БЛИСКАВКА", "РОЗЖЕНИСЬ ДО 180 КМ/Г", 150),
    BIKE_WIN("МОТО-ПЕРЕМОГА", "ВИГРАЙ НА СНІГОЦИКЛІ", 250),
    ALL_TRACKS("МАНДРІВНИК", "ПРОЇДЬ УСІ ТРАСИ", 300),
    RACES10("ГОНЩИК", "ПРОЇДЬ 10 ГОНОК", 200),
    RACES50("ВЕТЕРАН", "ПРОЇДЬ 50 ГОНОК", 800),
    CHAMPION("ЧЕМПІОН", "ВИГРАЙ ЧЕМПІОНАТ", 600),
    HARD_WIN("БЕЗ ПОБЛАЖОК", "ВИГРАЙ НА ВИСОКІЙ СКЛАДНОСТІ", 500),
    TUNED("ПОВНИЙ ТЮНІНГ", "ПРОКАЧАЙ УСЕ ДО МАКСИМУМУ", 1000),
    LAST_ONE("ОСТАННІЙ НА ТРАСІ", "ВИГРАЙ ВИБУВАННЯ", 300),
    TRICK_ATTACK("ШОУМЕН", "8000 ОЧОК У ТРЮК-АТАЦІ", 400),
    DRIFT("КОРОЛЬ ЗАНОСУ", "ДРИФТ 3 СЕКУНДИ БЕЗ ЗУПИНКИ", 200),
    COLLECTOR("СКАРБНИЧКА", "ЗБЕРИ 50 МОНЕТ НА ТРАСІ ЗА ГОНКУ", 250),
}

/** Coins, garage levels, achievements and per-player career counters. */
class Progress(private val prefs: Preferences) {
    var coins: Int
        get() = prefs.getInteger("coins", 0)
        private set(v) { prefs.putInteger("coins", v.coerceAtLeast(0)); prefs.flush() }
    var totalRaces: Int
        get() = prefs.getInteger("careerRaces", 0)
        private set(v) { prefs.putInteger("careerRaces", v); prefs.flush() }

    fun level(p: Part): Int = prefs.getInteger("up_${p.name}", 0).coerceIn(0, Part.MAX)
    fun price(p: Part): Int = if (level(p) >= Part.MAX) 0 else Part.PRICES[level(p)]

    /** Buys the next level of [p]; false if maxed or too expensive. */
    fun buy(p: Part): Boolean {
        val l = level(p)
        if (l >= Part.MAX || coins < Part.PRICES[l]) return false
        coins -= Part.PRICES[l]
        prefs.putInteger("up_${p.name}", l + 1); prefs.flush()
        return true
    }

    fun upgrades(): Upgrades = Upgrades.of(level(Part.ENGINE), level(Part.TURBO), level(Part.GRIP), level(Part.FRAME))
    val fullyTuned get() = Part.values().all { level(it) >= Part.MAX }

    fun has(a: Achievement) = prefs.getBoolean("ach_${a.name}", false)
    val unlockedCount get() = Achievement.values().count { has(it) }

    /** Unlocks [a] if new, pays its reward and returns true. */
    fun unlock(a: Achievement): Boolean {
        if (has(a)) return false
        prefs.putBoolean("ach_${a.name}", true)
        prefs.putInteger("coins", coins + a.reward)
        prefs.flush()
        return true
    }

    fun visited(track: Int) = prefs.getBoolean("visited_$track", false)
    fun markVisited(track: Int) { prefs.putBoolean("visited_$track", true); prefs.flush() }

    /** Coins for a finished race: position, trick score and difficulty. */
    fun raceReward(place: Int, tricks: Int, difficulty: Int): Int {
        val base = intArrayOf(120, 85, 60, 40, 30, 20).getOrElse(place - 1) { 20 }
        val mul = floatArrayOf(0.8f, 1f, 1.3f)[difficulty.coerceIn(0, 2)]
        return ((base + tricks / 25) * mul).toInt()
    }

    fun earn(n: Int) { coins += n }
    fun countRace() { totalRaces += 1 }
}
