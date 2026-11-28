package snowrush.desktop

import com.badlogic.gdx.backends.lwjgl3.Lwjgl3Application
import com.badlogic.gdx.backends.lwjgl3.Lwjgl3ApplicationConfiguration
import snowrush.SnowGame

/** Desktop runner for quick testing on a PC: arrows/WASD, SPACE = turbo, Z/X = tricks, P = pause. */
object DesktopLauncher {
    @JvmStatic
    fun main(args: Array<String>) {
        val cfg = Lwjgl3ApplicationConfiguration()
        cfg.setTitle("Snowdrift Rush")
        cfg.setWindowedMode(1280, 720)
        cfg.useVsync(true)
        cfg.setForegroundFPS(60)
        Lwjgl3Application(SnowGame(), cfg)
    }
}
