package com.clipvault.android.ui.navigation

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

@Composable
fun AppNavGraph(
    repository: SyncRepository,
    updater: AppUpdater,
    onSendCurrentClipboard: () -> Unit,
) {
    val navController = rememberNavController()

    NavHost(navController = navController, startDestination = Routes.HOME) {
        composable(Routes.HOME) {
            val vm: HomeViewModel = viewModel(factory = HomeViewModel.Factory(repository, updater))
            HomeScreen(
                viewModel = vm,
                onOpenPairing = { navController.navigate(Routes.PAIRING) },
                onOpenSettings = { navController.navigate(Routes.SETTINGS) },
                onSendCurrentClipboard = onSendCurrentClipboard,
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
