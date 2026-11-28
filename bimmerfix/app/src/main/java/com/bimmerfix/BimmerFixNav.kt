package com.bimmerfix

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.MenuBook
import androidx.compose.material.icons.filled.*
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import androidx.navigation.NavType
import androidx.navigation.compose.*
import androidx.navigation.navArgument
import com.bimmerfix.core.R
import com.bimmerfix.core.ui.ComingSoon
import com.bimmerfix.feature.codes.CodesScreen
import com.bimmerfix.feature.garage.GarageScreen
import com.bimmerfix.feature.home.HomeScreen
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

@Composable
fun BimmerFixNav() {
    val nav = rememberNavController()
    val entry by nav.currentBackStackEntryAsState()
    val route = entry?.destination?.route
    Scaffold(
        bottomBar = {
            if (tabs.any { it.route == route }) NavigationBar {
                tabs.forEach { t ->
                    NavigationBarItem(
                        selected = route == t.route,
                        onClick = {
                            nav.navigate(t.route) {
                                popUpTo(nav.graph.startDestinationId) { saveState = true }
                                launchSingleTop = true; restoreState = true
                            }
                        },
                        icon = { Icon(t.icon, contentDescription = null) },
                        label = { Text(stringResource(t.label), maxLines = 1) },
                    )
                }
            }
        },
    ) { pad ->
        NavHost(nav, startDestination = "home", modifier = Modifier.padding(pad)) {
            composable("home") {
                HomeScreen { r, title ->
                    if (r == "soon") nav.navigate("soon/$title") else nav.navigate(r) {
                        popUpTo(nav.graph.startDestinationId) { saveState = true }
                        launchSingleTop = true; restoreState = true
                    }
                }
            }
            composable("garage") { GarageScreen() }
            composable("codes") { CodesScreen() }
            composable("reference") { ReferenceScreen { nav.navigate("soon/$it") } }
            composable("settings") { SettingsScreen() }
            composable("soon/{titleRes}", listOf(navArgument("titleRes") { type = NavType.IntType })) {
                val res = it.arguments!!.getInt("titleRes")
                ComingSoon(stringResource(res), onBack = { nav.popBackStack() })
            }
        }
    }
}
