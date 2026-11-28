package com.bimmerfix

import android.net.Uri
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.MenuBook
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import androidx.navigation.NavType
import androidx.navigation.compose.*
import androidx.navigation.navArgument
import com.bimmerfix.core.R
import com.bimmerfix.core.ui.NoDataScreen
import com.bimmerfix.feature.codes.CodeDetailScreen
import com.bimmerfix.feature.codes.CodesScreen
import com.bimmerfix.feature.garage.*
import com.bimmerfix.feature.reference.ReferenceScreen
import com.bimmerfix.feature.settings.SettingsScreen

private data class Tab(val route: String, val label: Int, val icon: ImageVector)

private val tabs = listOf(
    Tab("home", R.string.nav_home, Icons.Filled.Home),
    Tab("garage", R.string.nav_garage, Icons.Filled.Garage),
    Tab("codes", R.string.nav_codes, Icons.Filled.Warning),
    Tab("reference", R.string.nav_reference, Icons.AutoMirrored.Filled.MenuBook),
    Tab("settings", R.string.nav_settings, Icons.Filled.Settings),
)

private fun NavHostController.goTab(route: String) = navigate(route) {
    popUpTo(graph.startDestinationId) { saveState = true }
    launchSingleTop = true; restoreState = true
}

@Composable
fun BimmerFixNav(vm: MainViewModel = hiltViewModel()) {
    val state by vm.garageState.collectAsStateWithLifecycle()
    val garage = state ?: return          // чекаємо на завантаження гаража (заставка ще видна)
    val nav = rememberNavController()
    val entry by nav.currentBackStackEntryAsState()
    val route = entry?.destination?.route
    val active = garage.active
    val activeGen = active?.let { vm.catalog.generation(it.generationId) }

    Scaffold(
        bottomBar = {
            if (tabs.any { it.route == route }) NavigationBar {
                tabs.forEach { t ->
                    NavigationBarItem(
                        selected = route == t.route, onClick = { nav.goTab(t.route) },
                        icon = { Icon(t.icon, contentDescription = null) },
                        label = { Text(stringResource(t.label), maxLines = 1) },
                    )
                }
            }
        },
    ) { pad ->
        NavHost(nav, startDestination = "home", modifier = Modifier.padding(pad)) {
            composable("home") {
                if (active != null && activeGen != null) {
                    CarMenuScreen(activeGen, active.engineName) { tile ->
                        when (tile) {
                            Tile.CODES, Tile.DIAGNOSTICS -> nav.goTab("codes")
                            Tile.ENGINE -> activeGen.engines.firstOrNull { it.name == active.engineName }?.let {
                                nav.navigate("engine/${activeGen.id}/${Uri.encode(it.name)}")
                            }
                            Tile.CHANGE -> nav.navigate("series/pick")
                            Tile.MAINTENANCE -> nav.navigate("nodata/${R.string.tile_maintenance}")
                            Tile.FLUIDS -> nav.navigate("nodata/${R.string.tile_fluids}")
                            Tile.TORQUE -> nav.navigate("nodata/${R.string.tile_torque}")
                            Tile.PROBLEMS -> nav.navigate("nodata/${R.string.tile_problems}")
                            Tile.HISTORY -> nav.navigate("nodata/${R.string.tile_history}")
                        }
                    }
                } else {
                    SeriesScreen(vm.catalog.series, onPick = { nav.navigate("gen/pick/${Uri.encode(it)}") })
                }
            }
            composable("series/{mode}") { e ->
                val mode = e.arguments!!.getString("mode")!!
                SeriesScreen(vm.catalog.series, onPick = { nav.navigate("gen/$mode/${Uri.encode(it)}") }, onBack = { nav.popBackStack() })
            }
            composable("gen/{mode}/{series}") { e ->
                val mode = e.arguments!!.getString("mode")!!
                val s = e.arguments!!.getString("series")!!
                GenerationScreen(s, vm.catalog.generationsOf(s), onPick = { nav.navigate("eng/$mode/${it.id}") }, onBack = { nav.popBackStack() })
            }
            composable("eng/{mode}/{gen}") { e ->
                val mode = e.arguments!!.getString("mode")!!
                val gen = vm.catalog.generation(e.arguments!!.getString("gen")!!)
                if (gen != null) EngineScreen(gen, onBack = { nav.popBackStack() }, onPick = { eng ->
                    if (mode == "pick") {
                        vm.addCar(gen.id, eng.name)
                        nav.popBackStack("home", inclusive = false)
                    } else nav.navigate("engine/${gen.id}/${Uri.encode(eng.name)}")
                })
            }
            composable("engine/{gen}/{name}") { e ->
                val gen = vm.catalog.generation(e.arguments!!.getString("gen")!!)
                val eng = gen?.engines?.firstOrNull { it.name == e.arguments!!.getString("name") }
                if (gen != null && eng != null) EngineDetailScreen(gen, eng) { nav.popBackStack() }
            }
            composable("garage") {
                GarageScreen(
                    rows = garage.cars.map { CarRow(it, vm.catalog.generation(it.generationId)) },
                    activeId = active?.id, onSelect = { vm.select(it) }, onDelete = { vm.remove(it) },
                    onAdd = { nav.navigate("series/pick") },
                )
            }
            composable("codes") { CodesScreen(vm.codes::search) { nav.navigate("code/$it") } }
            composable("code/{code}") { e ->
                val c = vm.codes.find(e.arguments!!.getString("code")!!)
                if (c != null) CodeDetailScreen(c, activeGen?.let { "${it.series} ${it.code} · ${active.engineName}" }) { nav.popBackStack() }
            }
            composable("reference") {
                ReferenceScreen(onBrowseCatalog = { nav.navigate("series/browse") }, onNoData = { nav.navigate("nodata/$it") })
            }
            composable("settings") { SettingsScreen() }
            composable("nodata/{titleRes}", listOf(navArgument("titleRes") { type = NavType.IntType })) {
                NoDataScreen(stringResource(it.arguments!!.getInt("titleRes"))) { nav.popBackStack() }
            }
        }
    }
}
