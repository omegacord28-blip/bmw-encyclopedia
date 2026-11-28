package snowrush

import com.badlogic.gdx.Gdx
import com.badlogic.gdx.graphics.Color
import com.badlogic.gdx.graphics.GL20
import com.badlogic.gdx.graphics.Mesh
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

class Renderer(private val track: Track, private val settings: Settings) : Disposable {
    companion object {
        const val FOG_NEAR = 55f
        const val FOG_FAR = 215f
        val FOG = floatArrayOf(0.78f, 0.86f, 0.93f)
        const val PS1_HEIGHT = 240

        private const val VERT = """
attribute vec3 a_position;
attribute vec4 a_color;
uniform mat4 u_proj;
uniform mat4 u_model;
uniform vec2 u_fog;
uniform vec2 u_snap;
varying vec4 v_color;
varying float v_fog;
void main() {
    vec4 p = u_proj * (u_model * vec4(a_position, 1.0));
    if (u_snap.x > 0.0 && p.w > 0.01) {
        vec2 ndc = p.xy / p.w;
        vec2 px = floor((ndc * 0.5 + 0.5) * u_snap + 0.5);
        p.xy = ((px / u_snap) * 2.0 - 1.0) * p.w;
    }
    gl_Position = p;
    v_fog = clamp((p.w - u_fog.x) / (u_fog.y - u_fog.x), 0.0, 1.0);
    v_color = a_color;
}
"""
        private const val FRAG = """
#ifdef GL_ES
precision mediump float;
#endif
uniform vec3 u_fogColor;
varying vec4 v_color;
varying float v_fog;
void main() {
    gl_FragColor = vec4(mix(v_color.rgb, u_fogColor, v_fog), v_color.a);
}
"""
    }

    lateinit var shader: ShaderProgram
    val world = World(track)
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
    private var fbo: FrameBuffer? = null
    private var fboW = 0; private var fboH = 0
    private var blit: SpriteBatch? = null
    private var lastPixel = true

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
        shader = ShaderProgram(VERT, FRAG)
        check(shader.isCompiled) { "shader: " + shader.log }
        sledMeshes = Array(Race.NAMES.size) { buildSled(Race.BODY[it], Race.SUIT[it]) }
        flame = buildFlame()
        shadow = buildShadow()
        sky = buildSky()
        mountains = buildMountains()
        pMesh = Mesh(false, particles.size * 6, 0, Geo.ATTRS)
        blit = SpriteBatch()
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
    private fun buildSled(body: Int, suit: Int): Mesh? {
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
        val n = 10
        for (i in 0 until n) {
            val a0 = i * 2f * PI.toFloat() / n; val a1 = (i + 1) * 2f * PI.toFloat() / n
            g.tri2(0f, 0f, 0f, cos(a0) * 1.9f, 0f, sin(a0) * 0.95f, cos(a1) * 1.9f, 0f, sin(a1) * 0.95f, 0.05f, 0.08f, 0.2f, 0.38f)
        }
        return g.toMesh()
    }

    private fun buildSky(): Mesh? {
        val g = Geo(); g.lit = false
        // rings: elevation (rad), colour
        val ring = arrayOf(
            floatArrayOf(-0.5f, 0.78f, 0.86f, 0.93f),
            floatArrayOf(0.0f, 0.78f, 0.86f, 0.93f),
            floatArrayOf(0.18f, 0.70f, 0.82f, 0.93f),
            floatArrayOf(0.45f, 0.56f, 0.72f, 0.90f),
            floatArrayOf(0.85f, 0.42f, 0.60f, 0.86f),
            floatArrayOf(1.55f, 0.32f, 0.50f, 0.80f),
        )
        val seg = 20; val rad = 3000f
        for (k in 0 until ring.size - 1) for (i in 0 until seg) {
            val a0 = i * 2f * PI.toFloat() / seg; val a1 = (i + 1) * 2f * PI.toFloat() / seg
            val e0 = ring[k][0]; val e1 = ring[k + 1][0]
            fun p(a: Float, e: Float) = floatArrayOf(cos(a) * cos(e) * rad, sin(e) * rad, sin(a) * cos(e) * rad)
            val p00 = p(a0, e0); val p10 = p(a1, e0); val p01 = p(a0, e1); val p11 = p(a1, e1)
            val c0 = ring[k]; val c1 = ring[k + 1]
            // vertices need individual colours: emit through two tris with averaged colours (banded, PS1-like)
            val cr = (c0[1] + c1[1]) / 2f; val cg = (c0[2] + c1[2]) / 2f; val cb = (c0[3] + c1[3]) / 2f
            g.tri2(p00[0], p00[1], p00[2], p10[0], p10[1], p10[2], p11[0], p11[1], p11[2], cr, cg, cb)
            g.tri2(p00[0], p00[1], p00[2], p11[0], p11[1], p11[2], p01[0], p01[1], p01[2], cr, cg, cb)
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
            fun v(x: Float, y: Float, z: Float) { pData[o] = x; pData[o + 1] = y; pData[o + 2] = z; pData[o + 3] = bits; o += Geo.STRIDE }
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

    // ---- drawing -----------------------------------------------------------------------------------------
    private fun setModel(mat: Matrix4) { shader.setUniformMatrix("u_model", mat) }

    fun resize(w: Int, h: Int) {
        cam.viewportWidth = w.toFloat(); cam.viewportHeight = h.toFloat()
        skyCam.viewportWidth = w.toFloat(); skyCam.viewportHeight = h.toFloat()
    }

    private fun ensureTarget(sw: Int, sh: Int) {
        val pixel = settings.pixelated
        if (!pixel) {
            fbo?.dispose(); fbo = null
            fboW = sw; fboH = sh
            return
        }
        val th = PS1_HEIGHT
        val tw = max(64, Math.round(th * sw / sh.toFloat()))
        if (fbo == null || fboW != tw || fboH != th) {
            fbo?.dispose()
            fbo = FrameBuffer(Pixmap.Format.RGBA8888, tw, th, true)
            fbo!!.colorBufferTexture.setFilter(Texture.TextureFilter.Nearest, Texture.TextureFilter.Nearest)
            fboW = tw; fboH = th
        }
        lastPixel = true
    }

    /** Renders the 3D scene (and blits it to the screen). Camera must have been positioned before. */
    fun render(race: Race, sw: Int, sh: Int, time: Float) {
        ensureTarget(sw, sh)
        val f = fbo
        if (f != null) { f.begin() } else Gdx.gl.glViewport(0, 0, sw, sh)
        val vw = if (f != null) fboW else sw; val vh = if (f != null) fboH else sh

        cam.viewportWidth = vw.toFloat(); cam.viewportHeight = vh.toFloat()
        cam.fieldOfView = chase.fov
        cam.near = 1.2f; cam.far = 330f
        cam.position.set(chase.pos)
        cam.up.set(0f, 1f, 0f)
        cam.lookAt(chase.look)
        cam.update()

        skyCam.viewportWidth = vw.toFloat(); skyCam.viewportHeight = vh.toFloat()
        skyCam.fieldOfView = chase.fov
        skyCam.near = 10f; skyCam.far = 6000f
        skyCam.position.set(0f, 0f, 0f)
        skyCam.direction.set(cam.direction)
        skyCam.up.set(0f, 1f, 0f)
        skyCam.update()

        Gdx.gl.glClearColor(FOG[0], FOG[1], FOG[2], 1f)
        Gdx.gl.glClear(GL20.GL_COLOR_BUFFER_BIT or GL20.GL_DEPTH_BUFFER_BIT)
        Gdx.gl.glEnable(GL20.GL_CULL_FACE)
        Gdx.gl.glCullFace(GL20.GL_BACK)
        Gdx.gl.glFrontFace(GL20.GL_CCW)

        shader.bind()
        shader.setUniformf("u_fogColor", FOG[0], FOG[1], FOG[2])
        if (settings.pixelated) shader.setUniformf("u_snap", vw.toFloat(), vh.toFloat()) else shader.setUniformf("u_snap", 0f, 0f)

        // sky (no depth, no fog)
        Gdx.gl.glDisable(GL20.GL_DEPTH_TEST)
        shader.setUniformMatrix("u_proj", skyCam.combined)
        shader.setUniformf("u_fog", 1e7f, 2e7f)
        setModel(ident)
        Gdx.gl.glDisable(GL20.GL_CULL_FACE)
        sky?.render(shader, GL20.GL_TRIANGLES)
        Gdx.gl.glEnable(GL20.GL_CULL_FACE)
        mountains?.render(shader, GL20.GL_TRIANGLES)

        // scene
        Gdx.gl.glEnable(GL20.GL_DEPTH_TEST)
        Gdx.gl.glDepthFunc(GL20.GL_LEQUAL)
        shader.setUniformMatrix("u_proj", cam.combined)
        shader.setUniformf("u_fog", FOG_NEAR, FOG_FAR)
        setModel(ident)
        val fx = cam.direction.x; val fz = cam.direction.z
        world.draw(shader, cam.position.x, cam.position.z, fx, fz, FOG_FAR + 15f)

        Gdx.gl.glEnable(GL20.GL_BLEND)
        Gdx.gl.glBlendFunc(GL20.GL_SRC_ALPHA, GL20.GL_ONE_MINUS_SRC_ALPHA)
        // shadows (blended, no depth write)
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
        Gdx.gl.glDisable(GL20.GL_BLEND)

        // sleds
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

        // snow spray
        Gdx.gl.glEnable(GL20.GL_BLEND)
        drawParticles()
        Gdx.gl.glDisable(GL20.GL_BLEND)

        // SpriteBatch quads are clockwise: culling must be off for everything 2D that follows
        Gdx.gl.glDisable(GL20.GL_CULL_FACE)
        if (f != null) {
            f.end()
            Gdx.gl.glViewport(0, 0, sw, sh)
            Gdx.gl.glDisable(GL20.GL_DEPTH_TEST)
            val b = blit!!
            b.projectionMatrix.setToOrtho2D(0f, 0f, sw.toFloat(), sh.toFloat())
            b.begin()
            b.setColor(Color.WHITE)
            b.disableBlending()
            b.draw(f.colorBufferTexture, 0f, 0f, sw.toFloat(), sh.toFloat(), 0, 0, fboW, fboH, false, true)
            b.end()
        }
        Gdx.gl.glDisable(GL20.GL_DEPTH_TEST)
        Gdx.gl.glEnable(GL20.GL_BLEND)
    }

    override fun dispose() {
        world.dispose()
        shader.dispose()
        for (mm in sledMeshes) mm?.dispose()
        flame?.dispose(); shadow?.dispose(); sky?.dispose(); mountains?.dispose(); pMesh?.dispose()
        fbo?.dispose(); blit?.dispose()
    }
}
