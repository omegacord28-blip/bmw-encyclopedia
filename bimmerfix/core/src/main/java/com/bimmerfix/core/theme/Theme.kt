package com.bimmerfix.core.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

val MBlue = Color(0xFF1C69D4)
val MDarkBlue = Color(0xFF0A2A5E)
val MRed = Color(0xFFE22718)

private val Dark = darkColorScheme(
    primary = MBlue, onPrimary = Color.White,
    primaryContainer = MDarkBlue, onPrimaryContainer = Color(0xFFD6E3FF),
    secondary = MRed, onSecondary = Color.White,
    background = Color(0xFF0B0F17), onBackground = Color(0xFFE6E9EF),
    surface = Color(0xFF121826), onSurface = Color(0xFFE6E9EF),
    surfaceVariant = Color(0xFF1B2433), onSurfaceVariant = Color(0xFFB8C0CE),
)
private val Light = lightColorScheme(
    primary = MBlue, onPrimary = Color.White,
    primaryContainer = Color(0xFFD6E3FF), onPrimaryContainer = MDarkBlue,
    secondary = MRed, onSecondary = Color.White,
)

/** Темна тема за замовчуванням (ТЗ). */
@Composable
fun BimmerFixTheme(darkTheme: Boolean = true, content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = if (darkTheme) Dark else Light, content = content)
}
