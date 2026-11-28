package com.bimmerfix.feature.garage

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.bimmerfix.core.R
import com.bimmerfix.core.ui.CarCard
import com.bimmerfix.core.ui.ScreenScaffold
import com.bimmerfix.domain.EngineSpec
import com.bimmerfix.domain.Generation

@Composable
fun SeriesScreen(series: List<String>, onPick: (String) -> Unit, onBack: (() -> Unit)? = null) {
    ScreenScaffold(stringResource(R.string.choose_bmw), onBack) { pad ->
        LazyColumn(Modifier.padding(pad), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            items(series) { s -> CarCard(seriesLabel(s), null, s, onClick = { onPick(s) }) }
        }
    }
}

@Composable
fun GenerationScreen(series: String, gens: List<Generation>, onPick: (Generation) -> Unit, onBack: () -> Unit) {
    ScreenScaffold(seriesLabel(series) + " · " + stringResource(R.string.choose_generation), onBack) { pad ->
        LazyColumn(Modifier.padding(pad), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            items(gens) { g -> CarCard(g.code, yearsLabel(g), g.code, onClick = { onPick(g) }) }
        }
    }
}

@Composable
fun EngineScreen(gen: Generation, onPick: (EngineSpec) -> Unit, onBack: () -> Unit) {
    ScreenScaffold(gen.code + " · " + stringResource(R.string.choose_engine), onBack) { pad ->
        LazyColumn(Modifier.padding(pad), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            items(gen.engines) { e ->
                ElevatedCard(onClick = { onPick(e) }, shape = RoundedCornerShape(16.dp), modifier = Modifier.fillMaxWidth()) {
                    Column(Modifier.padding(16.dp).heightIn(min = 40.dp), verticalArrangement = Arrangement.Center) {
                        Text(e.name, style = MaterialTheme.typography.titleMedium)
                        val bits = listOfNotNull(
                            e.powerPs?.let { stringResource(R.string.unit_ps, it) },
                            e.torqueNm?.let { stringResource(R.string.unit_nm, it) },
                            fuelLabel(e.fuel),
                        )
                        Text(bits.joinToString(" · "), style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
            }
        }
    }
}
