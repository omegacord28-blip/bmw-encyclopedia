package com.bimmerfix.core.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.bimmerfix.core.R

@Composable
fun currentLang(): String = LocalConfiguration.current.locales[0]?.language ?: "en"

/** Заглушка-силует кузова, поки немає ліцензованого фото (див. docs/PHOTOS_TODO.md). */
@Composable
fun CarPlaceholder(label: String, modifier: Modifier = Modifier) {
    Box(
        modifier.clip(RoundedCornerShape(20.dp))
            .background(Brush.verticalGradient(listOf(Color(0xFF1B2B4A), Color(0xFF0A1220)))),
        contentAlignment = Alignment.Center,
    ) {
        Canvas(Modifier.fillMaxSize().padding(24.dp)) {
            val w = size.width; val h = size.height
            val body = Path().apply {
                moveTo(0f, h * 0.75f)
                lineTo(0f, h * 0.55f)
                lineTo(w * 0.14f, h * 0.48f)
                lineTo(w * 0.28f, h * 0.22f)
                lineTo(w * 0.68f, h * 0.22f)
                lineTo(w * 0.84f, h * 0.48f)
                lineTo(w, h * 0.55f)
                lineTo(w, h * 0.75f)
                close()
            }
            drawPath(body, Color(0xFF2E4B7C))
            val r = h * 0.14f
            drawCircle(Color(0xFF05080F), r, Offset(w * 0.22f, h * 0.76f))
            drawCircle(Color(0xFF05080F), r, Offset(w * 0.78f, h * 0.76f))
            drawCircle(Color(0xFF6D8DBF), r * 0.45f, Offset(w * 0.22f, h * 0.76f))
            drawCircle(Color(0xFF6D8DBF), r * 0.45f, Offset(w * 0.78f, h * 0.76f))
            drawRect(Color(0xFF9DB8E6), Offset(w * 0.31f, h * 0.27f), Size(w * 0.36f, h * 0.18f))
        }
        Text(label, Modifier.align(Alignment.TopStart).padding(14.dp), color = Color.White,
            fontWeight = FontWeight.Bold, style = MaterialTheme.typography.titleMedium)
    }
}

/** Велика картка з «фото» (заглушкою), назвою й підзаголовком поверх градієнта. */
@Composable
fun CarCard(title: String, subtitle: String?, placeholder: String, onClick: () -> Unit, modifier: Modifier = Modifier) {
    Card(onClick = onClick, modifier = modifier.fillMaxWidth(), shape = RoundedCornerShape(20.dp)) {
        Box {
            CarPlaceholder(placeholder, Modifier.fillMaxWidth().height(170.dp))
            Column(
                Modifier.align(Alignment.BottomStart).fillMaxWidth()
                    .background(Brush.verticalGradient(listOf(Color.Transparent, Color(0xCC000000))))
                    .padding(14.dp),
            ) {
                Text(title, color = Color.White, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                if (subtitle != null) Text(subtitle, color = Color(0xFFD0D6E2), style = MaterialTheme.typography.bodyMedium)
            }
        }
    }
}

@Composable
fun VerificationBadge(verified: Boolean, source: String) {
    Column {
        Text(
            if (verified) "✅ " + stringResource(R.string.verified) else "⚠️ " + stringResource(R.string.needs_review),
            style = MaterialTheme.typography.labelLarge,
        )
        Text(stringResource(R.string.source_label, source), style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
fun DisclaimerText() = Text(
    stringResource(R.string.disclaimer), style = MaterialTheme.typography.bodySmall,
    color = MaterialTheme.colorScheme.onSurfaceVariant,
)

/** Розділ без даних: чесно кажемо «Дані ще не додані». */
@Composable
fun NoDataScreen(title: String, onBack: (() -> Unit)? = null) {
    ScreenScaffold(title, onBack) { pad ->
        Column(
            Modifier.fillMaxSize().padding(pad).padding(24.dp),
            verticalArrangement = Arrangement.Center, horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Text(stringResource(R.string.no_data), style = MaterialTheme.typography.titleLarge)
            Spacer(Modifier.height(12.dp))
            DisclaimerText()
        }
    }
}
