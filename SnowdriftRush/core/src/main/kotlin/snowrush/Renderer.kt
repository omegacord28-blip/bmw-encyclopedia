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
    /** 0 behind, 1 close behind, 2 first person (rider's eyes). */
    var mode = 0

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
        if (mode == 2 && !crashView) {
            // helmet camera: rides with the machine, looks along the heading and the slope
            val c = cos(s.heading); val sn = sin(s.heading)
            val headH = if (s.type == Vehicle.BIKE) 1.95f else 1.78f
            val back = if (s.type == Vehicle.BIKE) -0.2f else -0.4f
            pos.set(s.x + c * back, s.y + headH + s.standVis * 0.15f - s.compress * 0.3f, s.z + sn * back)
            val pitchLook = s.pitch.coerceIn(-0.6f, 0.6f)
            look.set(pos.x + c * 10f, pos.y - 1.2f + kotlin.math.tan(pitchLook) * 10f, pos.z + sn * 10f)
            yaw = s.heading; init = true; lookY = s.y + 1.3f
            val wantFov = 74f + 12f * sf + (if (s.turboActive) 6f else 0f)
            fov += (wantFov - fov) * (1f - exp(-3f * dt))
            shake = max(0f, shake - dt * 2.5f)
            if (shake > 0f) { pos.x += (rnd.nextFloat() - 0.5f) * shake * 0.3f; pos.y += (rnd.nextFloat() - 0.5f) * shake * 0.3f }
            return
        }
        val dist = (if (mode == 1) 4.9f else 7.4f) + sf * 1.6f + (if (s.turboActive) 1.0f else 0f)
        val height = (if (mode == 1) 2.1f else 3.0f) + sf * 0.6f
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
        const val SNOW_COUNT = 1000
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
    var tod = TimeOfDay.DAY
    var weather = Weather.SNOW
    /** Northern lights strength (0 = off); shown at night. */
    var aurora = 0f
    private var playerBody = Race.BODY[0]
    private var playerSuit = Race.SUIT[0]
    /** id of the sled whose rider is hidden (first-person camera), or -1. */
    var hideRiderOf = -1
    private val sun = FloatArray(3)
    private var lampSled: Sled? = null
    private var lampMesh: Mesh? = null
    private val lampData = FloatArray(12 * 6 * Geo.STRIDE)
    private val SHADOW_R = 95f
    private var stage = 0
    var ready = false
    val cam = PerspectiveCamera(62f, 16f, 9f)
    private val skyCam = PerspectiveCamera(62f, 16f, 9f)
    val chase = ChaseCam()

    private lateinit var sledParts: Array<VehicleParts>
    private lateinit var bikeParts: Array<VehicleParts>
    private fun partsOf(type: Vehicle, id: Int): VehicleParts = if (type == Vehicle.BIKE) bikeParts[id] else sledParts[id]
    private val m3 = Matrix4()
    private var flame: Mesh? = null
    private var coinMesh: Mesh? = null
    private var canMesh: Mesh? = null
    private class AnimalModel(val body: Mesh?, val leg: Mesh?, val legs: Array<FloatArray>, val hipH: Float)
    private var animalModels: Map<Species, AnimalModel> = emptyMap()
    private val m2 = Matrix4()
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
    private class Particle { var x = 0f; var y = 0f; var z = 0f; var vx = 0f; var vy = 0f; var vz = 0f; var life = 0f; var max = 1f; var size = 1f; var alive = false; var smoke = false }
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
        sledParts = Array(Race.NAMES.size) { Models.snowmobile(Race.BODY[it], Race.SUIT[it]) }
        bikeParts = Array(Race.NAMES.size) { Models.snowbike(Race.BODY[it], Race.SUIT[it]) }
        flame = buildFlame()
        coinMesh = buildCoin(); canMesh = buildCan()
        animalModels = Species.values().associateWith { buildAnimal(it) }
        shadow = buildShadow()
        sky = buildSky()
        mountains = buildMountains()
        pMesh = Mesh(false, particles.size * 6, 0, Geo.ATTRS)
        snowMesh = Mesh(false, SNOW_COUNT * 6, 0, Geo.ATTRS)
        trailMesh = Mesh(false, 1400 * 6, 0, Geo.ATTRS)
        lampMesh = Mesh(false, 12 * 6, 0, Geo.ATTRS)
    }

    /** Recolours the player's machines (sled and bike). */
    fun setPlayerColor(body: Int, suit: Int = playerSuit) {
        if (body == playerBody && suit == playerSuit) return
        playerBody = body; playerSuit = suit
        sledParts[0].dispose(); bikeParts[0].dispose()
        sledParts[0] = Models.snowmobile(body, suit); bikeParts[0] = Models.snowbike(body, suit)
    }

    fun setTrack(t: Track) { track = t; cabinY = null; rebuildWorld() }

    /** Rebuilds the scenery after the graphics mode changed (PS1 flat <-> modern smooth). */
    fun rebuildWorld() {
        world.dispose()
        world = World(track, true)
        stage = 0
        ready = false
        sky?.dispose(); sky = buildSky()
        for (am in animalModels.values) { am.body?.dispose(); am.leg?.dispose() }
        animalModels = Species.values().associateWith { buildAnimal(it) }
        for (vp in sledParts) vp.dispose()
        for (vp in bikeParts) vp.dispose()
        sledParts = Array(Race.NAMES.size) { Models.snowmobile(if (it == 0) playerBody else Race.BODY[it], if (it == 0) playerSuit else Race.SUIT[it]) }
        bikeParts = Array(Race.NAMES.size) { Models.snowbike(if (it == 0) playerBody else Race.BODY[it], if (it == 0) playerSuit else Race.SUIT[it]) }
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
    /** A recognisable modern snowmobile: hood, screen, headlight, bars, sprung skis, lugged track, rider in gear. */
    private fun buildSledRound(body: Int, suit: Int): Mesh? {
        val g = Geo()
        val b = Geo.rgb(body)
        val bTop = floatArrayOf(min(1f, b[0] * 1.12f + 0.06f), min(1f, b[1] * 1.12f + 0.06f), min(1f, b[2] * 1.12f + 0.06f))
        val bDark = floatArrayOf(b[0] * 0.55f, b[1] * 0.55f, b[2] * 0.55f)
        val black = Geo.rgb(0x15181D); val rubber = Geo.rgb(0x23262B); val seat = Geo.rgb(0x1C1D22)
        val glass = Geo.rgb(0x8FC4EE); val metal = Geo.rgb(0xB9C2CD); val steel = Geo.rgb(0x6D7682)
        val lamp = Geo.rgb(0xFFF4C8)
        val su = Geo.rgb(suit)
        val suD = floatArrayOf(su[0] * 0.7f, su[1] * 0.7f, su[2] * 0.7f)
        val suT = floatArrayOf(min(1f, su[0] * 1.12f + 0.05f), min(1f, su[1] * 1.12f + 0.05f), min(1f, su[2] * 1.12f + 0.05f))
        val helm = floatArrayOf(min(1f, su[0] * 0.4f + 0.6f), min(1f, su[1] * 0.4f + 0.6f), min(1f, su[2] * 0.4f + 0.6f))
        val goggle = Geo.rgb(0x3D5E85); val skin = Geo.rgb(0x1B1B1F)

        // ---- track: belt with rollers and lugs ----
        g.box(-1.5f, 0.05f, -0.24f, 0.05f, 0.40f, 0.24f, rubber)
        g.ellipsoid(-1.5f, 0.225f, 0f, 0.18f, 0.18f, 0.24f, 10, 5, rubber)
        g.ellipsoid(0.05f, 0.225f, 0f, 0.18f, 0.18f, 0.24f, 10, 5, rubber)
        var lx = -1.6f
        while (lx < 0.2f) { g.box(lx, 0.0f, -0.25f, lx + 0.07f, 0.09f, 0.25f, black); lx += 0.22f }
        // ---- tunnel + rear bumper ----
        g.frustum(-1.62f, 0.15f, -0.42f, 0.42f, 0.38f, -1.55f, 0.0f, -0.3f, 0.3f, 0.66f, bDark, black)
        g.box(-1.75f, 0.4f, -0.32f, -1.6f, 0.52f, 0.32f, steel)
        // ---- seat ----
        g.frustum(-1.5f, -0.3f, -0.26f, 0.26f, 0.64f, -1.45f, -0.4f, -0.2f, 0.2f, 0.86f, seat, Geo.rgb(0x2A2C33))
        g.frustum(-1.55f, -1.3f, -0.22f, 0.22f, 0.7f, -1.52f, -1.38f, -0.17f, 0.17f, 0.97f, seat)   // passenger lip
        // ---- footboards ----
        for (side in intArrayOf(-1, 1)) g.box(-0.85f, 0.4f, if (side < 0) -0.66f else 0.4f, 0.12f, 0.47f, if (side < 0) -0.4f else 0.66f, steel)
        // ---- body: lower tub, hood, nose ----
        g.frustum(-0.5f, 1.0f, -0.46f, 0.46f, 0.42f, -0.32f, 0.78f, -0.38f, 0.38f, 0.82f, b, bTop)
        g.frustum(0.0f, 1.0f, -0.4f, 0.4f, 0.7f, 0.1f, 0.74f, -0.28f, 0.28f, 1.0f, b, bTop)         // hood
        g.frustum(0.8f, 1.42f, -0.38f, 0.38f, 0.44f, 0.9f, 1.3f, -0.3f, 0.3f, 0.7f, b, bTop)         // nose cone
        for (side in intArrayOf(-1, 1)) {                                                          // side stripe + air vents
            g.box(-0.1f, 0.62f, side * 0.455f - 0.012f, 1.15f, 0.7f, side * 0.455f + 0.012f, suT)
            g.box(0.35f, 0.82f, side * 0.34f - 0.01f, 0.65f, 0.9f, side * 0.34f + 0.01f, black)
        }
        // ---- windshield (tinted, raked) ----
        g.frustum(0.12f, 0.52f, -0.34f, 0.34f, 0.99f, 0.0f, 0.1f, -0.29f, 0.29f, 1.5f, glass)
        // ---- headlight and bumper ----
        g.ellipsoid(1.3f, 0.62f, -0.2f, 0.1f, 0.07f, 0.1f, 8, 5, lamp)
        g.ellipsoid(1.3f, 0.62f, 0.2f, 0.1f, 0.07f, 0.1f, 8, 5, lamp)
        g.box(1.36f, 0.46f, -0.3f, 1.44f, 0.52f, 0.3f, steel)
        // ---- steering: column, bar, grips ----
        g.box(0.22f, 0.98f, -0.025f, 0.28f, 1.2f, 0.025f, black)
        g.box(0.08f, 1.19f, -0.5f, 0.16f, 1.24f, 0.5f, black)
        // ---- skis on struts with a visible spring ----
        for (side in intArrayOf(-1, 1)) {
            val zc = side * 0.5f
            g.ellipsoid(0.95f, 0.06f, zc, 0.95f, 0.045f, 0.1f, 12, 4, metal)                 // ski body
            g.ellipsoid(1.8f, 0.17f, zc, 0.24f, 0.13f, 0.1f, 8, 4, metal, rotZ = 0.7f)        // curled tip
            g.box(0.9f, 0.0f, zc - 0.012f, 1.5f, 0.035f, zc + 0.012f, steel)                // keel
            g.box(0.62f, 0.08f, zc - 0.03f, 0.7f, 0.5f, zc + 0.03f, steel)                   // strut
            g.ellipsoid(0.66f, 0.3f, zc, 0.05f, 0.12f, 0.05f, 6, 4, b)                       // spring
            g.box(0.45f, 0.45f, side * 0.38f - 0.015f, 0.72f, 0.5f, side * 0.5f + 0.015f, steel) // control arm
        }
        // ---- rider ----
        g.ellipsoid(-0.72f, 1.0f, 0f, 0.26f, 0.15f, 0.26f, 10, 5, suD)                         // hips
        g.ellipsoid(-0.64f, 1.46f, 0f, 0.27f, 0.4f, 0.27f, 12, 7, su, suT, rotZ = -0.18f)     // torso leaning in
        g.box(-0.64f, 1.2f, -0.255f, -0.58f, 1.62f, -0.24f, suD)                              // jacket seam
        for (side in intArrayOf(-1, 1)) {
            g.ellipsoid(-0.28f, 0.98f, side * 0.2f, 0.4f, 0.12f, 0.12f, 8, 5, suD, rotZ = 0.12f)   // thigh
            g.ellipsoid(0.02f, 0.72f, side * 0.22f, 0.11f, 0.3f, 0.1f, 8, 5, suD, rotZ = 0.35f)    // shin
            g.ellipsoid(0.16f, 0.46f, side * 0.22f, 0.22f, 0.08f, 0.1f, 8, 5, black)                // boot
            g.ellipsoid(-0.36f, 1.42f, side * 0.36f, 0.3f, 0.1f, 0.1f, 8, 5, su, rotZ = -0.55f)    // upper arm
            g.ellipsoid(-0.05f, 1.28f, side * 0.45f, 0.26f, 0.085f, 0.085f, 8, 5, su, rotZ = -0.2f) // forearm
            g.ellipsoid(0.12f, 1.22f, side * 0.5f, 0.09f, 0.075f, 0.08f, 6, 4, skin)                // glove
        }
        g.ellipsoid(-0.5f, 1.82f, 0f, 0.1f, 0.1f, 0.1f, 8, 4, suD)                              // neck
        g.ellipsoid(-0.5f, 2.0f, 0f, 0.25f, 0.26f, 0.23f, 12, 7, helm)                          // helmet
        g.ellipsoid(-0.3f, 1.98f, 0f, 0.11f, 0.095f, 0.2f, 8, 5, goggle)                         // visor / goggles
        g.ellipsoid(-0.5f, 2.22f, 0f, 0.1f, 0.05f, 0.09f, 6, 4, su)                              // helmet stripe
        return g.toMesh()
    }

    /** Snow bike: motorcycle frame with a single steering ski in front and a lugged track at the back. */
    private fun buildBike(body: Int, suit: Int): Mesh? {
        val g = Geo()
        val b = Geo.rgb(body)
        val bTop = floatArrayOf(min(1f, b[0] * 1.12f + 0.06f), min(1f, b[1] * 1.12f + 0.06f), min(1f, b[2] * 1.12f + 0.06f))
        val black = Geo.rgb(0x15181D); val rubber = Geo.rgb(0x23262B); val seat = Geo.rgb(0x1C1D22)
        val metal = Geo.rgb(0xB9C2CD); val steel = Geo.rgb(0x6D7682); val lamp = Geo.rgb(0xFFF4C8)
        val su = Geo.rgb(suit)
        val suD = floatArrayOf(su[0] * 0.7f, su[1] * 0.7f, su[2] * 0.7f)
        val suT = floatArrayOf(min(1f, su[0] * 1.12f + 0.05f), min(1f, su[1] * 1.12f + 0.05f), min(1f, su[2] * 1.12f + 0.05f))
        val helm = floatArrayOf(min(1f, su[0] * 0.4f + 0.6f), min(1f, su[1] * 0.4f + 0.6f), min(1f, su[2] * 0.4f + 0.6f))
        val goggle = Geo.rgb(0x3D5E85); val skin = Geo.rgb(0x1B1B1F)
        // rear track: narrow belt with lugs, cover and mud flap
        g.box(-1.35f, 0.05f, -0.12f, -0.05f, 0.36f, 0.12f, rubber)
        g.ellipsoid(-1.35f, 0.21f, 0f, 0.16f, 0.16f, 0.12f, 10, 5, rubber)
        g.ellipsoid(-0.05f, 0.21f, 0f, 0.16f, 0.16f, 0.12f, 10, 5, rubber)
        var lx = -1.5f
        while (lx < 0.1f) { g.box(lx, 0.0f, -0.13f, lx + 0.06f, 0.08f, 0.13f, black); lx += 0.2f }
        g.frustum(-1.45f, 0.0f, -0.2f, 0.2f, 0.36f, -1.3f, -0.1f, -0.15f, 0.15f, 0.56f, b, bTop)
        g.box(-1.62f, 0.3f, -0.1f, -1.45f, 0.5f, 0.1f, black)
        // engine, frame and exhaust
        g.ellipsoid(0.15f, 0.5f, 0f, 0.32f, 0.24f, 0.22f, 10, 6, steel)
        g.ellipsoid(0.15f, 0.62f, 0f, 0.2f, 0.12f, 0.24f, 8, 5, black)
        g.ellipsoid(-0.2f, 0.52f, 0.25f, 0.42f, 0.055f, 0.055f, 8, 4, metal)
        // tank, seat, rear fender
        g.ellipsoid(0.18f, 0.9f, 0f, 0.42f, 0.2f, 0.22f, 12, 6, b, bTop)
        g.ellipsoid(-0.5f, 0.9f, 0f, 0.55f, 0.09f, 0.19f, 10, 5, seat)
        g.ellipsoid(-0.95f, 0.78f, 0f, 0.4f, 0.1f, 0.2f, 8, 5, b)
        g.box(0.2f, 0.84f, -0.235f, 0.6f, 0.92f, -0.225f, suT); g.box(0.2f, 0.84f, 0.225f, 0.6f, 0.92f, 0.235f, suT)
        // front fork, ski and fender
        for (side in intArrayOf(-1, 1)) {
            g.ellipsoid(0.95f, 0.62f, side * 0.1f, 0.035f, 0.5f, 0.035f, 6, 4, metal, rotZ = 0.33f)
            g.ellipsoid(0.15f, 0.2f, side * 0.18f, 0.05f, 0.05f, 0.05f, 6, 4, steel)
        }
        g.ellipsoid(1.08f, 0.1f, 0f, 0.9f, 0.05f, 0.13f, 12, 4, metal)
        g.ellipsoid(2.0f, 0.22f, 0f, 0.26f, 0.15f, 0.12f, 8, 4, metal, rotZ = 0.75f)
        g.box(0.95f, 0.0f, -0.012f, 1.6f, 0.04f, 0.012f, steel)
        g.ellipsoid(0.98f, 0.98f, 0f, 0.22f, 0.07f, 0.17f, 8, 5, b, bTop)
        g.ellipsoid(1.1f, 0.9f, 0f, 0.1f, 0.09f, 0.11f, 8, 5, lamp)
        // handlebar
        g.box(0.64f, 1.1f, -0.4f, 0.7f, 1.15f, 0.4f, black)
        for (side in intArrayOf(-1, 1)) g.ellipsoid(0.67f, 1.13f, side * 0.4f, 0.04f, 0.04f, 0.07f, 6, 4, black)
        // footpegs
        for (side in intArrayOf(-1, 1)) g.box(-0.05f, 0.38f, side * 0.24f - 0.02f, 0.2f, 0.42f, side * 0.36f + 0.02f, steel)
        // rider in a motocross stance
        g.ellipsoid(-0.58f, 0.99f, 0f, 0.24f, 0.14f, 0.24f, 10, 5, suD)
        g.ellipsoid(-0.4f, 1.46f, 0f, 0.25f, 0.4f, 0.26f, 12, 7, su, suT, rotZ = -0.38f)
        for (side in intArrayOf(-1, 1)) {
            g.ellipsoid(-0.28f, 0.96f, side * 0.19f, 0.38f, 0.1f, 0.1f, 8, 5, suD, rotZ = 0.25f)
            g.ellipsoid(0.04f, 0.65f, side * 0.21f, 0.1f, 0.3f, 0.09f, 8, 5, suD, rotZ = 0.35f)
            g.ellipsoid(0.12f, 0.42f, side * 0.21f, 0.2f, 0.075f, 0.09f, 8, 5, black)
            g.ellipsoid(-0.12f, 1.44f, side * 0.3f, 0.3f, 0.09f, 0.09f, 8, 5, su, rotZ = -0.5f)
            g.ellipsoid(0.32f, 1.27f, side * 0.35f, 0.24f, 0.08f, 0.08f, 8, 5, su, rotZ = -0.25f)
            g.ellipsoid(0.66f, 1.15f, side * 0.38f, 0.08f, 0.07f, 0.08f, 6, 4, skin)
        }
        g.ellipsoid(-0.18f, 1.84f, 0f, 0.1f, 0.1f, 0.1f, 8, 4, suD)
        g.ellipsoid(-0.12f, 2.0f, 0f, 0.25f, 0.26f, 0.23f, 12, 7, helm)
        g.ellipsoid(0.08f, 1.98f, 0f, 0.11f, 0.095f, 0.2f, 8, 5, goggle)
        g.ellipsoid(-0.12f, 2.22f, 0f, 0.1f, 0.05f, 0.09f, 6, 4, su)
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

    private fun buildAnimal(sp: Species): AnimalModel {
        val g = Geo(); val lg = Geo()
        fun c(r: Int, gr: Int, b: Int) = floatArrayOf(r / 255f, gr / 255f, b / 255f)
        // body length, height, width, hip height, leg length, leg radius, head l/h/w, ear height, tail radius/length
        val bl: Float; val bh: Float; val bw: Float; val hip: Float; val legL: Float; val legR: Float
        val hl: Float; val hh: Float; val hw: Float; val ear: Float; val earW: Float; val tailR: Float; val tailL: Float
        val body: FloatArray; val top: FloatArray; val belly: FloatArray; val dark: FloatArray; val tail: FloatArray; val tip: FloatArray?
        when (sp) {
            Species.WOLF -> { bl = 1.25f; bh = 0.46f; bw = 0.32f; hip = 0.62f; legL = 0.64f; legR = 0.065f; hl = 0.3f; hh = 0.2f; hw = 0.18f; ear = 0.13f; earW = 0.05f; tailR = 0.09f; tailL = 0.5f
                body = c(112, 112, 120); top = c(78, 78, 88); belly = c(190, 190, 196); dark = c(40, 40, 46); tail = c(92, 92, 100); tip = c(30, 30, 36) }
            Species.FOX -> { bl = 0.66f; bh = 0.24f; bw = 0.18f; hip = 0.3f; legL = 0.32f; legR = 0.036f; hl = 0.19f; hh = 0.12f; hw = 0.11f; ear = 0.11f; earW = 0.04f; tailR = 0.11f; tailL = 0.5f
                body = c(214, 96, 28); top = c(190, 78, 20); belly = c(245, 238, 228); dark = c(30, 24, 22); tail = c(220, 100, 30); tip = c(250, 250, 250) }
            Species.BEAR -> { bl = 1.7f; bh = 0.78f; bw = 0.62f; hip = 0.64f; legL = 0.62f; legR = 0.15f; hl = 0.42f; hh = 0.3f; hw = 0.3f; ear = 0.08f; earW = 0.07f; tailR = 0.07f; tailL = 0.12f
                body = c(86, 56, 36); top = c(64, 40, 26); belly = c(96, 64, 42); dark = c(24, 18, 14); tail = c(70, 46, 30); tip = null }
            Species.DEER -> { bl = 1.35f; bh = 0.5f; bw = 0.32f; hip = 0.95f; legL = 0.95f; legR = 0.055f; hl = 0.32f; hh = 0.18f; hw = 0.16f; ear = 0.14f; earW = 0.05f; tailR = 0.07f; tailL = 0.12f
                body = c(150, 108, 70); top = c(126, 88, 56); belly = c(226, 212, 192); dark = c(40, 30, 24); tail = c(240, 235, 228); tip = null }
            Species.HARE -> { bl = 0.46f; bh = 0.24f; bw = 0.17f; hip = 0.2f; legL = 0.2f; legR = 0.04f; hl = 0.12f; hh = 0.1f; hw = 0.09f; ear = 0.2f; earW = 0.035f; tailR = 0.05f; tailL = 0.08f
                body = c(232, 234, 240); top = c(212, 214, 222); belly = c(248, 248, 252); dark = c(40, 38, 40); tail = c(255, 255, 255); tip = null }
        }
        val sd = 10; val rg = 6
        g.ellipsoid(0f, hip, 0f, bl / 2f, bh / 2f, bw / 2f, sd, rg, body, top)
        g.ellipsoid(bl * 0.2f, hip - bh * 0.04f, 0f, bl * 0.3f, bh * 0.56f, bw * 0.53f, sd, rg, body, top)
        g.ellipsoid(bl * 0.42f, hip + bh * 0.3f, 0f, bl * 0.2f, bh * 0.3f, bw * 0.3f, sd, rg, body, top)
        g.ellipsoid(bl * 0.55f, hip + bh * 0.42f, 0f, hl / 2f, hh / 2f, hw / 2f, sd, rg, body, top)
        g.ellipsoid(bl * 0.55f + hl * 0.5f, hip + bh * 0.34f, 0f, hl * 0.38f, hh * 0.3f, hw * 0.32f, 8, 5, belly)
        g.ellipsoid(bl * 0.55f + hl * 0.86f, hip + bh * 0.36f, 0f, hl * 0.08f, hh * 0.1f, hw * 0.12f, 6, 4, dark)
        for (side in intArrayOf(-1, 1)) {
            val tilt = if (sp == Species.HARE) 0.35f else 0f
            g.ellipsoid(bl * 0.5f - tilt * ear * 0.4f, hip + bh * 0.42f + hh * 0.5f + ear * 0.45f, side * hw * 0.34f, earW, ear * 0.55f, 0.018f, 6, 4, if (sp == Species.HARE) top else body)
        }
        g.ellipsoid(-bl * 0.55f - tailL * 0.35f, hip + bh * 0.05f, 0f, tailL * 0.5f, tailR, tailR, 8, 5, tail)
        if (tip != null) g.ellipsoid(-bl * 0.55f - tailL * 0.8f, hip + bh * 0.02f, 0f, tailL * 0.22f, tailR * 0.95f, tailR * 0.95f, 8, 5, tip)
        if (sp == Species.DEER) {
            // long neck lifting a second, higher head, plus branching antlers
            g.ellipsoid(bl * 0.5f, hip + bh * 0.55f, 0f, 0.12f, 0.34f, 0.1f, 8, 5, body, top, rotZ = -0.45f)
            g.ellipsoid(bl * 0.62f, hip + bh * 0.95f, 0f, hl * 0.55f, hh * 0.55f, hw * 0.5f, 10, 6, body, top)
            g.ellipsoid(bl * 0.62f + hl * 0.45f, hip + bh * 0.9f, 0f, hl * 0.32f, hh * 0.3f, hw * 0.3f, 8, 5, belly)
            val ant = c(214, 196, 160)
            for (side in intArrayOf(-1, 1)) {
                g.ellipsoid(bl * 0.6f, hip + bh * 1.35f, side * 0.12f, 0.025f, 0.22f, 0.025f, 5, 3, ant, rotZ = 0.35f)
                g.ellipsoid(bl * 0.55f, hip + bh * 1.6f, side * 0.2f, 0.02f, 0.16f, 0.02f, 5, 3, ant, rotZ = 0.9f)
                g.ellipsoid(bl * 0.66f, hip + bh * 1.6f, side * 0.15f, 0.02f, 0.12f, 0.02f, 5, 3, ant, rotZ = -0.3f)
                g.ellipsoid(bl * 0.6f, hip + bh * 1.05f, side * 0.1f, earW, ear * 0.5f, 0.018f, 6, 4, body, rotZ = 0.8f * side)
            }
        }
        // leg: pivot at the hip joint, hangs down
        lg.ellipsoid(0f, -legL / 2f, 0f, legR, legL / 2f, legR, 7, 4, top)
        lg.ellipsoid(legR * 0.6f, -legL + legR * 0.5f, 0f, legR * 1.5f, legR * 0.7f, legR * 1.1f, 7, 4, if (sp == Species.FOX || sp == Species.WOLF) dark else belly)
        val lz = bw * 0.36f
        val legs = arrayOf(
            floatArrayOf(bl * 0.33f, hip - bh * 0.1f, -lz), floatArrayOf(bl * 0.33f, hip - bh * 0.1f, lz),
            floatArrayOf(-bl * 0.33f, hip - bh * 0.05f, -lz), floatArrayOf(-bl * 0.33f, hip - bh * 0.05f, lz),
        )
        return AnimalModel(g.toMesh(), lg.toMesh(), legs, hip)
    }

    private fun drawAnimals(sh: ShaderProgram, fauna: Fauna, cx: Float, cz: Float, maxDist: Float) {
        for (a in fauna.animals) {
            val dx = a.x - cx; val dz = a.z - cz
            if (dx * dx + dz * dz > maxDist * maxDist) continue
            val md = animalModels[a.species] ?: continue
            q1.setFromAxisRad(0f, 1f, 0f, -a.heading)
            q2.setFromAxisRad(0f, 0f, 1f, a.pitch); q1.mul(q2)
            m.set(tmpV.set(a.x, a.y + a.bob - 0.1f * (if (a.species == Species.BEAR) 0f else 0f), a.z), q1)
            sh.setUniformMatrix("u_model", m)
            md.body?.render(sh, GL20.GL_TRIANGLES)
            val moving = a.speed > 0.25f
            val amp = if (moving) min(0.95f, 0.2f + a.speed * 0.11f) else 0f
            for (i in 0 until 4) {
                val ph = if (a.species.hops) (if (i < 2) 0f else 0.5f) else (if (i % 2 == 0) 0f else PI.toFloat()) + (if (i >= 2) PI.toFloat() * 0.5f else 0f)
                val swing = sin(a.phase * (if (a.species.hops) 1.6f else 1f) + ph) * amp
                val lp = md.legs[i]
                m2.set(m).translate(lp[0], lp[1], lp[2]).rotateRad(0f, 0f, 1f, swing)
                sh.setUniformMatrix("u_model", m2)
                md.leg?.render(sh, GL20.GL_TRIANGLES)
            }
        }
    }

    private fun steerAngle(s: Sled) = if (s.crashed) 0f else s.steerVisual * 0.42f
    private fun riderLean(s: Sled) = if (s.crashed) 0f else s.steerVisual * 0.38f * min(1f, s.speed / 12f)

    /** Chassis, steering, skis and rider, each with its own transform (steer, lean, stand-up, suspension). */
    private fun drawVehicle(sh: ShaderProgram, vp: VehicleParts, base: Matrix4, steer: Float, lean: Float, stand: Float, compress: Float, rider: Boolean = true) {
        m2.set(base).translate(0f, -compress * 0.45f, 0f)
        sh.setUniformMatrix("u_model", m2)
        vp.chassis?.render(sh, GL20.GL_TRIANGLES)
        m3.set(m2).translate(vp.barPivot[0], vp.barPivot[1], vp.barPivot[2]).rotateRad(0f, 1f, 0f, -steer)
        sh.setUniformMatrix("u_model", m3)
        vp.bar?.render(sh, GL20.GL_TRIANGLES)
        if (vp.skiL != null) {
            m3.set(base).translate(vp.skiPivotL[0], vp.skiPivotL[1], vp.skiPivotL[2]).rotateRad(0f, 1f, 0f, -steer * 0.9f)
            sh.setUniformMatrix("u_model", m3)
            vp.skiL.render(sh, GL20.GL_TRIANGLES)
            m3.set(base).translate(vp.skiPivotR[0], vp.skiPivotR[1], vp.skiPivotR[2]).rotateRad(0f, 1f, 0f, -steer * 0.9f)
            sh.setUniformMatrix("u_model", m3)
            vp.skiR?.render(sh, GL20.GL_TRIANGLES)
        }
        m3.set(m2).translate(vp.riderPivot[0], vp.riderPivot[1] + stand * 0.15f - compress * 0.25f, vp.riderPivot[2])
            .rotateRad(1f, 0f, 0f, lean).rotateRad(0f, 0f, 1f, -stand * 0.12f)
        sh.setUniformMatrix("u_model", m3)
        if (rider) vp.rider?.render(sh, GL20.GL_TRIANGLES)
    }

    /** Polished gold coin: a lens with a raised rim and an embossed star-like centre. */
    private fun buildCoin(): Mesh? {
        val g = Geo()
        val gold = Geo.rgb(0xF2C230); val dark = Geo.rgb(0xC8901A)
        g.defaultAlpha = 0.75f    // metal
        g.ellipsoid(0f, 0f, 0f, 0.09f, 0.56f, 0.56f, 22, 8, gold)
        g.tube(-0.1f, 0f, 0f, 0.1f, 0f, 0f, 0.6f, dark, 22, 0.6f)
        g.ellipsoid(0f, 0f, 0f, 0.13f, 0.24f, 0.24f, 12, 5, Geo.rgb(0xFFE070))
        return g.toMesh()
    }

    /** Turbo canister: orange paint, dark caps, a glowing band. */
    private fun buildCan(): Mesh? {
        val g = Geo()
        g.defaultAlpha = 0.95f    // paint
        g.tube(0f, -0.45f, 0f, 0f, 0.4f, 0f, 0.34f, Geo.rgb(0xF06A10), 16)
        g.defaultAlpha = 0.75f
        g.ellipsoid(0f, 0.4f, 0f, 0.34f, 0.12f, 0.34f, 16, 4, Geo.rgb(0x2A2E36))
        g.ellipsoid(0f, -0.45f, 0f, 0.34f, 0.1f, 0.34f, 16, 4, Geo.rgb(0x2A2E36))
        g.tube(0f, 0.48f, 0f, 0f, 0.62f, 0f, 0.1f, Geo.rgb(0x9098A8), 10)
        g.defaultAlpha = 0.03f    // lamp: emissive band
        g.tube(0f, -0.08f, 0f, 0f, 0.06f, 0f, 0.355f, Geo.rgb(0xFFD24A), 16)
        return g.toMesh()
    }

    private fun drawPickups(race: Race, time: Float) {
        val cx = cam.position.x; val cz = cam.position.z
        shader.setUniformf("u_world", 2f)
        Gdx.gl.glDisable(GL20.GL_CULL_FACE)
        for (p in race.pickups) {
            if (!p.active) continue
            val dx = p.x - cx; val dz = p.z - cz
            if (dx * dx + dz * dz > 160f * 160f) continue
            val bob = sin(time * 2.4f + p.phase) * 0.15f
            q1.setFromAxisRad(0f, 1f, 0f, time * (if (p.kind == Pickup.COIN) 3.2f else 1.4f) + p.phase)
            m.set(tmpV.set(p.x, p.y + bob, p.z), q1)
            setModel(m)
            (if (p.kind == Pickup.COIN) coinMesh else canMesh)?.render(shader, GL20.GL_TRIANGLES)
        }
        Gdx.gl.glEnable(GL20.GL_CULL_FACE)
        shader.setUniformf("u_world", 0f)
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

    // value noise for the mountain range
    private fun hash2(x: Int, y: Int): Float {
        var h = x * 374761393 + y * 668265263
        h = (h xor (h ushr 13)) * 1274126177
        return ((h xor (h ushr 16)) and 0xffffff) / 16777215f
    }

    private fun vnoise(x: Float, y: Float): Float {
        val xi = kotlin.math.floor(x).toInt(); val yi = kotlin.math.floor(y).toInt()
        val fx = x - xi; val fy = y - yi
        val ux = fx * fx * (3f - 2f * fx); val uy = fy * fy * (3f - 2f * fy)
        val a = hash2(xi, yi); val b = hash2(xi + 1, yi); val c = hash2(xi, yi + 1); val d = hash2(xi + 1, yi + 1)
        return a + (b - a) * ux + (c - a) * uy + (a - b - c + d) * ux * uy
    }

    /** Ridged multi-fractal: sharp crests, eroded valleys. */
    private fun ridged(x: Float, y: Float): Float {
        var f = 1f; var amp = 1f; var sum = 0f; var norm = 0f; var prev = 1f
        for (o in 0 until 6) {
            val n = 1f - abs(vnoise(x * f, y * f) * 2f - 1f)
            val v = n * n * prev
            sum += v * amp; norm += amp
            prev = v.coerceIn(0f, 1f)
            f *= 2.03f; amp *= 0.5f
        }
        return sum / norm
    }

    private fun mountainH(x: Float, z: Float): Float {
        val r = sqrt(x * x + z * z)
        val env = ((r - 950f) / 650f).coerceIn(0f, 1f)
        val e = env * env * (3f - 2f * env)
        val big = vnoise(x * 0.0009f + 7f, z * 0.0009f + 3f)
        val h = ridged(x * 0.0024f, z * 0.0024f) * (260f + 420f * big) + vnoise(x * 0.004f, z * 0.004f) * 40f
        return -70f + e * h
    }

    private fun buildMountains(): Mesh? {
        val g = Geo()
        val segA = 420; val segR = 40
        val r0 = 900f; val r1 = 2700f
        val pts = Array(segR + 1) { FloatArray((segA + 1) * 3) }
        val nrm = Array(segR + 1) { FloatArray((segA + 1) * 3) }
        val e = 6f
        for (j in 0..segR) {
            val t = j / segR.toFloat()
            val rr = r0 + (r1 - r0) * t * t * 0.6f + (r1 - r0) * t * 0.4f
            for (i in 0..segA) {
                val a = i * 2f * PI.toFloat() / segA
                val x = cos(a) * rr; val z = sin(a) * rr
                val y = mountainH(x, z)
                pts[j][i * 3] = x; pts[j][i * 3 + 1] = y; pts[j][i * 3 + 2] = z
                val nx = mountainH(x - e, z) - mountainH(x + e, z)
                val nz = mountainH(x, z - e) - mountainH(x, z + e)
                val ny = 2f * e
                val l = sqrt(nx * nx + ny * ny + nz * nz)
                nrm[j][i * 3] = nx / l; nrm[j][i * 3 + 1] = ny / l; nrm[j][i * 3 + 2] = nz / l
            }
        }
        val rnd = Random(5)
        fun col(j: Int, i: Int): FloatArray {
            val y = pts[j][i * 3 + 1]; val ny = nrm[j][i * 3 + 1]
            // snow sticks to gentle slopes and high ground, rock shows on steep faces
            val snowLine = 40f + 60f * hash2(i / 6, 11)
            val flat = ((ny - 0.62f) / 0.18f).coerceIn(0f, 1f)
            val high = ((y - snowLine) / 120f).coerceIn(0f, 1f)
            val snow = max(flat, high * 0.85f).coerceIn(0f, 1f)
            val rv = 0.9f + 0.1f * rnd.nextFloat()
            val rock = floatArrayOf(0.34f * rv, 0.37f * rv, 0.45f * rv)
            val sn = floatArrayOf(0.93f, 0.96f, 1f)
            return floatArrayOf(rock[0] + (sn[0] - rock[0]) * snow, rock[1] + (sn[1] - rock[1]) * snow, rock[2] + (sn[2] - rock[2]) * snow)
        }
        val cols = Array(segR + 1) { j -> Array(segA + 1) { i -> col(j, i) } }
        val n = FloatArray(9)
        for (j in 0 until segR) for (i in 0 until segA) {
            val a = pts[j]; val b = pts[j + 1]
            val na = nrm[j]; val nb = nrm[j + 1]
            // two triangles; faces point inward (towards the track at the centre)
            fun v(arr: FloatArray, k: Int, o: Int) = arr[k * 3 + o]
            val c = cols[j][i]; val c2 = cols[j + 1][i + 1]
            val avg1 = floatArrayOf((c[0] + c2[0] + cols[j + 1][i][0]) / 3f, (c[1] + c2[1] + cols[j + 1][i][1]) / 3f, (c[2] + c2[2] + cols[j + 1][i][2]) / 3f)
            val avg2 = floatArrayOf((c[0] + c2[0] + cols[j][i + 1][0]) / 3f, (c[1] + c2[1] + cols[j][i + 1][1]) / 3f, (c[2] + c2[2] + cols[j][i + 1][2]) / 3f)
            n[0] = na[i * 3]; n[1] = na[i * 3 + 1]; n[2] = na[i * 3 + 2]
            n[3] = nb[i * 3]; n[4] = nb[i * 3 + 1]; n[5] = nb[i * 3 + 2]
            n[6] = nb[(i + 1) * 3]; n[7] = nb[(i + 1) * 3 + 1]; n[8] = nb[(i + 1) * 3 + 2]
            g.triN(v(a, i, 0), v(a, i, 1), v(a, i, 2), v(b, i, 0), v(b, i, 1), v(b, i, 2), v(b, i + 1, 0), v(b, i + 1, 1), v(b, i + 1, 2), n.copyOf(), avg1[0], avg1[1], avg1[2])
            n[3] = nb[(i + 1) * 3]; n[4] = nb[(i + 1) * 3 + 1]; n[5] = nb[(i + 1) * 3 + 2]
            n[6] = na[(i + 1) * 3]; n[7] = na[(i + 1) * 3 + 1]; n[8] = na[(i + 1) * 3 + 2]
            g.triN(v(a, i, 0), v(a, i, 1), v(a, i, 2), v(b, i + 1, 0), v(b, i + 1, 1), v(b, i + 1, 2), v(a, i + 1, 0), v(a, i + 1, 1), v(a, i + 1, 2), n.copyOf(), avg2[0], avg2[1], avg2[2])
        }
        return g.toMesh()
    }

    // ---- particles -----------------------------------------------------------------------------------
    private fun spawn(x: Float, y: Float, z: Float, vx: Float, vy: Float, vz: Float, life: Float, size: Float, smoke: Boolean = false) {
        val p = particles[nextParticle]
        p.smoke = smoke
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

    private var smokeAcc = 0f
    private var cabinY: FloatArray? = null

    fun updateParticles(dt: Float, race: Race) {
        updateTrails(dt, race)
        // chimney smoke
        val cy = cabinY ?: FloatArray(track.cabins.size) { track.heightAt(track.cabins[it].x, track.cabins[it].z) }.also { cabinY = it }
        smokeAcc += dt * 5f
        while (smokeAcc >= 1f) {
            smokeAcc -= 1f
            for ((i, c) in track.cabins.withIndex()) {
                val dx = c.x - cam.position.x; val dz = c.z - cam.position.z
                if (dx * dx + dz * dz > 180f * 180f || i >= cy.size) continue
                spawn(c.x - 2.05f, cy[i] - 0.4f + 2.8f + 2.7f, c.z - 1.65f, 0.5f + rnd.nextFloat() * 0.4f, 1.0f + rnd.nextFloat() * 0.5f, 0.2f, 3.5f + rnd.nextFloat(), 0.9f, smoke = true)
            }
        }
        for (p in particles) {
            if (!p.alive) continue
            p.life -= dt
            if (p.life <= 0f) { p.alive = false; continue }
            p.x += p.vx * dt; p.y += p.vy * dt; p.z += p.vz * dt
            p.vy -= (if (p.smoke) -0.2f else 6f) * dt
            val d = exp(-1.4f * dt); p.vx *= d; p.vz *= d
        }
        val px = cam.position.x; val pz = cam.position.z
        for ((i, s) in race.sleds.withIndex()) {
            if (!s.onGround) continue
            val sp = s.speed
            if (sp < 5f) continue
            val dx = s.x - px; val dz = s.z - pz
            if (dx * dx + dz * dz > 70f * 70f) continue
            val rate = (sp * 0.5f + s.slideAmount * 14f + s.powder * sp * 1.3f) * (if (s.turboActive) 1.4f else 1f)
            pAccum[i] += rate * dt
            while (pAccum[i] >= 1f) {
                pAccum[i] -= 1f
                val c = cos(s.heading); val sn = sin(s.heading)
                val lat = (rnd.nextFloat() - 0.5f) * 1.2f
                val bx = s.x - c * 1.6f + (-sn) * lat; val bz = s.z - sn * 1.6f + c * lat
                val back = 0.25f * sp
                spawn(bx, s.y + 0.25f, bz, -c * back * 0.4f + s.vx * 0.5f + (rnd.nextFloat() - 0.5f) * 2f,
                    1.5f + rnd.nextFloat() * 2.5f, -sn * back * 0.4f + s.vz * 0.5f + (rnd.nextFloat() - 0.5f) * 2f,
                    0.35f + rnd.nextFloat() * 0.3f + s.powder * 0.3f, 0.28f + s.powder * 0.4f)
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
            val bits = if (p.smoke) Color.toFloatBits(0.62f, 0.64f, 0.68f, a * 0.55f) else Color.toFloatBits(0.97f, 0.98f, 1f, a)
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

    private val ghostState = FloatArray(Ghost.F)
    var ghostVisible = true

    /** Translucent blue machine replaying the best lap on this track. */
    private fun drawGhost(race: Race) {
        val g = race.ghost ?: return
        if (!ghostVisible) return
        val t = race.ghostTime()
        if (t < 0f || !g.at(t, ghostState)) return
        val p = race.player
        val dx = ghostState[0] - p.x; val dz = ghostState[2] - p.z
        val near = sqrt(dx * dx + dz * dz)
        if (near < 2.5f) return
        q1.setFromAxisRad(0f, 1f, 0f, -ghostState[3])
        q2.setFromAxisRad(0f, 0f, 1f, ghostState[4]); q1.mul(q2)
        q3.setFromAxisRad(1f, 0f, 0f, ghostState[5]); q1.mul(q3)
        m.set(tmpV.set(ghostState[0], ghostState[1] + 0.02f, ghostState[2]), q1)
        setModel(m)
        val a = (0.6f * min(1f, (near - 2.5f) / 6f)).coerceAtLeast(0.15f)
        shader.setUniformf("u_tint", 0.35f, 0.7f, 1.7f, a)
        Gdx.gl.glDepthMask(false)
        shader.setUniformf("u_world", 2f)
        drawVehicle(shader, partsOf(if (g.vehicle == Vehicle.BIKE.ordinal) Vehicle.BIKE else Vehicle.SLED, 0), m, 0f, 0f, 0f, 0f)
        shader.setUniformf("u_world", 0f)
        Gdx.gl.glDepthMask(true)
        shader.setUniformf("u_tint", 1f, 1f, 1f, 1f)
    }

    /** Glowing headlights and red tail lights on every machine at night. */
    private fun drawLamps(race: Race) {
        val right = tmpV.set(cam.direction).crs(cam.up).nor()
        val rx = right.x; val ry = right.y; val rz = right.z
        val ux = cam.up.x; val uy = cam.up.y; val uz = cam.up.z
        var n = 0
        for (s in race.sleds) {
            val dx = s.x - cam.position.x; val dz = s.z - cam.position.z
            if (dx * dx + dz * dz > 200f * 200f) continue
            val c = cos(s.heading); val sn = sin(s.heading)
            for (k in 0..1) {
                val front = k == 0
                val fwd = if (front) (if (s.type == Vehicle.BIKE) 1.1f else 1.35f) else -1.5f
                val h = if (front) (if (s.type == Vehicle.BIKE) 0.9f else 0.65f) else 0.55f
                val x = s.x + c * fwd; val y = s.y + h - 0.3f * s.powder; val z = s.z + sn * fwd
                val sz = if (front) 0.28f else 0.16f
                val bits = if (front) Color.toFloatBits(1f, 0.95f, 0.78f, 0.95f) else Color.toFloatBits(1f, 0.1f, 0.08f, 0.95f)
                var o = n * 6 * Geo.STRIDE
                fun v(px: Float, py: Float, pz: Float) { lampData[o] = px; lampData[o + 1] = py; lampData[o + 2] = pz; lampData[o + 3] = 0f; lampData[o + 4] = 0f; lampData[o + 5] = 0f; lampData[o + 6] = bits; o += Geo.STRIDE }
                v(x - rx * sz - ux * sz, y - ry * sz - uy * sz, z - rz * sz - uz * sz); v(x + rx * sz - ux * sz, y + ry * sz - uy * sz, z + rz * sz - uz * sz); v(x + rx * sz + ux * sz, y + ry * sz + uy * sz, z + rz * sz + uz * sz)
                v(x - rx * sz - ux * sz, y - ry * sz - uy * sz, z - rz * sz - uz * sz); v(x + rx * sz + ux * sz, y + ry * sz + uy * sz, z + rz * sz + uz * sz); v(x - rx * sz + ux * sz, y - ry * sz + uy * sz, z - rz * sz + uz * sz)
                n++
            }
        }
        if (n == 0) return
        lampMesh!!.setVertices(lampData, 0, n * 6 * Geo.STRIDE)
        setModel(ident)
        Gdx.gl.glDisable(GL20.GL_CULL_FACE)
        Gdx.gl.glDepthMask(false)
        lampMesh!!.render(shader, GL20.GL_TRIANGLES, 0, n * 6)
        Gdx.gl.glDepthMask(true)
        Gdx.gl.glEnable(GL20.GL_CULL_FACE)
    }

    private fun drawSnow(time: Float, q: Quality) {
        val right = tmpV.set(cam.direction).crs(cam.up).nor()
        val rx = right.x; val ry = right.y; val rz = right.z
        val ux = cam.up.x; val uy = cam.up.y; val uz = cam.up.z
        val ws = weather.flakeSpeed
        val box = if (ws > 2f) 50f else 70f; val h = if (ws > 2f) 26f else 36f
        val sz = if (ws > 2f) 0.1f else 0.075f
        val bits = Color.toFloatBits(1f, 1f, 1f, if (settings.pixelated) 0.9f else 0.75f)
        var o = 0
        val flakes = min(SNOW_COUNT, (q.flakes * weather.flakeMul).toInt())
        if (flakes <= 0) return
        for (i in 0 until flakes) {
            val h1 = (i * 0.6180339f) % 1f; val h2 = (i * 0.7548776f + 0.3f) % 1f; val h3 = (i * 0.5698403f + 0.7f) % 1f
            var x = (h1 * box + time * (1.6f + 5f * (ws - 1f)) + sin(time * 0.7f + i) * 0.6f) % box
            var z = (h3 * box - time * 0.8f) % box
            if (z < 0f) z += box
            var y = (h2 * h - time * (2.2f + 1.2f * h2) * (0.7f + 0.3f * ws)) % h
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
        val cv = weather.cover
        val sunK = 1f - 0.6f * cv; val ambK = 1f + 0.35f * cv
        sh.setUniformf("u_sunCol", tod.sunCol[0] * sunK, tod.sunCol[1] * sunK, tod.sunCol[2] * sunK)
        sh.setUniformf("u_ambSky", tod.ambSky[0] * ambK, tod.ambSky[1] * ambK, tod.ambSky[2] * ambK)
        sh.setUniformf("u_ambGnd", tod.ambGnd[0], tod.ambGnd[1], tod.ambGnd[2])
        val fg = (tod.fog[0] * 0.3f + tod.fog[1] * 0.5f + tod.fog[2] * 0.2f)
        val fm = cv * 0.6f
        sh.setUniformf("u_fogColor", lin(tod.fog[0] + (fg - tod.fog[0]) * fm), lin(tod.fog[1] + (fg - tod.fog[1]) * fm), lin(tod.fog[2] + (fg - tod.fog[2]) * fm))
        sh.setUniformf("u_fogSun", lin(tod.fogSun[0]), lin(tod.fogSun[1]), lin(tod.fogSun[2]))
        sh.setUniformf("u_skyZen", tod.zen[0], tod.zen[1], tod.zen[2])
        sh.setUniformf("u_skyHor", tod.hor[0], tod.hor[1], tod.hor[2])
        val ls = lampSled
        if (tod.lamps && ls != null && world) {
            val c = cos(ls.heading); val sn = sin(ls.heading)
            sh.setUniformf("u_lampPos", ls.x + c * 1.4f, ls.y + 1.0f, ls.z + sn * 1.4f)
            sh.setUniformf("u_lampDir", c * 0.97f, -0.22f, sn * 0.97f)
            sh.setUniformf("u_lampOn", 1f)
        } else {
            sh.setUniformf("u_lampOn", 0f)
        }
        sh.setUniformf("u_fog", fogNear, fogDensity)
        sh.setUniformf("u_world", if (world) 1f else 0f)
        sh.setUniformf("u_shadowOn", if (shadowOn) 1f else 0f)
        sh.setUniformf("u_shadowTexel", 1f / max(1, shadowMap?.size ?: 1024))
        sh.setUniformf("u_exposure", tod.exposure)
        sh.setUniformMatrix("u_lightVP", lightVP)
        sh.setUniformf("u_tint", 1f, 1f, 1f, 1f)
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
            q1.setFromAxisRad(0f, 1f, 0f, -(s.heading + s.spinVis + s.driftYaw))
            q2.setFromAxisRad(0f, 0f, 1f, s.pitch + s.superPose * 0.55f); q1.mul(q2)
            q3.setFromAxisRad(1f, 0f, 0f, s.roll); q1.mul(q3)
            m.set(tmpV.set(s.x, s.y + 0.02f - 0.3f * s.powder, s.z), q1)
            drawVehicle(shDepth, partsOf(s.type, s.id), m, steerAngle(s), riderLean(s), s.standVis, s.compress)
        }
        drawAnimals(shDepth, race.fauna, focus.x, focus.z, R * 1.4f)
        Gdx.gl.glCullFace(GL20.GL_BACK)
        sm.fbo.end()
    }

    /** Renders the 3D scene with all post effects to the screen. The chase camera must be positioned first. */
    fun render(race: Race, sw: Int, sh: Int, time: Float) {
        val q = quality
        val pf = post!!
        run { val v = tod.sun; val l = sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]); sun[0] = v[0] / l; sun[1] = v[1] / l; sun[2] = v[2] / l }
        lampSled = race.player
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
        Gdx.gl.glClearColor(tod.hor[0], tod.hor[1], tod.hor[2], 1f)
        Gdx.gl.glClear(GL20.GL_COLOR_BUFFER_BIT or GL20.GL_DEPTH_BUFFER_BIT)

        // ---- sky: procedural gradient, sun and clouds, then distant mountains ----
        Gdx.gl.glDisable(GL20.GL_DEPTH_TEST)
        Gdx.gl.glDisable(GL20.GL_CULL_FACE)
        shSky.bind()
        shSky.setUniformMatrix("u_proj", skyCam.combined)
        shSky.setUniformf("u_sunDir", sun[0], sun[1], sun[2])
        shSky.setUniformf("u_zen", tod.zen[0], tod.zen[1], tod.zen[2])
        shSky.setUniformf("u_mid", tod.mid[0], tod.mid[1], tod.mid[2])
        shSky.setUniformf("u_hor", tod.hor[0], tod.hor[1], tod.hor[2])
        shSky.setUniformf("u_glow", tod.glow[0], tod.glow[1], tod.glow[2])
        shSky.setUniformf("u_disc", tod.disc[0], tod.disc[1], tod.disc[2])
        shSky.setUniformf("u_discCut", tod.discLo, tod.discHi)
        shSky.setUniformf("u_stars", tod.stars)
        shSky.setUniformf("u_cloud", tod.cloudTint[0], tod.cloudTint[1], tod.cloudTint[2])
        shSky.setUniformf("u_cover", weather.cover)
        shSky.setUniformf("u_aurora", if (tod == TimeOfDay.NIGHT) max(aurora, 0.35f) else 0f)
        shSky.setUniformf("u_time", time)
        shSky.setUniformf("u_exposure", tod.skyExposure)
        sky?.render(shSky, GL20.GL_TRIANGLES)
        setLighting(false, false, tmpV.set(0f, 0f, 0f), 300f, 0.00022f)
        shader.setUniformMatrix("u_proj", skyCam.combined)
        setModel(ident)
        // the range is a heightfield seen from inside: depth-sorted with its own depth test, no culling
        Gdx.gl.glEnable(GL20.GL_DEPTH_TEST)
        Gdx.gl.glDepthFunc(GL20.GL_LESS)
        mountains?.render(shader, GL20.GL_TRIANGLES)
        Gdx.gl.glClear(GL20.GL_DEPTH_BUFFER_BIT)
        Gdx.gl.glDisable(GL20.GL_DEPTH_TEST)
        Gdx.gl.glEnable(GL20.GL_CULL_FACE)
        Gdx.gl.glCullFace(GL20.GL_BACK)
        Gdx.gl.glFrontFace(GL20.GL_CCW)

        // ---- scene ----
        Gdx.gl.glEnable(GL20.GL_DEPTH_TEST)
        Gdx.gl.glDepthFunc(GL20.GL_LEQUAL)
        setLighting(true, useShadow, cam.position, 45f / weather.fogMul, 0.0072f * weather.fogMul)
        shader.setUniformMatrix("u_proj", cam.combined)
        setModel(ident)
        val fx = cam.direction.x; val fz = cam.direction.z
        world.draw(shader, cam.position.x, cam.position.z, fx, fz, 285f / kotlin.math.sqrt(weather.fogMul).coerceAtLeast(1f))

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
            q1.setFromAxisRad(0f, 1f, 0f, -(s.heading + s.spinVis + s.driftYaw))
            q2.setFromAxisRad(0f, 0f, 1f, s.pitch + s.superPose * 0.55f); q1.mul(q2)
            q3.setFromAxisRad(1f, 0f, 0f, s.roll); q1.mul(q3)
            m.set(tmpV.set(s.x, s.y + 0.02f - 0.3f * s.powder, s.z), q1)
            shader.setUniformf("u_world", 2f)
            drawVehicle(shader, partsOf(s.type, s.id), m, steerAngle(s), riderLean(s), s.standVis, s.compress, s.id != hideRiderOf)
            shader.setUniformf("u_world", 0f)
            if (s.turboActive) {
                m.scale(0.7f + rnd.nextFloat() * 0.7f, 1f, 1f)
                setModel(m)
                Gdx.gl.glDisable(GL20.GL_CULL_FACE)
                flame?.render(shader, GL20.GL_TRIANGLES)
                Gdx.gl.glEnable(GL20.GL_CULL_FACE)
            }
        }

        drawPickups(race, time)
        drawAnimals(shader, race.fauna, cam.position.x, cam.position.z, 190f)
        Gdx.gl.glEnable(GL20.GL_BLEND)
        drawGhost(race)
        if (tod.lamps) drawLamps(race)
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
        for (vp in sledParts) vp.dispose()
        for (vp in bikeParts) vp.dispose()
        flame?.dispose(); coinMesh?.dispose(); canMesh?.dispose(); shadow?.dispose(); sky?.dispose(); mountains?.dispose(); pMesh?.dispose()
        snowMesh?.dispose(); trailMesh?.dispose(); lampMesh?.dispose()
        post?.dispose(); shadowMap?.dispose(); shDepth.dispose(); shSky.dispose()
        texSnow.dispose(); texIce.dispose(); texGlint.dispose()
    }
}
