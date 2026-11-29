package snowrush

import com.badlogic.gdx.graphics.Mesh
import com.badlogic.gdx.utils.Disposable
import kotlin.math.min

/**
 * A machine split into animated parts: the chassis, the steering assembly, the skis and the rider.
 * Pivots are in the machine's local frame (x forward, y up, z right; y = 0 is the snow).
 */
class VehicleParts(
    val chassis: Mesh?, val bar: Mesh?, val skiL: Mesh?, val skiR: Mesh?, val rider: Mesh?,
    val barPivot: FloatArray, val skiPivotL: FloatArray, val skiPivotR: FloatArray, val riderPivot: FloatArray,
) : Disposable {
    override fun dispose() { chassis?.dispose(); bar?.dispose(); skiL?.dispose(); skiR?.dispose(); rider?.dispose() }
}

/** Procedural, materials-aware models of the snowmobile, the snow bike and their riders. */
object Models {
    // material codes stored in vertex alpha (see the vehicle branch of the main shader)
    const val PAINT = 0.95f
    const val METAL = 0.75f
    const val RUBBER = 0.55f
    const val GLASS = 0.35f
    const val FABRIC = 0.15f
    const val LAMP = 0.03f

    private fun rgb(hex: Int) = Geo.rgb(hex)
    private fun shade(c: FloatArray, k: Float) = floatArrayOf(min(1f, c[0] * k), min(1f, c[1] * k), min(1f, c[2] * k))

    // ---------------------------------------------------------------------------------------------
    // Rider: limbs as tubes between joints, rounded torso, full-face helmet with goggles and peak
    // ---------------------------------------------------------------------------------------------
    private class Pose(
        val hip: FloatArray, val knee: FloatArray, val foot: FloatArray,
        val chest: FloatArray, val chestTilt: Float, val shoulder: FloatArray, val elbow: FloatArray, val hand: FloatArray,
        val head: FloatArray,
    )

    private fun rider(g: Geo, suit: FloatArray, helmet: FloatArray, accent: FloatArray, p: Pose) {
        val pants = shade(suit, 0.55f)
        val black = rgb(0x17181C)
        val jacket = suit
        val jacketHi = shade(suit, 1.15f)
        g.defaultAlpha = FABRIC
        // pelvis and legs
        g.ellipsoid(0f, p.hip[1], 0f, 0.17f, 0.12f, 0.19f, 12, 6, pants)
        for (sd in intArrayOf(-1, 1)) {
            val z = sd.toFloat()
            g.tube(p.hip[0], p.hip[1], p.hip[2] * z, p.knee[0], p.knee[1], p.knee[2] * z, 0.09f, pants, 10, 0.075f)
            g.ellipsoid(p.knee[0], p.knee[1], p.knee[2] * z, 0.08f, 0.08f, 0.08f, 8, 5, pants)
            g.tube(p.knee[0], p.knee[1], p.knee[2] * z, p.foot[0] - 0.04f, p.foot[1] + 0.1f, p.foot[2] * z, 0.072f, pants, 10, 0.06f)
        }
        g.defaultAlpha = RUBBER
        for (sd in intArrayOf(-1, 1)) {
            val z = sd.toFloat()
            g.ellipsoid(p.foot[0] + 0.03f, p.foot[1] + 0.02f, p.foot[2] * z, 0.16f, 0.085f, 0.075f, 10, 5, black)   // boot
            g.ellipsoid(p.foot[0] - 0.03f, p.foot[1] + 0.12f, p.foot[2] * z, 0.08f, 0.1f, 0.075f, 8, 5, black)      // boot shaft
        }
        g.defaultAlpha = FABRIC
        // torso: belly + chest leaning towards the bars, zip stripe, accent shoulder panels
        g.ellipsoid(0.02f, p.hip[1] + 0.22f, 0f, 0.16f, 0.2f, 0.19f, 12, 7, jacket, jacketHi)
        g.ellipsoid(p.chest[0], p.chest[1], 0f, 0.16f, 0.21f, 0.215f, 14, 8, jacket, jacketHi, rotZ = p.chestTilt)
        g.ellipsoid(p.chest[0] + 0.14f, p.chest[1] - 0.02f, 0f, 0.02f, 0.18f, 0.025f, 6, 4, accent, rotZ = p.chestTilt)
        for (sd in intArrayOf(-1, 1)) {
            val z = sd.toFloat()
            g.ellipsoid(p.shoulder[0], p.shoulder[1], p.shoulder[2] * z, 0.095f, 0.09f, 0.09f, 10, 6, accent)
            g.tube(p.shoulder[0], p.shoulder[1], p.shoulder[2] * z, p.elbow[0], p.elbow[1], p.elbow[2] * z, 0.07f, jacket, 10, 0.06f)
            g.ellipsoid(p.elbow[0], p.elbow[1], p.elbow[2] * z, 0.062f, 0.062f, 0.062f, 8, 5, jacket)
            g.tube(p.elbow[0], p.elbow[1], p.elbow[2] * z, p.hand[0] - 0.05f, p.hand[1] + 0.02f, p.hand[2] * z, 0.058f, jacket, 10, 0.05f)
            // reflective stripe on the forearm
            val mx = (p.elbow[0] + p.hand[0]) / 2f; val my = (p.elbow[1] + p.hand[1]) / 2f
            g.ellipsoid(mx, my, ((p.elbow[2] + p.hand[2]) / 2f) * z, 0.03f, 0.062f, 0.062f, 8, 4, accent)
        }
        g.defaultAlpha = RUBBER
        for (sd in intArrayOf(-1, 1)) {
            val z = sd.toFloat()
            g.ellipsoid(p.hand[0], p.hand[1], p.hand[2] * z, 0.065f, 0.055f, 0.06f, 8, 5, black)                     // glove
            g.ellipsoid(p.hand[0] - 0.08f, p.hand[1] + 0.01f, p.hand[2] * z, 0.05f, 0.06f, 0.065f, 8, 5, black)      // cuff
        }
        g.ellipsoid(p.chest[0] - 0.17f, p.chest[1] - 0.05f, 0f, 0.08f, 0.15f, 0.14f, 10, 6, black)                 // backpack
        g.defaultAlpha = FABRIC
        g.tube(p.chest[0] + 0.05f, p.chest[1] + 0.18f, 0f, p.head[0] - 0.02f, p.head[1] - 0.1f, 0f, 0.055f, black, 8)
        // helmet: shell, chin bar, peak, goggles
        g.defaultAlpha = PAINT
        g.ellipsoid(p.head[0], p.head[1], 0f, 0.155f, 0.16f, 0.14f, 16, 10, helmet)
        g.ellipsoid(p.head[0] + 0.12f, p.head[1] - 0.08f, 0f, 0.075f, 0.06f, 0.105f, 10, 6, helmet)
        g.ellipsoid(p.head[0] - 0.02f, p.head[1] + 0.12f, 0f, 0.1f, 0.03f, 0.07f, 10, 5, accent)                    // top stripe
        g.ellipsoid(p.head[0] + 0.12f, p.head[1] + 0.11f, 0f, 0.13f, 0.018f, 0.11f, 10, 4, accent, rotZ = 0.18f)  // peak
        g.defaultAlpha = RUBBER
        g.ellipsoid(p.head[0] + 0.1f, p.head[1] + 0.01f, 0f, 0.06f, 0.06f, 0.125f, 10, 5, black)                     // goggle frame
        g.defaultAlpha = GLASS
        g.ellipsoid(p.head[0] + 0.135f, p.head[1] + 0.012f, 0f, 0.035f, 0.045f, 0.11f, 10, 5, rgb(0x3A5C8C))        // mirrored lens
        g.defaultAlpha = 1f
    }

    // ---------------------------------------------------------------------------------------------
    // Snowmobile
    // ---------------------------------------------------------------------------------------------
    fun snowmobile(body: Int, suit: Int): VehicleParts {
        val b = rgb(body); val bHi = shade(b, 1.12f)
        val acc = rgb(suit).let { if (it[0] + it[1] + it[2] < 0.5f) rgb(0xF2F2F2) else it }
        val black = rgb(0x16181C); val alu = rgb(0x7C858F); val chrome = rgb(0xC9D1DA); val glass = rgb(0x22313F)
        val g = Geo()
        // body: belly pan, hood, nose with accent stripe
        g.defaultAlpha = RUBBER
        g.sweep(listOf(
            Geo.Sec(1.32f, 0.40f, 0.26f, 0.07f), Geo.Sec(1.05f, 0.38f, 0.42f, 0.09f), Geo.Sec(0.5f, 0.38f, 0.45f, 0.1f), Geo.Sec(-0.05f, 0.4f, 0.4f, 0.09f),
        ), black)
        g.defaultAlpha = PAINT
        g.sweep(listOf(
            Geo.Sec(1.48f, 0.56f, 0.06f, 0.05f), Geo.Sec(1.40f, 0.56f, 0.26f, 0.14f, col = acc), Geo.Sec(1.25f, 0.58f, 0.38f, 0.21f, col = acc),
            Geo.Sec(1.0f, 0.61f, 0.45f, 0.27f), Geo.Sec(0.7f, 0.65f, 0.47f, 0.31f), Geo.Sec(0.4f, 0.68f, 0.46f, 0.32f),
            Geo.Sec(0.12f, 0.69f, 0.43f, 0.29f), Geo.Sec(-0.08f, 0.67f, 0.38f, 0.22f),
        ), b, ring = 20)
        for (sd in intArrayOf(-1, 1)) {
            g.box(0.05f, 0.5f, sd * 0.462f - 0.008f, 1.05f, 0.545f, sd * 0.462f + 0.008f, acc)       // side graphic
            g.box(0.3f, 0.62f, sd * 0.47f - 0.006f, 0.75f, 0.66f, sd * 0.47f + 0.006f, bHi)
        }
        g.defaultAlpha = RUBBER
        for (sd in intArrayOf(-1, 1)) g.box(0.45f, 0.93f, sd * 0.16f - 0.06f, 0.8f, 0.97f, sd * 0.16f + 0.06f, black)   // hood vents
        g.ellipsoid(0.27f, 1.0f, 0f, 0.08f, 0.05f, 0.13f, 10, 5, black)                                                    // gauge pod
        for (sd in intArrayOf(-1, 1)) g.ellipsoid(1.355f, 0.62f, sd * 0.15f, 0.05f, 0.06f, 0.095f, 10, 5, black)          // lamp bezels
        g.defaultAlpha = LAMP
        for (sd in intArrayOf(-1, 1)) g.ellipsoid(1.385f, 0.62f, sd * 0.15f, 0.025f, 0.045f, 0.075f, 10, 5, rgb(0xFFF6D8))
        // windshield (tinted, curved)
        g.defaultAlpha = GLASS
        g.sweep(listOf(
            Geo.Sec(0.34f, 0.97f, 0.33f, 0.018f, 3f), Geo.Sec(0.22f, 1.11f, 0.31f, 0.018f, 3f),
            Geo.Sec(0.1f, 1.25f, 0.27f, 0.016f, 3f), Geo.Sec(0.02f, 1.34f, 0.22f, 0.014f, 3f),
        ), glass, ring = 14)
        // tunnel, seat, running boards
        g.defaultAlpha = METAL
        g.sweep(listOf(Geo.Sec(-0.05f, 0.5f, 0.25f, 0.13f, 6f), Geo.Sec(-1.62f, 0.5f, 0.24f, 0.12f, 6f)), rgb(0x3A3F47), ring = 16)
        for (sd in intArrayOf(-1, 1)) g.box(-0.95f, 0.36f, if (sd < 0) -0.5f else 0.27f, 0.05f, 0.4f, if (sd < 0) -0.27f else 0.5f, alu)
        g.defaultAlpha = RUBBER
        g.sweep(listOf(
            Geo.Sec(-0.08f, 0.76f, 0.18f, 0.06f, 3f), Geo.Sec(-0.3f, 0.8f, 0.22f, 0.1f, 3f), Geo.Sec(-0.8f, 0.81f, 0.22f, 0.1f, 3f),
            Geo.Sec(-1.2f, 0.8f, 0.2f, 0.09f, 3f), Geo.Sec(-1.36f, 0.77f, 0.15f, 0.06f, 3f),
        ), black, ring = 16)
        // track: belt, idler wheels, lugs
        g.box(-1.55f, 0.06f, -0.19f, 0.0f, 0.37f, 0.19f, rgb(0x202226))
        var lx = -1.6f
        while (lx < 0.05f) { g.box(lx, 0.0f, -0.2f, lx + 0.05f, 0.07f, 0.2f, black); lx += 0.16f }
        g.defaultAlpha = METAL
        for (wx in floatArrayOf(-1.48f, -0.95f, -0.45f)) for (sd in intArrayOf(-1, 1)) g.ellipsoid(wx, 0.14f, sd * 0.21f, 0.1f, 0.1f, 0.03f, 12, 4, chrome)
        g.ellipsoid(-0.02f, 0.25f, 0f, 0.13f, 0.13f, 0.2f, 12, 5, alu)
        // rear bumper and tail light
        for (sd in intArrayOf(-1, 1)) g.tube(-1.6f, 0.52f, sd * 0.27f, -1.78f, 0.5f, sd * 0.27f, 0.025f, chrome)
        g.tube(-1.78f, 0.5f, -0.27f, -1.78f, 0.5f, 0.27f, 0.025f, chrome)
        g.defaultAlpha = LAMP
        g.box(-1.64f, 0.58f, -0.12f, -1.61f, 0.63f, 0.12f, rgb(0xFF2A1A))
        // front suspension: A-arms, spindles, shocks with springs
        g.defaultAlpha = METAL
        for (sd in intArrayOf(-1, 1)) {
            val z = sd.toFloat()
            g.tube(0.95f, 0.12f, 0.52f * z, 0.93f, 0.44f, 0.5f * z, 0.03f, alu)
            g.tube(0.7f, 0.32f, 0.18f * z, 0.94f, 0.18f, 0.5f * z, 0.02f, black)
            g.tube(1.08f, 0.32f, 0.18f * z, 0.96f, 0.18f, 0.5f * z, 0.02f, black)
            g.tube(0.85f, 0.46f, 0.2f * z, 0.93f, 0.4f, 0.5f * z, 0.018f, black)
            g.tube(0.72f, 0.62f, 0.2f * z, 0.92f, 0.3f, 0.46f * z, 0.018f, chrome)
            g.defaultAlpha = PAINT
            g.tube(0.77f, 0.55f, 0.25f * z, 0.88f, 0.37f, 0.4f * z, 0.045f, acc, 10)
            g.defaultAlpha = METAL
        }
        g.defaultAlpha = 1f
        val chassis = g.toMesh()

        // steering assembly (pivot on the steering post)
        val bar = Geo()
        bar.defaultAlpha = METAL
        bar.tube(0f, 0f, 0f, -0.06f, 0.13f, 0f, 0.022f, chrome)
        bar.tube(-0.06f, 0.13f, -0.42f, -0.06f, 0.13f, 0.42f, 0.017f, chrome)
        bar.defaultAlpha = RUBBER
        for (sd in intArrayOf(-1, 1)) bar.tube(-0.06f, 0.13f, sd * 0.3f, -0.06f, 0.13f, sd * 0.43f, 0.024f, black, 10)
        bar.defaultAlpha = PAINT
        for (sd in intArrayOf(-1, 1)) bar.ellipsoid(0.0f, 0.15f, sd * 0.43f, 0.09f, 0.055f, 0.03f, 10, 5, b)               // hand guards
        bar.defaultAlpha = 1f

        fun ski(): Mesh? {
            val s = Geo()
            s.defaultAlpha = RUBBER
            s.sweep(listOf(
                Geo.Sec(-0.62f, -0.045f, 0.085f, 0.022f, 4f), Geo.Sec(-0.2f, -0.055f, 0.092f, 0.026f, 4f), Geo.Sec(0.35f, -0.055f, 0.092f, 0.026f, 4f),
                Geo.Sec(0.66f, -0.045f, 0.087f, 0.025f, 4f), Geo.Sec(0.83f, -0.005f, 0.08f, 0.024f, 4f), Geo.Sec(0.93f, 0.07f, 0.07f, 0.022f, 4f),
                Geo.Sec(0.98f, 0.16f, 0.055f, 0.018f, 4f),
            ), black, ring = 12)
            s.defaultAlpha = METAL
            s.box(-0.45f, -0.1f, -0.01f, 0.5f, -0.075f, 0.01f, chrome)          // carbide keel
            s.box(-0.09f, -0.04f, -0.035f, 0.09f, 0.06f, 0.035f, alu)           // saddle
            s.defaultAlpha = PAINT
            s.tube(0.9f, 0.1f, 0f, 0.7f, 0.12f, 0f, 0.018f, acc)                // grab loop
            s.defaultAlpha = 1f
            return s.toMesh()
        }

        val r = Geo()
        rider(r, rgb(suit), helmetColor(suit), acc, Pose(
            hip = floatArrayOf(0f, 0.08f, 0.1f), knee = floatArrayOf(0.4f, 0.06f, 0.22f), foot = floatArrayOf(0.3f, -0.43f, 0.36f),
            chest = floatArrayOf(0.1f, 0.54f, 0f), chestTilt = -0.32f, shoulder = floatArrayOf(0.16f, 0.66f, 0.21f),
            elbow = floatArrayOf(0.42f, 0.48f, 0.31f), hand = floatArrayOf(0.69f, 0.27f, 0.38f), head = floatArrayOf(0.24f, 0.93f, 0f),
        ))
        return VehicleParts(chassis, bar.toMesh(), ski(), ski(), r.toMesh(),
            floatArrayOf(0.2f, 1.0f, 0f), floatArrayOf(0.95f, 0.1f, -0.52f), floatArrayOf(0.95f, 0.1f, 0.52f), floatArrayOf(-0.55f, 0.86f, 0f))
    }

    // ---------------------------------------------------------------------------------------------
    // Snow bike
    // ---------------------------------------------------------------------------------------------
    fun snowbike(body: Int, suit: Int): VehicleParts {
        val b = rgb(body)
        val acc = rgb(suit).let { if (it[0] + it[1] + it[2] < 0.5f) rgb(0xF2F2F2) else it }
        val black = rgb(0x16181C); val alu = rgb(0x7C858F); val chrome = rgb(0xC9D1DA)
        val g = Geo()
        // rear track kit
        g.defaultAlpha = RUBBER
        g.box(-1.38f, 0.05f, -0.13f, -0.08f, 0.33f, 0.13f, rgb(0x202226))
        var lx = -1.45f
        while (lx < 0.0f) { g.box(lx, 0.0f, -0.14f, lx + 0.05f, 0.07f, 0.14f, black); lx += 0.15f }
        g.defaultAlpha = METAL
        for (wx in floatArrayOf(-1.3f, -0.8f, -0.3f)) for (sd in intArrayOf(-1, 1)) g.ellipsoid(wx, 0.13f, sd * 0.15f, 0.09f, 0.09f, 0.025f, 12, 4, chrome)
        g.defaultAlpha = PAINT
        g.sweep(listOf(Geo.Sec(-0.1f, 0.41f, 0.16f, 0.06f, 6f), Geo.Sec(-1.42f, 0.41f, 0.15f, 0.06f, 6f)), rgb(0x2A2D33), ring = 14)
        // engine, frame, exhaust
        g.defaultAlpha = METAL
        val engine = rgb(0x4A5058)
        g.ellipsoid(0.15f, 0.5f, 0f, 0.27f, 0.2f, 0.16f, 14, 7, engine)
        g.ellipsoid(0.3f, 0.7f, 0f, 0.13f, 0.12f, 0.13f, 10, 5, rgb(0x2E3238))
        for (k in 0 until 4) g.box(0.2f + k * 0.045f, 0.62f, -0.15f, 0.22f + k * 0.045f, 0.82f, 0.15f, engine)   // cooling fins
        g.tube(0.75f, 1.0f, 0f, 0.0f, 0.78f, 0f, 0.035f, black)
        g.tube(0.7f, 0.95f, 0f, 0.38f, 0.4f, 0f, 0.035f, black)
        g.tube(0.4f, 0.58f, 0.1f, 0.05f, 0.38f, 0.2f, 0.04f, chrome)
        g.tube(0.05f, 0.38f, 0.2f, -0.6f, 0.62f, 0.2f, 0.04f, chrome)
        g.tube(-0.6f, 0.62f, 0.2f, -0.98f, 0.74f, 0.2f, 0.06f, alu, 12, 0.05f)
        // tank / shrouds / seat / fender
        g.defaultAlpha = PAINT
        g.sweep(listOf(
            Geo.Sec(0.7f, 0.95f, 0.06f, 0.06f), Geo.Sec(0.55f, 0.97f, 0.17f, 0.11f), Geo.Sec(0.25f, 0.95f, 0.2f, 0.12f),
            Geo.Sec(-0.05f, 0.9f, 0.17f, 0.09f), Geo.Sec(-0.2f, 0.88f, 0.12f, 0.06f),
        ), b, ring = 18)
        for (sd in intArrayOf(-1, 1)) g.ellipsoid(0.42f, 0.84f, sd * 0.19f, 0.22f, 0.11f, 0.035f, 12, 5, acc)
        // side panels close the gap between the track tunnel and the seat
        g.sweep(listOf(
            Geo.Sec(-0.12f, 0.68f, 0.13f, 0.2f, 5f), Geo.Sec(-0.55f, 0.7f, 0.15f, 0.22f, 5f), Geo.Sec(-1.0f, 0.72f, 0.14f, 0.2f, 5f),
            Geo.Sec(-1.18f, 0.76f, 0.11f, 0.14f, 5f),
        ), b, ring = 16)
        for (sd in intArrayOf(-1, 1)) g.box(-0.95f, 0.58f, sd * 0.152f - 0.006f, -0.25f, 0.68f, sd * 0.152f + 0.006f, acc)   // decal
        g.sweep(listOf(Geo.Sec(-1.05f, 0.9f, 0.11f, 0.03f), Geo.Sec(-1.3f, 0.88f, 0.1f, 0.03f), Geo.Sec(-1.45f, 0.84f, 0.07f, 0.02f)), b, ring = 12)
        g.defaultAlpha = RUBBER
        g.sweep(listOf(
            Geo.Sec(-0.1f, 0.94f, 0.08f, 0.05f, 3f), Geo.Sec(-0.35f, 0.96f, 0.11f, 0.06f, 3f),
            Geo.Sec(-0.85f, 0.96f, 0.11f, 0.06f, 3f), Geo.Sec(-1.05f, 0.94f, 0.08f, 0.05f, 3f),
        ), black, ring = 14)
        g.defaultAlpha = METAL
        for (sd in intArrayOf(-1, 1)) g.tube(0.05f, 0.4f, sd * 0.12f, 0.05f, 0.4f, sd * 0.3f, 0.02f, chrome)
        g.defaultAlpha = LAMP
        g.box(-1.47f, 0.82f, -0.06f, -1.44f, 0.86f, 0.06f, rgb(0xFF2A1A))
        g.defaultAlpha = 1f
        val chassis = g.toMesh()

        // steering assembly: fork, front ski, fender, number plate with lamp, handlebar
        val s = Geo()
        s.defaultAlpha = METAL
        for (sd in intArrayOf(-1, 1)) {
            s.tube(0.02f, 0f, sd * 0.08f, 0.3f, -0.84f, sd * 0.08f, 0.035f, chrome)
            s.defaultAlpha = PAINT
            s.tube(0.0f, 0.05f, sd * 0.08f, 0.12f, -0.3f, sd * 0.08f, 0.045f, acc, 10)
            s.defaultAlpha = METAL
        }
        s.tube(-0.05f, 0.05f, 0f, -0.05f, 0.17f, 0f, 0.025f, chrome)
        s.tube(-0.05f, 0.17f, -0.38f, -0.05f, 0.17f, 0.38f, 0.017f, chrome)
        s.defaultAlpha = RUBBER
        for (sd in intArrayOf(-1, 1)) s.tube(-0.05f, 0.17f, sd * 0.26f, -0.05f, 0.17f, sd * 0.39f, 0.024f, black, 10)
        s.sweep(listOf(
            Geo.Sec(-0.45f, -0.9f, 0.1f, 0.024f, 4f), Geo.Sec(0.0f, -0.91f, 0.11f, 0.026f, 4f), Geo.Sec(0.55f, -0.91f, 0.11f, 0.026f, 4f),
            Geo.Sec(0.85f, -0.88f, 0.1f, 0.025f, 4f), Geo.Sec(1.02f, -0.82f, 0.09f, 0.024f, 4f), Geo.Sec(1.12f, -0.72f, 0.07f, 0.02f, 4f),
        ), black, ring = 12)
        s.defaultAlpha = PAINT
        s.ellipsoid(0.22f, -0.6f, 0f, 0.3f, 0.04f, 0.12f, 12, 5, b)                         // front fender
        s.ellipsoid(0.12f, 0.02f, 0f, 0.04f, 0.15f, 0.16f, 10, 6, acc)                      // number plate
        s.defaultAlpha = LAMP
        s.ellipsoid(0.16f, 0.04f, 0f, 0.02f, 0.05f, 0.07f, 8, 5, rgb(0xFFF6D8))
        s.defaultAlpha = 1f

        val r = Geo()
        rider(r, rgb(suit), helmetColor(suit), acc, Pose(
            hip = floatArrayOf(0f, 0.12f, 0.1f), knee = floatArrayOf(0.34f, -0.08f, 0.2f), foot = floatArrayOf(0.43f, -0.55f, 0.24f),
            chest = floatArrayOf(0.2f, 0.52f, 0f), chestTilt = -0.55f, shoulder = floatArrayOf(0.3f, 0.62f, 0.21f),
            elbow = floatArrayOf(0.62f, 0.5f, 0.33f), hand = floatArrayOf(1.08f, 0.22f, 0.35f), head = floatArrayOf(0.42f, 0.86f, 0f),
        ))
        return VehicleParts(chassis, s.toMesh(), null, null, r.toMesh(),
            floatArrayOf(0.75f, 1.0f, 0f), floatArrayOf(0f, 0f, 0f), floatArrayOf(0f, 0f, 0f), floatArrayOf(-0.4f, 0.97f, 0f))
    }

    private fun helmetColor(suit: Int): FloatArray {
        val c = Geo.rgb(suit)
        return floatArrayOf(min(1f, c[0] * 0.35f + 0.62f), min(1f, c[1] * 0.35f + 0.62f), min(1f, c[2] * 0.35f + 0.62f))
    }
}
