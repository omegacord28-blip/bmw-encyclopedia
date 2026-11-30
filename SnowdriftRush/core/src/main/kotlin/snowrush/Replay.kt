package snowrush

/**
 * Ring buffer of every machine's pose (30 Hz). At the finish a snapshot is taken and played back
 * on the results screen from several camera angles.
 */
class ReplayRecorder(private val count: Int, private val hz: Int = 30, seconds: Float = 14f) {
    companion object { const val F = 12 } // x y z heading pitch roll spin steer stand compress powder turbo
    private val cap = (hz * seconds).toInt()
    private val buf = FloatArray(cap * count * F)
    private var head = 0
    private var filled = 0
    private var acc = 0f

    fun tick(dt: Float, sleds: List<Sled>) {
        acc += dt
        val step = 1f / hz
        while (acc >= step) {
            acc -= step
            var o = head * count * F
            for (s in sleds) {
                buf[o] = s.x; buf[o + 1] = s.y; buf[o + 2] = s.z; buf[o + 3] = s.heading + s.driftYaw; buf[o + 4] = s.pitch; buf[o + 5] = s.roll
                buf[o + 6] = s.spinVis; buf[o + 7] = s.steerVisual; buf[o + 8] = s.standVis; buf[o + 9] = s.compress
                buf[o + 10] = s.powder; buf[o + 11] = if (s.turboActive) 1f else 0f
                o += F
            }
            head = (head + 1) % cap
            filled = minOf(filled + 1, cap)
        }
    }

    /** Oldest-to-newest copy of what has been recorded. */
    fun snapshot(): Replay {
        val out = FloatArray(filled * count * F)
        val start = (head - filled + cap) % cap
        for (i in 0 until filled) {
            val src = ((start + i) % cap) * count * F
            System.arraycopy(buf, src, out, i * count * F, count * F)
        }
        return Replay(filled, count, hz, out)
    }
}

class Replay(val frames: Int, private val count: Int, private val hz: Int, private val data: FloatArray) {
    val duration get() = (frames - 1).coerceAtLeast(0) / hz.toFloat()

    /** Puts every sled into its recorded pose at time [t] (interpolated). */
    fun apply(t: Float, sleds: List<Sled>) {
        if (frames < 2) return
        val ft = (t * hz).coerceIn(0f, frames - 1.001f)
        val i = ft.toInt(); val k = ft - i
        for ((n, s) in sleds.withIndex()) {
            if (n >= count) break
            val a = (i * count + n) * ReplayRecorder.F; val b = ((i + 1) * count + n) * ReplayRecorder.F
            fun lerp(j: Int) = data[a + j] + (data[b + j] - data[a + j]) * k
            fun alerp(j: Int) = data[a + j] + wrapPi(data[b + j] - data[a + j]) * k
            s.x = lerp(0); s.y = lerp(1); s.z = lerp(2); s.heading = alerp(3); s.driftYaw = 0f; s.pitch = alerp(4); s.roll = alerp(5)
            s.spinVis = alerp(6); s.steerVisual = lerp(7); s.standVis = lerp(8); s.compress = lerp(9); s.powder = lerp(10)
            s.turboActive = data[a + 11] > 0.5f
            s.onGround = s.standVis < 0.5f
            s.vx = (data[b] - data[a]) * hz; s.vz = (data[b + 2] - data[a + 2]) * hz
        }
    }
}
