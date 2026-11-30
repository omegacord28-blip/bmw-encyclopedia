package snowrush

import com.badlogic.gdx.Gdx
import com.badlogic.gdx.audio.AudioDevice
import java.util.Random
import java.util.concurrent.ConcurrentLinkedQueue
import kotlin.math.PI
import kotlin.math.min
import kotlin.math.sin

/**
 * Fully synthesised audio: an engine voice whose pitch follows the speed, plus short effects
 * (beeps, thumps, noise bursts). Samples are generated on a background thread and pushed
 * into a libGDX AudioDevice, so no sound files are needed.
 */
class SoundEngine {
    companion object {
        const val RATE = 22050
        const val CHUNK = 512
    }

    private class Fx(
        val wave: Int,          // 0 sine, 1 square, 2 noise
        val f0: Float, val f1: Float,
        val dur: Float, val vol: Float,
        var delay: Float = 0f,
        val vibDepth: Float = 0f, val vibRate: Float = 0f, val swell: Boolean = false,
    ) { var t = 0f; var phase = 0f; var lp = 0f }

    // ---- state written by the game thread ----
    @Volatile var enabled = true
    @Volatile var master = 0.8f
    @Volatile var engineActive = false
    @Volatile var enginePitch = 0f      // 0..1 speed fraction
    @Volatile var engineLoad = 0f       // 0..1 throttle
    @Volatile var turbo = false
    @Volatile var slide = 0f            // 0..1 skid hiss
    @Volatile var ice = false           // brighter, ringing skid on ice
    @Volatile var ambient = false       // wind in the trees
    @Volatile var windMul = 1f
    @Volatile var music = true
    @Volatile var musicMode = 1          // 0 silent, 1 menu (calm), 2 race (with drums)

    private val fx = ConcurrentLinkedQueue<Fx>()
    private val active = ArrayList<Fx>()
    @Volatile private var running = false
    private var thread: Thread? = null
    private var device: AudioDevice? = null

    fun start() {
        if (running) return
        try {
            device = Gdx.audio.newAudioDevice(RATE, true)
        } catch (e: Throwable) {
            device = null
            return
        }
        running = true
        thread = Thread({ loop() }, "snow-audio").also { it.isDaemon = true; it.start() }
    }

    fun stop() {
        running = false
        try { thread?.join(300) } catch (_: Throwable) {}
        thread = null
        try { device?.dispose() } catch (_: Throwable) {}
        device = null
    }

    // ---- effects -------------------------------------------------------------------------------
    fun click() { fx.add(Fx(1, 660f, 660f, 0.05f, 0.25f)) }
    fun back() { fx.add(Fx(1, 440f, 330f, 0.07f, 0.25f)) }
    fun beep() { fx.add(Fx(1, 440f, 440f, 0.16f, 0.35f)) }
    fun go() { fx.add(Fx(1, 880f, 880f, 0.5f, 0.35f)) }
    fun land(strength: Float) {
        val v = min(1f, 0.35f + strength / 20f)
        fx.add(Fx(0, 110f, 38f, 0.28f, 0.9f * v))
        fx.add(Fx(2, 600f, 120f, 0.18f, 0.55f * v))
    }
    fun crash() {
        fx.add(Fx(2, 900f, 80f, 0.7f, 0.9f))
        fx.add(Fx(0, 90f, 30f, 0.5f, 0.9f))
    }
    fun wall(strength: Float) {
        val v = min(1f, 0.25f + strength / 25f)
        fx.add(Fx(2, 500f, 150f, 0.14f, 0.6f * v))
        fx.add(Fx(0, 150f, 70f, 0.1f, 0.5f * v))
    }
    fun coin() {
        fx.add(Fx(1, 1318f, 1318f, 0.06f, 0.2f))
        fx.add(Fx(1, 1975f, 1975f, 0.14f, 0.2f, 0.06f))
    }
    fun turboPickup() {
        fx.add(Fx(1, 380f, 1250f, 0.28f, 0.26f))
        fx.add(Fx(2, 1500f, 400f, 0.25f, 0.15f))
    }
    fun trick() {
        fx.add(Fx(1, 523f, 523f, 0.09f, 0.28f))
        fx.add(Fx(1, 659f, 659f, 0.09f, 0.28f, 0.09f))
        fx.add(Fx(1, 784f, 784f, 0.09f, 0.28f, 0.18f))
        fx.add(Fx(1, 1046f, 1046f, 0.22f, 0.28f, 0.27f))
    }
    fun lap(best: Boolean) {
        fx.add(Fx(1, 660f, 660f, 0.12f, 0.3f))
        fx.add(Fx(1, if (best) 990f else 880f, if (best) 990f else 880f, 0.25f, 0.3f, 0.12f))
    }
    fun finish() {
        val notes = floatArrayOf(523f, 659f, 784f, 1046f)
        for ((i, n) in notes.withIndex()) fx.add(Fx(1, n, n, 0.2f, 0.3f, i * 0.16f))
    }
    // ---- wildlife (vol 0..1 from distance) ----
    fun howl(vol: Float) {
        fx.add(Fx(0, 300f, 480f, 1.5f, 0.5f * vol, 0f, 7f, 5.5f, true))
        fx.add(Fx(0, 600f, 960f, 1.5f, 0.14f * vol, 0f, 10f, 5.5f, true))
        fx.add(Fx(0, 480f, 330f, 1.9f, 0.5f * vol, 1.4f, 9f, 5f, true))
        fx.add(Fx(0, 960f, 660f, 1.9f, 0.14f * vol, 1.4f, 12f, 5f, true))
    }
    fun bark(vol: Float) {
        for (i in 0..1) {
            fx.add(Fx(2, 1100f, 500f, 0.12f, 0.55f * vol, i * 0.22f))
            fx.add(Fx(1, 620f, 380f, 0.1f, 0.22f * vol, i * 0.22f))
        }
    }
    fun squeak(vol: Float) { fx.add(Fx(0, 1900f, 2700f, 0.14f, 0.3f * vol)); fx.add(Fx(0, 2400f, 2000f, 0.1f, 0.2f * vol, 0.15f)) }
    fun growl(vol: Float) {
        fx.add(Fx(2, 160f, 90f, 0.9f, 0.55f * vol, 0f, 0f, 0f, true))
        fx.add(Fx(0, 75f, 60f, 0.9f, 0.55f * vol, 0f, 8f, 22f, true))
    }
    fun crunch(vol: Float) { fx.add(Fx(2, 1400f, 500f, 0.1f, 0.35f * vol)) }

    fun turboStart() {
        fx.add(Fx(2, 300f, 2400f, 0.45f, 0.5f))
    }

    // ---- synthesis ---------------------------------------------------------------------------------
    private val rng = Random(1234)
    private var ph1 = 0f; private var ph2 = 0f; private var ph3 = 0f; private var whistle = 0f
    private var lp = 0f; private var lp2 = 0f
    private var gain = 0f           // smoothed engine volume
    private var freq = 40f          // smoothed engine frequency
    private var hiss = 0f
    private var windG = 0f; private var windLp = 0f; private var windT = 0f; private var ringPh = 0f

    private fun loop() {
        val buf = FloatArray(CHUNK)
        while (running) {
            mix(buf)
            try {
                device?.writeSamples(buf, 0, CHUNK)
            } catch (_: Throwable) {
                running = false
            }
        }
    }

    // ---- procedural music: Am - F - C - G, bass, arpeggio, pad and drums ----
    private var musicSample = 0L
    private val bpm = 124f
    private val chords = arrayOf(intArrayOf(57, 60, 64), intArrayOf(53, 57, 60), intArrayOf(48, 52, 55), intArrayOf(55, 59, 62))
    private val arpOrder = intArrayOf(0, 1, 2, 1, 0, 2, 1, 2)
    private fun midi(n: Int) = (440.0 * Math.pow(2.0, (n - 69) / 12.0)).toFloat()

    private fun scheduleMusic(n: Int) {
        val mode = musicMode
        if (!music || mode == 0) { musicSample += n; return }
        val stepLen = RATE * 60.0 / bpm / 4.0
        val start = musicSample; val end = start + n
        var k = Math.ceil(start / stepLen).toLong()
        while (k * stepLen < end) {
            val delay = ((k * stepLen - start) / RATE).toFloat()
            val bar = ((k / 16) % 4).toInt(); val st = (k % 16).toInt()
            val phrase = ((k / 64) % 4).toInt()
            val ch = chords[bar]
            val v = if (mode == 2) 0.85f else 1f
            val beat = (60f / bpm)
            if (st == 0) for (t in ch) active.add(Fx(0, midi(t), midi(t), beat * 4f, 0.05f * v, delay, 1.2f, 4.5f, true))
            if (st % 2 == 0) {
                val root = midi(ch[0] - 24)
                active.add(Fx(0, root, root, beat * 0.45f, 0.16f * v, delay))
                active.add(Fx(1, root, root, beat * 0.3f, 0.025f * v, delay))
            }
            if (mode == 2 || phrase >= 1) {
                val note = ch[arpOrder[st % 8]] + if ((st / 8 + phrase) % 2 == 0) 12 else 24
                if (st % 2 == 0 || mode == 2) active.add(Fx(0, midi(note), midi(note), beat * 0.22f, 0.055f * v, delay))
            }
            if (mode == 2) {
                if (st == 0 || st == 8 || (st == 10 && phrase % 2 == 1)) active.add(Fx(0, 140f, 42f, 0.18f, 0.5f, delay))
                if (st == 4 || st == 12) active.add(Fx(2, 2200f, 900f, 0.13f, 0.22f, delay))
                if (st % 2 == 1) active.add(Fx(2, 9000f, 8000f, 0.035f, 0.07f, delay))
            }
            k++
        }
        musicSample = end
    }

    /** Fills [buf] with the next block of mono samples (-1..1). No libGDX calls: unit-testable. */
    fun mix(buf: FloatArray) {
        val n = buf.size
        val dt = 1f / RATE
        while (true) { val f = fx.poll() ?: break; active.add(f) }
        if (enabled) scheduleMusic(n) else musicSample += n
        val on = enabled && engineActive
        val targetGain = if (on) 0.16f + 0.14f * engineLoad + 0.1f * enginePitch else 0f
        val targetFreq = 38f + 120f * enginePitch + 18f * engineLoad
        val tb = turbo
        val sl = slide
        val m = master
        for (i in 0 until n) {
            gain += (targetGain - gain) * 0.0008f
            freq += (targetFreq - freq) * 0.0012f
            // two-stroke style: saw + pulse of the firing frequency with a noisy exhaust
            ph1 += freq * dt; if (ph1 >= 1f) ph1 -= 1f
            ph2 += freq * 2.01f * dt; if (ph2 >= 1f) ph2 -= 1f
            ph3 += freq * 0.5f * dt; if (ph3 >= 1f) ph3 -= 1f
            val saw = 2f * ph1 - 1f
            val pulse = if (ph2 < 0.3f) 1f else -1f
            val sub = if (ph3 < 0.5f) 1f else -1f
            val noise = rng.nextFloat() * 2f - 1f
            var e = saw * 0.55f + pulse * 0.25f + sub * 0.3f + noise * 0.18f
            lp += (e - lp) * (0.12f + 0.25f * enginePitch)
            e = lp
            var s = e * gain
            if (tb && on) {
                whistle += (900f + 700f * enginePitch) * dt
                if (whistle >= 1f) whistle -= 1f
                s += sin(whistle * 2f * PI.toFloat()) * 0.05f + noise * 0.05f
            }
            hiss += ((if (enabled) sl else 0f) - hiss) * 0.0004f
            lp2 += (noise - lp2) * (if (ice) 0.8f else 0.35f)
            s += lp2 * hiss * (if (ice) 0.4f else 0.25f)
            if (ice) { ringPh += 2100f * dt; if (ringPh >= 1f) ringPh -= 1f; s += sin(ringPh * 2f * PI.toFloat()) * hiss * 0.04f }
            // wind: slow gusts of low-passed noise
            windT += dt
            val gust = 0.5f + 0.5f * sin(windT * 0.35f) * sin(windT * 0.13f + 1f)
            windG += ((if (ambient && enabled) (0.03f + 0.05f * gust) * windMul else 0f) - windG) * 0.0003f
            windLp += (noise - windLp) * 0.03f
            s += windLp * windG * 5f
            buf[i] = s
        }
        if (enabled) {
            val it = active.iterator()
            while (it.hasNext()) {
                val f = it.next()
                var finished = false
                for (i in 0 until n) {
                    if (f.delay > 0f) { f.delay -= dt; continue }
                    val p = f.t / f.dur
                    if (p >= 1f) { finished = true; break }
                    val fr = f.f0 + (f.f1 - f.f0) * p + (if (f.vibDepth > 0f) f.vibDepth * sin(f.t * f.vibRate * 2f * PI.toFloat()) else 0f)
                    val env = if (f.swell) sin(p * PI.toFloat()) else (1f - p) * (1f - p) * min(1f, f.t * 400f)
                    val v: Float = when (f.wave) {
                        0 -> sin(f.phase * 2f * PI.toFloat())
                        1 -> if (f.phase < 0.5f) 0.8f else -0.8f
                        else -> { val nz = rng.nextFloat() * 2f - 1f; f.lp += (nz - f.lp) * min(1f, fr / 3000f + 0.02f); f.lp * 2f }
                    }
                    f.phase += fr * dt; if (f.phase >= 1f) f.phase -= 1f
                    buf[i] += v * env * f.vol
                    f.t += dt
                }
                if (finished) it.remove()
            }
        } else {
            active.clear()
        }
        for (i in 0 until n) {
            var s = buf[i] * m
            s = if (s > 1f) 1f else if (s < -1f) -1f else s * (1.5f - 0.5f * s * s)   // soft clip
            buf[i] = s
        }
    }
}
