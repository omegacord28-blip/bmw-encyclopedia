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
    var pixelated: Boolean
        get() = prefs.getBoolean("pixel", false)
        set(v) { prefs.putBoolean("pixel", v); prefs.flush() }
    var vibration: Boolean
        get() = prefs.getBoolean("vibration", true)
        set(v) { prefs.putBoolean("vibration", v); prefs.flush() }
}

class RaceEntry(val time: Float, val place: Int, val tricks: Int)

/** Best lap, best race, best trick score and a top-5 table of race times. */
class Records(private val prefs: Preferences) {
    companion object {
        const val TOP = 5
        fun open(): Preferences = Gdx.app.getPreferences("snowdrift_rush")
    }

    var bestLap: Float
        get() = prefs.getFloat("bestLap", 0f)
        private set(v) { prefs.putFloat("bestLap", v) }
    var bestRace: Float
        get() = prefs.getFloat("bestRace", 0f)
        private set(v) { prefs.putFloat("bestRace", v) }
    var bestTricks: Int
        get() = prefs.getInteger("bestTricks", 0)
        private set(v) { prefs.putInteger("bestTricks", v) }
    var races: Int
        get() = prefs.getInteger("races", 0)
        private set(v) { prefs.putInteger("races", v) }
    var wins: Int
        get() = prefs.getInteger("wins", 0)
        private set(v) { prefs.putInteger("wins", v) }

    fun top(): List<RaceEntry> = (0 until TOP).mapNotNull { i ->
        val t = prefs.getFloat("top${i}_time", 0f)
        if (t <= 0f) null else RaceEntry(t, prefs.getInteger("top${i}_place", 6), prefs.getInteger("top${i}_tricks", 0))
    }

    class Outcome(val newBestLap: Boolean, val newBestRace: Boolean, val newBestTricks: Boolean, val rank: Int)

    /** Stores a finished race. [lap] is the player's best lap (0 if none). */
    fun submit(time: Float, lap: Float, tricks: Int, place: Int): Outcome {
        val nl = lap > 0f && (bestLap <= 0f || lap < bestLap)
        if (nl) bestLap = lap
        val nr = bestRace <= 0f || time < bestRace
        if (nr) bestRace = time
        val nt = tricks > bestTricks
        if (nt) bestTricks = tricks
        races += 1
        if (place == 1) wins += 1
        val list = ArrayList(top())
        list.add(RaceEntry(time, place, tricks))
        list.sortBy { it.time }
        while (list.size > TOP) list.removeAt(list.size - 1)
        for (i in 0 until TOP) {
            if (i < list.size) {
                prefs.putFloat("top${i}_time", list[i].time)
                prefs.putInteger("top${i}_place", list[i].place)
                prefs.putInteger("top${i}_tricks", list[i].tricks)
            } else {
                prefs.putFloat("top${i}_time", 0f)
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
