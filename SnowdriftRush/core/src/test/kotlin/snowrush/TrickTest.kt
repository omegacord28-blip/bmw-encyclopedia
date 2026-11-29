package snowrush

import kotlin.test.Test
import kotlin.test.assertTrue

class TrickTest {
    private fun jump(track: Track, sl: Sled, hold: (Sled, Float) -> Unit): String {
        sl.place(track, 500f, 0f)
        sl.invuln = 0f
        sl.y += 4f; sl.vy = 9f; sl.onGround = false; sl.airTime = 0f
        sl.vx = kotlin.math.cos(sl.heading) * 30f; sl.vz = kotlin.math.sin(sl.heading) * 30f
        var name = ""
        val ev = object : SledEvents { override fun onTrick(s: Sled, points: Int, flips: Int, rolls: Int) { name = s.lastTrickName } }
        var t = 0f
        while (t < 4f) {
            hold(sl, t)
            sl.update(Tune.DT, track, ev)
            t += Tune.DT
            if (sl.onGround && t > 0.5f) break
        }
        assertTrue(!sl.crashed, "clean landing expected")
        return name
    }

    @Test
    fun spinSupermanAndCombo() {
        val track = Track()
        val sl = Sled(0, "ТИ", true, 0, 0)
        val spin = jump(track, sl) { s, t -> s.trick1 = t < 0.72f; s.trick2 = t < 0.72f; s.brake = 0f }
        assertTrue(spin.startsWith("ГВИНТ"), "spin trick: '$spin'")
        assertTrue(sl.comboMult == 2, "combo grows after a clean trick")
        sl.trick1 = false; sl.trick2 = false
        val sup = jump(track, sl) { s, t -> s.brake = if (t < 0.6f) 1f else 0f }
        assertTrue(sup.startsWith("СУПЕРМЕН") && sup.contains("x2"), "superman with combo: '$sup'")
    }
}
