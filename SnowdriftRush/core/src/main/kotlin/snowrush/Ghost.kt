package snowrush

import com.badlogic.gdx.utils.Base64Coder
import java.nio.ByteBuffer

/**
 * A recorded lap: position and attitude of the player's machine sampled every [STEP] seconds.
 * Stored in Preferences as Base64 so the best lap of every track can be raced against later.
 */
class Ghost(val vehicle: Int, val samples: FloatArray) {
    companion object {
        const val STEP = 0.1f
        const val F = 6 // x, y, z, heading, pitch, roll

        fun decode(s: String?): Ghost? {
            if (s.isNullOrEmpty()) return null
            return try {
                val bb = ByteBuffer.wrap(Base64Coder.decode(s))
                val v = bb.int
                val n = bb.int
                if (n <= 0 || n > 200_000) return null
                Ghost(v, FloatArray(n) { bb.float })
            } catch (e: Exception) { null }
        }
    }

    val duration get() = ((samples.size / F) - 1).coerceAtLeast(0) * STEP

    fun encode(): String {
        val bb = ByteBuffer.allocate(8 + samples.size * 4)
        bb.putInt(vehicle); bb.putInt(samples.size)
        for (f in samples) bb.putFloat(f)
        return String(Base64Coder.encode(bb.array()))
    }

    /** Interpolated state at lap time [t]; false when the lap is over. */
    fun at(t: Float, out: FloatArray): Boolean {
        val n = samples.size / F
        if (n < 2 || t < 0f || t > duration) return false
        val fi = t / STEP
        val i = fi.toInt().coerceAtMost(n - 2)
        val k = fi - i
        val a = i * F; val b = (i + 1) * F
        for (j in 0 until F) {
            out[j] = if (j >= 3) samples[a + j] + wrapPi(samples[b + j] - samples[a + j]) * k
            else samples[a + j] + (samples[b + j] - samples[a + j]) * k
        }
        return true
    }
}

/** Growable recorder used by the race while the player drives a lap. */
class GhostRecorder {
    private var buf = FloatArray(Ghost.F * 900)
    private var n = 0
    private var timer = 0f

    fun reset(s: Sled) { n = 0; timer = 0f; add(s) }

    fun tick(dt: Float, s: Sled) {
        timer += dt
        while (timer >= Ghost.STEP) { timer -= Ghost.STEP; add(s) }
    }

    private fun add(s: Sled) {
        if (n + Ghost.F > buf.size) buf = buf.copyOf(buf.size * 2)
        buf[n] = s.x; buf[n + 1] = s.y; buf[n + 2] = s.z; buf[n + 3] = s.heading; buf[n + 4] = s.pitch; buf[n + 5] = s.roll
        n += Ghost.F
    }

    fun finish(s: Sled): Ghost { add(s); return Ghost(s.type.ordinal, buf.copyOf(n)) }
}
