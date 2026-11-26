package com.bmwencyclopedia.ui.theme

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

val BmwBlue = Color(0xFF1C69D4)
val BmwBlueLight = Color(0xFF81C4FF)
val BmwBlueDark = Color(0xFF0653B6)
val MRed = Color(0xFFE7222E)
val StarYellow = Color(0xFFFFC83D)

private val DarkColors = darkColorScheme(
    primary = BmwBlue,
    onPrimary = Color.White,
    primaryContainer = Color(0xFF0F3E80),
    onPrimaryContainer = Color(0xFFD6E6FF),
    secondary = BmwBlueLight,
    onSecondary = Color(0xFF00315A),
    tertiary = MRed,
    background = Color(0xFF0D1015),
    onBackground = Color(0xFFE6E8EB),
    surface = Color(0xFF14181F),
    onSurface = Color(0xFFE6E8EB),
    surfaceVariant = Color(0xFF1D232C),
    onSurfaceVariant = Color(0xFFA9B1BC),
    outline = Color(0xFF3A434F),
)

@Composable
fun BmwTheme(content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = DarkColors, typography = Typography(), content = content)
}
