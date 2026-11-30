package snowrush.desktop

import com.badlogic.gdx.ApplicationListener
import com.badlogic.gdx.Gdx
import com.badlogic.gdx.backends.lwjgl3.Lwjgl3Application
import com.badlogic.gdx.backends.lwjgl3.Lwjgl3ApplicationConfiguration
import com.badlogic.gdx.files.FileHandle
import com.badlogic.gdx.graphics.Pixmap
import com.badlogic.gdx.graphics.PixmapIO
import snowrush.Screen
import snowrush.SnowGame

/** Development helper: runs the game with an autopilot and writes PNG screenshots to a directory. */
class Stop(val s: Float, val d: Float, val v: Float, val wait: Int)

private fun race0(g: SnowGame) = g.currentRace?.state == snowrush.RaceState.RACING

object ShotLauncher {
    @JvmStatic
    fun main(args: Array<String>) {
        val dir = args.getOrElse(0) { "shots" }
        val w = args.getOrElse(1) { "960" }.toInt()
        val h = args.getOrElse(2) { "540" }.toInt()
        val plan = args.getOrElse(3) { "menu@5,race@40,race@300,race@600" }
        val game = SnowGame()
        game.debugAutopilot = true
        val pixel = System.getenv("PIXEL") != "0"
        game.debugTimeScale = (System.getenv("TS") ?: "1").toFloat()
        System.getenv("STEER")?.let { game.debugSteer = it.toFloat() }
        val shots = plan.split(",").map { val (n, f) = it.split("@"); n to f.toInt() }
        var frame = 0
        var tourIdx = 0; var tourFrame = 0
        // TOUR="s:d:v:wait;..." teleports the player and shoots after `wait` frames
        val tour = System.getenv("TOUR")?.split(";")?.map { val a = it.split(":"); Stop(a[0].toFloat(), a[1].toFloat(), a[2].toFloat(), a[3].toInt()) }
        var started = false
        val wrapper = object : ApplicationListener by game {
            override fun render() {
                if (frame == 0 && !started) { game.debugSetPixel(pixel); game.debugSetQuality((System.getenv("QUALITY") ?: "0").toInt()); game.debugSetVehicle((System.getenv("VEHICLE") ?: "0").toInt()); game.debugSetTod((System.getenv("TOD") ?: "0").toInt()); game.debugSetWeather((System.getenv("WEATHER") ?: "1").toInt()); game.debugSetCam((System.getenv("CAM") ?: "0").toInt()); game.debugSetTrack((System.getenv("TRACK") ?: "0").toInt()); game.debugSetMode((System.getenv("MODE") ?: "0").toInt()) }
                game.render()
                frame++
                val rc = game.currentRace
                if (started && rc != null && System.getenv("FAKEGHOST") != null && frame % 20 == 0) {
                    val g = rc.ghost; val o = FloatArray(snowrush.Ghost.F); val t = rc.ghostTime()
                    val ok = g != null && t >= 0f && g.at(t, o)
                    println("G frame=$frame t=$t ghost=${g != null} ok=$ok dx=${o[0] - rc.player.x} dz=${o[2] - rc.player.z} ps=${rc.player.pos.s}")
                }
                if (started && rc != null && frame % 120 == 0) {
                    val p = rc.player
                    println("T=%.1f rank=%d lap=%d s=%.0f v=%.0f air=%s crash=%s trick=%d turbo=%.2f screen=%s".format(rc.clock, p.rank, p.lapCount, p.pos.s, p.speed * 3.6f, !p.onGround, p.crashed, p.trickScore, p.turboMeter, game.currentScreen))
                }
                if (System.getenv("GARAGE") != null) {
                    if (frame == 20) game.debugProgress()
                    if (frame == 40) take(dir, "menu", w, h)
                    if (frame == 41) game.debugOpenGarage()
                    if (frame == 60) take(dir, "garage", w, h)
                    if (frame == 61) game.debugOpenAchievements()
                    if (frame == 80) take(dir, "achievements", w, h)
                    if (frame == 81) game.debugOpenHelp(1)
                    if (frame == 100) { take(dir, "help", w, h); game.debugStartRace(); started = true; frame = 0 }
                    if (started && frame == 40) { take(dir, "countdown", w, h); Gdx.app.exit() }
                } else if (game.currentScreen == Screen.MENU && !started && frame == 30) {
                    take(dir, "menu", w, h)
                    game.debugOpenTracks()
                } else if (game.currentScreen == Screen.TRACKS && !started && frame == 40) {
                    take(dir, "tracks", w, h)
                    if (System.getenv("SET") != null) game.debugOpenSettings() else game.debugOpenRecords()
                } else if ((game.currentScreen == Screen.RECORDS || game.currentScreen == Screen.SETTINGS) && !started && frame == 50) {
                    take(dir, if (game.currentScreen == Screen.SETTINGS) "settings" else "records", w, h)
                    game.debugStartRace(); started = true; frame = 0
                } else if (started && System.getenv("STAND") != null) {
                    if (frame == 30) game.debugStandings()
                    if (frame == 60) { take(dir, "standings", w, h); Gdx.app.exit() }
                } else if (started && tour != null) {
                    val st = tour[tourIdx.coerceAtMost(tour.size - 1)]
                    if (tourFrame == 0 && race0(game)) { if (st.v < 0f) game.debugAnimalShot(st.s.toInt(), -st.v) else game.debugTeleport(st.s, st.d, st.v) }
                    if (race0(game)) tourFrame++
                    if (tourFrame == st.wait) { take(dir, "tour_%02d".format(tourIdx), w, h); tourIdx++; tourFrame = 0 }
                    if (tourIdx >= tour.size) Gdx.app.exit()
                } else if (started && System.getenv("CLOSE") != null) {
                    val angles = floatArrayOf(0.7f, 2.2f, -1.6f, 3.6f)
                    val k = frame / 40
                    if (k < angles.size) { game.debugCloseAngle = angles[k]; if (frame % 40 == 39) take(dir, "close_$k", w, h) } else Gdx.app.exit()
                } else if (started && System.getenv("RESULTS") != null) {
                    if (frame == 300) game.debugResults()
                    if (frame == 330) { take(dir, "results", w, h); Gdx.app.exit() }
                } else if (started && System.getenv("REPLAY") != null) {
                    if (frame == 400) game.debugReplay()
                    if (frame == 470 || frame == 560 || frame == 650) take(dir, "replay_$frame", w, h)
                    if (frame > 660) Gdx.app.exit()
                } else if (started) {
                    if (frame == 5 && System.getenv("FAKEGHOST") != null) game.debugFakeGhost()
                    for ((i, s) in shots.withIndex()) if (s.second == frame) take(dir, "race_${i}_f${frame}", w, h)
                    if (frame > shots.maxOf { it.second } + 5) Gdx.app.exit()
                }
            }
        }
        val cfg = Lwjgl3ApplicationConfiguration()
        cfg.setTitle("shots")
        cfg.setWindowedMode(w, h)
        cfg.useVsync(false)
        cfg.setForegroundFPS(0)
        Lwjgl3Application(wrapper, cfg)
    }

    private fun take(dir: String, name: String, w: Int, h: Int) {
        println("glError=" + Gdx.gl.glGetError() + " bb=" + Gdx.graphics.backBufferWidth + "x" + Gdx.graphics.backBufferHeight + " gl=" + Gdx.gl.glGetString(com.badlogic.gdx.graphics.GL20.GL_RENDERER) + " ver=" + Gdx.gl.glGetString(com.badlogic.gdx.graphics.GL20.GL_VERSION))
        val pm = Pixmap.createFromFrameBuffer(0, 0, Gdx.graphics.backBufferWidth, Gdx.graphics.backBufferHeight)
        FileHandle(dir).mkdirs()
        PixmapIO.writePNG(FileHandle("$dir/$name.png"), pm)
        pm.dispose()
        println("shot $name")
    }
}
