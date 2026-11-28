package com.bimmerfix.feature.codes

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.bimmerfix.core.R
import com.bimmerfix.core.ui.*
import com.bimmerfix.domain.FaultCode
import com.bimmerfix.domain.Probability

@Composable
fun CodesScreen(search: (String) -> List<FaultCode>, onOpen: (String) -> Unit) {
    var q by rememberSaveable { mutableStateOf("") }
    val lang = currentLang()
    val results = remember(q) { search(q) }
    ScreenScaffold(stringResource(R.string.tile_codes)) { pad ->
        Column(Modifier.padding(pad).padding(horizontal = 16.dp)) {
            OutlinedTextField(
                q, { q = it }, singleLine = true, leadingIcon = { Icon(Icons.Filled.Search, null) },
                placeholder = { Text(stringResource(R.string.codes_search_hint)) },
                modifier = Modifier.fillMaxWidth().padding(vertical = 8.dp),
            )
            if (results.isEmpty()) Text(stringResource(R.string.codes_none), Modifier.padding(16.dp))
            LazyColumn(verticalArrangement = Arrangement.spacedBy(8.dp), contentPadding = PaddingValues(bottom = 16.dp)) {
                items(results, key = { it.code }) { c ->
                    ElevatedCard(onClick = { onOpen(c.code) }, Modifier.fillMaxWidth()) {
                        Column(Modifier.padding(16.dp).heightIn(min = 40.dp)) {
                            Text(c.code, style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.primary)
                            Text(c.title.get(lang), style = MaterialTheme.typography.bodyMedium)
                        }
                    }
                }
            }
        }
    }
}

@Composable
fun CodeDetailScreen(code: FaultCode, carLabel: String?, onBack: () -> Unit) {
    val lang = currentLang()
    val translated = lang == "en" || lang == "uk"
    ScreenScaffold(code.code, onBack) { pad ->
        Column(Modifier.padding(pad).padding(16.dp).verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(code.title.get(lang), style = MaterialTheme.typography.titleLarge)
            if (!translated) Text("⚠️ " + stringResource(R.string.translation_missing), style = MaterialTheme.typography.bodySmall)
            carLabel?.let { Text(stringResource(R.string.for_my_car, it), color = MaterialTheme.colorScheme.primary) }
            Text(stringResource(R.string.severity, stringResource(sevRes(code.severity))))
            HorizontalDivider()
            Text(stringResource(R.string.causes), style = MaterialTheme.typography.titleMedium)
            code.causes.forEachIndexed { i, c ->
                val dot = when (c.probability) { Probability.HIGH -> "🔴"; Probability.MEDIUM -> "🟠"; Probability.LOW -> "⚪" }
                Text("$dot ${i + 1}. ${c.text.get(lang)}")
            }
            HorizontalDivider()
            Text(stringResource(R.string.diag_steps), style = MaterialTheme.typography.titleMedium)
            code.steps.forEachIndexed { i, s -> Text("${i + 1}. ${s.get(lang)}") }
            HorizontalDivider()
            VerificationBadge(code.verification == com.bimmerfix.domain.Verification.VERIFIED, code.source)
            DisclaimerText()
        }
    }
}

private fun sevRes(s: String) = when (s) {
    "HIGH" -> R.string.sev_HIGH
    "MEDIUM" -> R.string.sev_MEDIUM
    else -> R.string.sev_LOW
}
