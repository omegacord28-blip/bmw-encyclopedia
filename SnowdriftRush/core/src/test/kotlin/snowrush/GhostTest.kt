package snowrush

import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

class GhostTest {
    @Test
    fun encodeDecodeAndInterpolate() {
        val n = 50
        val g = Ghost(1, FloatArray(n * Ghost.F) { i -> if (i % Ghost.F == 0) (i / Ghost.F).toFloat() else 0f })
        val back = assertNotNull(Ghost.decode(g.encode()))
        assertTrue(back.vehicle == 1 && back.samples.contentEquals(g.samples))
        val out = FloatArray(Ghost.F)
        assertTrue(back.at(0.25f, out) && abs(out[0] - 2.5f) < 1e-4f, "x interpolates between samples")
        assertTrue(!back.at(back.duration + 1f, out), "no ghost after the recorded lap")
        assertTrue(Ghost.decode("garbage!") == null)
    }

    @Test
    fun raceRecordsTheLapForTheGhost() {
        val track = Track(TrackDefs.CLASSIC)
        val race = Race(track, 2, seed = 9L)
        val bot = AiDriver(track, race.player, 0.95f, 0.2f, 1L)
        var lapGhost: Ghost? = null; var lapTime = 0f
        race.events = object : RaceEvents {
            override fun onLap(s: Sled, t: Float, lap: Int, best: Boolean) { if (s.isPlayer && lapGhost == null) { lapGhost = race.lastLapGhost; lapTime = t } }
        }
        var t = 0f
        while (t < 200f && lapGhost == null) {
            if (race.state != RaceState.COUNTDOWN) {
                bot.update(Tune.DT, 1f)
                race.input.steer = race.player.steer; race.input.throttle = race.player.throttle; race.input.brake = race.player.brake
            }
            race.update(Tune.DT); t += Tune.DT
        }
        val g = assertNotNull(lapGhost, "a full lap must produce a ghost")
        assertTrue(abs(g.duration - lapTime) < 0.3f, "ghost length ${g.duration} ~ lap time $lapTime")
    }
}
