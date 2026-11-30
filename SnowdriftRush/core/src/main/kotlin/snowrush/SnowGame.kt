package snowrush

import com.badlogic.gdx.ApplicationListener
import com.badlogic.gdx.Gdx
import com.badlogic.gdx.Input
import com.badlogic.gdx.graphics.Color
import com.badlogic.gdx.graphics.GL20
import com.badlogic.gdx.graphics.g2d.SpriteBatch
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

enum class Screen { LOADING, MENU, TRACKS, SETTINGS, RECORDS, GARAGE, ACHIEVEMENTS, HELP, RACE, RESULTS }

/** An on-screen rectangular touch button. */
class Pad(val id: Int, val label: String) {
    var x = 0f; var y = 0f; var w = 0f; var h = 0f
    var down = false
    var anim = 0f
    fun hit(px: Float, py: Float, slop: Float) = px >= x - slop && px <= x + w + slop && py >= y - slop && py <= y + h + slop
}

class MenuButton(val label: () -> String, val action: () -> Unit) {
    var x = 0f; var y = 0f; var w = 0f; var h = 0f
}

class Popup(val text: String, val color: Color, var t: Float, val scale: Float)

class SnowGame : ApplicationListener, RaceEvents {
    companion object {
        /** "How to play" pages: a title and up to six lines each. */
        val HELP = listOf(
            "КЕРУВАННЯ" to listOf(
                "СТРІЛКИ < > ЛІВОРУЧ - ПОВОРОТ (АБО НАХИЛ ТЕЛЕФОНА: НАЛАШТУВАННЯ)",
                "ГАЗ - РОЗГІН.  ГАЛЬМО - ГАЛЬМУВАННЯ, НА МІСЦІ - ЗАДНІЙ ХІД",
                "ТУРБО - ПРИСКОРЕННЯ, ПОКИ Є ЗАРЯД (КІЛЬЦЕ НАВКОЛО КНОПКИ)",
                "КАМ ВГОРІ - ТРИ КАМЕРИ: ЗЗАДУ, БЛИЖЧЕ, ВІД ПЕРШОЇ ОСОБИ",
                "ПАУЗА - КНОПКА ПРАВОРУЧ ВГОРІ",
            ),
            "ТРЮКИ" to listOf(
                "ТРЮКИ РОБЛЯТЬСЯ ТІЛЬКИ В ПОВІТРІ, ПІСЛЯ ТРАМПЛІНА",
                "САЛЬТО - ОБЕРТ ВПЕРЕД.  БОЧКА - ОБЕРТ ВБІК",
                "ОБИДВІ КНОПКИ РАЗОМ - ГВИНТ.  ГАЛЬМО В ПОВІТРІ - СУПЕРМЕН",
                "ВІДПУСТИ КНОПКУ ДО ПРИЗЕМЛЕННЯ, ІНАКШЕ БУДЕ ПАДІННЯ",
                "ТРЮКИ ПІДРЯД (ДО 6 С) ПІДНІМАЮТЬ КОМБО ДО x5",
                "КОЖЕН ТРЮК ЗАПОВНЮЄ ТУРБО",
            ),
            "ЗАНОС (ДРИФТ)" to listOf(
                "ТРИМАЙ ПОВОРОТ НА ШВИДКОСТІ - ЗАДНЮ ЧАСТИНУ ЗАНОСИТЬ",
                "АБО КОРОТКО ПРИГАЛЬМУЙ НА ВХОДІ В ПОВОРОТ",
                "У ЗАНОСІ МАШИНА ПОВЕРТАЄ ГОСТРІШЕ І ПІДЛИВАЄ ТУРБО",
                "ЗАНОС ДОВШЕ 1 СЕКУНДИ ДАЄ ОЧКИ ТРЮКІВ",
                "НА ЛЬОДУ ЗАНОСИТЬ СИЛЬНІШЕ, У ГЛИБОКОМУ СНІГУ - СЛАБШЕ",
            ),
            "ТРАСА" to listOf(
                "ЛІД - СЛИЗЬКО.  ГЛИБОКИЙ СНІГ - ПОВІЛЬНО",
                "ЗОЛОТІ МОНЕТИ НА ДОРОЗІ - ГРОШІ ДЛЯ ГАРАЖА",
                "ПОМАРАНЧЕВІ КАНІСТРИ - ПЛЮС 40% ТУРБО",
                "ЗАСТРЯГ АБО ЗЛЕТІВ У ПРІРВУ - ЗА 2 С ПОВЕРНЕ НА ДОРОГУ",
                "СИНІЙ ПРИВИД - ТВОЄ НАЙКРАЩЕ КОЛО НА ЦІЙ ТРАСІ",
            ),
            "РЕЖИМИ" to listOf(
                "ГОНКА - 6 ГОНЩИКІВ, ХТО ПЕРШИЙ ПІСЛЯ ВСІХ КІЛ",
                "НА ЧАС - САМ НА ТРАСІ ПРОТИ ПРИВИДА",
                "ВИБУВАННЯ - КОЖНІ 30 С ОСТАННІЙ ВИЛІТАЄ",
                "ТРЮК-АТАКА - 2 ХВИЛИНИ, МАКСИМУМ ОЧОК",
                "ЧЕМПІОНАТ - 3 ГОНКИ, ОЧКИ 10-8-6-4-3-2",
                "РЕЖИМ ОБИРАЄТЬСЯ НА ЕКРАНІ ВИБОРУ ТРАСИ",
            ),
            "ГАРАЖ І НАГОРОДИ" to listOf(
                "МОНЕТИ ДАЮТЬ ЗА МІСЦЕ, ТРЮКИ І МОНЕТИ З ТРАСИ",
                "У ГАРАЖІ 4 ДЕТАЛІ ПО 5 РІВНІВ - ТОРКНИСЬ, ЩОБ КУПИТИ",
                "У ГАРАЖІ ТЕХНІКУ МОЖНА КРУТИТИ ПАЛЬЦЕМ І НАБЛИЖАТИ",
                "ДОСЯГНЕННЯ ДАЮТЬ ДОДАТКОВІ МОНЕТИ",
                "КОЖЕН П'ЄДЕСТАЛ ВІДКРИВАЄ НОВИЙ КОЛІР ТЕХНІКИ",
            ),
        )
        val TIPS = listOf(
            "ТРИМАЙ ПОВОРОТ НА ШВИДКОСТІ - БУДЕ ЗАНОС",
            "У ПОВІТРІ: ОБИДВІ КНОПКИ ТРЮКІВ - ГВИНТ",
            "ГАЛЬМО В ПОВІТРІ - СУПЕРМЕН",
            "ВІДПУСКАЙ ТРЮК ДО ПРИЗЕМЛЕННЯ",
            "ПОМАРАНЧЕВІ КАНІСТРИ ДОЛИВАЮТЬ ТУРБО",
            "ЗБИРАЙ МОНЕТИ - ТЮНІНГ У ГАРАЖІ",
            "ТРЮКИ ПІДРЯД - КОМБО ДО x5",
            "НА ЛЬОДУ ГАЛЬМУЙ ЗАЗДАЛЕГІДЬ",
        )
        const val PAD_LEFT = 0; const val PAD_RIGHT = 1; const val PAD_GAS = 2; const val PAD_BRAKE = 3
        const val PAD_TURBO = 4; const val PAD_TRICK1 = 5; const val PAD_TRICK2 = 6
        val WHITE = Color(1f, 1f, 1f, 1f)
        val GOLD = Color(1f, 0.85f, 0.25f, 1f)
        val ORANGE = Color(1f, 0.55f, 0.15f, 1f)
        val CYAN = Color(0.55f, 0.9f, 1f, 1f)
        val RED = Color(1f, 0.3f, 0.25f, 1f)
        val GREY = Color(0.75f, 0.8f, 0.9f, 1f)
        val PANEL = Color(0.04f, 0.09f, 0.18f, 0.78f)
        val PANEL_HI = Color(0.12f, 0.3f, 0.55f, 0.9f)
        /** Body colours for the player's machine. The first three are free, each podium unlocks the next. */
        val PALETTE = intArrayOf(0xE8401C, 0x2C6BE0, 0x2FA84F, 0xE8C21C, 0x8A3FD0, 0x111318, 0xFF4FA3, 0x00C2C7, 0xE8E8F0, 0xB08D57)
        val SUITS = intArrayOf(0x1B1F2A, 0xF2F2F2, 0xD8342A, 0x2C6BE0, 0xF0A020, 0x2FA84F, 0x8A3FD0, 0xE8C21C)
        val SUIT_NAMES = arrayOf("ЧОРНИЙ", "БІЛИЙ", "ЧЕРВОНИЙ", "СИНІЙ", "ПОМАРАНЧЕВИЙ", "ЗЕЛЕНИЙ", "ФІОЛЕТОВИЙ", "ЖОВТИЙ")
        val CAM_NAMES = arrayOf("ЗЗАДУ", "БЛИЖЧЕ", "ВІД 1-Ї ОСОБИ")
        val PALETTE_NAMES = arrayOf("ПОМАРАНЧЕВИЙ", "СИНІЙ", "ЗЕЛЕНИЙ", "ЖОВТИЙ", "ФІОЛЕТОВИЙ", "ЧОРНИЙ", "РОЖЕВИЙ", "БІРЮЗОВИЙ", "БІЛИЙ", "ЗОЛОТИЙ")
    }

    // ---- services ----
    private lateinit var settings: Settings
    private lateinit var progress: Progress
    private lateinit var recs: Array<Records>
    private val records get() = recs[if (screen == Screen.RECORDS) recordsIdx else trackIdx]
    private lateinit var track: Track
    private var trackIdx = 0
    private var recordsIdx = 0
    private val trackCache = arrayOfNulls<Track>(TrackDefs.ALL.size)
    private lateinit var renderer: Renderer
    private lateinit var font: PixelFont
    private lateinit var batch: SpriteBatch
    private lateinit var sound: SoundEngine

    // ---- state ----
    private var screen = Screen.LOADING
    private var race: Race? = null
    private var menuRace: Race? = null
    private var paused = false
    private var time = 0f
    private var sw = 1; private var sh = 1
    private val pads = arrayOf(
        Pad(PAD_LEFT, "<"), Pad(PAD_RIGHT, ">"), Pad(PAD_GAS, "ГАЗ"), Pad(PAD_BRAKE, "ГАЛЬМО"),
        Pad(PAD_TURBO, "ТУРБО"), Pad(PAD_TRICK1, "САЛЬТО"), Pad(PAD_TRICK2, "БОЧКА"),
    )
    private var steerSmooth = 0f
    private val popups = ArrayList<Popup>()
    private var menuButtons = ArrayList<MenuButton>()
    private var lastTouched = false
    private var results: List<ResultRow>? = null
    private var outcome: Records.Outcome? = null
    private var resultSubmitted = false
    private var menuAngle = 0f
    private var lastCountShown = 0
    private var finishPlace = 0
    private var wasAir = false
    private class Champ { var round = 0; val points = IntArray(6); val gain = IntArray(6); var applied = false }
    private var champ: Champ? = null
    private var standings = false
    private val champTracks = intArrayOf(0, 1, 2)
    private val POINTS = intArrayOf(10, 8, 6, 4, 3, 2)
    private var afterLoad = Screen.MENU
    private var unlockMsg: String? = null
    private val achMsgs = ArrayList<String>()
    private var earned = 0
    private var mode = Mode.RACE
    private var newTaBest = false
    private var garageFlash = 0f
    // trick freeze-frame: time stops, the camera circles the machine once
    private var freezeT = -1f
    private val freezeDur = 2.6f
    private var freezeYaw = 0f
    private var freezeUsed = false
    private var freezeName = ""
    // finish replay
    private var replay: Replay? = null
    private var replayT = 0f
    private var replayStart = 0f
    private var showTable = true

    // ---- test hooks (used by the desktop screenshot runner) ----
    var debugAutopilot = false
    var debugTimeScale = 1f
    var debugRoll = false
    var debugSteer = Float.NaN
    private var bot: AiDriver? = null
    val currentScreen get() = screen
    val currentRace get() = race
    fun debugStartRace() { startRace() }
    fun debugSetPixel(v: Boolean) {}
    fun debugStandings() {
        val c = Champ(); c.round = 2; c.applied = true
        val pts = intArrayOf(24, 26, 18, 14, 9, 6); for (i in 0 until 6) { c.points[i] = pts[i]; c.gain[i] = intArrayOf(6, 10, 8, 4, 3, 2)[i] }
        champ = c; screen = Screen.RESULTS; showStandings()
    }
    fun debugSetTod(v: Int) { settings.tod = v; renderer.tod = TimeOfDay.values()[v] }
    fun debugFakeGhost() {
        val r = race ?: return
        val n = 700
        val a = FloatArray(n * Ghost.F)
        for (i in 0 until n) {
            val t = i * Ghost.STEP
            val s0 = 22f + if (t < 4f) 4.5f * t * t else 72f + 36f * (t - 4f)
            val o = i * Ghost.F
            a[o] = track.xAt(s0, 2.5f); a[o + 2] = track.zAt(s0, 2.5f); a[o + 1] = track.heightAt(a[o], a[o + 2]); a[o + 3] = track.headingAt(s0)
        }
        r.ghost = Ghost(1, a)
    }
    fun debugSetWeather(v: Int) { settings.weather = v; renderer.weather = Weather.values()[v] }
    fun debugSetCam(m: Int) { settings.camMode = m; renderer.chase.mode = m }
    fun debugResults() { race?.let { it.player.trickScore = 1300; enterResults(it) } }
    fun debugReplay() { race?.let { enterResults(it); showTable = false } }
    fun debugSetVehicle(v: Int) { settings.vehicle = v }
    fun debugSetMode(v: Int) { settings.mode = v }
    fun debugSetQuality(q: Int) { settings.quality = q }
    fun debugTeleport(s: Float, d: Float, speed: Float) {
        val p = race?.player ?: return
        p.place(track, s, d)
        p.vx = cos(p.heading) * speed; p.vz = sin(p.heading) * speed
        renderer.chase.snapTo(p)
    }
    var debugCamAnimal: Animal? = null
    var debugCloseAngle = Float.NaN
    var debugCamDist = 6f
    fun debugAnimalShot(i: Int, dist: Float) {
        debugCamAnimal = race?.fauna?.animals?.getOrNull(i); debugCamDist = dist
        if (debugCamAnimal != null) return
        val r = race ?: return
        val a = r.fauna.animals.getOrNull(i) ?: return
        debugAutopilot = false
        val p = r.player
        val ang = Math.atan2((a.z - track.centerZ(a.pos.s)).toDouble(), (a.x - track.centerX(a.pos.s)).toDouble()).toFloat()
        p.place(track, a.pos.s, 0f)
        // stand dist metres from the animal on the line towards the road centre, looking at it
        p.x = a.x - cos(ang) * dist; p.z = a.z - sin(ang) * dist
        p.y = track.heightAt(p.x, p.z)
        p.heading = ang
        p.vx = 0f; p.vz = 0f
        renderer.chase.snapTo(p)
    }
    fun debugSetTrack(i: Int) { if (i != trackIdx) { chooseTrack(i); afterLoad = Screen.MENU } }
    fun debugOpenTracks() { buildTracks() }
    fun debugOpenSettings() { buildSettings() }
    fun debugOpenRecords() { buildRecords() }
    fun debugOpenGarage() { buildGarage() }
    fun debugOpenAchievements() { buildAchievements() }
    fun debugOpenHelp(p: Int) { helpPage = p; buildHelp() }
    fun debugProgress() { progress.earn(900); progress.buy(Part.ENGINE); progress.buy(Part.ENGINE); progress.buy(Part.GRIP); progress.unlock(Achievement.FIRST_WIN); progress.unlock(Achievement.DOUBLE) }

    // ================================================================================================
    override fun create() {
        val prefs = Records.open()
        settings = Settings(prefs)
        progress = Progress(prefs)
        recs = Array(TrackDefs.ALL.size) { Records(prefs, TrackDefs.ALL[it].id) }
        settings.lastTrack.let { if (it in TrackDefs.ALL.indices) trackIdx = it }
        track = trackOf(trackIdx)
        renderer = Renderer(track, settings)
        renderer.create()
        renderer.tod = TimeOfDay.values()[settings.tod.coerceIn(0, 2)]
        renderer.weather = Weather.values()[settings.weather.coerceIn(0, 2)]
        renderer.setPlayerColor(PALETTE[settings.color.coerceIn(0, PALETTE.size - 1)], SUITS[settings.suit.coerceIn(0, SUITS.size - 1)])
        renderer.chase.mode = settings.camMode.coerceIn(0, 2)
        font = PixelFont().also { it.build() }
        batch = SpriteBatch()
        sound = SoundEngine().also { it.start() }
        sound.enabled = settings.sound
        sound.music = settings.music
        rebuildMenuRace()
        Gdx.input.setCatchKey(Input.Keys.BACK, true)
        screen = Screen.LOADING
    }

    override fun resize(width: Int, height: Int) {
        sw = max(1, width); sh = max(1, height)
        renderer.resize(sw, sh)
        layoutPads()
    }

    private fun layoutPads() {
        val h = sh.toFloat(); val w = sw.toFloat()
        val k = floatArrayOf(0.85f, 1f, 1.15f)[settings.buttonSize.coerceIn(0, 2)]
        fun set(p: Pad, cx: Float, cy: Float, half: Float) { p.x = cx - half; p.y = cy - half; p.w = half * 2; p.h = half * 2 }
        fun l(off: Float) = off * k * h
        fun r(off: Float) = w - off * k * h
        set(pads[PAD_LEFT], l(0.17f), l(0.19f), l(0.135f))
        set(pads[PAD_RIGHT], l(0.47f), l(0.19f), l(0.135f))
        set(pads[PAD_GAS], r(0.17f), l(0.20f), l(0.15f))
        set(pads[PAD_BRAKE], r(0.50f), l(0.15f), l(0.115f))
        set(pads[PAD_TURBO], r(0.17f), l(0.55f), l(0.10f))
        set(pads[PAD_TRICK1], r(0.47f), l(0.40f), l(0.095f))
        set(pads[PAD_TRICK2], r(0.74f), l(0.27f), l(0.095f))
    }

    // ================================================================================================
    override fun render() {
        val dt = min(Gdx.graphics.deltaTime * debugTimeScale, 0.05f)
        time += dt
        when (screen) {
            Screen.LOADING -> drawLoading()
            Screen.MENU, Screen.TRACKS, Screen.SETTINGS, Screen.RECORDS, Screen.GARAGE, Screen.ACHIEVEMENTS, Screen.HELP -> updateMenu(dt)
            Screen.RACE, Screen.RESULTS -> updateRace(dt)
        }
        lastTouched = Gdx.input.isTouched
    }

    private fun drawLoading() {
        Gdx.gl.glClearColor(0.05f, 0.09f, 0.16f, 1f)
        Gdx.gl.glClear(GL20.GL_COLOR_BUFFER_BIT)
        beginUi()
        val s = ts(2f)
        font.drawCentered(batch, "SNOWDRIFT RUSH", sw / 2f, sh * 0.58f, s * 1.6f, WHITE)
        font.drawCentered(batch, "ЗАВАНТАЖЕННЯ " + renderer.loadLabel + "...", sw / 2f, sh * 0.42f, s * 0.7f, GREY)
        val bw = sh * 0.8f; val bx = (sw - bw) / 2f; val by = sh * 0.32f
        val bhh = sh * 0.04f
        font.round(batch, bx - 4, by - 4, bw + 8, bhh + 8, bhh / 2f + 4, Color(1f, 1f, 1f, 0.5f))
        font.round(batch, bx, by, bw, bhh, bhh / 2f, Color(0.05f, 0.09f, 0.16f, 1f))
        font.round(batch, bx, by, max(bhh, bw * renderer.loadProgress), bhh, bhh / 2f, CYAN)
        endUi()
        if (renderer.loadStep()) {
            when (afterLoad) { Screen.SETTINGS -> buildSettings(); Screen.RACE -> startRace(); else -> buildMainMenu() }
            afterLoad = Screen.MENU
        }
    }

    // ---- scale helpers -----------------------------------------------------------------------------
    /** Pixel scale of the font: integer multiple so glyphs stay crisp. */
    private fun ts(mult: Float = 1f): Float = max(1f, sh / 270f * mult)

    private fun beginUi() {
        Gdx.gl.glViewport(0, 0, sw, sh)
        Gdx.gl.glDisable(GL20.GL_DEPTH_TEST)
        Gdx.gl.glEnable(GL20.GL_BLEND)
        Gdx.gl.glBlendFunc(GL20.GL_SRC_ALPHA, GL20.GL_ONE_MINUS_SRC_ALPHA)
        batch.projectionMatrix.setToOrtho2D(0f, 0f, sw.toFloat(), sh.toFloat())
        batch.begin()
    }

    private fun endUi() { batch.end() }

    private fun trackOf(i: Int): Track = trackCache[i] ?: Track(TrackDefs.ALL[i]).also { trackCache[i] = it }

    private fun chooseTrack(i: Int) {
        sound.click()
        if (i == trackIdx) { startRace(); return }
        trackIdx = i
        settings.lastTrack = i
        track = trackOf(i)
        renderer.setTrack(track)
        rebuildMenuRace()
        afterLoad = Screen.RACE
        screen = Screen.LOADING
    }

    // ================================================================================================
    // Menus
    // ================================================================================================
    private fun buildMainMenu() {
        screen = Screen.MENU
        menuButtons = arrayListOf(
            MenuButton({ "ГОНКА" }) { sound.click(); champ = null; buildTracks() },
            MenuButton({ "ЧЕМПІОНАТ" }) { sound.click(); champ = Champ(); chooseTrack(champTracks[0]) },
            MenuButton({ "ГАРАЖ" }) { sound.click(); buildGarage() },
            MenuButton({ "ДОСЯГНЕННЯ" }) { sound.click(); buildAchievements() },
            MenuButton({ "НАЛАШТУВАННЯ" }) { sound.click(); buildSettings() },
            MenuButton({ "РЕКОРДИ" }) { sound.click(); buildRecords() },
            MenuButton({ "ЯК ГРАТИ" }) { sound.click(); helpPage = 0; buildHelp() },
        )
    }

    private val unlockedColors get() = (3 + recs[0].podiums).coerceAtMost(PALETTE.size)

    private fun buildTracks() {
        screen = Screen.TRACKS
        menuButtons = ArrayList()
        for (i in TrackDefs.ALL.indices) menuButtons.add(MenuButton({ TrackDefs.ALL[i].name }) { chooseTrack(i) })
        menuButtons.add(MenuButton({ "РЕЖИМ" }) { settings.mode = (settings.mode + 1) % Mode.values().size; sound.click() })
        menuButtons.add(MenuButton({ Vehicle.values()[settings.vehicle.coerceIn(0, 1)].label }) {
            settings.vehicle = (settings.vehicle + 1) % Vehicle.values().size; sound.click(); rebuildMenuRace()
        })
        menuButtons.add(MenuButton({ "КОЛІР" }) {
            settings.color = (settings.color + 1) % unlockedColors; sound.click()
            renderer.setPlayerColor(PALETTE[settings.color], SUITS[settings.suit.coerceIn(0, SUITS.size - 1)])
        })
        menuButtons.add(MenuButton({ "КОСТЮМ" }) {
            settings.suit = (settings.suit + 1) % SUITS.size; sound.click()
            renderer.setPlayerColor(PALETTE[settings.color.coerceIn(0, PALETTE.size - 1)], SUITS[settings.suit])
        })
        menuButtons.add(MenuButton({ "НАЗАД" }) { sound.back(); buildMainMenu() })
    }

    private fun buildSettings() {
        screen = Screen.SETTINGS
        val lvl = arrayOf("НИЗЬКА", "ЗВИЧАЙНА", "ВИСОКА")
        val size = arrayOf("МАЛІ", "СЕРЕДНІ", "ВЕЛИКІ")
        menuButtons = arrayListOf(
            MenuButton({ "КЕРУВАННЯ: " + if (settings.tilt) "НАХИЛ" else "КНОПКИ" }) { settings.tilt = !settings.tilt; sound.click() },
            MenuButton({ "ЧУТЛИВІСТЬ: " + lvl[settings.sensitivity.coerceIn(0, 2)] }) { settings.sensitivity = (settings.sensitivity + 1) % 3; sound.click() },
            MenuButton({ "КНОПКИ: " + size[settings.buttonSize.coerceIn(0, 2)] }) { settings.buttonSize = (settings.buttonSize + 1) % 3; layoutPads(); sound.click() },
            MenuButton({ "ЗВУК: " + if (settings.sound) "УВІМК." else "ВИМК." }) {
                settings.sound = !settings.sound; sound.enabled = settings.sound; sound.click()
            },
            MenuButton({ "МУЗИКА: " + if (settings.music) "УВІМК." else "ВИМК." }) {
                settings.music = !settings.music; sound.music = settings.music; sound.click()
            },
            MenuButton({ "ЯКІСТЬ: " + Quality.values()[settings.quality.coerceIn(0, 2)].label }) {
                settings.quality = (settings.quality + 1) % Quality.values().size; sound.click()
            },
            MenuButton({ "ЧАС ДОБИ: " + TimeOfDay.values()[settings.tod.coerceIn(0, 2)].label }) {
                settings.tod = (settings.tod + 1) % 3; renderer.tod = TimeOfDay.values()[settings.tod]; sound.click()
            },
            MenuButton({ "ПОГОДА: " + Weather.values()[settings.weather.coerceIn(0, 2)].label }) {
                settings.weather = (settings.weather + 1) % 3; renderer.weather = Weather.values()[settings.weather]; sound.click()
            },
            MenuButton({ "СКЛАДНІСТЬ: " + arrayOf("ЛЕГКО", "ЗВИЧАЙНО", "СКЛАДНО")[settings.difficulty.coerceIn(0, 2)] }) {
                settings.difficulty = (settings.difficulty + 1) % 3; sound.click()
            },
            MenuButton({ "ПРИВИД КОЛА: " + if (settings.ghost) "УВІМК." else "ВИМК." }) { settings.ghost = !settings.ghost; sound.click() },
            MenuButton({ "СТОП-КАДР ТРЮКУ: " + if (settings.trickCam) "УВІМК." else "ВИМК." }) { settings.trickCam = !settings.trickCam; sound.click() },
            MenuButton({ "КАМЕРА: " + CAM_NAMES[settings.camMode.coerceIn(0, 2)] }) {
                settings.camMode = (settings.camMode + 1) % 3; renderer.chase.mode = settings.camMode; sound.click()
            },
            MenuButton({ "ВІБРАЦІЯ: " + if (settings.vibration) "УВІМК." else "ВИМК." }) { settings.vibration = !settings.vibration; sound.click() },
            MenuButton({ "НАЗАД" }) { sound.back(); buildMainMenu() },
        )
    }

    private fun rebuildMenuRace() {
        menuRace = Race(track, track.def.laps, seed = 11L, playerVehicle = Vehicle.values()[settings.vehicle.coerceIn(0, 1)])
    }

    // garage showroom camera
    private var showAngle = 2.3f
    private var showDist = 7f
    private var dragX = -1f

    private fun buildGarage() {
        screen = Screen.GARAGE
        rebuildMenuRace()
        menuButtons = ArrayList()
        for (part in Part.values()) menuButtons.add(MenuButton({ part.label }) {
            if (progress.buy(part)) {
                sound.lap(true); garageFlash = 0.6f
                if (progress.fullyTuned && progress.unlock(Achievement.TUNED)) popup("ДОСЯГНЕННЯ: " + Achievement.TUNED.title, GOLD, 2.5f, 1.4f)
            } else sound.back()
        })
        menuButtons.add(MenuButton({ Vehicle.values()[settings.vehicle.coerceIn(0, 1)].label }) {
            settings.vehicle = (settings.vehicle + 1) % Vehicle.values().size; sound.click(); rebuildMenuRace()
        })
        menuButtons.add(MenuButton({ "КОЛІР" }) {
            settings.color = (settings.color + 1) % unlockedColors; sound.click()
            renderer.setPlayerColor(PALETTE[settings.color], SUITS[settings.suit.coerceIn(0, SUITS.size - 1)])
        })
        menuButtons.add(MenuButton({ "КОСТЮМ" }) {
            settings.suit = (settings.suit + 1) % SUITS.size; sound.click()
            renderer.setPlayerColor(PALETTE[settings.color.coerceIn(0, PALETTE.size - 1)], SUITS[settings.suit])
        })
        menuButtons.add(MenuButton({ "-" }) { showDist = min(11f, showDist + 1f); sound.click() })
        menuButtons.add(MenuButton({ "+" }) { showDist = max(3.5f, showDist - 1f); sound.click() })
        menuButtons.add(MenuButton({ "НАЗАД" }) { sound.back(); buildMainMenu() })
    }

    /** Bars for the machine as tuned: top speed, acceleration, handling, tricks (0..1). */
    private fun machineStats(): FloatArray {
        val v = Vehicle.values()[settings.vehicle.coerceIn(0, 1)]
        val u = progress.upgrades()
        fun n(x: Float, lo: Float, hi: Float) = ((x - lo) / (hi - lo)).coerceIn(0.05f, 1f)
        return floatArrayOf(
            n(v.vmax * u.vmax, 0.85f, 1.1f),
            n(v.accel * u.accel, 0.8f, 1.35f),
            n((v.turn * 0.5f + v.grip * 0.5f) * u.grip, 0.8f, 1.45f),
            n(v.trick * u.trick, 0.8f, 1.45f),
        )
    }

    private var helpPage = 0
    private var tip = ""

    private fun buildHelp() {
        screen = Screen.HELP
        menuButtons = arrayListOf(
            MenuButton({ "<" }) { sound.click(); helpPage = (helpPage + HELP.size - 1) % HELP.size },
            MenuButton({ ">" }) { sound.click(); helpPage = (helpPage + 1) % HELP.size },
            MenuButton({ "НАЗАД" }) { sound.back(); buildMainMenu() },
        )
    }

    private fun drawHelp() {
        val (title, lines) = HELP[helpPage]
        val t = ts(2f)
        font.drawShadow(batch, "ЯК ГРАТИ", sw / 2f - font.width("ЯК ГРАТИ", t) / 2f, sh * 0.89f, t, WHITE)
        val pw = min(sw - sh * 0.1f, sh * 1.55f); val px = (sw - pw) / 2f
        val top = sh * 0.80f; val bottom = sh * 0.17f
        font.round(batch, px, bottom, pw, top - bottom, sh * 0.03f, PANEL)
        val s = ts(1.0f)
        font.drawShadow(batch, title, px + s * 8, top - s * 6 - font.height(s * 1.5f), s * 1.5f, GOLD)
        font.drawRight(batch, "${helpPage + 1} / ${HELP.size}", px + pw - s * 8, top - s * 6 - font.height(s), s, GREY)
        var y = top - s * 14 - font.height(s * 1.5f) - font.height(s)
        val line = (top - bottom - s * 30) / 6.5f
        for (l in lines) {
            font.round(batch, px + s * 8, y + font.height(s) * 0.3f, s * 2.2f, s * 2.2f, s * 1.1f, CYAN)
            font.draw(batch, l, px + s * 14, y, s, WHITE)
            y -= line
        }
    }

    private fun buildAchievements() {
        screen = Screen.ACHIEVEMENTS
        menuButtons = arrayListOf(MenuButton({ "НАЗАД" }) { sound.back(); buildMainMenu() })
    }

    private fun drawCoins(x: Float, y: Float, sc: Float) {
        val txt = progress.coins.toString()
        val d = font.height(sc) * 1.25f
        val w = font.width(txt, sc)
        font.round(batch, x - w - d - sc * 4f - 2f, y - d * 0.12f - 2f, d + 4f, d + 4f, d / 2f + 2f, Color(0.55f, 0.35f, 0.05f, 1f))
        font.round(batch, x - w - d - sc * 4f, y - d * 0.12f, d, d, d / 2f, GOLD)
        font.drawShadow(batch, txt, x - w, y, sc, GOLD)
    }

    private fun drawGarage() {
        val title = ts(2f)
        val m = sh * 0.04f
        font.drawShadow(batch, "ГАРАЖ", m, sh * 0.88f, title, WHITE)
        drawCoins(sw - sh * 0.06f, sh * 0.89f, ts(1.5f))
        font.drawShadow(batch, "ТОРКНИСЬ ДЕТАЛІ, ЩОБ КУПИТИ. ТЮНІНГ ДІЄ НА ОБИДВІ МАШИНИ", m, sh * 0.83f, ts(0.75f), CYAN)
        // stats of the machine as tuned
        val st = machineStats()
        val names = arrayOf("ШВИДКІСТЬ", "РОЗГІН", "КЕРОВАНІСТЬ", "ТРЮКИ")
        val px = sw * 0.5f; val pw = sw - px - m - sh * 0.12f
        val sc = ts(0.8f)
        var y = sh * 0.78f
        font.round(batch, px, y - sh * 0.215f, pw, sh * 0.25f, sh * 0.02f, Color(0.04f, 0.09f, 0.18f, 0.55f))
        y -= sh * 0.005f
        for (i in names.indices) {
            font.draw(batch, names[i], px + sh * 0.02f, y - font.height(sc), sc, GREY)
            val bx = px + pw * 0.42f; val bw = pw * 0.54f; val bh = sh * 0.022f
            val by = y - font.height(sc) - bh * 0.1f
            font.round(batch, bx, by, bw, bh, bh / 2f, Color(1f, 1f, 1f, 0.15f))
            font.round(batch, bx, by, max(bh, bw * st[i]), bh, bh / 2f, if (i == 0) ORANGE else if (i == 3) Color(0.75f, 0.45f, 1f, 1f) else CYAN)
            y -= sh * 0.052f
        }
        font.drawShadow(batch, "ПОТЯГНИ ПАЛЬЦЕМ - ПОВЕРНУТИ.  + / - НАБЛИЗИТИ", px, sh * 0.155f, ts(0.7f), Color(1f, 1f, 1f, 0.8f))
        if (garageFlash > 0f) garageFlash -= Gdx.graphics.deltaTime
    }

    private fun drawPartCard(b: MenuButton, part: Part) {
        val lvl = progress.level(part)
        val price = progress.price(part)
        val afford = lvl < Part.MAX && progress.coins >= price
        val rad = sh * 0.025f
        font.round(batch, b.x - 3, b.y - 3, b.w + 6, b.h + 6, rad + 3, if (afford) GOLD else Color(0.7f, 0.9f, 1f, 0.6f))
        font.round(batch, b.x, b.y, b.w, b.h, rad, PANEL)
        val s = ts(1.25f) * (b.h / (sh * 0.24f)).coerceIn(0.7f, 1f)
        val pad = b.h * 0.12f
        font.draw(batch, part.label, b.x + pad, b.y + b.h - pad - font.height(s), s, WHITE)
        font.drawRight(batch, "РІВЕНЬ $lvl/${Part.MAX}", b.x + b.w - pad, b.y + b.h - pad - font.height(s * 0.8f), s * 0.8f, GREY)
        font.draw(batch, part.desc, b.x + pad, b.y + b.h * 0.56f - font.height(s * 0.7f) / 2f, s * 0.7f, CYAN)
        // level bar
        val segW = (b.w * 0.55f - pad) / Part.MAX
        val by = b.y + pad; val bh = b.h * 0.16f
        for (i in 0 until Part.MAX) {
            val c = if (i < lvl) ORANGE else Color(1f, 1f, 1f, 0.15f)
            font.round(batch, b.x + pad + i * segW, by, segW - sh * 0.008f, bh, bh * 0.3f, c)
        }
        val label = if (lvl >= Part.MAX) "МАКС" else "КУПИТИ $price"
        font.drawRight(batch, label, b.x + b.w - pad, by + (bh - font.height(s * 0.9f)) / 2f, s * 0.9f, if (lvl >= Part.MAX) GOLD else if (afford) WHITE else RED)
    }

    private fun drawAchievements() {
        val title = ts(2f)
        font.drawShadow(batch, "ДОСЯГНЕННЯ", sw / 2f - font.width("ДОСЯГНЕННЯ", title) / 2f, sh * 0.9f, title, WHITE)
        drawCoins(sw - sh * 0.06f, sh * 0.91f, ts(1.5f))
        val all = Achievement.values()
        font.drawCentered(batch, "ОТРИМАНО: ${progress.unlockedCount} / ${all.size}", sw / 2f, sh * 0.82f, ts(1f), CYAN)
        val rows = (all.size + 1) / 2
        val gap = sh * 0.012f
        val top = sh * 0.79f; val bottom = sh * 0.14f
        val rh = (top - bottom - gap * (rows - 1)) / rows
        val cw = min(sh * 0.95f, (sw - gap * 3f) / 2f)
        val left = (sw - cw * 2f - gap) / 2f
        val s = ts(0.95f)
        for ((i, a) in all.withIndex()) {
            val got = progress.has(a)
            val x = left + (i % 2) * (cw + gap); val y = top - (i / 2 + 1) * rh - (i / 2) * gap
            font.round(batch, x, y, cw, rh, rh * 0.25f, if (got) Color(0.16f, 0.32f, 0.12f, 0.85f) else PANEL)
            val ic = rh * 0.62f
            font.round(batch, x + rh * 0.19f, y + rh * 0.19f, ic, ic, ic / 2f, if (got) GOLD else Color(1f, 1f, 1f, 0.15f))
            if (got) font.drawCentered(batch, "+", x + rh * 0.19f + ic / 2f, y + (rh - font.height(s)) / 2f, s, Color(0.3f, 0.2f, 0f, 1f))
            val tx = x + rh * 0.19f * 2f + ic
            font.draw(batch, a.title, tx, y + rh * 0.55f, s, if (got) GOLD else WHITE)
            font.draw(batch, a.desc, tx, y + rh * 0.14f, s * 0.72f, GREY)
            font.drawRight(batch, "+" + a.reward, x + cw - rh * 0.2f, y + rh * 0.55f, s, if (got) GREY else GOLD)
        }
    }

    private fun achieve(a: Achievement) {
        if (!progress.unlock(a)) return
        val msg = "ДОСЯГНЕННЯ: " + a.title + "  +" + a.reward
        if (screen == Screen.RESULTS) achMsgs.add(msg) else { popup(msg, GOLD, 2.6f, 1.3f); sound.lap(true) }
    }

    private fun buildRecords() {
        screen = Screen.RECORDS
        menuButtons = arrayListOf(
            MenuButton({ "ТРАСА: " + TrackDefs.ALL[recordsIdx].name }) { sound.click(); recordsIdx = (recordsIdx + 1) % TrackDefs.ALL.size },
            MenuButton({ "НАЗАД" }) { sound.back(); buildMainMenu() },
        )
    }

    private fun layoutMenuButtons(top: Float, bw: Float, bh: Float, gap: Float, bottomAlign: Boolean = false) {
        var y = top
        for (b in menuButtons) {
            b.w = bw; b.h = bh; b.x = (sw - bw) / 2f; b.y = y - bh
            y -= bh + gap
        }
        if (bottomAlign && menuButtons.isNotEmpty()) {
            val b = menuButtons.last()
            b.y = sh * 0.05f
        }
    }

    private fun touchPoint(): Pair<Float, Float>? {
        if (Gdx.input.justTouched()) return Pair(Gdx.input.x.toFloat(), sh - Gdx.input.y.toFloat())
        return null
    }

    private fun updateMenu(dt: Float) {
        sound.musicMode = 1
        menuAngle += dt * 0.18f
        val mr = menuRace!!
        if (screen == Screen.GARAGE) {
            // showroom: close orbit around the player's machine; drag to turn it, +/- to zoom
            if (Gdx.input.isTouched && Gdx.input.x > sw * 0.47f) {
                val x = Gdx.input.x.toFloat()
                if (dragX >= 0f) showAngle += (x - dragX) * 0.008f
                dragX = x
            } else { dragX = -1f; showAngle += dt * 0.15f }
            val p = mr.player
            val a = p.heading + showAngle
            // the machine sits on the right half of the screen: aim the camera a little to its left
            val side = a + 1.5708f
            val off = showDist * 0.33f
            renderer.chase.pos.set(p.x + cos(a) * showDist + cos(side) * off, p.y + 0.9f + showDist * 0.16f, p.z + sin(a) * showDist + sin(side) * off)
            renderer.chase.look.set(p.x + cos(side) * off, p.y + 0.95f, p.z + sin(side) * off)
            renderer.chase.fov = 42f
            val g = track.heightAt(renderer.chase.pos.x, renderer.chase.pos.z) + 0.4f
            if (renderer.chase.pos.y < g) renderer.chase.pos.y = g
        } else {
            // camera orbits the starting grid
            val cs = track.length - 20f
            val cx = track.xAt(cs, 0f); val cz = track.zAt(cs, 0f); val cy = track.heightAt(cx, cz)
            val rad = 20f
            renderer.chase.pos.set(cx + cos(menuAngle) * rad, cy + 7f, cz + sin(menuAngle) * rad)
            renderer.chase.look.set(cx, cy + 1.2f, cz)
            renderer.chase.fov = 58f
        }
        renderer.cam.position.set(renderer.chase.pos)
        renderer.updateParticles(dt, mr)
        renderer.render(mr, sw, sh, time)

        beginUi()
        val s = ts(1f)
        when (screen) {
            Screen.MENU -> {
                val title = ts(2.2f)
                val ty = sh * 0.90f - font.height(title)
                font.drawShadow(batch, "SNOWDRIFT", sw / 2f - font.width("SNOWDRIFT", title) / 2f, ty, title, WHITE)
                val ry = ty - font.height(title * 1.5f) - title * 3f
                font.drawShadow(batch, "RUSH", sw / 2f - font.width("RUSH", title * 1.5f) / 2f, ry, title * 1.5f, ORANGE)
                font.drawShadow(batch, "ГОНКИ НА СНІГОХОДАХ", sw / 2f - font.width("ГОНКИ НА СНІГОХОДАХ", s * 1.3f) / 2f, ry - s * 12f, s * 1.3f, CYAN)
                // two columns: race / championship, garage / achievements, settings / records
                val bw = min(sh * 0.62f, sw * 0.42f); val bh = sh * 0.095f; val gap = sh * 0.02f
                val mbh = sh * 0.085f; val mgap = sh * 0.017f
                for ((i, b) in menuButtons.withIndex()) {
                    b.w = bw; b.h = mbh
                    b.x = if (i == menuButtons.size - 1 && menuButtons.size % 2 == 1) (sw - bw) / 2f else sw / 2f - bw - gap / 2f + (i % 2) * (bw + gap)
                    b.y = sh * 0.53f - (i / 2 + 1) * mbh - (i / 2) * mgap
                }
                drawCoins(sw - sh * 0.06f, sh * 0.9f, ts(1.5f))
            }
            Screen.GARAGE -> {
                drawGarage()
                val gap = sh * 0.018f
                val m = sh * 0.04f
                val cw = min(sw * 0.44f, sh * 0.95f); val ch = sh * 0.155f
                val np = Part.values().size
                val rightX = sw * 0.5f
                val rw = sw - rightX - m
                for ((i, b) in menuButtons.withIndex()) {
                    when {
                        i < np -> { b.w = cw; b.h = ch; b.x = m; b.y = sh * 0.81f - (i + 1) * ch - i * gap }
                        i in np..np + 2 -> {           // vehicle, colour, suit
                            val w3 = (rw - gap * 2f) / 3f
                            b.w = w3; b.h = sh * 0.1f; b.x = rightX + (i - np) * (w3 + gap); b.y = sh * 0.035f
                        }
                        i == np + 3 || i == np + 4 -> { // zoom - / +
                            b.w = sh * 0.1f; b.h = sh * 0.1f; b.x = sw - m - b.w; b.y = sh * 0.2f + (i - np - 3) * (b.h + gap)
                        }
                        else -> { b.w = cw; b.h = sh * 0.09f; b.x = m; b.y = sh * 0.035f }
                    }
                }
            }
            Screen.HELP -> {
                drawHelp()
                val bh = sh * 0.09f
                menuButtons[0].apply { w = sh * 0.14f; h = bh; x = sw / 2f - sh * 0.25f - sh * 0.17f; y = sh * 0.04f }
                menuButtons[2].apply { w = sh * 0.5f; h = bh; x = (sw - sh * 0.5f) / 2f; y = sh * 0.04f }
                menuButtons[1].apply { w = sh * 0.14f; h = bh; x = sw / 2f + sh * 0.25f + sh * 0.03f; y = sh * 0.04f }
            }
            Screen.ACHIEVEMENTS -> {
                drawAchievements()
                val b = menuButtons.last(); b.w = sh * 0.5f; b.h = sh * 0.09f; b.x = (sw - b.w) / 2f; b.y = sh * 0.025f
            }
            Screen.TRACKS -> {
                font.drawShadow(batch, "ОБЕРІТЬ ТРАСУ", sw / 2f - font.width("ОБЕРІТЬ ТРАСУ", ts(1.7f)) / 2f, sh * 0.895f, ts(1.7f), WHITE)
                // grid of tracks (2 columns), then vehicle + colour, back button at the bottom
                val nt = TrackDefs.ALL.size
                val rows = (nt + 1) / 2
                val gap = sh * 0.02f
                val cw = min(sh * 0.9f, (sw - gap * 3f) / 2f)
                val ch = sh * 0.148f
                val left = (sw - (cw * 2f + gap)) / 2f
                val top = sh * 0.84f
                val rowY = top - rows * ch - (rows - 1) * gap
                for ((i, b) in menuButtons.withIndex()) {
                    when {
                        i < nt -> {
                            val row = i / 2; val col = i % 2
                            b.w = cw; b.h = ch
                            b.x = if (i == nt - 1 && nt % 2 == 1) (sw - cw) / 2f else left + col * (cw + gap)
                            b.y = top - (row + 1) * ch - row * gap
                        }
                        i in nt..nt + 3 -> {
                            val w4 = (cw * 2f + gap - gap * 3f) / 4f
                            b.w = w4; b.h = sh * 0.105f; b.x = left + (i - nt) * (w4 + gap); b.y = rowY - gap - b.h
                        }
                        else -> { b.w = sh * 0.5f; b.h = sh * 0.08f; b.x = (sw - b.w) / 2f; b.y = sh * 0.02f }
                    }
                }
            }
            Screen.SETTINGS -> {
                font.drawShadow(batch, "НАЛАШТУВАННЯ", sw / 2f - font.width("НАЛАШТУВАННЯ", ts(2f)) / 2f, sh * 0.88f, ts(2f), WHITE)
                // two columns of options, back button centred at the bottom
                val bw = min(sh * 0.82f, sw * 0.44f); val bh = sh * 0.078f; val gap = sh * 0.016f
                for ((i, b) in menuButtons.withIndex()) {
                    if (i == menuButtons.size - 1) { b.w = sh * 0.5f; b.h = sh * 0.09f; b.x = (sw - b.w) / 2f; b.y = sh * 0.03f; continue }
                    val row = i / 2; val col = i % 2
                    b.w = bw; b.h = bh
                    b.x = sw / 2f - bw - gap / 2f + col * (bw + gap)
                    b.y = sh * 0.80f - (row + 1) * bh - row * gap
                }
            }
            Screen.RECORDS -> {
                drawRecords()
                layoutMenuButtons(sh * 0.3f, sh * 0.62f, sh * 0.09f, sh * 0.02f, true)
                menuButtons.last().w = sh * 0.5f; menuButtons.last().x = (sw - sh * 0.5f) / 2f
            }
            else -> {}
        }
        val tp = touchPoint()
        for (b in menuButtons) {
            val hot = tp != null && tp.first >= b.x && tp.first <= b.x + b.w && tp.second >= b.y && tp.second <= b.y + b.h
            val ti = menuButtons.indexOf(b)
            if (screen == Screen.GARAGE && ti < Part.values().size) drawPartCard(b, Part.values()[ti])
            else if (screen == Screen.GARAGE && ti == Part.values().size) drawVehicleCard(b)
            else if (screen == Screen.GARAGE && ti == Part.values().size + 1) drawColorCard(b)
            else if (screen == Screen.GARAGE && ti == Part.values().size + 2) drawSuitCard(b) else if (screen == Screen.TRACKS && ti < TrackDefs.ALL.size) drawTrackCard(b, ti) else if (screen == Screen.TRACKS && ti == TrackDefs.ALL.size) drawModeCard(b) else if (screen == Screen.TRACKS && ti == TrackDefs.ALL.size + 1) drawVehicleCard(b) else if (screen == Screen.TRACKS && ti == TrackDefs.ALL.size + 2) drawColorCard(b) else if (screen == Screen.TRACKS && ti == TrackDefs.ALL.size + 3) drawSuitCard(b) else drawMenuButton(b)
            if (hot) { b.action(); break }
        }
        if (Gdx.input.isKeyJustPressed(Input.Keys.BACK) && screen != Screen.MENU) { sound.back(); buildMainMenu() }
        if (Gdx.input.isKeyJustPressed(Input.Keys.ENTER) && screen == Screen.MENU) { startRace() }
        font.drawRight(batch, "V1.6", sw - s * 4f, s * 3f, s, Color(1f, 1f, 1f, 0.5f))
        endUi()
    }

    private fun drawTrackCard(b: MenuButton, i: Int) {
        val def = TrackDefs.ALL[i]
        val s = ts(1.22f)
        val sel = i == trackIdx
        val rad = sh * 0.025f
        font.round(batch, b.x - 3, b.y - 3, b.w + 6, b.h + 6, rad + 3, if (sel) GOLD else Color(0.7f, 0.9f, 1f, 0.7f))
        font.round(batch, b.x, b.y, b.w, b.h, rad, PANEL)
        val pad = b.h * 0.12f
        font.draw(batch, def.name, b.x + pad, b.y + b.h - pad - font.height(s), s, WHITE)
        font.draw(batch, def.desc, b.x + pad, b.y + b.h * 0.5f - font.height(s * 0.75f) / 2f, s * 0.75f, CYAN)
        val rec = recs[i]
        font.draw(batch, "КРАЩЕ " + formatTime(rec.bestLap) + "  ${def.laps} КОЛА", b.x + pad, b.y + pad, s * 0.75f, GOLD)
        val big = def.rampK.maxOrNull() ?: 1f
        val jump = "СТРИБКИ: " + "*".repeat(((big - 0.5f) * 1.6f).toInt().coerceIn(1, 5))
        font.drawRight(batch, jump, b.x + b.w - pad, b.y + pad, s * 0.75f, ORANGE)
    }

    private fun cardFrame(b: MenuButton) {
        val rad = sh * 0.025f
        font.round(batch, b.x - 3, b.y - 3, b.w + 6, b.h + 6, rad + 3, ORANGE)
        font.round(batch, b.x, b.y, b.w, b.h, rad, PANEL)
    }

    private fun drawModeCard(b: MenuButton) {
        val m = Mode.values()[settings.mode.coerceIn(0, Mode.values().size - 1)]
        val s = ts(1.05f)
        cardFrame(b)
        val pad = b.h * 0.15f
        font.draw(batch, "РЕЖИМ", b.x + pad, b.y + b.h - pad - font.height(s), s * 0.85f, GREY)
        font.draw(batch, m.label, b.x + pad, b.y + pad, s * 1.15f, GOLD)
    }

    private fun drawVehicleCard(b: MenuButton) {
        val v = Vehicle.values()[settings.vehicle.coerceIn(0, 1)]
        val s = ts(1.05f)
        cardFrame(b)
        val pad = b.h * 0.15f
        font.draw(batch, "ТЕХНІКА", b.x + pad, b.y + b.h - pad - font.height(s), s * 0.85f, GREY)
        font.draw(batch, v.label, b.x + pad, b.y + pad, s * 1.15f, WHITE)
    }

    private fun swatch(b: MenuButton, c: Int): Float {
        val pad = b.h * 0.15f
        val sz = b.h - pad * 2f
        font.round(batch, b.x + pad - 2, b.y + pad - 2, sz + 4, sz + 4, sz * 0.3f, WHITE)
        font.round(batch, b.x + pad, b.y + pad, sz, sz, sz * 0.28f, Color(((c shr 16) and 255) / 255f, ((c shr 8) and 255) / 255f, (c and 255) / 255f, 1f))
        return b.x + pad * 2f + sz
    }

    private fun drawColorCard(b: MenuButton) {
        val ci = settings.color.coerceIn(0, PALETTE.size - 1)
        val s = ts(1.05f)
        cardFrame(b)
        val tx = swatch(b, PALETTE[ci])
        val pad = b.h * 0.15f
        val open = unlockedColors
        val lbl = "КОЛІР $open/${PALETTE.size}"
        font.draw(batch, lbl, tx, b.y + b.h - pad - font.height(s), min(s * 0.85f, (b.x + b.w - pad - tx) / font.width(lbl, 1f)), GREY)
        val avail = b.x + b.w - pad - tx
        font.draw(batch, PALETTE_NAMES[ci], tx, b.y + pad, min(s, s * avail / font.width(PALETTE_NAMES[ci], s)), WHITE)
    }

    private fun drawSuitCard(b: MenuButton) {
        val ci = settings.suit.coerceIn(0, SUITS.size - 1)
        val s = ts(1.05f)
        cardFrame(b)
        val tx = swatch(b, SUITS[ci])
        val pad = b.h * 0.15f
        font.draw(batch, "КОСТЮМ", tx, b.y + b.h - pad - font.height(s), s * 0.85f, GREY)
        val avail = b.x + b.w - pad - tx
        font.draw(batch, SUIT_NAMES[ci], tx, b.y + pad, min(s, s * avail / font.width(SUIT_NAMES[ci], s)), WHITE)
    }

    private fun drawMenuButton(b: MenuButton) {
        val s = ts(1.4f)
        val rad = min(b.h * 0.3f, sh * 0.03f)
        font.round(batch, b.x - 3, b.y - 3, b.w + 6, b.h + 6, rad + 3, Color(0.7f, 0.9f, 1f, 0.7f))
        font.round(batch, b.x, b.y, b.w, b.h, rad, PANEL)
        val txt = b.label()
        font.drawCentered(batch, txt, b.x + b.w / 2f, b.y + (b.h - font.height(s)) / 2f, s, WHITE)
    }

    private fun drawRecords() {
        val s = ts(1.3f)
        val title = ts(2f)
        font.drawShadow(batch, "РЕКОРДИ", sw / 2f - font.width("РЕКОРДИ", title) / 2f, sh * 0.88f, title, WHITE)
        val px = sw * 0.5f - sh * 0.5f; val pw = sh * 1.0f
        font.round(batch, px, sh * 0.32f, pw, sh * 0.52f, sh * 0.03f, PANEL)
        var y = sh * 0.78f
        val line = s * 11f
        font.draw(batch, "НАЙКРАЩЕ КОЛО", px + s * 6, y, s, GREY); font.drawRight(batch, formatTime(records.bestLap), px + pw - s * 6, y, s, GOLD); y -= line
        font.draw(batch, "НАЙКРАЩА ГОНКА", px + s * 6, y, s, GREY); font.drawRight(batch, formatTime(records.bestRace), px + pw - s * 6, y, s, GOLD); y -= line
        font.draw(batch, "РЕКОРД ТРЮКІВ", px + s * 6, y, s, GREY); font.drawRight(batch, records.bestTricks.toString(), px + pw - s * 6, y, s, GOLD); y -= line
        font.draw(batch, "ЧЕМПІОНАТІВ ВИГРАНО", px + s * 6, y, s, GREY); font.drawRight(batch, recs[0].champs.toString(), px + pw - s * 6, y, s, GOLD); y -= line
        font.draw(batch, "ГОНОК / ПЕРЕМОГ", px + s * 6, y, s, GREY); font.drawRight(batch, "${records.races} / ${records.wins}", px + pw - s * 6, y, s, GOLD); y -= line
        font.draw(batch, "РЕКОРД ТРЮК-АТАКИ", px + s * 6, y, s, GREY); font.drawRight(batch, records.trickAttackBest.toString(), px + pw - s * 6, y, s, GOLD); y -= line
        font.draw(batch, "ПЕРЕМОГ У ВИБУВАННІ", px + s * 6, y, s, GREY); font.drawRight(batch, records.elimWins.toString(), px + pw - s * 6, y, s, GOLD); y -= line * 1.4f
        font.draw(batch, "ТОП ГОНОК", px + s * 6, y, s, CYAN); y -= line
        val top = records.top()
        if (top.isEmpty()) font.draw(batch, "ПОКИ ПОРОЖНЬО", px + s * 6, y, s, GREY)
        for ((i, e) in top.withIndex()) {
            font.draw(batch, "${i + 1}. ${formatTime(e.time)}", px + s * 6, y, s, WHITE)
            font.drawRight(batch, "МІСЦЕ ${e.place}  ТРЮКИ ${e.tricks}", px + pw - s * 6, y, s, GREY)
            y -= line * 0.95f
        }
    }

    // ================================================================================================
    // Race
    // ================================================================================================
    private fun startRace() {
        mode = if (champ != null) Mode.RACE else Mode.values()[settings.mode.coerceIn(0, Mode.values().size - 1)]
        val laps = if (mode == Mode.ELIMINATION || mode == Mode.TRICK_ATTACK) 99 else track.def.laps
        val r = Race(track, laps, playerVehicle = Vehicle.values()[settings.vehicle.coerceIn(0, 1)], difficulty = settings.difficulty, mode = mode)
        newTaBest = false
        renderer.tod = champ?.let { TimeOfDay.values()[it.round % 3] } ?: TimeOfDay.values()[settings.tod.coerceIn(0, 2)]
        if (track.def.night) renderer.tod = TimeOfDay.NIGHT
        renderer.aurora = if (track.def.night) 1f else 0f
        r.events = this
        tip = TIPS[(Math.random() * TIPS.size).toInt().coerceIn(0, TIPS.size - 1)]
        r.player.up = progress.upgrades()
        progress.markVisited(trackIdx)
        race = r
        bot = null
        r.ghost = if ((settings.ghost || mode == Mode.TIME_TRIAL) && champ == null && (mode == Mode.RACE || mode == Mode.TIME_TRIAL)) records.loadGhost() else null
        renderer.ghostVisible = settings.ghost
        r.fauna.onEvent = { a, k ->
            val dx = a.x - r.player.x; val dz = a.z - r.player.z
            val vol = (1f - Math.sqrt((dx * dx + dz * dz).toDouble()).toFloat() / 140f).coerceIn(0f, 1f)
            if (vol > 0.05f) when (k) { 0 -> sound.howl(vol); 1 -> sound.bark(vol); 2 -> sound.squeak(vol); else -> sound.growl(vol) }
        }
        paused = false
        results = null; outcome = null; resultSubmitted = false; unlockMsg = null; achMsgs.clear(); earned = 0
        freezeT = -1f; freezeUsed = false; replay = null
        popups.clear()
        steerSmooth = 0f
        lastCountShown = 0
        finishPlace = 0
        wasAir = false
        renderer.chase.snapTo(r.player)
        screen = Screen.RACE
        menuButtons.clear()
    }

    private fun readInput(r: Race) {
        val inp = r.input
        var steer = 0f; var gas = 0f; var brake = 0f; var turbo = false; var t1 = false; var t2 = false
        for (p in pads) p.down = false
        val h = sh.toFloat()
        val slop = h * 0.02f
        for (i in 0 until 5) {
            if (!Gdx.input.isTouched(i)) continue
            val px = Gdx.input.getX(i).toFloat(); val py = sh - Gdx.input.getY(i).toFloat()
            for (p in pads) {
                if (settings.tilt && (p.id == PAD_LEFT || p.id == PAD_RIGHT)) continue
                if (p.hit(px, py, slop)) p.down = true
            }
        }
        if (!settings.tilt) {
            if (pads[PAD_LEFT].down) steer -= 1f
            if (pads[PAD_RIGHT].down) steer += 1f
        } else {
            val acc = Gdx.input.accelerometerY
            val rot = Gdx.input.rotation
            val sign = if (rot == 270) -1f else 1f
            steer = (acc * sign / (4.0f * floatArrayOf(1.4f, 1f, 0.7f)[settings.sensitivity.coerceIn(0, 2)])).let { if (abs(it) < 0.06f) 0f else it }.coerceIn(-1f, 1f)
        }
        gas = if (pads[PAD_GAS].down) 1f else 0f
        brake = if (pads[PAD_BRAKE].down) 1f else 0f
        turbo = pads[PAD_TURBO].down
        t1 = pads[PAD_TRICK1].down; t2 = pads[PAD_TRICK2].down
        // keyboard (desktop testing)
        val k = Gdx.input
        if (k.isKeyPressed(Input.Keys.LEFT) || k.isKeyPressed(Input.Keys.A)) steer -= 1f
        if (k.isKeyPressed(Input.Keys.RIGHT) || k.isKeyPressed(Input.Keys.D)) steer += 1f
        if (k.isKeyPressed(Input.Keys.UP) || k.isKeyPressed(Input.Keys.W)) gas = 1f
        if (k.isKeyPressed(Input.Keys.DOWN) || k.isKeyPressed(Input.Keys.S)) brake = 1f
        if (k.isKeyPressed(Input.Keys.SPACE) || k.isKeyPressed(Input.Keys.SHIFT_LEFT)) turbo = true
        if (k.isKeyPressed(Input.Keys.Z)) t1 = true
        if (k.isKeyPressed(Input.Keys.X)) t2 = true
        steer = steer.coerceIn(-1f, 1f)
        steerSmooth = approach(steerSmooth, steer, (if (steer == 0f) 7f else 5.5f) * floatArrayOf(0.65f, 1f, 1.45f)[settings.sensitivity.coerceIn(0, 2)] * Gdx.graphics.deltaTime)
        inp.steer = steerSmooth; inp.throttle = gas; inp.brake = brake; inp.turbo = turbo; inp.trick1 = t1; inp.trick2 = t2
    }

    private fun updateRace(dt: Float) {
        val r = race ?: return
        val tp = if (Gdx.input.justTouched()) Pair(Gdx.input.x.toFloat(), sh - Gdx.input.y.toFloat()) else null

        if (screen == Screen.RACE) {
            val pauseSize = sh * 0.09f
            val pauseX = sw - pauseSize - sh * 0.03f; val pauseY = sh - pauseSize - sh * 0.03f
            if (!paused && tp != null && tp.first >= pauseX - 10 && tp.second >= pauseY - 10) { setPaused(true) }
            val camX = pauseX - pauseSize - sh * 0.02f
            if (!paused && tp != null && tp.first >= camX - 6 && tp.first <= camX + pauseSize + 6 && tp.second >= pauseY - 10) {
                settings.camMode = (settings.camMode + 1) % 3; renderer.chase.mode = settings.camMode; sound.click()
                popup("КАМЕРА: " + CAM_NAMES[settings.camMode], WHITE, 1.2f, 1.2f)
            }
            if (Gdx.input.isKeyJustPressed(Input.Keys.BACK) || Gdx.input.isKeyJustPressed(Input.Keys.ESCAPE) || Gdx.input.isKeyJustPressed(Input.Keys.P)) setPaused(!paused)
        }
        if (!paused) {
            readInput(r)
            if (debugAutopilot && r.state != RaceState.COUNTDOWN && !r.player.finished) {
                val b = bot ?: AiDriver(track, r.player, 0.97f, 0.3f, 3L).also { bot = it }
                b.update(dt, 1f)
                r.input.steer = r.player.steer; r.input.throttle = r.player.throttle; r.input.brake = r.player.brake
                r.input.turbo = r.player.turbo
                if (!debugSteer.isNaN()) { r.input.steer = debugSteer; r.input.throttle = 1f; r.input.brake = 0f }
                val pl = r.player
                if (!pl.onGround && pl.airTime > 0.15f) { r.input.trick1 = pl.flipAcc < Tune.TWO_PI + 0.3f; r.input.trick2 = debugRoll && pl.airTime > 0.5f && pl.rollAcc < Tune.TWO_PI + 0.3f }
            }
            val rp = replay
            if (screen == Screen.RESULTS && rp != null) {
                replayT += dt
                if (replayT > rp.duration) replayT = replayStart
                rp.apply(replayT, r.sleds)
            } else if (freezeT >= 0f) {
                freezeT += dt
                if (freezeT >= freezeDur) freezeT = -1f
            } else {
                r.update(dt)
                if (screen == Screen.RACE && settings.trickCam) checkFreeze(r.player)
                if (screen == Screen.RACE && r.player.speed * 3.6f >= 180f) achieve(Achievement.SPEED)
            }
        }
        val p = r.player
        val frozen = freezeT >= 0f && screen == Screen.RACE
        renderer.hideRiderOf = if (screen == Screen.RACE && !frozen && renderer.chase.mode == 2) 0 else -1
        // camera
        if (screen == Screen.RESULTS) {
            replayCamera(p)
        } else if (frozen) {
            val u = (freezeT / freezeDur).coerceIn(0f, 1f)
            val e = u * u * (3f - 2f * u)
            val ang = freezeYaw + Tune.TWO_PI * e
            val rad = 6.5f
            renderer.chase.pos.set(p.x + cos(ang) * rad, p.y + 1.0f + 1.3f * sin(Tune.PI_F * u), p.z + sin(ang) * rad)
            renderer.chase.look.set(p.x, p.y + 0.7f, p.z)
            renderer.chase.fov = 52f
            val g = track.heightAt(renderer.chase.pos.x, renderer.chase.pos.z) + 0.6f
            if (renderer.chase.pos.y < g) renderer.chase.pos.y = g
        } else if (!debugCloseAngle.isNaN()) {
            val a = p.heading + debugCloseAngle
            renderer.chase.pos.set(p.x + cos(a) * 4.2f, p.y + 1.5f, p.z + sin(a) * 4.2f)
            renderer.chase.look.set(p.x, p.y + 0.8f, p.z)
            renderer.chase.fov = 50f
        } else if (debugCamAnimal != null) {
            val a = debugCamAnimal!!
            val c = cos(a.heading + 0.9f); val sn = sin(a.heading + 0.9f)
            renderer.chase.pos.set(a.x + c * debugCamDist, a.y + 1.6f, a.z + sn * debugCamDist)
            renderer.chase.look.set(a.x, a.y + 0.5f, a.z)
            renderer.chase.fov = 55f
        } else if (!paused) {
            renderer.chase.update(dt, p, p.crashed)
            fixCamera(p)
        }
        renderer.cam.position.set(renderer.chase.pos)
        if (!paused && !frozen) renderer.updateParticles(dt, r)
        // audio
        sound.engineActive = !paused && screen == Screen.RACE
        sound.enginePitch = (p.speed / Tune.TURBO_MAX_SPEED).coerceIn(0f, 1f)
        sound.engineLoad = if (p.crashed) 0f else if (r.state == RaceState.COUNTDOWN) (if (r.input.throttle > 0f) 1f else 0.2f) else r.input.throttle
        sound.turbo = p.turboActive
        sound.ambient = !paused
        sound.musicMode = if (screen == Screen.RACE && !paused) 2 else 1
        sound.windMul = renderer.weather.wind
        sound.ice = p.onGround && p.surface == Surface.ICE && p.speed > 8f
        sound.slide = if (p.onGround) max(p.slideAmount * min(1f, p.speed / 20f), p.powder * min(1f, p.speed / 25f) * 0.7f) else 0f

        // finish -> results
        if (r.state == RaceState.FINISHED && screen == Screen.RACE && r.resultTimer > 2.2f) enterResults(r)

        renderer.render(r, sw, sh, time)
        beginUi()
        if (screen == Screen.RACE) {
            if (frozen) drawFreezeOverlay() else drawHud(r, dt)
            if (paused) drawPause(tp)
        } else {
            drawResults(tp)
        }
        endUi()
    }

    private fun checkFreeze(p: Sled) {
        if (p.onGround) { freezeUsed = false; return }
        if (freezeUsed || p.airTime < 0.25f || p.crashed) return
        val prog = maxOf(p.flipAcc, p.rollAcc, p.spinAcc)
        // freeze once a trick is committed, but only when the machine is (nearly) upright again:
        // a half flip would otherwise always be captured upside down
        val upright = abs(wrapPi(p.pitch)) < 0.75f && abs(wrapPi(p.roll)) < 0.75f
        if ((prog >= Tune.TWO_PI * 0.5f && upright) || p.superPose > 0.9f) {
            freezeUsed = true
            freezeT = 0f
            val c = renderer.chase.pos
            freezeYaw = kotlin.math.atan2(c.z - p.z, c.x - p.x)
            freezeName = when {
                p.spinAcc >= p.flipAcc && p.spinAcc >= p.rollAcc && p.spinAcc > 0f -> "ГВИНТ"
                p.flipAcc >= p.rollAcc && p.flipAcc > 0f -> "САЛЬТО"
                p.rollAcc > 0f -> "БОЧКА"
                else -> "СУПЕРМЕН"
            }
            sound.trick()
        }
    }

    private fun drawFreezeOverlay() {
        val h = sh.toFloat(); val w = sw.toFloat()
        val bar = h * 0.1f
        val a = minOf(1f, freezeT * 5f, (freezeDur - freezeT) * 5f).coerceIn(0f, 1f)
        font.rect(batch, 0f, h - bar * a, w, bar, Color(0f, 0f, 0f, 0.92f))
        font.rect(batch, 0f, bar * a - bar, w, bar, Color(0f, 0f, 0f, 0.92f))
        val sc = ts(3.2f)
        font.drawShadow(batch, freezeName, w / 2f - font.width(freezeName, sc) / 2f, h * 0.72f, sc, Color(1f, 0.85f, 0.25f, a))
        val sm = ts(1.1f)
        font.drawShadow(batch, "СТОП-КАДР", w / 2f - font.width("СТОП-КАДР", sm) / 2f, h * 0.72f - sc * 2.5f, sm, Color(1f, 1f, 1f, a * 0.85f))
    }

    /** Broadcast-style replay cameras: chase, side tracking, head-on, high orbit. */
    private fun replayCamera(p: Sled) {
        val tt = replayT - replayStart
        val seg = (tt / 3f).toInt() % 4
        val c = cos(p.heading); val sn = sin(p.heading)
        val ch = renderer.chase
        when (seg) {
            0 -> { ch.pos.set(p.x - c * 6f, p.y + 1.6f, p.z - sn * 6f); ch.look.set(p.x + c * 4f, p.y + 0.8f, p.z + sn * 4f); ch.fov = 60f }
            1 -> { ch.pos.set(p.x - sn * 6.5f - c * 1.5f, p.y + 1.0f, p.z + c * 6.5f - sn * 1.5f); ch.look.set(p.x, p.y + 0.8f, p.z); ch.fov = 50f }
            2 -> { ch.pos.set(p.x + c * 9f, p.y + 1.3f, p.z + sn * 9f); ch.look.set(p.x, p.y + 0.7f, p.z); ch.fov = 45f }
            else -> { val a = tt * 0.5f; ch.pos.set(p.x + cos(a) * 11f, p.y + 6f, p.z + sin(a) * 11f); ch.look.set(p.x, p.y + 0.8f, p.z); ch.fov = 55f }
        }
        val g = track.heightAt(ch.pos.x, ch.pos.z) + 0.8f
        if (ch.pos.y < g) ch.pos.y = g
    }

    /** Keeps the chase camera out of tree crowns and above the snow. */
    private fun fixCamera(p: Sled) {
        val c = renderer.chase.pos
        var n = 0
        while (n < 8 && track.treeHit(c.x, c.z, 1.6f) != null) { c.x += (p.x - c.x) * 0.25f; c.z += (p.z - c.z) * 0.25f; n++ }
        val g = track.heightAt(c.x, c.z) + 1.1f
        if (c.y < g) c.y = g
    }

    private fun setPaused(v: Boolean) {
        paused = v
        sound.engineActive = !v
        if (v) {
            menuButtons = arrayListOf(
                MenuButton({ "ПРОДОВЖИТИ" }) { sound.click(); paused = false },
                MenuButton({ "ПОЧАТИ ЗНОВУ" }) { sound.click(); startRace() },
                MenuButton({ "ГОЛОВНЕ МЕНЮ" }) { sound.back(); goMenu() },
            )
        }
    }

    private fun goMenu() {
        renderer.tod = TimeOfDay.values()[settings.tod.coerceIn(0, 2)]
        race = null
        paused = false
        sound.engineActive = false
        screen = Screen.MENU
        buildMainMenu()
    }

    private fun enterResults(r: Race) {
        val rows = r.results()
        results = rows
        val me = rows.first { it.isPlayer }
        if (!resultSubmitted) {
            resultSubmitted = true
            val lapBest = if (r.player.bestLap == Float.MAX_VALUE) 0f else r.player.bestLap
            outcome = when (mode) {
                Mode.RACE -> records.submit(me.time, lapBest, r.player.trickScore, me.place)
                Mode.TIME_TRIAL -> records.submit(me.time, lapBest, r.player.trickScore, 1, countWin = false)
                else -> null
            }
            if (mode == Mode.TRICK_ATTACK && r.player.trickScore > records.trickAttackBest) { records.trickAttackBest = r.player.trickScore; newTaBest = true }
            if (mode == Mode.ELIMINATION && me.place == 1) records.elimWins = records.elimWins + 1
            if (!mode.solo && me.place <= 3) {
                val before = unlockedColors
                recs[0].podiums = recs[0].podiums + 1
                if (unlockedColors > before) unlockMsg = "ВІДКРИТО КОЛІР: " + PALETTE_NAMES[unlockedColors - 1]
            }
            screen = Screen.RESULTS
            earned = when (mode) {
                Mode.RACE -> progress.raceReward(me.place, r.player.trickScore, settings.difficulty)
                Mode.ELIMINATION -> (progress.raceReward(me.place, r.player.trickScore, settings.difficulty) * 1.2f).toInt()
                Mode.TIME_TRIAL -> 50 + (if (outcome?.newBestLap == true) 60 else 0) + r.player.trickScore / 40
                Mode.TRICK_ATTACK -> r.player.trickScore / 12
            }
            earned += r.coinsCollected
            progress.earn(earned)
            progress.countRace()
            val pl = r.player
            val vs = !mode.solo
            if (vs && me.place == 1) achieve(Achievement.FIRST_WIN)
            if (vs && me.place <= 3) achieve(Achievement.PODIUM)
            if (mode == Mode.ELIMINATION && me.place == 1) achieve(Achievement.LAST_ONE)
            if (mode == Mode.TRICK_ATTACK && pl.trickScore >= 8000) achieve(Achievement.TRICK_ATTACK)
            if (mode != Mode.TRICK_ATTACK && !(mode == Mode.ELIMINATION && me.place > 1) && pl.crashCount == 0) achieve(Achievement.CLEAN)
            if (pl.trickScore >= 1000) achieve(Achievement.TRICKS_1K)
            if (pl.trickScore >= 5000) achieve(Achievement.TRICKS_5K)
            if (vs && me.place == 1 && pl.type == Vehicle.BIKE) achieve(Achievement.BIKE_WIN)
            if (vs && me.place == 1 && settings.difficulty >= 2) achieve(Achievement.HARD_WIN)
            if (TrackDefs.ALL.indices.all { progress.visited(it) }) achieve(Achievement.ALL_TRACKS)
            if (r.coinsCollected >= 50) achieve(Achievement.COLLECTOR)
            if (progress.totalRaces >= 10) achieve(Achievement.RACES10)
            if (progress.totalRaces >= 50) achieve(Achievement.RACES50)
        }
        screen = Screen.RESULTS
        standings = false
        replay = r.replay.snapshot().also { replayStart = (it.duration - 9f).coerceAtLeast(0f); replayT = replayStart }
        showTable = true
        val c = champ
        if (c != null) {
            if (!c.applied) {
                c.applied = true
                for (row in rows) {
                    val idx = Race.NAMES.indexOf(row.name)
                    val gain = POINTS.getOrElse(row.place - 1) { 0 }
                    if (idx >= 0) { c.gain[idx] = gain; c.points[idx] += gain }
                }
            }
            menuButtons = arrayListOf(
                MenuButton({ if (showTable) "ПОВТОР" else "ТАБЛИЦЯ" }) { sound.click(); showTable = !showTable },
                MenuButton({ "ДАЛІ" }) { sound.click(); showStandings() },
                MenuButton({ "ГОЛОВНЕ МЕНЮ" }) { sound.back(); champ = null; goMenu() },
            )
        } else {
            menuButtons = arrayListOf(
                MenuButton({ if (showTable) "ПОВТОР" else "ТАБЛИЦЯ" }) { sound.click(); showTable = !showTable },
                MenuButton({ "ЩЕ РАЗ" }) { sound.click(); startRace() },
                MenuButton({ "ГОЛОВНЕ МЕНЮ" }) { sound.back(); goMenu() },
            )
        }
        sound.finish()
    }

    private fun showStandings() {
        val c = champ ?: return
        standings = true
        val last = c.round >= champTracks.size - 1
        if (last) {
            val best = c.points.indices.maxByOrNull { c.points[it] } ?: 0
            if (best == 0) { recs[0].champs = recs[0].champs + 1; achieve(Achievement.CHAMPION) }
            menuButtons = arrayListOf(MenuButton({ "ГОЛОВНЕ МЕНЮ" }) { sound.back(); champ = null; goMenu() })
        } else {
            menuButtons = arrayListOf(
                MenuButton({ "НАСТУПНА ГОНКА" }) {
                    c.round++; c.applied = false; standings = false; chooseTrack(champTracks[c.round])
                },
                MenuButton({ "ГОЛОВНЕ МЕНЮ" }) { sound.back(); champ = null; goMenu() },
            )
        }
    }

    private fun drawStandings(tp: Pair<Float, Float>?) {
        val c = champ ?: return
        font.rect(batch, 0f, 0f, sw.toFloat(), sh.toFloat(), Color(0f, 0.02f, 0.06f, 0.6f))
        val last = c.round >= champTracks.size - 1
        val s = ts(1.35f)
        val t = ts(2.0f)
        val title = if (last) "ПІДСУМКИ ЧЕМПІОНАТУ" else "ЧЕМПІОНАТ: ГОНКА ${c.round + 1} З ${champTracks.size}"
        font.drawShadow(batch, title, sw / 2f - font.width(title, t) / 2f, sh * 0.89f, t, GOLD)
        val order = c.points.indices.sortedByDescending { c.points[it] }
        val pw = sh * 1.05f; val px = (sw - pw) / 2f
        val line = s * 11f
        val top = sh * 0.80f
        font.round(batch, px, top - line * 7.4f, pw, line * 7.7f, sh * 0.03f, PANEL)
        var y = top - line * 0.2f
        font.draw(batch, "#", px + s * 6, y, s, GREY); font.draw(batch, "ГОНЩИК", px + s * 22, y, s, GREY)
        font.drawRight(batch, "ЗА ГОНКУ", px + pw * 0.68f, y, s, GREY); font.drawRight(batch, "РАЗОМ", px + pw - s * 6, y, s, GREY)
        y -= line * 1.1f
        for ((i, idx) in order.withIndex()) {
            val me = idx == 0
            val col = if (me) GOLD else WHITE
            if (me) font.round(batch, px + 6, y - s * 2, pw - 12, line, line * 0.3f, Color(0.3f, 0.5f, 0.9f, 0.45f))
            font.draw(batch, "${i + 1}", px + s * 6, y, s, col)
            font.draw(batch, Race.NAMES[idx], px + s * 22, y, s, col)
            font.drawRight(batch, "+" + c.gain[idx], px + pw * 0.68f, y, s, col)
            font.drawRight(batch, c.points[idx].toString(), px + pw - s * 6, y, s, col)
            y -= line
        }
        if (last) {
            val champName = if (order[0] == 0) "ВИ ЧЕМПІОН!" else "ЧЕМПІОН: " + Race.NAMES[order[0]]
            font.drawCentered(batch, champName, sw / 2f, top - line * 8.8f, s * 1.5f, if ((time * 3).toInt() % 2 == 0) GOLD else WHITE)
        }
        val bw = sh * 0.55f; val bh = sh * 0.09f; val gap = sh * 0.03f
        var bx = (sw - (menuButtons.size * bw + (menuButtons.size - 1) * gap)) / 2f
        for (b in menuButtons) { b.w = bw; b.h = bh; b.x = bx; b.y = sh * 0.035f; bx += bw + gap }
        for (b in ArrayList(menuButtons)) {
            val hot = tp != null && tp.first >= b.x && tp.first <= b.x + b.w && tp.second >= b.y && tp.second <= b.y + b.h
            drawMenuButton(b)
            if (hot) { b.action(); break }
        }
    }

    // ---- HUD -----------------------------------------------------------------------------------------
    /** Round glassy touch button: soft shadow, tinted body, gloss, rim, icon and a small caption. */
    private fun drawPad(p: Pad, active: Boolean = true, big: Float = 2.6f, labelOverride: String? = null, meter: Float = -1f) {
        val dt = min(0.05f, Gdx.graphics.deltaTime)
        p.anim = approach(p.anim, if (p.down && active) 1f else 0f, dt * 14f)
        val k = if (active) 1f else 0.45f
        val base = when (p.id) {
            PAD_GAS -> floatArrayOf(0.15f, 0.85f, 0.4f)
            PAD_BRAKE -> floatArrayOf(1f, 0.28f, 0.22f)
            PAD_TURBO -> floatArrayOf(1f, 0.55f, 0.08f)
            PAD_TRICK1, PAD_TRICK2 -> floatArrayOf(0.7f, 0.4f, 1f)
            else -> floatArrayOf(0.35f, 0.7f, 1f)
        }
        val cx = p.x + p.w / 2f; val cy = p.y + p.h / 2f
        val d = p.w * (1f - 0.07f * p.anim)
        // drop shadow and press glow
        font.icon(batch, "shade", cx, cy - d * 0.05f, d * 1.2f, Color(0f, 0.02f, 0.06f, 0.38f * k))
        if (p.anim > 0.01f) font.icon(batch, "shade", cx, cy, d * 1.5f, Color(base[0], base[1], base[2], 0.55f * p.anim))
        // body: dark glass tinted with the button colour
        val m = 0.35f + 0.4f * p.anim
        font.icon(batch, "btn", cx, cy, d, Color(0.03f + base[0] * m, 0.05f + base[1] * m, 0.1f + base[2] * m, (0.5f + 0.3f * p.anim) * k))
        font.icon(batch, "gloss", cx, cy, d * 0.98f, Color(1f, 1f, 1f, 0.42f * k))
        font.icon(batch, "ring", cx, cy, d, Color(0.75f + base[0] * 0.25f, 0.75f + base[1] * 0.25f, 0.75f + base[2] * 0.25f, (0.55f + 0.45f * p.anim) * k))
        if (meter >= 0f) {
            // segmented turbo gauge around the rim, filling clockwise from the top
            val segs = 28
            val lit = (meter * segs + 0.001f).toInt()
            val rr = d * 0.585f; val dot = d * 0.075f
            val full = meter >= 0.999f && (time * 6f).toInt() % 2 == 0
            for (i in 0 until segs) {
                val a = (Math.PI / 2 - i * 2 * Math.PI / segs).toFloat()
                val on = i < lit
                val c = if (!on) Color(1f, 1f, 1f, 0.16f) else if (full) GOLD else Color(1f, 0.62f + 0.3f * i / segs, 0.1f, 0.95f)
                font.icon(batch, "btn", cx + cos(a) * rr, cy + sin(a) * rr, dot, c)
            }
        }
        val tint = Color(1f, 1f, 1f, 0.95f * k)
        val iconName = when (p.id) {
            PAD_LEFT -> "arrowL"; PAD_RIGHT -> "arrowR"; PAD_GAS -> "gas"; PAD_BRAKE -> "brake"
            PAD_TURBO -> "turbo"; PAD_TRICK1 -> "flip"; else -> "roll"
        }
        if (p.id == PAD_LEFT || p.id == PAD_RIGHT) {
            font.icon(batch, iconName, cx, cy, d * 0.6f, tint)
        } else {
            font.icon(batch, iconName, cx, cy + d * 0.08f, d * 0.5f, tint)
            val lbl = labelOverride ?: p.label
            val sc = ts(if (lbl.length > 6) 0.62f else 0.72f)
            font.drawCentered(batch, lbl, cx, cy - d * 0.34f, sc, Color(1f, 1f, 1f, 0.85f * k))
        }
    }

    private fun drawHud(r: Race, dt: Float) {
        val p = r.player
        val h = sh.toFloat(); val w = sw.toFloat()
        val s = ts(1f)
        val m = h * 0.035f
        // position (top-left)
        val ps = ts(4.2f)
        val py0 = h - m - font.height(s * 1.2f) - font.height(ps) - s * 3
        if (r.mode.solo) {
            font.drawShadow(batch, "РЕЖИМ", m, h - m - font.height(s * 1.2f), s * 1.2f, GREY)
            font.drawShadow(batch, r.mode.label, m, py0 + font.height(ps) * 0.35f, ps * 0.5f, GOLD)
        } else {
            font.drawShadow(batch, "ПОЗИЦІЯ", m, h - m - font.height(s * 1.2f), s * 1.2f, GREY)
            val posTxt = "${p.rank}"
            font.drawShadow(batch, posTxt, m, py0, ps, if (p.rank == 1) GOLD else WHITE)
            font.drawShadow(batch, "/${r.active.coerceAtLeast(1)}", m + font.width(posTxt, ps) + ps, py0, ps * 0.7f, GREY)
        }
        // tricks
        font.drawShadow(batch, "ТРЮКИ ${p.trickScore}", m, py0 - font.height(s * 1.2f) - s * 5, s * 1.2f, CYAN)
        run {
            val cy0 = py0 - font.height(s * 1.2f) * 2f - s * 10
            val cd = font.height(s * 1.2f) * 1.15f
            font.icon(batch, "btn", m + cd / 2f, cy0 + cd * 0.42f, cd, GOLD)
            font.drawShadow(batch, r.coinsCollected.toString(), m + cd * 1.35f, cy0, s * 1.2f, GOLD)
        }
        if (p.comboMult > 1) {
            val cy = py0 - font.height(s * 1.2f) * 3f - s * 18
            font.drawShadow(batch, "КОМБО x${p.comboMult}", m, cy, s * 1.4f, GOLD)
            val bw = h * 0.25f; val bh = h * 0.012f
            font.round(batch, m, cy - bh - s * 3, bw, bh, bh / 2f, Color(1f, 1f, 1f, 0.35f))
            font.round(batch, m, cy - bh - s * 3, max(bh, bw * (p.comboTimer / 6f).coerceIn(0f, 1f)), bh, bh / 2f, GOLD)
        }

        // lap + time (top-centre)
        val lapTxt = when (r.mode) {
            Mode.ELIMINATION -> if (r.state == RaceState.RACING) "ВИБУВАННЯ ЧЕРЕЗ ${kotlin.math.ceil(r.elimTimer).toInt()}" else "ВИБУВАННЯ"
            Mode.TRICK_ATTACK -> "ЗАЛИШИЛОСЬ"
            else -> "КОЛО ${r.lapOf(p)}/${r.laps}"
        }
        val danger = r.mode == Mode.ELIMINATION && r.state == RaceState.RACING && p.rank == r.active && r.elimTimer < 10f
        font.drawShadow(batch, lapTxt, w / 2f - font.width(lapTxt, s * 1.6f) / 2f, h - m - font.height(s * 1.6f), s * 1.6f,
            if (danger && (time * 4f).toInt() % 2 == 0) RED else WHITE)
        if (danger) font.drawShadow(batch, "ТИ ОСТАННІЙ!", w / 2f - font.width("ТИ ОСТАННІЙ!", s * 1.6f) / 2f, h * 0.62f, s * 1.6f, RED)
        val shown = if (r.state == RaceState.COUNTDOWN) (if (r.mode == Mode.TRICK_ATTACK) Mode.TRICK_TIME else 0f)
            else if (r.mode == Mode.TRICK_ATTACK) (Mode.TRICK_TIME - r.clock).coerceAtLeast(0f)
            else if (p.finished) r.playerFinishedAt else r.clock
        val tt = formatTime(shown)
        font.drawShadow(batch, tt, w / 2f - font.width(tt, s * 2.2f) / 2f, h - m - font.height(s * 1.6f) - font.height(s * 2.2f) - s * 4, s * 2.2f, WHITE)
        val lt = "ЛАП " + formatTime(if (p.lapCount < 0 || p.finished) p.lastLap else r.playerLapTime())
        font.drawShadow(batch, lt, w / 2f - font.width(lt, s) / 2f, h - m - font.height(s * 1.6f) - font.height(s * 2.2f) - s * 14, s, GREY)

        // best lap (top-right, left of the pause button)
        val pauseSize = h * 0.09f
        val bx = w - pauseSize * 2f - h * 0.05f - m
        font.drawRight(batch, "КРАЩЕ КОЛО", bx, h - m - font.height(s), s, GREY)
        font.drawRight(batch, formatTime(if (p.bestLap == Float.MAX_VALUE) 0f else p.bestLap), bx, h - m - font.height(s) - font.height(s * 1.5f) - s * 3, s * 1.5f, GOLD)
        // pause button
        val px = w - pauseSize - h * 0.03f; val py = h - pauseSize - h * 0.03f
        font.round(batch, px, py, pauseSize, pauseSize, pauseSize * 0.28f, Color(1f, 1f, 1f, 0.55f))
        font.round(batch, px + 3, py + 3, pauseSize - 6, pauseSize - 6, pauseSize * 0.26f, Color(0.05f, 0.1f, 0.2f, 0.75f))
        font.icon(batch, "pause", px + pauseSize / 2f, py + pauseSize / 2f, pauseSize * 0.8f, WHITE)
        val cx0 = px - pauseSize - h * 0.02f
        font.round(batch, cx0, py, pauseSize, pauseSize, pauseSize * 0.28f, Color(1f, 1f, 1f, 0.55f))
        font.round(batch, cx0 + 3, py + 3, pauseSize - 6, pauseSize - 6, pauseSize * 0.26f, Color(0.05f, 0.1f, 0.2f, 0.75f))
        val cs = ts(0.9f)
        font.drawCentered(batch, "КАМ", cx0 + pauseSize / 2f, py + pauseSize * 0.55f, cs, WHITE)
        font.drawCentered(batch, "${settings.camMode + 1}/3", cx0 + pauseSize / 2f, py + pauseSize * 0.18f, cs * 0.85f, GREY)

        // speed + turbo meter (bottom centre)
        val cx = (pads[PAD_RIGHT].x + pads[PAD_RIGHT].w + pads[PAD_TRICK2].x) / 2f
        val kmh = (p.speed * 3.6f).toInt()
        val sp = ts(3.6f)
        val sTxt = kmh.toString()
        font.drawShadow(batch, sTxt, cx - font.width(sTxt, sp) / 2f, h * 0.075f, sp, if (p.turboActive) ORANGE else WHITE)
        font.drawShadow(batch, "КМ/Г", cx - font.width("КМ/Г", s) / 2f, h * 0.075f - font.height(s) - s * 2, s, GREY)
        val bw = h * 0.30f; val bh = h * 0.04f; val by = h * 0.075f + font.height(sp) + h * 0.03f
        font.round(batch, cx - bw / 2f - 3, by - 3, bw + 6, bh + 6, bh / 2f + 3, Color(1f, 1f, 1f, 0.6f))
        font.round(batch, cx - bw / 2f, by, bw, bh, bh / 2f, Color(0.05f, 0.08f, 0.15f, 0.85f))
        val full = p.turboMeter >= 0.999f
        val col = if (full && (time * 6f).toInt() % 2 == 0) GOLD else ORANGE
        if (p.turboMeter > 0.01f) font.round(batch, cx - bw / 2f, by, max(bh, bw * p.turboMeter.coerceIn(0f, 1f)), bh, bh / 2f, col)
        font.drawShadow(batch, "ТУРБО", cx - font.width("ТУРБО", s) / 2f, by + bh + s * 3, s, ORANGE)

        // a tip while the lights count down
        if (r.state == RaceState.COUNTDOWN || (r.state == RaceState.RACING && r.clock < 1.5f)) {
            val ts0 = ts(1.0f)
            val tw = font.width("ПІДКАЗКА: " + tip, ts0) + ts0 * 12
            val ty = h * 0.37f
            font.round(batch, (w - tw) / 2f, ty - ts0 * 4, tw, font.height(ts0) + ts0 * 8, ts0 * 4, Color(0.02f, 0.06f, 0.14f, 0.7f))
            font.draw(batch, "ПІДКАЗКА: ", (w - tw) / 2f + ts0 * 6, ty, ts0, GOLD)
            font.draw(batch, tip, (w - tw) / 2f + ts0 * 6 + font.width("ПІДКАЗКА: ", ts0), ty, ts0, WHITE)
        }

        // touch pads
        val air = !p.onGround && p.airTime > 0.15f
        if (!settings.tilt) { drawPad(pads[PAD_LEFT]); drawPad(pads[PAD_RIGHT]) } else drawTiltIndicator(p)
        drawPad(pads[PAD_GAS]); drawPad(pads[PAD_BRAKE], true, labelOverride = if (air) "СУПЕРМЕН" else null); drawPad(pads[PAD_TURBO], p.turboMeter > 0.01f, meter = p.turboMeter)
        if (air) {
            val hs = ts(0.9f)
            val t = "ОБИДВІ КНОПКИ = ГВИНТ"
            font.drawShadow(batch, t, pads[PAD_TRICK1].x + pads[PAD_TRICK1].w - font.width(t, hs), pads[PAD_TRICK1].y + pads[PAD_TRICK1].h + hs * 4, hs, Color(1f, 1f, 1f, 0.85f))
        }
        drawPad(pads[PAD_TRICK1], air); drawPad(pads[PAD_TRICK2], air)

        // popups
        var py2 = h * 0.70f
        val it = popups.iterator()
        while (it.hasNext()) {
            val pp = it.next()
            pp.t -= dt
            if (pp.t <= 0f) { it.remove(); continue }
            val a = min(1f, pp.t * 2.5f)
            val sc = ts(pp.scale)
            val col = Color(pp.color.r, pp.color.g, pp.color.b, a)
            font.drawShadow(batch, pp.text, w / 2f - font.width(pp.text, sc) / 2f, py2, sc, col)
            py2 -= font.height(sc) * 1.6f
        }
        // countdown
        if (r.state == RaceState.COUNTDOWN) {
            val n = kotlin.math.ceil(r.countdown - 1f).toInt()
            val txt = if (n > 0) n.toString() else "СТАРТ!"
            val sc = ts(if (n > 0) 11f else 6f)
            font.drawShadow(batch, txt, w / 2f - font.width(txt, sc) / 2f, h * 0.46f, sc, if (n > 0) WHITE else GOLD)
        } else if (r.clock < 1.2f) {
            val sc = ts(6f)
            font.drawShadow(batch, "СТАРТ!", w / 2f - font.width("СТАРТ!", sc) / 2f, h * 0.46f, sc, Color(1f, 0.85f, 0.25f, (1.2f - r.clock).coerceIn(0f, 1f)))
        }
        if (r.state == RaceState.FINISHED) {
            val sc = ts(6f)
            font.drawShadow(batch, "ФІНІШ!", w / 2f - font.width("ФІНІШ!", sc) / 2f, h * 0.5f, sc, GOLD)
            val sp2 = ts(2f)
            val t = "МІСЦЕ $finishPlace"
            font.drawShadow(batch, t, w / 2f - font.width(t, sp2) / 2f, h * 0.5f - font.height(sc) - sp2 * 3, sp2, WHITE)
        }
        if (p.crashed) {
            val sc = ts(4f)
            font.drawShadow(batch, "ПАДІННЯ!", w / 2f - font.width("ПАДІННЯ!", sc) / 2f, h * 0.55f, sc, RED)
        }
        if (p.stuckTime > 1.0f) {
            val sc = ts(1.4f)
            font.drawShadow(batch, "ВІДНОВЛЕННЯ НА ТРАСІ...", w / 2f - font.width("ВІДНОВЛЕННЯ НА ТРАСІ...", sc) / 2f, h * 0.3f, sc, GREY)
        }
    }

    private fun drawTiltIndicator(p: Sled) {
        val h = sh.toFloat()
        val w = h * 0.5f; val x = h * 0.08f; val y = h * 0.08f; val bh = h * 0.05f
        font.round(batch, x - 3, y - 3, w + 6, bh + 6, bh / 2f + 3, Color(1f, 1f, 1f, 0.5f))
        font.round(batch, x, y, w, bh, bh / 2f, Color(0.05f, 0.1f, 0.2f, 0.6f))
        val c = x + w / 2f
        val v = steerSmooth
        if (abs(v) > 0.02f) font.round(batch, min(c, c + v * w / 2f), y, abs(v) * w / 2f, bh, bh / 2f, CYAN)
        font.drawCentered(batch, "НАХИЛ", c, y + bh + ts(1f) * 3, ts(1f), GREY)
    }

    private fun drawPause(tp: Pair<Float, Float>?) {
        font.rect(batch, 0f, 0f, sw.toFloat(), sh.toFloat(), Color(0f, 0.02f, 0.06f, 0.6f))
        val t = ts(2.4f)
        font.drawShadow(batch, "ПАУЗА", sw / 2f - font.width("ПАУЗА", t) / 2f, sh * 0.78f, t, WHITE)
        layoutMenuButtons(sh * 0.66f, sh * 0.62f, sh * 0.11f, sh * 0.03f)
        for (b in ArrayList(menuButtons)) {
            val hot = tp != null && tp.first >= b.x && tp.first <= b.x + b.w && tp.second >= b.y && tp.second <= b.y + b.h
            drawMenuButton(b)
            if (hot) { b.action(); break }
        }
    }

    private fun drawResults(tp: Pair<Float, Float>?) {
        touchPointCache = tp
        if (standings) { drawStandings(tp); return }
        val rows = results ?: return
        if (!showTable) {
            val sc = ts(1.6f)
            if ((time * 2f).toInt() % 2 == 0) font.round(batch, sh * 0.04f, sh * 0.9f, sc * 4f, sc * 4f, sc * 2f, RED)
            font.drawShadow(batch, "ПОВТОР", sh * 0.04f + sc * 6f, sh * 0.9f + sc * 0.4f, sc, WHITE)
            resultButtons(tp)
            return
        }
        font.rect(batch, 0f, 0f, sw.toFloat(), sh.toFloat(), Color(0f, 0.02f, 0.06f, 0.55f))
        val s = ts(1.25f)
        val t = ts(2.2f)
        val head = if (mode == Mode.RACE) "ФІНІШ" else mode.label
        font.drawShadow(batch, head, sw / 2f - font.width(head, t) / 2f, sh * 0.89f, t, GOLD)
        val pw = sh * 1.15f; val px = (sw - pw) / 2f
        val line = s * 11f
        val top = sh * 0.80f
        font.round(batch, px, top - line * 7.6f, pw, line * 7.9f, sh * 0.03f, PANEL)
        if (mode.solo) { drawSoloResult(rows.first { it.isPlayer }, px, pw, top, line, s); return }
        var y = top - line * 0.2f
        font.draw(batch, "#", px + s * 5, y, s, GREY)
        font.draw(batch, "ГОНЩИК", px + s * 20, y, s, GREY)
        font.drawRight(batch, if (mode == Mode.ELIMINATION) "СТАТУС" else "ЧАС", px + pw * 0.72f, y, s, GREY)
        font.drawRight(batch, "ТРЮКИ", px + pw - s * 5, y, s, GREY)
        y -= line * 1.1f
        for (r in rows) {
            val col = if (r.isPlayer) GOLD else WHITE
            if (r.isPlayer) font.round(batch, px + 6, y - s * 2, pw - 12, line, line * 0.3f, Color(0.3f, 0.5f, 0.9f, 0.45f))
            font.draw(batch, r.place.toString(), px + s * 5, y, s, col)
            font.draw(batch, r.name, px + s * 20, y, s, col)
            val tcol = when {
                mode == Mode.ELIMINATION && r.out -> "ВИБУВ"
                mode == Mode.ELIMINATION -> if (rows.count { !it.out } == 1) "ПЕРЕМОЖЕЦЬ" else "У ГОНЦІ"
                r.place == 1 -> formatTime(r.time)
                else -> "+" + "%.2f".format(r.gap)
            }
            font.drawRight(batch, tcol, px + pw * 0.72f, y, s, col)
            font.drawRight(batch, r.tricks.toString(), px + pw - s * 5, y, s, col)
            y -= line
        }
        val o = outcome
        val me = rows.first { it.isPlayer }
        var ny = top - line * 7.6f - s * 3
        font.drawCentered(batch, "КРАЩЕ КОЛО " + formatTime(me.bestLap), sw / 2f, ny, s, CYAN)
        ny -= line
        run {
            val msgs = ArrayList<String>()
            if (o != null && o.newBestRace) msgs.add("НОВИЙ РЕКОРД ГОНКИ!")
            if (o != null && o.newBestLap) msgs.add("НОВИЙ РЕКОРД КОЛА!")
            if (o != null && o.newBestTricks) msgs.add("НОВИЙ РЕКОРД ТРЮКІВ!")
            if (earned > 0) msgs.add("МОНЕТИ +$earned" + if ((race?.coinsCollected ?: 0) > 0) "  (З ТРАСИ ${race?.coinsCollected})" else "")
            unlockMsg?.let { msgs.add(it) }
            msgs.addAll(achMsgs)
            if (msgs.size > 5) { val more = msgs.size - 4; while (msgs.size > 4) msgs.removeAt(msgs.size - 1); msgs.add("ЩЕ ДОСЯГНЕНЬ: $more") }
            for (m in msgs) { font.drawCentered(batch, m, sw / 2f, ny, s * 1.1f, if ((time * 4).toInt() % 2 == 0) GOLD else WHITE); ny -= line }
        }
        resultButtons(tp)
    }

    private fun drawSoloResult(me: ResultRow, px: Float, pw: Float, top: Float, line: Float, s: Float) {
        var y = top - line * 0.9f
        val big = s * 2.6f
        if (mode == Mode.TRICK_ATTACK) {
            font.drawCentered(batch, "ОЧКИ ТРЮКІВ", sw / 2f, y, s, GREY); y -= line * 2.4f
            font.drawCentered(batch, me.tricks.toString(), sw / 2f, y, big, GOLD); y -= line * 1.6f
            font.draw(batch, "РЕКОРД ТРАСИ", px + s * 8, y, s, GREY); font.drawRight(batch, records.trickAttackBest.toString(), px + pw - s * 8, y, s, GOLD); y -= line
            font.draw(batch, "НАЙКРАЩЕ КОМБО", px + s * 8, y, s, GREY); font.drawRight(batch, (race?.player?.bestCombo ?: 0).toString(), px + pw - s * 8, y, s, WHITE); y -= line
        } else {
            font.drawCentered(batch, "ЧАС ЗАЇЗДУ", sw / 2f, y, s, GREY); y -= line * 2.4f
            font.drawCentered(batch, formatTime(me.time), sw / 2f, y, big, GOLD); y -= line * 1.6f
            font.draw(batch, "КРАЩЕ КОЛО", px + s * 8, y, s, GREY); font.drawRight(batch, formatTime(me.bestLap), px + pw - s * 8, y, s, WHITE); y -= line
            font.draw(batch, "РЕКОРД КОЛА ТРАСИ", px + s * 8, y, s, GREY); font.drawRight(batch, formatTime(records.bestLap), px + pw - s * 8, y, s, GOLD); y -= line
        }
        font.draw(batch, "ПАДІНЬ", px + s * 8, y, s, GREY); font.drawRight(batch, (race?.player?.crashCount ?: 0).toString(), px + pw - s * 8, y, s, WHITE)
        var ny = top - line * 7.6f - line * 0.95f
        val msgs = ArrayList<String>()
        val o = outcome
        if (o != null && o.newBestRace) msgs.add("НОВИЙ РЕКОРД ГОНКИ!")
        if (o != null && o.newBestLap) msgs.add("НОВИЙ РЕКОРД КОЛА!")
        if (newTaBest) msgs.add("НОВИЙ РЕКОРД ТРЮК-АТАКИ!")
        if (earned > 0) msgs.add("МОНЕТИ +$earned")
        msgs.addAll(achMsgs)
        while (msgs.size > 5) msgs.removeAt(msgs.size - 1)
        for (m in msgs) { font.drawCentered(batch, m, sw / 2f, ny, s * 1.1f, if ((time * 4).toInt() % 2 == 0) GOLD else WHITE); ny -= line }
        resultButtons(touchPointCache)
    }

    private var touchPointCache: Pair<Float, Float>? = null

    private fun resultButtons(tp: Pair<Float, Float>?) {
        val bw = minOf(sh * 0.5f, (sw - sh * 0.1f) / menuButtons.size - sh * 0.03f); val bh = sh * 0.095f; val gap = sh * 0.03f
        var bx = (sw - (menuButtons.size * bw + (menuButtons.size - 1) * gap)) / 2f
        for (b in menuButtons) { b.w = bw; b.h = bh; b.x = bx; b.y = sh * 0.035f; bx += bw + gap }
        for (b in ArrayList(menuButtons)) {
            val hot = tp != null && tp.first >= b.x && tp.first <= b.x + b.w && tp.second >= b.y && tp.second <= b.y + b.h
            drawMenuButton(b)
            if (hot) { b.action(); break }
        }
    }

    // ================================================================================================
    // Race events -> sound, effects, popups
    // ================================================================================================
    private fun popup(text: String, color: Color, t: Float = 1.8f, scale: Float = 2.2f) {
        popups.add(Popup(text, color, t, scale))
        if (popups.size > 3) popups.removeAt(0)
    }

    private fun buzz(ms: Int) { if (settings.vibration) try { Gdx.input.vibrate(ms) } catch (_: Throwable) {} }

    override fun onCountdown(n: Int) { sound.beep() }
    override fun onGo() { sound.go() }

    override fun onLand(s: Sled, impact: Float) {
        renderer.puff(s, impact)
        if (s.isPlayer) {
            sound.land(impact)
            if (impact > 10f) { renderer.chase.shake = min(1.2f, impact / 20f); buzz(30) }
        } else if (distToPlayer(s) < 60f) sound.land(impact * 0.4f)
    }

    override fun onCrash(s: Sled) {
        renderer.puff(s, 20f)
        if (s.isPlayer) { sound.crash(); renderer.chase.shake = 1.6f; buzz(250) }
        else if (distToPlayer(s) < 70f) sound.wall(15f)
    }

    override fun onTrick(s: Sled, points: Int, flips: Int, rolls: Int) {
        if (!s.isPlayer) return
        sound.trick()
        popup(s.lastTrickName + "  +" + points, GOLD)
        buzz(40)
        if (flips >= 2 || rolls >= 2 || s.lastTrickName.contains("ПОДВІЙН")) achieve(Achievement.DOUBLE)
        if (s.comboMult >= 5) achieve(Achievement.COMBO5)
    }

    override fun onFall(s: Sled) {
        if (!s.isPlayer) return
        s.crashCount++
        sound.crash()
        popup("ПРІРВА! НАЗАД НА ДОРОГУ", RED, 2.2f, 1.6f)
        buzz(200)
    }

    override fun onWall(s: Sled, speed: Float) {
        if (s.isPlayer) { sound.wall(speed); renderer.chase.shake = max(renderer.chase.shake, min(1f, speed / 25f)); if (speed > 12f) buzz(40) }
        else if (distToPlayer(s) < 50f) sound.wall(speed * 0.4f)
    }

    override fun onTurboStart(s: Sled) { if (s.isPlayer) sound.turboStart() }

    override fun onLap(s: Sled, lapTime: Float, lap: Int, best: Boolean) {
        if (!s.isPlayer) return
        val r = race ?: return
        val g = r.lastLapGhost
        if (g != null && (records.ghostTime <= 0f || lapTime < records.ghostTime)) {
            records.saveGhost(g, lapTime)
            if (settings.ghost && champ == null) { r.ghost = g; popup("НОВИЙ ПРИВИД КОЛА", CYAN, 2.0f, 1.2f) }
        }
        if (lap < r.laps) {
            sound.lap(best)
            popup("КОЛО $lap  ${formatTime(lapTime)}", if (best) GOLD else WHITE, 2.4f, 1.6f)
            if (best) popup("КРАЩЕ КОЛО!", GOLD, 2.0f, 1.6f)
        }
    }

    override fun onFinish(s: Sled, place: Int) {
        if (!s.isPlayer) return
        finishPlace = place; sound.finish()
        when {
            mode == Mode.TRICK_ATTACK -> popup("ЧАС ВИЙШОВ!", GOLD, 2f, 2.4f)
            mode == Mode.ELIMINATION && place == 1 -> popup("ТИ ОСТАННІЙ НА ТРАСІ!", GOLD, 2.4f, 2f)
            mode == Mode.ELIMINATION -> popup("ТИ ВИБУВ - МІСЦЕ $place", RED, 2.4f, 2f)
            else -> popup("ФІНІШ!", GOLD, 2f, 3f)
        }
    }

    override fun onDrift(s: Sled, points: Int, seconds: Float) {
        if (!s.isPlayer) return
        s.trickScore += points
        popup("ДРИФТ  %.1f С  +$points".format(seconds), CYAN, 1.6f, 1.5f)
        if (seconds >= 3f) achieve(Achievement.DRIFT)
    }

    override fun onPickup(s: Sled, kind: Int) {
        if (!s.isPlayer) return
        if (kind == Pickup.COIN) sound.coin() else { sound.turboPickup(); popup("ТУРБО +", ORANGE, 1.0f, 1.3f); buzz(25) }
    }

    override fun onEliminated(s: Sled, left: Int) {
        sound.wall(18f)
        if (!s.isPlayer) popup("ВИБУВ: " + s.name + "  (ЗАЛИШИЛОСЬ $left)", ORANGE, 2.2f, 1.4f)
        buzz(60)
    }

    private fun distToPlayer(s: Sled): Float {
        val p = race?.player ?: return 1e9f
        val dx = s.x - p.x; val dz = s.z - p.z
        return kotlin.math.sqrt(dx * dx + dz * dz)
    }

    // ================================================================================================
    override fun pause() {
        sound.engineActive = false
        if (screen == Screen.RACE && !paused && race != null) setPaused(true)
    }

    override fun resume() {}

    override fun dispose() {
        sound.stop()
        renderer.dispose()
        font.dispose()
        batch.dispose()
    }
}
