package com.bimmerfix.feature.settings

import androidx.appcompat.app.AppCompatDelegate
import androidx.core.os.LocaleListCompat
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.bimmerfix.core.R
import com.bimmerfix.core.ui.ScreenScaffold

private val languages = listOf(
    "uk" to "🇺🇦 Українська",
    "en" to "🇬🇧 English",
    "de" to "🇩🇪 Deutsch",
    "pl" to "🇵🇱 Polski",
    "es" to "🇪🇸 Español",
)

@Composable
fun SettingsScreen() {
    val current = AppCompatDelegate.getApplicationLocales().toLanguageTags().substringBefore('-')
    ScreenScaffold(stringResource(R.string.nav_settings)) { pad ->
        Column(Modifier.padding(pad).padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(stringResource(R.string.settings_language), style = MaterialTheme.typography.titleMedium)
            languages.forEach { (tag, label) ->
                val selected = tag == current
                val m = Modifier.fillMaxWidth().heightIn(min = 56.dp)
                val click = { AppCompatDelegate.setApplicationLocales(LocaleListCompat.forLanguageTags(tag)) }
                if (selected) Button(onClick = click, modifier = m) { Text(label) }
                else OutlinedButton(onClick = click, modifier = m) { Text(label) }
            }
        }
    }
}
