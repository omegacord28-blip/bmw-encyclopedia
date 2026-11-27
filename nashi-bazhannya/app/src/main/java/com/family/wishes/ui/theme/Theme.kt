package com.family.wishes.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

// Рожево-ягідна палітра
private val LightColors = lightColorScheme(
    primary = Color(0xFFB4235F),
    onPrimary = Color.White,
    primaryContainer = Color(0xFFFFD9E2),
    onPrimaryContainer = Color(0xFF3E001D),
    secondary = Color(0xFF8A4A6B),
    onSecondary = Color.White,
    secondaryContainer = Color(0xFFFFD8EB),
    onSecondaryContainer = Color(0xFF38072A),
    tertiary = Color(0xFF7D5635),
    tertiaryContainer = Color(0xFFFFDCC2),
    onTertiaryContainer = Color(0xFF2C1600),
    background = Color(0xFFFFF8F8),
    onBackground = Color(0xFF201A1B),
    surface = Color(0xFFFFF8F8),
    onSurface = Color(0xFF201A1B),
    surfaceVariant = Color(0xFFF3DDE2),
    onSurfaceVariant = Color(0xFF524347),
    outline = Color(0xFF847377),
)

private val DarkColors = darkColorScheme(
    primary = Color(0xFFFFB1C8),
    onPrimary = Color(0xFF650033),
    primaryContainer = Color(0xFF8E0F49),
    onPrimaryContainer = Color(0xFFFFD9E2),
    secondary = Color(0xFFF0B0D2),
    onSecondary = Color(0xFF52203F),
    secondaryContainer = Color(0xFF6B3656),
    onSecondaryContainer = Color(0xFFFFD8EB),
    tertiary = Color(0xFFEEBD98),
    tertiaryContainer = Color(0xFF5F3F20),
    onTertiaryContainer = Color(0xFFFFDCC2),
    background = Color(0xFF201A1B),
    onBackground = Color(0xFFECE0E1),
    surface = Color(0xFF201A1B),
    onSurface = Color(0xFFECE0E1),
    surfaceVariant = Color(0xFF524347),
    onSurfaceVariant = Color(0xFFD6C2C6),
    outline = Color(0xFF9F8C90),
)

@Composable
fun WishesTheme(darkTheme: Boolean = isSystemInDarkTheme(), content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = if (darkTheme) DarkColors else LightColors,
        content = content,
    )
}
