package snowrush

import com.badlogic.gdx.Gdx
import com.badlogic.gdx.graphics.Color
import com.badlogic.gdx.graphics.GL20
import com.badlogic.gdx.graphics.Mesh
import com.badlogic.gdx.graphics.OrthographicCamera
import com.badlogic.gdx.graphics.PerspectiveCamera
import com.badlogic.gdx.graphics.Pixmap
import com.badlogic.gdx.graphics.Texture
import com.badlogic.gdx.graphics.g2d.SpriteBatch
import com.badlogic.gdx.graphics.glutils.FrameBuffer
import com.badlogic.gdx.graphics.glutils.ShaderProgram
import com.badlogic.gdx.math.Matrix4
import com.badlogic.gdx.math.Quaternion
import com.badlogic.gdx.math.Vector3
import com.badlogic.gdx.utils.Disposable
import java.util.Random
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/** Third-person chase camera that eases towards a spot behind the sled. */
class ChaseCam {
    var yaw = 0f
    val pos = Vector3()
    val look = Vector3()
    var fov = 62f
    var shake = 0f
    private var lookY = 0f
    private var init = false
    private val rnd = Random(5)

    fun snapTo(s: Sled) { init = false; update(1f, s, false) }

    fun update(dt: Float, s: Sled, crashView: Boolean) {
        val speed = s.speed
        var wantYaw = s.heading
        if (speed > 8f && !crashView) {
            val vyaw = atan2(s.vz, s.vx)
            wantYaw = s.heading + wrapPi(vyaw - s.heading) * 0.35f
        }
        if (!init) { yaw = wantYaw; init = true }
        yaw += wrapPi(wantYaw - yaw) * (1f - exp(-4.2f * dt))
        val sf = min(1f, speed / Tune.MAX_SPEED)
        val dist = 7.4f + sf * 1.6f + (if (s.turboActive) 1.0f else 0f)
        val height = 3.0f + sf * 0.6f
        val tx = s.x - cos(yaw) * dist
        val tz = s.z - sin(yaw) * dist
        val k = 1f - exp(-9f * dt)
        if (dt >= 1f) { pos.set(tx, s.y + height, tz) } else {
            pos.x += (tx - pos.x) * k
            pos.z += (tz - pos.z) * k
            pos.y += (s.y + height - pos.y) * (1f - exp(-5f * dt))
        }
        lookY += (s.y + 1.3f - lookY) * (1f - exp(-7f * dt))
        if (dt >= 1f) lookY = s.y + 1.3f
        look.set(s.x + cos(yaw) * 8f, lookY, s.z + sin(yaw) * 8f)
        shake = max(0f, shake - dt * 2.5f)
        if (shake > 0f) {
            pos.x += (rnd.nextFloat() - 0.5f) * shake * 0.5f
            pos.y += (rnd.nextFloat() - 0.5f) * shake * 0.5f
        }
        val wantFov = 62f + 16f * sf + (if (s.turboActive) 7f else 0f)
        fov += (wantFov - fov) * (1f - exp(-3f * dt))
    }
}

class Renderer(private var track: Track, private val settings: Settings) : Disposable {
    companion object {
        const val SNOW_COUNT = 520
        const val FOG_NEAR = 55f
        const val FOG_FAR = 215f
        val FOG = floatArrayOf(0.78f, 0.86f, 0.93f)
    }

    lateinit var shader: ShaderProgram
    var world = World(track, true)
        private set
    private lateinit var shDepth: ShaderProgram
    private lateinit var shSky: ShaderProgram
    private lateinit var texSnow: Texture
    private lateinit var texIce: Texture
    private lateinit var texGlint: Texture
    private var post: PostFx? = null
    private var shadowMap: ShadowMap? = null
    private val lightCam = OrthographicCamera(1f, 1f)
    private val lightVP = Matrix4()
    private val focus = Vector3()
    private val quality get() = Quality.values()[settings.quality.coerceIn(0, Quality.values().size - 1)]
    // low winter sun: long shadows, warm light
    private val sun = floatArrayOf(-0.58f, 0.52f, 0.46f).let { v -> val l = sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]); floatArrayOf(v[0] / l, v[1] / l, v[2] / l) }
    private val SHADOW_R = 95f
    private var stage = 0
    var ready = false
    val cam = PerspectiveCamera(62f, 16f, 9f)
    private val skyCam = PerspectiveCamera(62f, 16f, 9f)
    val chase = ChaseCam()

    private lateinit var sledMeshes: Array<Mesh?>
    private var flame: Mesh? = null
    private var shadow: Mesh? = null
    private var sky: Mesh? = null
    private var mountains: Mesh? = null
    private var snowMesh: Mesh? = null
    private var trailMesh: Mesh? = null
    private class Trail { var x0 = 0f; var z0 = 0f; var x1 = 0f; var z1 = 0f; var y = 0f; var age = 99f }
    private val trails = Array(1400) { Trail() }
    private var trailNext = 0
    private val trailLast = Array(12) { FloatArray(3) }       // per sled and runner: x, z, valid
    private val trailTimer = FloatArray(6)
    private val trailData = FloatArray(1400 * 6 * Geo.STRIDE)
    private val snowData = FloatArray(SNOW_COUNT * 6 * Geo.STRIDE)

    private val m = Matrix4()
    private val ident = Matrix4()
    private val q1 = Quaternion(); private val q2 = Quaternion(); private val q3 = Quaternion()
    private val tmpV = Vector3()
    private val rnd = Random(77)

    // ---- particles ---------------------------------------------------------------------------------
    private class Particle { var x = 0f; var y = 0f; var z = 0f; var vx = 0f; var vy = 0f; var vz = 0f; var life = 0f; var max = 1f; var size = 1f; var alive = false }
    private val particles = Array(360) { Particle() }
    private var nextParticle = 0
    private var pMesh: Mesh? = null
    private val pData = FloatArray(particles.size * 6 * Geo.STRIDE)
    private val pAccum = FloatArray(6)

    val stageCount get() = world.stages.size
    val loadProgress get() = stage / world.stages.size.toFloat()
    val loadLabel get() = if (stage < world.stageNames.size) world.stageNames[stage] else ""

    fun create() {
        ShaderProgram.pedantic = false
        shader = ShaderProgram(Shaders.MAIN_VERT, Shaders.MAIN_FRAG)
        check(shader.isCompiled) { "main shader: " + shader.log }
        shDepth = ShaderProgram(Shaders.DEPTH_VERT, Shaders.DEPTH_FRAG)
        check(shDepth.isCompiled) { "depth shader: " + shDepth.log }
        shSky = ShaderProgram(Shaders.SKY_VERT, Shaders.SKY_FRAG)
        check(shSky.isCompiled) { "sky shader: " + shSky.log }
        fun tex(name: String, mip: Boolean): Texture {
            val t = Texture(Gdx.files.internal(name), mip)
            t.setWrap(Texture.TextureWrap.Repeat, Texture.TextureWrap.Repeat)
            if (mip) { t.setFilter(Texture.TextureFilter.MipMapLinearLinear, Texture.TextureFilter.Linear); try { t.setAnisotropicFilter(8f) } catch (_: Throwable) {} }
            else t.setFilter(Texture.TextureFilter.Nearest, Texture.TextureFilter.Nearest)
            return t
        }
        texSnow = tex("snow.png", true); texIce = tex("ice.png", true); texGlint = tex("glint.png", false)
        post = PostFx()
        sledMeshes = Array(Race.NAMES.size) { buildSled(Race.BODY[it], Race.SUIT[it]) }
        flame = buildFlame()
        shadow = buildShadow()
        sky = buildSky()
        mountains = buildMountains()
        pMesh = Mesh(false, particles.size * 6, 0, Geo.ATTRS)
        snowMesh = Mesh(false, SNOW_COUNT * 6, 0, Geo.ATTRS)
        trailMesh = Mesh(false, 1400 * 6, 0, Geo.ATTRS)
    }

    fun setTrack(t: Track) { track = t; rebuildWorld() }

    /** Rebuilds the scenery after the graphics mode changed (PS1 flat <-> modern smooth). */
    fun rebuildWorld() {
        world.dispose()
        world = World(track, true)
        stage = 0
        ready = false
        sky?.dispose(); sky = buildSky()
        for (m in sledMeshes) m?.dispose()
        sledMeshes = Array(Race.NAMES.size) { buildSled(Race.BODY[it], Race.SUIT[it]) }
        shadow?.dispose(); shadow = buildShadow()
    }

    /** Builds one stage of the world per call; returns true once everything is ready. */
    fun loadStep(): Boolean {
        if (ready) return true
        world.stages[stage]()
        stage++
        if (stage >= world.stages.size) ready = true
        return ready
    }

    // ---- models ----------------------------------------------------------------------------------------
    private fun buildSledRound(body: Int, suit: Int): Mesh? {
        val g = Geo()
        val b = Geo.rgb(body)
        val bTop = floatArrayOf(min(1f, b[0] * 1.12f + 0.06f), min(1f, b[1] * 1.12f + 0.06f), min(1f, b[2] * 1.12f + 0.06f))
        val dark = Geo.rgb(0x20262F); val seat = Geo.rgb(0x15171C); val glass = Geo.rgb(0x7FB8E8)
        val metal = Geo.rgb(0xAEB8C4); val su = Geo.rgb(suit)
        val suD = floatArrayOf(su[0] * 0.75f, su[1] * 0.75f, su[2] * 0.75f)
        val suT = floatArrayOf(min(1f, su[0] * 1.1f + 0.05f), min(1f, su[1] * 1.1f + 0.05f), min(1f, su[2] * 1.1f + 0.05f))
        val helm = floatArrayOf(min(1f, su[0] * 0.5f + 0.5f), min(1f, su[1] * 0.5f + 0.5f), min(1f, su[2] * 0.5f + 0.5f))
        g.ellipsoid(-0.55f, 0.28f, 0f, 0.95f, 0.30f, 0.40f, 12, 6, dark)                 // rear track
        g.ellipsoid(-0.05f, 0.68f, 0f, 1.35f, 0.40f, 0.58f, 16, 8, b, bTop)               // hull
        g.ellipsoid(0.85f, 0.62f, 0f, 0.55f, 0.28f, 0.46f, 12, 6, b, bTop)                // nose
        g.ellipsoid(0.35f, 1.00f, 0f, 0.50f, 0.17f, 0.30f, 10, 5, bTop)                   // hood bump
        g.ellipsoid(-0.65f, 1.08f, 0f, 0.55f, 0.14f, 0.30f, 10, 5, seat)                  // seat
        g.frustum(0.12f, 0.5f, -0.4f, 0.4f, 1.0f, 0.08f, 0.18f, -0.36f, 0.36f, 1.55f, glass) // windshield
        g.box(-0.05f, 1.05f, -0.6f, 0.08f, 1.18f, 0.6f, dark)                             // handlebar
        for (side in intArrayOf(-1, 1)) {
            val zc = side * 0.66f
            g.ellipsoid(0.85f, 0.07f, zc, 1.05f, 0.07f, 0.12f, 12, 4, metal)               // ski
            g.ellipsoid(1.9f, 0.2f, zc, 0.22f, 0.16f, 0.1f, 8, 4, metal)                   // curled tip
            g.box(0.45f, 0.1f, zc - 0.06f, 0.7f, 0.5f, zc + 0.06f, dark)                   // strut
            g.ellipsoid(-0.4f, 1.12f, side * 0.3f, 0.42f, 0.17f, 0.15f, 8, 5, suD)         // leg
            g.ellipsoid(-0.1f, 1.55f, side * 0.38f, 0.32f, 0.12f, 0.11f, 8, 5, su)         // arm
        }
        g.ellipsoid(-0.62f, 1.58f, 0f, 0.38f, 0.5f, 0.32f, 12, 7, su, suT)                // torso
        g.ellipsoid(-0.62f, 2.16f, 0f, 0.3f, 0.3f, 0.28f, 12, 7, helm)                    // helmet
        g.ellipsoid(-0.38f, 2.13f, 0f, 0.12f, 0.12f, 0.22f, 8, 5, dark)                   // visor
        return g.toMesh()
    }

    private fun buildSled(body: Int, suit: Int): Mesh? {
        if (!settings.pixelated) return buildSledRound(body, suit)
        val g = Geo()
        val b = Geo.rgb(body)
        val bTop = floatArrayOf(min(1f, b[0] * 1.15f + 0.05f), min(1f, b[1] * 1.15f + 0.05f), min(1f, b[2] * 1.15f + 0.05f))
        val dark = Geo.rgb(0x20262F); val seat = Geo.rgb(0x15171C); val glass = Geo.rgb(0x6FA8D8)
        val metal = Geo.rgb(0xAEB8C4); val su = Geo.rgb(suit)
        val suD = floatArrayOf(su[0] * 0.75f, su[1] * 0.75f, su[2] * 0.75f)
        val helm = floatArrayOf(min(1f, su[0] * 0.5f + 0.5f), min(1f, su[1] * 0.5f + 0.5f), min(1f, su[2] * 0.5f + 0.5f))
        // rear track
        g.box(-1.45f, 0.0f, -0.38f, 0.35f, 0.5f, 0.38f, dark)
        // hull with sloped nose
        g.frustum(-1.35f, 1.25f, -0.58f, 0.58f, 0.38f, -1.15f, 0.45f, -0.5f, 0.5f, 1.0f, b, bTop)
        // hood scoop
        g.frustum(0.05f, 0.9f, -0.2f, 0.2f, 0.85f, 0.15f, 0.55f, -0.12f, 0.12f, 1.05f, bTop)
        // seat
        g.box(-1.2f, 1.0f, -0.32f, -0.1f, 1.2f, 0.32f, seat)
        // wind shield
        g.frustum(0.12f, 0.5f, -0.4f, 0.4f, 1.0f, 0.08f, 0.18f, -0.36f, 0.36f, 1.6f, glass)
        // handlebar
        g.box(-0.05f, 1.05f, -0.6f, 0.08f, 1.18f, 0.6f, dark)
        // skis + struts
        for (side in intArrayOf(-1, 1)) {
            val zc = side * 0.66f
            g.box(0.0f, 0.0f, zc - 0.11f, 1.5f, 0.1f, zc + 0.11f, metal)
            g.frustum(1.5f, 1.75f, zc - 0.11f, zc + 0.11f, 0.0f, 1.62f, 2.0f, zc - 0.11f, zc + 0.11f, 0.34f, metal)
            g.box(0.45f, 0.1f, zc - 0.06f, 0.7f, 0.5f, zc + 0.06f, dark)
        }
        // rider
        g.box(-0.95f, 1.2f, -0.3f, -0.3f, 1.95f, 0.3f, su)                    // torso
        g.box(-0.75f, 0.95f, -0.45f, -0.05f, 1.22f, -0.12f, suD)               // legs
        g.box(-0.75f, 0.95f, 0.12f, -0.05f, 1.22f, 0.45f, suD)
        g.box(-0.3f, 1.45f, -0.48f, 0.12f, 1.68f, -0.24f, su)                   // arms to the bar
        g.box(-0.3f, 1.45f, 0.24f, 0.12f, 1.68f, 0.48f, su)
        g.box(-0.85f, 1.95f, -0.25f, -0.4f, 2.32f, 0.25f, helm)                 // helmet
        g.box(-0.43f, 2.03f, -0.22f, -0.36f, 2.22f, 0.22f, dark)                // visor
        return g.toMesh()
    }

    private fun buildFlame(): Mesh? {
        val g = Geo(); g.lit = false
        val sides = 6
        for (i in 0 until sides) {
            val a0 = i * 2f * PI.toFloat() / sides; val a1 = (i + 1) * 2f * PI.toFloat() / sides
            val y0 = 0.75f; val r = 0.26f
            g.tri2(-1.5f, y0 + sin(a0) * r, cos(a0) * r, -1.5f, y0 + sin(a1) * r, cos(a1) * r, -3.1f, y0, 0f, 1f, 0.62f, 0.12f)
            g.tri2(-1.5f, y0 + sin(a0) * r * 0.5f, cos(a0) * r * 0.5f, -1.5f, y0 + sin(a1) * r * 0.5f, cos(a1) * r * 0.5f, -2.5f, y0, 0f, 1f, 0.95f, 0.5f)
        }
        return g.toMesh()
    }

    private fun buildShadow(): Mesh? {
        val g = Geo(); g.lit = false
        val n = 12
        // modern: stacked translucent discs give a soft falloff; PS1: one hard blob
        val layers = if (settings.pixelated) 1 else 5
        for (l in 0 until layers) {
            val k = 1f - l * 0.17f
            val a = if (settings.pixelated) 0.38f else 0.11f
            for (i in 0 until n) {
                val a0 = i * 2f * PI.toFloat() / n; val a1 = (i + 1) * 2f * PI.toFloat() / n
                g.tri2(0f, 0f, 0f, cos(a0) * 2.3f * k, 0f, sin(a0) * 1.15f * k, cos(a1) * 2.3f * k, 0f, sin(a1) * 1.15f * k, 0.04f, 0.07f, 0.2f, a)
            }
        }
        return g.toMesh()
    }

    /** Plain dome: the sky shader paints it (gradient, sun, clouds) from the view direction. */
    private fun buildSky(): Mesh? {
        val g = Geo(); g.lit = false
        val seg = 32; val rings = 14; val rad = 3000f
        for (k in 0 until rings) for (i in 0 until seg) {
            val e0 = -0.35f + (PI.toFloat() / 2f + 0.35f) * k / rings; val e1 = -0.35f + (PI.toFloat() / 2f + 0.35f) * (k + 1) / rings
            val a0 = i * 2f * PI.toFloat() / seg; val a1 = (i + 1) * 2f * PI.toFloat() / seg
            fun p(a: Float, e: Float) = floatArrayOf(cos(a) * cos(e) * rad, sin(e) * rad, sin(a) * cos(e) * rad)
            val p00 = p(a0, e0); val p10 = p(a1, e0); val p01 = p(a0, e1); val p11 = p(a1, e1)
            g.tri2(p00[0], p00[1], p00[2], p10[0], p10[1], p10[2], p11[0], p11[1], p11[2], 1f, 1f, 1f)
            g.tri2(p00[0], p00[1], p00[2], p11[0], p11[1], p11[2], p01[0], p01[1], p01[2], 1f, 1f, 1f)
        }
        return g.toMesh()
    }

    private fun buildMountains(): Mesh? {
        val g = Geo()
        val r = Random(99)
        val count = 30
        for (i in 0 until count) {
            val a = (i + r.nextFloat() * 0.6f) * 2f * PI.toFloat() / count
            val dist = 1500f + r.nextFloat() * 400f
            val cx = cos(a) * dist; val cz = sin(a) * dist
            val w = 250f + r.nextFloat() * 220f
            val h = 140f + r.nextFloat() * 240f
            val rot = r.nextFloat() * 1.5f
            val rock = floatArrayOf(0.50f + r.nextFloat() * 0.08f, 0.60f + r.nextFloat() * 0.06f, 0.76f)
            val snow = floatArrayOf(0.96f, 0.98f, 1f)
            val yb = -60f
            val ym = yb + (h - yb) * 0.55f
            // lower body: frustum, upper: snowy cap
            val sides = 5
            for (k in 0 until sides) {
                val a0 = rot + k * 2f * PI.toFloat() / sides; val a1 = rot + (k + 1) * 2f * PI.toFloat() / sides
                val bx0 = cx + cos(a0) * w; val bz0 = cz + sin(a0) * w
                val bx1 = cx + cos(a1) * w; val bz1 = cz + sin(a1) * w
                val mx0 = cx + cos(a0) * w * 0.45f; val mz0 = cz + sin(a0) * w * 0.45f
                val mx1 = cx + cos(a1) * w * 0.45f; val mz1 = cz + sin(a1) * w * 0.45f
                val cc = if (k % 2 == 0) rock else floatArrayOf(rock[0] * 0.9f, rock[1] * 0.92f, rock[2] * 0.95f)
                g.triOut(bx0, yb, bz0, bx1, yb, bz1, mx1, ym, mz1, cx, ym, cz, cc[0], cc[1], cc[2])
                g.triOut(bx0, yb, bz0, mx1, ym, mz1, mx0, ym, mz0, cx, ym, cz, cc[0], cc[1], cc[2])
                g.triOut(mx0, ym, mz0, mx1, ym, mz1, cx, h, cz, cx, ym, cz, snow[0], snow[1], snow[2])
            }
        }
        return g.toMesh()
    }

    // ---- particles -----------------------------------------------------------------------------------
    private fun spawn(x: Float, y: Float, z: Float, vx: Float, vy: Float, vz: Float, life: Float, size: Float) {
        val p = particles[nextParticle]
        nextParticle = (nextParticle + 1) % particles.size
        p.x = x; p.y = y; p.z = z; p.vx = vx; p.vy = vy; p.vz = vz
        p.life = life; p.max = life; p.size = size; p.alive = true
    }

    fun puff(s: Sled, strength: Float) {
        val n = (6 + strength).toInt().coerceIn(6, 22)
        for (i in 0 until n) {
            val a = rnd.nextFloat() * 2f * PI.toFloat()
            val sp = 2f + rnd.nextFloat() * 5f
            spawn(s.x, s.y + 0.3f, s.z, cos(a) * sp, 1.5f + rnd.nextFloat() * 3f, sin(a) * sp, 0.5f + rnd.nextFloat() * 0.4f, 0.45f)
        }
    }

    fun updateParticles(dt: Float, race: Race) {
        updateTrails(dt, race)
        for (p in particles) {
            if (!p.alive) continue
            p.life -= dt
            if (p.life <= 0f) { p.alive = false; continue }
            p.x += p.vx * dt; p.y += p.vy * dt; p.z += p.vz * dt
            p.vy -= 6f * dt
            val d = exp(-1.4f * dt); p.vx *= d; p.vz *= d
        }
        val px = cam.position.x; val pz = cam.position.z
        for ((i, s) in race.sleds.withIndex()) {
            if (!s.onGround) continue
            val sp = s.speed
            if (sp < 5f) continue
            val dx = s.x - px; val dz = s.z - pz
            if (dx * dx + dz * dz > 70f * 70f) continue
            val rate = (sp * 0.5f + s.slideAmount * 14f) * (if (s.turboActive) 1.4f else 1f)
            pAccum[i] += rate * dt
            while (pAccum[i] >= 1f) {
                pAccum[i] -= 1f
                val c = cos(s.heading); val sn = sin(s.heading)
                val lat = (rnd.nextFloat() - 0.5f) * 1.2f
                val bx = s.x - c * 1.6f + (-sn) * lat; val bz = s.z - sn * 1.6f + c * lat
                val back = 0.25f * sp
                spawn(bx, s.y + 0.25f, bz, -c * back * 0.4f + s.vx * 0.5f + (rnd.nextFloat() - 0.5f) * 2f,
                    1.5f + rnd.nextFloat() * 2.5f, -sn * back * 0.4f + s.vz * 0.5f + (rnd.nextFloat() - 0.5f) * 2f,
                    0.35f + rnd.nextFloat() * 0.3f, 0.28f)
            }
        }
    }

    private fun drawParticles() {
        val right = tmpV.set(cam.direction).crs(cam.up).nor()
        val rx = right.x; val ry = right.y; val rz = right.z
        val ux = cam.up.x; val uy = cam.up.y; val uz = cam.up.z
        var n = 0
        for (p in particles) {
            if (!p.alive) continue
            val t = 1f - p.life / p.max
            val sz = p.size * (0.6f + 1.2f * t)
            val a = (1f - t) * 0.7f
            val bits = Color.toFloatBits(0.97f, 0.98f, 1f, a)
            val x0 = p.x - rx * sz; val y0 = p.y - ry * sz; val z0 = p.z - rz * sz
            val x1 = p.x + rx * sz; val y1 = p.y + ry * sz; val z1 = p.z + rz * sz
            val tx = ux * sz * 1.6f; val ty = uy * sz * 1.6f; val tz = uz * sz * 1.6f
            var o = n * 6 * Geo.STRIDE
            fun v(x: Float, y: Float, z: Float) { pData[o] = x; pData[o + 1] = y; pData[o + 2] = z; pData[o + 3] = 0f; pData[o + 4] = 0f; pData[o + 5] = 0f; pData[o + 6] = bits; o += Geo.STRIDE }
            v(x0, y0, z0); v(x1, y1, z1); v(x1 + tx * 0.2f, y1 + ty, z1 + tz * 0.2f)
            v(x0, y0, z0); v(x1 + tx * 0.2f, y1 + ty, z1 + tz * 0.2f); v(x0 + tx * 0.2f, y0 + ty, z0 + tz * 0.2f)
            n++
        }
        if (n == 0) return
        pMesh!!.setVertices(pData, 0, n * 6 * Geo.STRIDE)
        setModel(ident)
        Gdx.gl.glDisable(GL20.GL_CULL_FACE)
        Gdx.gl.glDepthMask(false)
        pMesh!!.render(shader, GL20.GL_TRIANGLES, 0, n * 6)
        Gdx.gl.glDepthMask(true)
        Gdx.gl.glEnable(GL20.GL_CULL_FACE)
    }

    private fun updateTrails(dt: Float, race: Race) {
        for (t in trails) if (t.age < 99f) t.age += dt
        if (settings.pixelated) return
        for ((i, s) in race.sleds.withIndex()) {
            trailTimer[i] += dt
            if (trailTimer[i] < 0.09f) continue
            trailTimer[i] = 0f
            val ok = s.onGround && s.speed > 4f && s.surface != Surface.ICE
            for (side in 0..1) {
                val sg = if (side == 0) -1f else 1f
                val x = s.x + (-sin(s.heading)) * sg * 0.62f - cos(s.heading) * 0.3f
                val z = s.z + cos(s.heading) * sg * 0.62f - sin(s.heading) * 0.3f
                val last = trailLast[i * 2 + side]
                if (ok && last[2] > 0.5f) {
                    val dx = x - last[0]; val dz = z - last[1]
                    if (dx * dx + dz * dz < 36f) {
                        val t = trails[trailNext]; trailNext = (trailNext + 1) % trails.size
                        t.x0 = last[0]; t.z0 = last[1]; t.x1 = x; t.z1 = z; t.y = s.y + 0.1f; t.age = 0f
                    }
                }
                last[0] = x; last[1] = z; last[2] = if (ok) 1f else 0f
            }
        }
    }

    private fun drawTrails() {
        if (settings.pixelated) return
        var n = 0
        val life = 7f
        for (t in trails) {
            if (t.age >= life) continue
            val dx = t.x1 - t.x0; val dz = t.z1 - t.z0
            val l = sqrt(dx * dx + dz * dz)
            if (l < 0.01f) continue
            val cx = t.x0 - cam.position.x; val cz = t.z0 - cam.position.z
            if (cx * cx + cz * cz > 140f * 140f) continue
            val px = -dz / l * 0.17f; val pz = dx / l * 0.17f
            val a = 0.32f * (1f - t.age / life)
            val bits = Color.toFloatBits(0.42f, 0.52f, 0.72f, a)
            var o = n * 6 * Geo.STRIDE
            fun v(x: Float, z: Float) { trailData[o] = x; trailData[o + 1] = t.y; trailData[o + 2] = z; trailData[o + 3] = 0f; trailData[o + 4] = 0f; trailData[o + 5] = 0f; trailData[o + 6] = bits; o += Geo.STRIDE }
            v(t.x0 - px, t.z0 - pz); v(t.x0 + px, t.z0 + pz); v(t.x1 + px, t.z1 + pz)
            v(t.x0 - px, t.z0 - pz); v(t.x1 + px, t.z1 + pz); v(t.x1 - px, t.z1 - pz)
            n++
        }
        if (n == 0) return
        trailMesh!!.setVertices(trailData, 0, n * 6 * Geo.STRIDE)
        setModel(ident)
        Gdx.gl.glDisable(GL20.GL_CULL_FACE)
        Gdx.gl.glDepthMask(false)
        trailMesh!!.render(shader, GL20.GL_TRIANGLES, 0, n * 6)
        Gdx.gl.glDepthMask(true)
        Gdx.gl.glEnable(GL20.GL_CULL_FACE)
    }

    private fun drawSnow(time: Float, q: Quality) {
        val right = tmpV.set(cam.direction).crs(cam.up).nor()
        val rx = right.x; val ry = right.y; val rz = right.z
        val ux = cam.up.x; val uy = cam.up.y; val uz = cam.up.z
        val box = 70f; val h = 36f
        val sz = if (settings.pixelated) 0.16f else 0.075f
        val bits = Color.toFloatBits(1f, 1f, 1f, if (settings.pixelated) 0.9f else 0.75f)
        var o = 0
        val flakes = min(SNOW_COUNT, q.flakes)
        for (i in 0 until flakes) {
            val h1 = (i * 0.6180339f) % 1f; val h2 = (i * 0.7548776f + 0.3f) % 1f; val h3 = (i * 0.5698403f + 0.7f) % 1f
            var x = (h1 * box + time * 1.6f + sin(time * 0.7f + i) * 0.6f) % box
            var z = (h3 * box - time * 0.8f) % box
            if (z < 0f) z += box
            var y = (h2 * h - time * (2.2f + 1.2f * h2)) % h
            if (y < 0f) y += h
            val px = cam.position.x + x - box / 2f
            val pz = cam.position.z + z - box / 2f
            val py = cam.position.y + y - h * 0.45f
            fun v(vx: Float, vy: Float, vz: Float) { snowData[o] = vx; snowData[o + 1] = vy; snowData[o + 2] = vz; snowData[o + 3] = 0f; snowData[o + 4] = 0f; snowData[o + 5] = 0f; snowData[o + 6] = bits; o += Geo.STRIDE }
            v(px - rx * sz, py - ry * sz, pz - rz * sz); v(px + rx * sz, py + ry * sz, pz + rz * sz); v(px + ux * sz * 2f, py + uy * sz * 2f, pz + uz * sz * 2f)
            v(px - rx * sz, py - ry * sz, pz - rz * sz); v(px + ux * sz * 2f, py + uy * sz * 2f, pz + uz * sz * 2f); v(px + rx * sz, py + ry * sz, pz + rz * sz)
        }
        snowMesh!!.setVertices(snowData, 0, flakes * 6 * Geo.STRIDE)
        setModel(ident)
        Gdx.gl.glDisable(GL20.GL_CULL_FACE)
        Gdx.gl.glDepthMask(false)
        snowMesh!!.render(shader, GL20.GL_TRIANGLES, 0, flakes * 6)
        Gdx.gl.glDepthMask(true)
        Gdx.gl.glEnable(GL20.GL_CULL_FACE)
    }

    // ---- drawing -----------------------------------------------------------------------------------------
    private fun setModel(mat: Matrix4) { shader.setUniformMatrix("u_model", mat) }

    fun resize(w: Int, h: Int) {
        cam.viewportWidth = w.toFloat(); cam.viewportHeight = h.toFloat()
        skyCam.viewportWidth = w.toFloat(); skyCam.viewportHeight = h.toFloat()
    }

    // ---- frame --------------------------------------------------------------------------------------------
    private fun lin(c: Float) = Math.pow(c.toDouble(), 2.2).toFloat()

    private fun setLighting(world: Boolean, shadowOn: Boolean, camPos: Vector3, fogNear: Float, fogDensity: Float) {
        val sh = shader
        sh.bind()
        sh.setUniformf("u_cam", camPos.x, camPos.y, camPos.z)
        sh.setUniformf("u_sunDir", sun[0], sun[1], sun[2])
        sh.setUniformf("u_sunCol", 2.9f, 2.35f, 1.75f)
        sh.setUniformf("u_ambSky", 0.40f, 0.56f, 1.00f)
        sh.setUniformf("u_ambGnd", 0.30f, 0.36f, 0.48f)
        sh.setUniformf("u_fogColor", lin(0.66f), lin(0.80f), lin(0.95f))
        sh.setUniformf("u_fogSun", lin(0.95f), lin(0.82f), lin(0.64f))
        sh.setUniformf("u_fog", fogNear, fogDensity)
        sh.setUniformf("u_world", if (world) 1f else 0f)
        sh.setUniformf("u_shadowOn", if (shadowOn) 1f else 0f)
        sh.setUniformf("u_shadowTexel", 1f / max(1, shadowMap?.size ?: 1024))
        sh.setUniformf("u_exposure", 0.52f)
        sh.setUniformMatrix("u_lightVP", lightVP)
        texSnow.bind(0); sh.setUniformi("u_snowTex", 0)
        texIce.bind(1); sh.setUniformi("u_iceTex", 1)
        texGlint.bind(2); sh.setUniformi("u_glintTex", 2)
        (shadowMap?.texture ?: texGlint).bind(3); sh.setUniformi("u_shadowTex", 3)
        Gdx.gl.glActiveTexture(GL20.GL_TEXTURE0)
    }

    private fun renderShadows(race: Race) {
        val q = quality
        if (shadowMap?.size != q.shadowSize) { shadowMap?.dispose(); shadowMap = ShadowMap(q.shadowSize) }
        val sm = shadowMap!!
        val R = SHADOW_R
        focus.set(cam.position.x + cam.direction.x * 38f, cam.position.y - 2f, cam.position.z + cam.direction.z * 38f)
        lightCam.viewportWidth = 2f * R; lightCam.viewportHeight = 2f * R
        lightCam.near = 1f; lightCam.far = 520f
        lightCam.up.set(0f, 1f, 0f)
        lightCam.direction.set(-sun[0], -sun[1], -sun[2])
        lightCam.position.set(focus.x + sun[0] * 250f, focus.y + sun[1] * 250f, focus.z + sun[2] * 250f)
        lightCam.update()
        // snap the focus to the texel grid so shadows do not shimmer while moving
        tmpV.set(focus).prj(lightCam.combined)
        val texel = 2f / sm.size
        val sx = Math.round(tmpV.x / texel) * texel - tmpV.x
        val sy = Math.round(tmpV.y / texel) * texel - tmpV.y
        val right = Vector3(lightCam.direction).crs(lightCam.up).nor()
        val upv = Vector3(right).crs(lightCam.direction).nor()
        lightCam.position.mulAdd(right, -sx * R).mulAdd(upv, -sy * R)
        lightCam.update()
        lightVP.set(lightCam.combined)

        sm.fbo.begin()
        Gdx.gl.glClearColor(1f, 1f, 1f, 1f)
        Gdx.gl.glClear(GL20.GL_COLOR_BUFFER_BIT or GL20.GL_DEPTH_BUFFER_BIT)
        Gdx.gl.glEnable(GL20.GL_DEPTH_TEST)
        Gdx.gl.glDepthFunc(GL20.GL_LEQUAL)
        Gdx.gl.glEnable(GL20.GL_CULL_FACE)
        Gdx.gl.glCullFace(GL20.GL_FRONT)
        shDepth.bind()
        shDepth.setUniformMatrix("u_lightVP", lightVP)
        shDepth.setUniformMatrix("u_model", ident)
        world.draw(shDepth, focus.x, focus.z, 0f, 0f, R * 1.5f)
        for (s in race.sleds) {
            val dx = s.x - focus.x; val dz = s.z - focus.z
            if (dx * dx + dz * dz > R * R * 2.2f) continue
            q1.setFromAxisRad(0f, 1f, 0f, -s.heading)
            q2.setFromAxisRad(0f, 0f, 1f, s.pitch); q1.mul(q2)
            q3.setFromAxisRad(1f, 0f, 0f, s.roll); q1.mul(q3)
            m.set(tmpV.set(s.x, s.y + 0.02f, s.z), q1)
            shDepth.setUniformMatrix("u_model", m)
            sledMeshes[s.id]?.render(shDepth, GL20.GL_TRIANGLES)
        }
        Gdx.gl.glCullFace(GL20.GL_BACK)
        sm.fbo.end()
    }

    /** Renders the 3D scene with all post effects to the screen. The chase camera must be positioned first. */
    fun render(race: Race, sw: Int, sh: Int, time: Float) {
        val q = quality
        val pf = post!!
        cam.fieldOfView = chase.fov
        cam.near = 1.2f; cam.far = 420f
        cam.position.set(chase.pos)
        cam.up.set(0f, 1f, 0f)
        cam.lookAt(chase.look)
        val tw = max(64, (sw * q.scale).toInt()); val th = max(64, (sh * q.scale).toInt())
        cam.viewportWidth = tw.toFloat(); cam.viewportHeight = th.toFloat()
        cam.update()
        skyCam.viewportWidth = tw.toFloat(); skyCam.viewportHeight = th.toFloat()
        skyCam.fieldOfView = chase.fov
        skyCam.near = 10f; skyCam.far = 6000f
        skyCam.position.set(0f, 0f, 0f)
        skyCam.direction.set(cam.direction)
        skyCam.up.set(0f, 1f, 0f)
        skyCam.update()

        val useShadow = q.shadowSize > 0
        if (useShadow) renderShadows(race)

        pf.begin(sw, sh, q)
        Gdx.gl.glClearColor(0.66f, 0.80f, 0.95f, 1f)
        Gdx.gl.glClear(GL20.GL_COLOR_BUFFER_BIT or GL20.GL_DEPTH_BUFFER_BIT)

        // ---- sky: procedural gradient, sun and clouds, then distant mountains ----
        Gdx.gl.glDisable(GL20.GL_DEPTH_TEST)
        Gdx.gl.glDisable(GL20.GL_CULL_FACE)
        shSky.bind()
        shSky.setUniformMatrix("u_proj", skyCam.combined)
        shSky.setUniformf("u_sunDir", sun[0], sun[1], sun[2])
        shSky.setUniformf("u_time", time)
        shSky.setUniformf("u_exposure", 0.62f)
        sky?.render(shSky, GL20.GL_TRIANGLES)
        Gdx.gl.glEnable(GL20.GL_CULL_FACE)
        Gdx.gl.glCullFace(GL20.GL_BACK)
        Gdx.gl.glFrontFace(GL20.GL_CCW)
        setLighting(false, false, tmpV.set(0f, 0f, 0f), 300f, 0.00022f)
        shader.setUniformMatrix("u_proj", skyCam.combined)
        setModel(ident)
        mountains?.render(shader, GL20.GL_TRIANGLES)

        // ---- scene ----
        Gdx.gl.glEnable(GL20.GL_DEPTH_TEST)
        Gdx.gl.glDepthFunc(GL20.GL_LEQUAL)
        setLighting(true, useShadow, cam.position, 45f, 0.0072f)
        shader.setUniformMatrix("u_proj", cam.combined)
        setModel(ident)
        val fx = cam.direction.x; val fz = cam.direction.z
        world.draw(shader, cam.position.x, cam.position.z, fx, fz, 285f)

        shader.setUniformf("u_world", 0f)
        Gdx.gl.glEnable(GL20.GL_BLEND)
        Gdx.gl.glBlendFunc(GL20.GL_SRC_ALPHA, GL20.GL_ONE_MINUS_SRC_ALPHA)
        drawTrails()
        if (!useShadow) {
            Gdx.gl.glDepthMask(false)
            for (s in race.sleds) {
                val dx = s.x - cam.position.x; val dz = s.z - cam.position.z
                if (dx * dx + dz * dz > 230f * 230f) continue
                val gy = track.heightAt(s.x, s.z) + 0.12f
                q1.setFromAxisRad(0f, 1f, 0f, -s.heading)
                if (s.onGround) {
                    q2.setFromAxisRad(0f, 0f, 1f, s.pitch); q1.mul(q2)
                    q3.setFromAxisRad(1f, 0f, 0f, s.roll * 0.5f); q1.mul(q3)
                }
                m.set(tmpV.set(s.x, if (s.onGround) s.y + 0.08f else gy, s.z), q1)
                setModel(m)
                shadow?.render(shader, GL20.GL_TRIANGLES)
            }
            Gdx.gl.glDepthMask(true)
        }
        Gdx.gl.glDisable(GL20.GL_BLEND)

        for (s in race.sleds) {
            val dx = s.x - cam.position.x; val dz = s.z - cam.position.z
            if (dx * dx + dz * dz > 230f * 230f) continue
            q1.setFromAxisRad(0f, 1f, 0f, -s.heading)
            q2.setFromAxisRad(0f, 0f, 1f, s.pitch); q1.mul(q2)
            q3.setFromAxisRad(1f, 0f, 0f, s.roll); q1.mul(q3)
            m.set(tmpV.set(s.x, s.y + 0.02f, s.z), q1)
            setModel(m)
            sledMeshes[s.id]?.render(shader, GL20.GL_TRIANGLES)
            if (s.turboActive) {
                m.scale(0.7f + rnd.nextFloat() * 0.7f, 1f, 1f)
                setModel(m)
                Gdx.gl.glDisable(GL20.GL_CULL_FACE)
                flame?.render(shader, GL20.GL_TRIANGLES)
                Gdx.gl.glEnable(GL20.GL_CULL_FACE)
            }
        }

        Gdx.gl.glEnable(GL20.GL_BLEND)
        drawParticles()
        drawSnow(time, q)
        Gdx.gl.glDisable(GL20.GL_BLEND)

        pf.end(sw, sh, q)
        Gdx.gl.glDisable(GL20.GL_DEPTH_TEST)
        Gdx.gl.glDisable(GL20.GL_CULL_FACE)
        Gdx.gl.glEnable(GL20.GL_BLEND)
    }

    override fun dispose() {
        world.dispose()
        shader.dispose()
        for (mm in sledMeshes) mm?.dispose()
        flame?.dispose(); shadow?.dispose(); sky?.dispose(); mountains?.dispose(); pMesh?.dispose()
        snowMesh?.dispose(); trailMesh?.dispose()
        post?.dispose(); shadowMap?.dispose(); shDepth.dispose(); shSky.dispose()
        texSnow.dispose(); texIce.dispose(); texGlint.dispose()
    }
}
