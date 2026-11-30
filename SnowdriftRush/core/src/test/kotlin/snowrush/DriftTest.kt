package snowrush

import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertTrue

class DriftTest {
    @Test
    fun hardTurnSwingsTheTailAndScores() {
        val track = Track(TrackDefs.LAKE)
        val sl = Sled(0, "ТИ", true, 0, 0)
        sl.place(track, 300f, 0f)
        sl.invuln = 0f
        sl.vx = kotlin.math.cos(sl.heading) * 28f; sl.vz = kotlin.math.sin(sl.heading) * 28f
        var points = 0
        val ev = object : SledEvents { override fun onDrift(s: Sled, p: Int, seconds: Float) { points = p } }
        var maxYaw = 0f; var minSpeed = 99f
        var t = 0f
        // pick a stretch of road without bumps: the lake track's frozen straight
        while (t < 3.5f) {
            sl.throttle = 1f
            sl.steer = if (t < 1.5f) 1f else 0f
            sl.update(Tune.DT, track, ev)
            if (sl.onGround) maxYaw = maxOf(maxYaw, abs(sl.driftYaw))
            if (t < 1.45f) minSpeed = minOf(minSpeed, sl.speed)
            t += Tune.DT
        }
        assertTrue(maxYaw > 0.3f, "tail swings out (yaw $maxYaw)")
        assertTrue(minSpeed > 14f, "drift keeps speed ($minSpeed)")
        assertTrue(points > 0, "drift scores when it ends")
        assertTrue(abs(sl.driftYaw) < 0.1f, "straightens out afterwards (${sl.driftYaw})")
        assertTrue(!sl.crashed, "no crash")
    }
}
