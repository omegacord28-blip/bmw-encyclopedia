package snowrush

import kotlin.math.abs
import kotlin.math.hypot
import kotlin.test.Test
import kotlin.test.assertTrue

class MultiTrackTest {
    @Test
    fun everyTrackIsSane() {
        val out = StringBuilder()
        for (def in TrackDefs.ALL) {
            val t = Track(def)
            var sep = 1e9f
            for (i in 0 until t.n step 2) for (j in i + 1 until t.n step 2) {
                val d = minOf(j - i, t.n - (j - i)) * t.ds
                if (d > 200f) sep = minOf(sep, hypot(t.cx[i] - t.cx[j], t.cz[i] - t.cz[j]))
            }
            var minR = 1e9f
            for (i in 0 until t.n) minR = minOf(minR, 1f / maxOf(1e-4f, abs(t.curv[i])))
            // each ramp must sit on a nearly straight bit of road
            for (r in t.ramps) {
                var k = 0f; var s = r.s0
                while (s < r.sEnd) { k = maxOf(k, abs(t.curvAt(s))); s += 4f }
                out.append("${def.name}: ramp at ${(r.s0 / t.length * 100).toInt()}% k=${r.k} minR=${(1f / maxOf(k, 1e-4f)).toInt()}\n")
            }
            out.append("${def.name}: length=${t.length.toInt()} minR=${minR.toInt()} sep=${sep.toInt()}\n")
            assertTrue(sep > 110f, "${def.name}: sections too close ($sep)")
            assertTrue(minR > 38f, "${def.name}: curve too tight ($minR)")
        }
        java.io.File("/tmp/tracks.txt").writeText(out.toString())
    }

    @Test
    fun aiFinishesEveryTrack() {
        val out = StringBuilder()
        for (def in TrackDefs.ALL) {
            val track = Track(def)
            val race = Race(track, def.laps, seed = 3L)
            var crashes = 0
            val crashAt = ArrayList<Int>()
            race.events = object : RaceEvents {
                override fun onCrash(s: Sled) { crashes++; crashAt.add((s.pos.s / track.length * 100).toInt()) }
            }
            var t = 0f
            while (t < 600f && race.sleds.count { it.finished } < 6) { race.update(Tune.DT); t += Tune.DT }
            val fin = race.sleds.count { it.finished }
            val best = race.sleds.minOf { it.bestLap }
            out.append("${def.name}: finished=$fin crashes=$crashes at%=$crashAt time=${t.toInt()} bestLap=${"%.1f".format(best)}\n")
            assertTrue(fin >= 5, "${def.name}: AI must finish ($fin)")
        }
        java.io.File("/tmp/ai.txt").writeText(out.toString())
    }
}
