package snowrush

import com.badlogic.gdx.Gdx
import com.badlogic.gdx.Preferences

/** Persistent options, stored through libGDX Preferences (SharedPreferences on Android). */
class Settings(private val prefs: Preferences) {
    var tilt: Boolean
        get() = prefs.getBoolean("tilt", false)
        set(v) { prefs.putBoolean("tilt", v); prefs.flush() }
    var sound: Boolean
        get() = prefs.getBoolean("sound", true)
        set(v) { prefs.putBoolean("sound", v); prefs.flush() }
    /** The old PS1 look is gone: always false (kept so old code paths compile). */
    val pixelated: Boolean get() = false
    var quality: Int
        get() = prefs.getInteger("quality", 0)
        set(v) { prefs.putInteger("quality", v); prefs.flush() }
    var tod: Int
        get() = prefs.getInteger("tod", 0)
        set(v) { prefs.putInteger("tod", v); prefs.flush() }
    var difficulty: Int
        get() = prefs.getInteger("difficulty", 1)
        set(v) { prefs.putInteger("difficulty", v); prefs.flush() }
    var ghost: Boolean
        get() = try { prefs.getBoolean("ghost", true) } catch (e: Exception) { true }
        set(v) { prefs.putBoolean("ghost", v); prefs.flush() }
    var sensitivity: Int
        get() = prefs.getInteger("sensitivity", 1)
        set(v) { prefs.putInteger("sensitivity", v); prefs.flush() }
    var buttonSize: Int
        get() = prefs.getInteger("buttonSize", 1)
        set(v) { prefs.putInteger("buttonSize", v); prefs.flush() }
    var music: Boolean
        get() = prefs.getBoolean("music", true)
        set(v) { prefs.putBoolean("music", v); prefs.flush() }
    var suit: Int
        get() = prefs.getInteger("suit", 0)
        set(v) { prefs.putInteger("suit", v); prefs.flush() }
    var camMode: Int
        get() = prefs.getInteger("camMode", 0)
        set(v) { prefs.putInteger("camMode", v); prefs.flush() }
    var trickCam: Boolean
        get() = prefs.getBoolean("trickCam", true)
        set(v) { prefs.putBoolean("trickCam", v); prefs.flush() }
    var weather: Int
        get() = prefs.getInteger("weather", 1)
        set(v) { prefs.putInteger("weather", v); prefs.flush() }
    var color: Int
        get() = prefs.getInteger("color", 0)
        set(v) { prefs.putInteger("color", v); prefs.flush() }
    var vehicle: Int
        get() = prefs.getInteger("vehicle", 0)
        set(v) { prefs.putInteger("vehicle", v); prefs.flush() }
    var lastTrack: Int
        get() = prefs.getInteger("lastTrack", 0)
        set(v) { prefs.putInteger("lastTrack", v); prefs.flush() }
    var mode: Int
        get() = prefs.getInteger("mode", 0)
        set(v) { prefs.putInteger("mode", v); prefs.flush() }
    var vibration: Boolean
        get() = prefs.getBoolean("vibration", true)
        set(v) { prefs.putBoolean("vibration", v); prefs.flush() }
}

class RaceEntry(val time: Float, val place: Int, val tricks: Int)

/** Best lap, best race, best trick score and a top-5 table of race times. */
class Records(private val prefs: Preferences, private val id: String = "") {
    private fun k(name: String) = if (id.isEmpty()) name else "${id}_$name"
    companion object {
        const val TOP = 5
        fun open(): Preferences = Gdx.app.getPreferences("snowdrift_rush")
    }

    var bestLap: Float
        get() = prefs.getFloat(k("bestLap"), 0f)
        private set(v) { prefs.putFloat(k("bestLap"), v) }
    var bestRace: Float
        get() = prefs.getFloat(k("bestRace"), 0f)
        private set(v) { prefs.putFloat(k("bestRace"), v) }
    var bestTricks: Int
        get() = prefs.getInteger(k("bestTricks"), 0)
        private set(v) { prefs.putInteger(k("bestTricks"), v) }
    var races: Int
        get() = prefs.getInteger(k("races"), 0)
        private set(v) { prefs.putInteger(k("races"), v) }
    val ghostTime: Float get() = prefs.getFloat(k("ghostTime"), 0f)
    fun loadGhost(): Ghost? = Ghost.decode(prefs.getString(k("ghostData"), ""))
    fun saveGhost(g: Ghost, lapTime: Float) {
        prefs.putString(k("ghostData"), g.encode()); prefs.putFloat(k("ghostTime"), lapTime); prefs.flush()
    }

    var trickAttackBest: Int
        get() = prefs.getInteger(k("taBest"), 0)
        set(v) { prefs.putInteger(k("taBest"), v); prefs.flush() }
    var elimWins: Int
        get() = prefs.getInteger(k("elimWins"), 0)
        set(v) { prefs.putInteger(k("elimWins"), v); prefs.flush() }

    var podiums: Int
        get() = prefs.getInteger(k("podiums"), 0)
        set(v) { prefs.putInteger(k("podiums"), v); prefs.flush() }
    var champs: Int
        get() = prefs.getInteger(k("champs"), 0)
        set(v) { prefs.putInteger(k("champs"), v); prefs.flush() }
    var wins: Int
        get() = prefs.getInteger(k("wins"), 0)
        private set(v) { prefs.putInteger(k("wins"), v) }

    fun top(): List<RaceEntry> = (0 until TOP).mapNotNull { i ->
        val t = prefs.getFloat(k("top${i}_time"), 0f)
        if (t <= 0f) null else RaceEntry(t, prefs.getInteger(k("top${i}_place"), 6), prefs.getInteger(k("top${i}_tricks"), 0))
    }

    class Outcome(val newBestLap: Boolean, val newBestRace: Boolean, val newBestTricks: Boolean, val rank: Int)

    /** Stores a finished race. [lap] is the player's best lap (0 if none). */
    fun submit(time: Float, lap: Float, tricks: Int, place: Int, countWin: Boolean = true): Outcome {
        val nl = lap > 0f && (bestLap <= 0f || lap < bestLap)
        if (nl) bestLap = lap
        val nr = bestRace <= 0f || time < bestRace
        if (nr) bestRace = time
        val nt = tricks > bestTricks
        if (nt) bestTricks = tricks
        races += 1
        if (place == 1 && countWin) wins += 1
        val list = ArrayList(top())
        list.add(RaceEntry(time, place, tricks))
        list.sortBy { it.time }
        while (list.size > TOP) list.removeAt(list.size - 1)
        for (i in 0 until TOP) {
            if (i < list.size) {
                prefs.putFloat(k("top${i}_time"), list[i].time)
                prefs.putInteger(k("top${i}_place"), list[i].place)
                prefs.putInteger(k("top${i}_tricks"), list[i].tricks)
            } else {
                prefs.putFloat(k("top${i}_time"), 0f)
            }
        }
        prefs.flush()
        return Outcome(nl, nr, nt, list.indexOfFirst { it.time == time } + 1)
    }
}

fun formatTime(t: Float): String {
    if (t <= 0f) return "--:--.--"
    val total = (t * 100f + 0.5f).toInt()
    val cs = total % 100
    val sec = (total / 100) % 60
    val min = total / 6000
    return "%02d:%02d.%02d".format(min, sec, cs)
}
