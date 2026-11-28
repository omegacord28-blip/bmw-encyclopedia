package snowrush.android

import android.os.Bundle
import com.badlogic.gdx.backends.android.AndroidApplication
import com.badlogic.gdx.backends.android.AndroidApplicationConfiguration
import snowrush.SnowGame

class AndroidLauncher : AndroidApplication() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val config = AndroidApplicationConfiguration().apply {
            useImmersiveMode = true      // full screen, hidden system bars
            useAccelerometer = true      // tilt steering
            useCompass = false
            useGyroscope = false
            numSamples = 2               // light MSAA for the modern graphics mode
            r = 8; g = 8; b = 8; a = 0
            depth = 24
            useWakelock = true
        }
        initialize(SnowGame(), config)
    }
}
