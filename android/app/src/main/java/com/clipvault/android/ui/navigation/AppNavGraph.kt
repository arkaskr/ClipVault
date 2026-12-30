package com.clipvault.android.ui.navigation

import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.runtime.Composable
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import com.clipvault.android.data.repository.SyncRepository
import com.clipvault.android.ui.screens.home.HomeScreen
import com.clipvault.android.ui.screens.home.HomeViewModel
import com.clipvault.android.ui.screens.pairing.PairingScreen
import com.clipvault.android.ui.screens.pairing.PairingViewModel
import com.clipvault.android.ui.screens.settings.SettingsScreen
import com.clipvault.android.ui.screens.settings.SettingsViewModel
import com.clipvault.android.updater.AppUpdater

private object Routes {
    const val HOME = "home"
    const val PAIRING = "pairing"
    const val SETTINGS = "settings"
}

private val SmoothEasing = CubicBezierEasing(0.22f, 1f, 0.36f, 1f)
private const val TRANSITION_MS = 320

@Composable
fun AppNavGraph(
    repository: SyncRepository,
    updater: AppUpdater,
) {
    val navController = rememberNavController()

    NavHost(
        navController = navController,
        startDestination = Routes.HOME,
        enterTransition = {
            slideInHorizontally(
                animationSpec = tween(TRANSITION_MS, easing = SmoothEasing),
                initialOffsetX = { fullWidth -> (fullWidth * 0.28f).toInt() },
            ) + fadeIn(animationSpec = tween(TRANSITION_MS, easing = SmoothEasing))
        },
        exitTransition = {
            slideOutHorizontally(
                animationSpec = tween(TRANSITION_MS, easing = SmoothEasing),
                targetOffsetX = { fullWidth -> -(fullWidth * 0.14f).toInt() },
            ) + fadeOut(animationSpec = tween(TRANSITION_MS - 60, easing = SmoothEasing))
        },
        popEnterTransition = {
            slideInHorizontally(
                animationSpec = tween(TRANSITION_MS, easing = SmoothEasing),
                initialOffsetX = { fullWidth -> -(fullWidth * 0.14f).toInt() },
            ) + fadeIn(animationSpec = tween(TRANSITION_MS, easing = SmoothEasing))
        },
        popExitTransition = {
            slideOutHorizontally(
                animationSpec = tween(TRANSITION_MS, easing = SmoothEasing),
                targetOffsetX = { fullWidth -> (fullWidth * 0.28f).toInt() },
            ) + fadeOut(animationSpec = tween(TRANSITION_MS - 60, easing = SmoothEasing))
        },
    ) {
        composable(Routes.HOME) {
            val vm: HomeViewModel = viewModel(factory = HomeViewModel.Factory(repository, updater))
            HomeScreen(
                viewModel = vm,
                onOpenPairing = { navController.navigate(Routes.PAIRING) },
                onOpenSettings = { navController.navigate(Routes.SETTINGS) },
            )
        }
        composable(Routes.PAIRING) {
            val vm: PairingViewModel = viewModel(factory = PairingViewModel.Factory(repository))
            PairingScreen(
                viewModel = vm,
                onPaired = { navController.popBackStack() },
                onBack = { navController.popBackStack() },
            )
        }
        composable(Routes.SETTINGS) {
            val vm: SettingsViewModel = viewModel(factory = SettingsViewModel.Factory(repository, updater))
            SettingsScreen(
                viewModel = vm,
                onBack = { navController.popBackStack() },
            )
        }
    }
}
