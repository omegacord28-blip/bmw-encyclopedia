package com.bimmerfix.feature.home

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.grid.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.bimmerfix.core.R
import com.bimmerfix.core.ui.BigTile
import com.bimmerfix.core.ui.ScreenScaffold

/** Сітка великих кнопок-плиток. Маршрути — рядки, їх обробляє app-модуль. */
@Composable
fun HomeScreen(onNavigate: (route: String, titleRes: Int) -> Unit) {
    data class T(val title: Int, val icon: androidx.compose.ui.graphics.vector.ImageVector, val route: String)
    val tiles = listOf(
        T(R.string.tile_garage, Icons.Filled.Garage, "garage"),
        T(R.string.tile_codes, Icons.Filled.Warning, "codes"),
        T(R.string.tile_diagnostics, Icons.Filled.Search, "soon"),
        T(R.string.tile_maintenance, Icons.Filled.Build, "soon"),
        T(R.string.tile_fluids, Icons.Filled.OilBarrel, "soon"),
        T(R.string.tile_torque, Icons.Filled.Settings, "soon"),
        T(R.string.tile_catalog, Icons.Filled.DirectionsCar, "soon"),
        T(R.string.tile_settings, Icons.Filled.Tune, "settings"),
    )
    ScreenScaffold(stringResource(R.string.app_name)) { pad ->
        LazyVerticalGrid(
            columns = GridCells.Fixed(2), contentPadding = PaddingValues(16.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier.padding(pad),
        ) {
            items(tiles.size) { i ->
                val t = tiles[i]
                BigTile(stringResource(t.title), t.icon, onClick = { onNavigate(t.route, t.title) })
            }
        }
    }
}
