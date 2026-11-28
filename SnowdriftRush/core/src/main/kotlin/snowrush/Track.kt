package snowrush

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

enum class Surface { SNOW, ICE, DEEP }

/** Result of projecting a world point onto the track centre line. */
class TrackPos {
    var s = 0f          // distance along the track [0, length)
    var d = 0f          // lateral offset, + = right of travel direction
    var idx = 0         // sample index
    var t = 0f          // fraction inside segment idx -> idx+1
    var dist = 0f       // |d|
    var valid = false
}

/** Static, circular rock that blocks sleds. */
class Rock(val x: Float, val z: Float, val r: Float)

/** A take-off ramp followed by a landing mound. */
class Ramp(val s0: Float) {
    companion object {
        const val UP = 11f          // length of the take-off slope
        const val HEIGHT = 2.4f
        const val MOUND_START = 26f
        const val MOUND_PEAK = 34f
        const val MOUND_END = 58f
        const val MOUND_H = 1.5f
    }

    val sLip get() = s0 + UP
    val sEnd get() = s0 + MOUND_END

    fun profile(s: Float): Float {
        val r = s - s0
        return when {
            r < 0f -> 0f
            r <= UP -> HEIGHT * r / UP
            r < MOUND_START -> 0f
            r < MOUND_PEAK -> MOUND_H * smooth((r - MOUND_START) / (MOUND_PEAK - MOUND_START))
            r < MOUND_END -> MOUND_H * (1f - smooth((r - MOUND_PEAK) / (MOUND_END - MOUND_PEAK)))
            else -> 0f
        }
    }
}

class Patch(val u0: Float, val u1: Float, val type: Surface, val side: Int) // side: 0 all, -1 left, +1 right

fun smooth(x: Float): Float {
    val t = if (x < 0f) 0f else if (x > 1f) 1f else x
    return t * t * (3f - 2f * t)
}

/**
 * The circuit: a closed Catmull-Rom loop resampled at constant spacing.
 * All gameplay (physics, AI, rendering) queries the same analytic height / surface functions.
 */
class Track {
    companion object {
        const val STEP = 4f
        const val HW0 = 8.5f            // normal half width of the road
        const val FORK_EXTRA = 14f      // extra half width inside the fork
        const val SHOULDER = 3.5f       // deep-snow shoulder before the invisible wall
        const val ROW_PAD = 8f          // detailed strip extends this far beyond the road edge
        const val ROLLER_PERIODS = 39f  // integer => the bumps are periodic over the lap
        const val BLEND_END = 34f       // distance beyond the edge where terrain becomes pure noise

        private const val SCALE = 0.8f
        private val CONTROL = floatArrayOf(
            0f, 0f, 160f, -6f, 320f, -30f, 450f, -110f, 520f, -230f, 480f, -350f, 360f, -410f,
            250f, -380f, 190f, -290f, 110f, -250f, 20f, -300f, -70f, -390f, -190f, -420f,
            -300f, -360f, -340f, -240f, -300f, -130f, -200f, -60f, -100f, -20f,
        )
    }

    // ---- centre line samples -------------------------------------------------------------
    val n: Int
    val ds: Float
    val length: Float
    val cx: FloatArray
    val cz: FloatArray
    val tx: FloatArray      // unit tangent
    val tz: FloatArray
    val curv: FloatArray    // signed curvature (+ = turning right), 1/m
    private val baseH: FloatArray

    // ---- features (fractions of the lap) -------------------------------------------------
    val ramps: List<Ramp>
    val forkS0: Float
    val forkS1: Float
    val patches: List<Patch>
    val rocks = ArrayList<Rock>()

    val minX: Float
    val maxX: Float
    val minZ: Float
    val maxZ: Float

    init {
        // 1. dense Catmull-Rom points
        val cp = CONTROL.size / 2
        val dense = ArrayList<FloatArray>()
        val sub = 40
        for (i in 0 until cp) {
            val p0 = (i - 1 + cp) % cp; val p1 = i; val p2 = (i + 1) % cp; val p3 = (i + 2) % cp
            for (k in 0 until sub) {
                val t = k / sub.toFloat()
                val t2 = t * t; val t3 = t2 * t
                val pt = FloatArray(2)
                for (a in 0..1) {
                    val a0 = CONTROL[p0 * 2 + a]; val a1 = CONTROL[p1 * 2 + a]
                    val a2 = CONTROL[p2 * 2 + a]; val a3 = CONTROL[p3 * 2 + a]
                    pt[a] = SCALE * 0.5f * (2f * a1 + (-a0 + a2) * t + (2f * a0 - 5f * a1 + 4f * a2 - a3) * t2 +
                        (-a0 + 3f * a1 - 3f * a2 + a3) * t3)
                }
                dense.add(pt)
            }
        }
        // 2. arc length resample
        val m = dense.size
        val cum = FloatArray(m + 1)
        for (i in 0 until m) {
            val a = dense[i]; val b = dense[(i + 1) % m]
            cum[i + 1] = cum[i] + sqrt((b[0] - a[0]) * (b[0] - a[0]) + (b[1] - a[1]) * (b[1] - a[1]))
        }
        val total = cum[m]
        n = Math.round(total / STEP)
        ds = total / n
        length = total
        cx = FloatArray(n); cz = FloatArray(n)
        var j = 0
        for (i in 0 until n) {
            val s = i * ds
            while (cum[j + 1] < s) j++
            val t = (s - cum[j]) / (cum[j + 1] - cum[j])
            val a = dense[j]; val b = dense[(j + 1) % m]
            cx[i] = a[0] + (b[0] - a[0]) * t
            cz[i] = a[1] + (b[1] - a[1]) * t
        }
        tx = FloatArray(n); tz = FloatArray(n); curv = FloatArray(n)
        for (i in 0 until n) {
            val a = (i - 1 + n) % n; val b = (i + 1) % n
            var dx = cx[b] - cx[a]; var dz = cz[b] - cz[a]
            val l = sqrt(dx * dx + dz * dz)
            dx /= l; dz /= l
            tx[i] = dx; tz[i] = dz
        }
        for (i in 0 until n) {
            val a = (i - 2 + n) % n; val b = (i + 2) % n
            // angle between tangents / arc length; right turn = positive
            val cross = tx[a] * tz[b] - tz[a] * tx[b]
            val dot = tx[a] * tx[b] + tz[a] * tz[b]
            curv[i] = Math.atan2(cross.toDouble(), dot.toDouble()).toFloat() / (4f * ds)
        }
        minX = cx.min(); maxX = cx.max(); minZ = cz.min(); maxZ = cz.max()

        // 3. features
        ramps = listOf(0.04f, 0.16f, 0.29f, 0.55f, 0.82f).map { Ramp(it * length) }
        forkS0 = 0.88f * length
        forkS1 = 0.965f * length
        patches = listOf(
            Patch(0.09f, 0.125f, Surface.ICE, 0),
            Patch(0.70f, 0.74f, Surface.ICE, 0),
            Patch(0.36f, 0.40f, Surface.DEEP, -1),
            Patch(0.605f, 0.625f, Surface.DEEP, 0),
            Patch(0.755f, 0.79f, Surface.DEEP, 1),
        )

        // 4. terrain under the centre line follows the global noise field, lightly smoothed
        val raw = FloatArray(n) { terrainNoise(cx[it], cz[it]) }
        baseH = FloatArray(n)
        for (i in 0 until n) {
            var acc = 0f
            for (k in -3..3) acc += raw[(i + k + n) % n]
            baseH[i] = acc / 7f
        }

        // 5. island rocks in the fork
        var s = forkS0
        while (s < forkS1) {
            val iw = islandHalf(s)
            if (iw > 1.6f) {
                for (side in intArrayOf(-1, 1)) {
                    val d = side * (iw - 0.6f)
                    rocks.add(Rock(xAt(s, d), zAt(s, d), 2.3f))
                }
            }
            s += 5f
        }
        // tip boulders
        for (sTip in floatArrayOf(forkS0 + 0.30f * (forkS1 - forkS0) - 3f, forkS1 - 0.30f * (forkS1 - forkS0) + 3f)) {
            rocks.add(Rock(xAt(sTip, 0f), zAt(sTip, 0f), 2.8f))
        }
    }

    // ---- centre line helpers ---------------------------------------------------------------
    fun wrap(s: Float): Float {
        var r = s % length
        if (r < 0f) r += length
        return r
    }

    private fun segOf(s: Float): Int {
        val w = wrap(s)
        return min(n - 1, floor(w / ds).toInt())
    }

    fun centerX(s: Float): Float {
        val w = wrap(s); val i = segOf(w); val t = w / ds - i
        return cx[i] + (cx[(i + 1) % n] - cx[i]) * t
    }

    fun centerZ(s: Float): Float {
        val w = wrap(s); val i = segOf(w); val t = w / ds - i
        return cz[i] + (cz[(i + 1) % n] - cz[i]) * t
    }

    fun tanX(s: Float): Float {
        val w = wrap(s); val i = segOf(w); val t = w / ds - i
        val a = tx[i]; val b = tx[(i + 1) % n]
        val c = a + (b - a) * t
        val z = tz[i] + (tz[(i + 1) % n] - tz[i]) * t
        return c / sqrt(c * c + z * z)
    }

    fun tanZ(s: Float): Float {
        val w = wrap(s); val i = segOf(w); val t = w / ds - i
        val x = tx[i] + (tx[(i + 1) % n] - tx[i]) * t
        val c = tz[i] + (tz[(i + 1) % n] - tz[i]) * t
        return c / sqrt(c * c + x * x)
    }

    fun curvAt(s: Float): Float {
        val w = wrap(s); val i = segOf(w); val t = w / ds - i
        return curv[i] + (curv[(i + 1) % n] - curv[i]) * t
    }

    /** World X of the point at (s, d). Right vector = (-tz, tx). */
    fun xAt(s: Float, d: Float) = centerX(s) - tanZ(s) * d
    fun zAt(s: Float, d: Float) = centerZ(s) + tanX(s) * d

    // ---- width / fork ---------------------------------------------------------------------
    fun forkEnv(s: Float): Float {
        if (s <= forkS0 || s >= forkS1) return 0f
        val u = (s - forkS0) / (forkS1 - forkS0)
        return smooth(u / 0.30f) * smooth((1f - u) / 0.30f)
    }

    fun halfWidth(s: Float) = HW0 + FORK_EXTRA * forkEnv(s)
    fun islandHalf(s: Float) = max(0f, halfWidth(s) - 14f)
    fun inFork(s: Float) = s > forkS0 && s < forkS1

    /** Largest |d| a sled can reach before hitting the invisible wall. */
    fun wallDist(s: Float) = halfWidth(s) + SHOULDER

    // ---- terrain --------------------------------------------------------------------------
    fun terrainNoise(x: Float, z: Float): Float =
        6.3f * sin(x * 0.0125f + 1.3f) * sin(z * 0.0105f + 1.9f) +
            3.5f * sin(x * 0.027f + z * 0.021f + 2.0f) +
            1.5f * sin(x * 0.052f - z * 0.047f + 0.7f) + 6f

    private fun baseAt(s: Float): Float {
        val w = wrap(s); val i = segOf(w); val t = w / ds - i
        val rollerAmp = 0.9f * max(0f, sin(2f * PI.toFloat() * w / length * 3f + 1f))
        val rollers = rollerAmp * sin(2f * PI.toFloat() * w / length * ROLLER_PERIODS)
        return baseH[i] + (baseH[(i + 1) % n] - baseH[i]) * t + rollers
    }

    fun rampHeight(s: Float): Float {
        var h = 0f
        for (r in ramps) h += r.profile(s)
        return h
    }

    /** Height of the road surface (+ island + bumps + banks) at track coordinates. */
    fun roadHeight(s: Float, d: Float): Float {
        val w = wrap(s)
        val hw = halfWidth(w)
        val ad = abs(d)
        var h = baseAt(w)
        if (ad <= hw + 0.01f) {
            val edge = smooth((hw - ad) / 2.0f)
            h += rampHeight(w) * edge
            val env = forkEnv(w)
            if (env > 0f) {
                val iw = islandHalf(w)
                if (iw > 0.2f && ad < iw) h += 1.4f * smooth((iw - 2.5f) / 3f) * smooth((iw - ad) / 1.2f)
                // washboard bumps on the right branch
                if (d > iw && env > 0.5f) {
                    val b = sin(2f * PI.toFloat() * (w - forkS0) / 13f)
                    if (b > 0f) h += 0.55f * b * smooth((d - iw) / 2f) * smooth((env - 0.5f) / 0.3f) * edge
                }
            }
        }
        if (ad > hw) h += 3.6f * smooth((ad - hw - 1f) / 8f)
        return h
    }

    /** Full terrain height; road region exact, blends to global noise far from the road. */
    fun heightAt(x: Float, z: Float, pos: TrackPos): Float {
        project(x, z, pos)
        val hw = halfWidth(pos.s)
        val k = 1f - smooth((pos.dist - hw - ROW_PAD) / (BLEND_END - ROW_PAD))
        val road = roadHeight(pos.s, pos.d)
        if (k >= 1f) return road
        val far = terrainNoise(x, z)
        // blend with the noise field; the road height already contains the bank
        return far + (road - far) * k
    }

    private val scratch = TrackPos()
    fun heightAt(x: Float, z: Float) = heightAt(x, z, scratch)

    // ---- surface --------------------------------------------------------------------------
    fun surfaceAt(s: Float, d: Float): Surface {
        val w = wrap(s)
        val hw = halfWidth(w)
        if (abs(d) > hw) return Surface.DEEP
        val env = forkEnv(w)
        val iw = islandHalf(w)
        if (env > 0.35f && iw > 1f && abs(d) > iw - 0.5f) {
            return if (d < 0f) Surface.ICE else Surface.SNOW
        }
        val u = w / length
        for (p in patches) {
            if (u >= p.u0 && u <= p.u1 && (p.side == 0 || (p.side < 0 && d < 0f) || (p.side > 0 && d > 0f))) return p.type
        }
        return Surface.SNOW
    }

    // ---- projection -----------------------------------------------------------------------
    /** Project a point onto the centre line; searches near the last index when [pos] is valid. */
    fun project(x: Float, z: Float, pos: TrackPos) {
        var best = Float.MAX_VALUE
        var bi = 0
        var bt = 0f
        var bo = 0
        var curO = 0
        fun test(i: Int) {
            val j = (i + 1) % n
            val ex = cx[j] - cx[i]; val ez = cz[j] - cz[i]
            val px = x - cx[i]; val pz = z - cz[i]
            var t = (px * ex + pz * ez) / (ex * ex + ez * ez)
            if (t < 0f) t = 0f else if (t > 1f) t = 1f
            val qx = px - ex * t; val qz = pz - ez * t
            val dd = qx * qx + qz * qz
            if (dd < best) { best = dd; bi = i; bt = t; bo = curO }
        }
        if (pos.valid) {
            val w = 24
            for (o in -w..w) { curO = o; test(((pos.idx + o) % n + n) % n) }
            // best match at the edge of the window (or very far): the hint was stale, search everything
            if (abs(bo) >= w - 1 || best > 55f * 55f) { best = Float.MAX_VALUE; for (i in 0 until n) test(i) }
        } else {
            for (i in 0 until n) test(i)
        }
        val j = (bi + 1) % n
        // tangent at the foot point
        var ttx = tx[bi] + (tx[j] - tx[bi]) * bt
        var ttz = tz[bi] + (tz[j] - tz[bi]) * bt
        val tl = sqrt(ttx * ttx + ttz * ttz); ttx /= tl; ttz /= tl
        val fx = cx[bi] + (cx[j] - cx[bi]) * bt
        val fz = cz[bi] + (cz[j] - cz[bi]) * bt
        pos.idx = bi
        pos.t = bt
        pos.s = (bi + bt) * ds
        pos.d = (x - fx) * (-ttz) + (z - fz) * ttx
        pos.dist = abs(pos.d)
        pos.valid = true
    }

    fun distanceToTrack(x: Float, z: Float): Float {
        val p = TrackPos()
        project(x, z, p)
        return p.dist
    }

    /** Heading angle (atan2(z, x)) of the track direction at s. */
    fun headingAt(s: Float) = Math.atan2(tanZ(s).toDouble(), tanX(s).toDouble()).toFloat()
}
