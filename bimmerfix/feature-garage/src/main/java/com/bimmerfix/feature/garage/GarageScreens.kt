package com.bimmerfix.feature.garage

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.grid.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.bimmerfix.core.R
import com.bimmerfix.core.ui.*
import com.bimmerfix.domain.EngineSpec
import com.bimmerfix.domain.GarageCar
import com.bimmerfix.domain.Generation

data class CarRow(val car: GarageCar, val gen: Generation?)

@Composable
fun GarageScreen(rows: List<CarRow>, activeId: String?, onSelect: (String) -> Unit,
                 onDelete: (String) -> Unit, onAdd: () -> Unit) {
    ScreenScaffold(stringResource(R.string.nav_garage)) { pad ->
        Column(Modifier.padding(pad).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Button(onClick = onAdd, modifier = Modifier.fillMaxWidth().heightIn(min = 56.dp)) {
                Icon(Icons.Filled.Add, null); Spacer(Modifier.width(8.dp)); Text(stringResource(R.string.add_car))
            }
            if (rows.isEmpty()) Text(stringResource(R.string.garage_empty), style = MaterialTheme.typography.bodyLarge)
            LazyColumn(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                items(rows, key = { it.car.id }) { r ->
                    val g = r.gen
                    ElevatedCard(Modifier.fillMaxWidth()) {
                        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            CarPlaceholder(g?.code ?: "?", Modifier.fillMaxWidth().height(120.dp))
                            Text("BMW ${g?.series ?: ""} ${g?.code ?: ""} · ${r.car.engineName}", style = MaterialTheme.typography.titleMedium)
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                if (r.car.id == activeId) AssistChip(onClick = {}, label = { Text(stringResource(R.string.active)) })
                                else OutlinedButton(onClick = { onSelect(r.car.id) }, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.select)) }
                                TextButton(onClick = { onDelete(r.car.id) }, modifier = Modifier.heightIn(min = 48.dp)) { Text(stringResource(R.string.delete)) }
                            }
                        }
                    }
                }
            }
        }
    }
}

/** Меню активної машини: фото, назва й плитки. */
@Composable
fun CarMenuScreen(gen: Generation, engine: String, onTile: (Tile) -> Unit) {
    data class T(val tile: Tile, val title: Int, val icon: androidx.compose.ui.graphics.vector.ImageVector)
    val tiles = listOf(
        T(Tile.CODES, R.string.tile_codes, Icons.Filled.Warning),
        T(Tile.DIAGNOSTICS, R.string.tile_diagnostics, Icons.Filled.Search),
        T(Tile.MAINTENANCE, R.string.tile_maintenance, Icons.Filled.Build),
        T(Tile.FLUIDS, R.string.tile_fluids, Icons.Filled.OilBarrel),
        T(Tile.TORQUE, R.string.tile_torque, Icons.Filled.Settings),
        T(Tile.ENGINE, R.string.tile_engine, Icons.Filled.DirectionsCar),
        T(Tile.PROBLEMS, R.string.tile_problems, Icons.Filled.ReportProblem),
        T(Tile.HISTORY, R.string.tile_history, Icons.Filled.History),
        T(Tile.CHANGE, R.string.tile_change_car, Icons.Filled.SwapHoriz),
    )
    ScreenScaffold("BMW ${gen.series} ${gen.code}") { pad ->
        LazyVerticalGrid(
            columns = GridCells.Fixed(2), contentPadding = PaddingValues(16.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp), verticalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier.padding(pad),
        ) {
            item(span = { GridItemSpan(2) }) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    CarPlaceholder(gen.code, Modifier.fillMaxWidth().height(180.dp))
                    Text("BMW ${seriesLabel(gen.series)} ${gen.code} · $engine", style = MaterialTheme.typography.titleMedium)
                }
            }
            items(tiles.size) { i ->
                val t = tiles[i]
                BigTile(stringResource(t.title), t.icon, onClick = { onTile(t.tile) })
            }
        }
    }
}

enum class Tile { CODES, DIAGNOSTICS, MAINTENANCE, FLUIDS, TORQUE, ENGINE, PROBLEMS, HISTORY, CHANGE }

@Composable
fun EngineDetailScreen(gen: Generation, engine: EngineSpec, onBack: () -> Unit) {
    ScreenScaffold(engine.name, onBack) { pad ->
        Column(Modifier.padding(pad).padding(16.dp).verticalScroll(androidx.compose.foundation.rememberScrollState()), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text("BMW ${gen.series} ${gen.code} · ${yearsLabel(gen)}", style = MaterialTheme.typography.titleMedium)
            engine.displacementCc?.let { Spec(R.string.spec_displacement, stringResource(R.string.unit_cc, it)) }
            engine.cylinders?.let { Spec(R.string.spec_cylinders, it.toString()) }
            engine.powerPs?.let { Spec(R.string.spec_power, stringResource(R.string.unit_ps, it)) }
            engine.torqueNm?.let { Spec(R.string.spec_torque, stringResource(R.string.unit_nm, it)) }
            Spec(R.string.spec_fuel, fuelLabel(engine.fuel))
            engine.years?.let { Spec(R.string.spec_years, it) }
            HorizontalDivider()
            VerificationBadge(gen.verification == com.bimmerfix.domain.Verification.VERIFIED, gen.source)
            DisclaimerText()
            if (gen.history.isNotBlank()) {
                HorizontalDivider()
                Text(stringResource(R.string.history_uk_only), style = MaterialTheme.typography.labelLarge)
                Text(gen.history, style = MaterialTheme.typography.bodyMedium)
            }
        }
    }
}

@Composable
private fun Spec(label: Int, value: String) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        Text(stringResource(label), color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(value, style = MaterialTheme.typography.titleSmall)
    }
}
