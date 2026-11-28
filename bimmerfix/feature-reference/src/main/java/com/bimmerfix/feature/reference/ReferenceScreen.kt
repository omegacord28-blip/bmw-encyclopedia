package com.bimmerfix.feature.reference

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

@Composable
fun ReferenceScreen(onOpen: (titleRes: Int) -> Unit) {
    val items = listOf(
        R.string.tile_catalog to Icons.Filled.DirectionsCar,
        R.string.tile_maintenance to Icons.Filled.Build,
        R.string.tile_fluids to Icons.Filled.OilBarrel,
        R.string.tile_torque to Icons.Filled.Settings,
    )
    ScreenScaffold(stringResource(R.string.nav_reference)) { pad ->
        LazyVerticalGrid(
            columns = GridCells.Fixed(2), contentPadding = PaddingValues(16.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier.padding(pad),
        ) {
            items(items.size) { i ->
                val (res, icon) = items[i]
                BigTile(stringResource(res), icon, onClick = { onOpen(res) })
            }
        }
    }
}
