package com.bmwencyclopedia.ui

import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.runtime.Composable
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import androidx.navigation.navArgument
import com.bmwencyclopedia.AppGraph
import com.bmwencyclopedia.data.Era
import com.bmwencyclopedia.ui.gallery.FullscreenGalleryScreen
import com.bmwencyclopedia.ui.home.HomeScreen
import com.bmwencyclopedia.ui.list.ModelListScreen
import com.bmwencyclopedia.ui.model.ModelScreen
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue

private const val DUR = 320

@Composable
fun AppNav() {
    val nav = rememberNavController()
    val repo = AppGraph.models

    NavHost(
        navController = nav,
        startDestination = "home",
        enterTransition = { slideInHorizontally(tween(DUR)) { it / 5 } + fadeIn(tween(DUR)) },
        exitTransition = { slideOutHorizontally(tween(DUR)) { -it / 6 } + fadeOut(tween(DUR / 2)) },
        popEnterTransition = { slideInHorizontally(tween(DUR)) { -it / 6 } + fadeIn(tween(DUR)) },
        popExitTransition = { slideOutHorizontally(tween(DUR)) { it / 5 } + fadeOut(tween(DUR / 2)) },
    ) {
        composable("home") {
            HomeScreen(
                onEra = { nav.navigate("era/${it.id}") },
                onMModels = { nav.navigate("m") },
                onFavorites = { nav.navigate("fav") },
                onModel = { nav.navigate("model/$it") },
            )
        }
        composable("era/{eraId}") { entry ->
            val era = Era.byId(entry.arguments?.getString("eraId")) ?: Era.E1
            ModelListScreen(
                title = era.label,
                subtitle = "Моделі BMW цієї епохи",
                models = repo.byEra(era),
                emptyText = "У цій епосі моделей немає.",
                onBack = { nav.navigateUp() },
                onModel = { nav.navigate("model/$it") },
            )
        }
        composable("m") {
            ModelListScreen(
                title = "M-версії",
                subtitle = "Моделі, що мають версії від BMW M",
                models = repo.mModels(),
                emptyText = "Немає моделей.",
                onBack = { nav.navigateUp() },
                onModel = { nav.navigate("model/$it") },
            )
        }
        composable("fav") {
            val favs by AppGraph.favorites.ids.collectAsState()
            ModelListScreen(
                title = "Вибране",
                subtitle = null,
                models = repo.all.filter { it.id in favs }.sortedBy { it.yearFrom },
                emptyText = "Поки що порожньо. Натисніть ★ на сторінці або картці моделі, щоб додати її сюди.",
                onBack = { nav.navigateUp() },
                onModel = { nav.navigate("model/$it") },
            )
        }
        composable("model/{id}") { entry ->
            val id = entry.arguments?.getString("id").orEmpty()
            ModelScreen(
                modelId = id,
                onBack = { nav.navigateUp() },
                onOpenPhoto = { index -> nav.navigate("photo/$id/$index") },
            )
        }
        composable(
            route = "photo/{id}/{index}",
            arguments = listOf(
                navArgument("id") { type = NavType.StringType },
                navArgument("index") { type = NavType.IntType },
            ),
            enterTransition = { fadeIn(tween(DUR)) },
            exitTransition = { fadeOut(tween(DUR)) },
            popEnterTransition = { fadeIn(tween(DUR)) },
            popExitTransition = { fadeOut(tween(DUR)) },
        ) { entry ->
            FullscreenGalleryScreen(
                modelId = entry.arguments?.getString("id").orEmpty(),
                startIndex = entry.arguments?.getInt("index") ?: 0,
                onBack = { nav.navigateUp() },
            )
        }
    }
}
