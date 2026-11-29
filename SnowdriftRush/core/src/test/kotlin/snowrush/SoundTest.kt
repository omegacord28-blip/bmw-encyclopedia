package snowrush

import kotlin.math.abs
import kotlin.math.sqrt
import kotlin.test.Test
import kotlin.test.assertTrue

class SoundTest {
    private fun render(se: SoundEngine, seconds: Float): FloatArray {
        val n = (SoundEngine.RATE * seconds).toInt() / SoundEngine.CHUNK * SoundEngine.CHUNK
        val out = FloatArray(n)
        val chunk = FloatArray(SoundEngine.CHUNK)
        var i = 0
        while (i < n) { se.mix(chunk); System.arraycopy(chunk, 0, out, i, chunk.size); i += chunk.size }
        return out
    }

    private fun rms(a: FloatArray, from: Int = 0) = sqrt(a.drop(from).map { it * it }.average().toFloat())

    private fun zeroCrossings(a: FloatArray, from: Int): Int {
        var c = 0
        for (i in from + 1 until a.size) if ((a[i - 1] < 0f) != (a[i] < 0f)) c++
        return c
    }

    @Test
    fun engineIsAudibleBoundedAndPitchFollowsSpeed() {
        val slow = SoundEngine().apply { engineActive = true; enginePitch = 0.1f; engineLoad = 1f }
        val fast = SoundEngine().apply { engineActive = true; enginePitch = 0.9f; engineLoad = 1f }
        val a = render(slow, 1.5f); val b = render(fast, 1.5f)
        val warm = SoundEngine.RATE / 2
        assertTrue(rms(a, warm) > 0.02f, "engine must not be silent: ${rms(a, warm)}")
        assertTrue(a.all { abs(it) <= 1f } && b.all { abs(it) <= 1f }, "samples must stay in [-1, 1]")
        assertTrue(zeroCrossings(b, warm) > zeroCrossings(a, warm) * 1.5, "faster sled must sound higher")
    }

    @Test
    fun silentWhenDisabledAndEffectsPlay() {
        val se = SoundEngine().apply { engineActive = true; enginePitch = 0.5f; enabled = false }
        se.land(15f)
        assertTrue(rms(render(se, 0.5f)) < 1e-4f, "muted engine must be silent")
        val fx = SoundEngine()
        fx.land(15f); fx.crash(); fx.trick(); fx.beep()
        val out = render(fx, 0.4f)
        assertTrue(rms(out) > 0.01f && out.all { abs(it) <= 1f }, "effects audible and bounded")
    }

    @Test
    fun wildlifeAndWindAreAudible() {
        val se = SoundEngine().apply { ambient = true; engineActive = false }
        val w = render(se, 2.5f)
        assertTrue(rms(w, SoundEngine.RATE) > 0.001f, "wind should be faintly audible")
        for (f in listOf<(SoundEngine) -> Unit>({ it.howl(1f) }, { it.bark(1f) }, { it.squeak(1f) }, { it.growl(1f) })) {
            val e = SoundEngine(); f(e)
            val out = render(e, 1.0f)
            assertTrue(rms(out) > 0.01f && out.all { abs(it) <= 1f }, "animal call audible and bounded")
        }
    }

    @Test
    fun musicPlaysAndCanBeSilenced() {
        val race = SoundEngine().apply { musicMode = 2 }
        val out = render(race, 4f)
        assertTrue(rms(out) > 0.02f && out.all { abs(it) <= 1f }, "race music audible and bounded: ${rms(out)}")
        val off = SoundEngine().apply { music = false }
        assertTrue(rms(render(off, 2f)) < 1e-4f, "music off is silent")
    }
}
