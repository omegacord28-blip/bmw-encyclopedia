package snowrush

import kotlin.math.abs
import kotlin.math.hypot
import kotlin.test.Test
import kotlin.test.assertTrue

class SimTest {
    @Test
    fun trackGeometry() {
        val t = Track()
        println("length=${t.length} n=${t.n} bbox=${t.minX}..${t.maxX} ${t.minZ}..${t.maxZ}")
        // min separation of far apart sections
        var sep = 1e9f
        for (i in 0 until t.n step 2) for (j in i + 1 until t.n step 2) {
            val ds = minOf(j - i, t.n - (j - i)) * t.ds
            if (ds > 200f) sep = minOf(sep, hypot(t.cx[i] - t.cx[j], t.cz[i] - t.cz[j]))
        }
        println("min separation=$sep")
        assertTrue(sep > 110f)
        var minR = 1e9f; var maxSlope = 0f
        for (i in 0 until t.n) {
            minR = minOf(minR, 1f / maxOf(1e-4f, abs(t.curv[i])))
            val h0 = t.roadHeight(i * t.ds, 0f); val h1 = t.roadHeight((i + 1) * t.ds - 0.001f, 0f)
            maxSlope = maxOf(maxSlope, abs(h1 - h0) / t.ds)
        }
        println("minR=$minR maxSlope(no ramps)=$maxSlope")
        // fork curvature
        var fk = 0f
        var s = t.forkS0; while (s < t.forkS1) { fk = maxOf(fk, abs(t.curvAt(s))); s += 4f }
        println("fork min radius=${1f / fk}  fork length=${t.forkS1 - t.forkS0}")
        println("rocks=${t.rocks.size}")
        // projection roundtrip
        val p = TrackPos()
        for (k in 0 until 50) {
            val s0 = k * 37.3f % t.length
            val d0 = (k % 11 - 5).toFloat()
            t.project(t.xAt(s0, d0), t.zAt(s0, d0), p)
            assertTrue(abs(p.s - s0) < 0.5f && abs(p.d - d0) < 0.2f, "roundtrip s=$s0 d=$d0 got ${p.s} ${p.d}")
        }
        // turn direction sign: positive curvature = right turn means d>0 side is inside
    }

    @Test
    fun aiLap() {
        val track = Track()
        val race = Race(track, 3, seed = 7L)
        var crashes = 0; var landings = 0; var walls = 0
        race.events = object : RaceEvents {
            override fun onCrash(s: Sled) { crashes++; println("crash ${s.name} at s=${s.pos.s} t=${race.clock}") }
            override fun onLand(s: Sled, impact: Float) { landings++ }
            override fun onWall(s: Sled, speed: Float) { walls++ }
            override fun onLap(s: Sled, lapTime: Float, lap: Int, best: Boolean) { println("lap ${s.name} #$lap ${"%.2f".format(lapTime)}") }
            override fun onFinish(s: Sled, place: Int) { println("finish ${s.name} place=$place t=${race.clock}") }
        }
        // player drives like a simple AI too (full throttle, follows the line)
        val bot = AiDriver(track, race.player, 0.9f, 0.3f, 5L)
        var t = 0f
        var maxV = 0f
        while (t < 400f && race.sleds.count { it.finished } < 6) {
            if (race.state != RaceState.COUNTDOWN) {
                bot.update(Tune.DT, 1f)
                race.input.steer = race.player.steer; race.input.throttle = race.player.throttle
                race.input.brake = race.player.brake; race.input.turbo = race.player.turbo
            }
            race.update(Tune.DT)
            t += Tune.DT
            for (s in race.sleds) maxV = maxOf(maxV, s.speed)
            if (((t * 60).toInt() % 1200) == 0) println("t=${"%.0f".format(t)} " + race.sleds.joinToString { "${it.name}:${it.lapCount}/${"%.0f".format(it.pos.s)}/${"%.0f".format(it.speed)}" })
        }
        println("crashes=$crashes landings=$landings walls=$walls maxV=$maxV time=$t")
        assertTrue(race.sleds.count { it.finished } >= 5, "AI should finish the race")
    }
}
