package com.family.wishes.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import com.family.wishes.AppViewModel
import com.family.wishes.data.Role
import com.family.wishes.data.Session
import com.family.wishes.ui.screens.DetailScreen
import com.family.wishes.ui.screens.EditScreen
import com.family.wishes.ui.screens.HistoryScreen
import com.family.wishes.ui.screens.HomeScreen
import com.family.wishes.ui.screens.SetupScreen

@Composable
fun WishesRoot(vm: AppViewModel = viewModel()) {
    val uid by vm.uid.collectAsStateWithLifecycle()
    val session by vm.session.collectAsStateWithLifecycle()
    val authError by vm.authError.collectAsStateWithLifecycle()

    val u = uid
    val s = session
    when {
        u == null -> AuthGate(error = authError, onRetry = vm::signIn)
        s == null -> SetupScreen(vm)
        else -> MainFlow(vm, s, u)
    }
}

@Composable
private fun AuthGate(error: String?, onRetry: () -> Unit) {
    Column(
        modifier = Modifier.fillMaxSize().padding(32.dp),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        if (error == null) {
            CircularProgressIndicator()
            Text("Входимо…", modifier = Modifier.padding(top = 16.dp))
        } else {
            Text("💔", style = MaterialTheme.typography.displayMedium)
            Text(error, textAlign = TextAlign.Center, modifier = Modifier.padding(vertical = 16.dp))
            Text(
                "Перевірте інтернет і те, що в Firebase увімкнено Anonymous Auth, а google-services.json справжній.",
                style = MaterialTheme.typography.bodySmall,
                textAlign = TextAlign.Center,
            )
            Button(onClick = onRetry, modifier = Modifier.padding(top = 16.dp)) { Text("Спробувати ще раз") }
        }
    }
}

@Composable
private fun MainFlow(vm: AppViewModel, session: Session, uid: String) {
    val nav = rememberSaveable(saver = Navigator.Saver) { Navigator() }
    val snackbar = remember { SnackbarHostState() }
    val wishes by vm.wishes.collectAsStateWithLifecycle()
    val notes by vm.notes.collectAsStateWithLifecycle()
    val family by vm.family.collectAsStateWithLifecycle()
    val syncError by vm.syncError.collectAsStateWithLifecycle()
    val saving by vm.saving.collectAsStateWithLifecycle()

    LaunchedEffect(Unit) { vm.messages.collect { snackbar.showSnackbar(it) } }

    // Системна кнопка «Назад»: крок назад по стеку (на Home — стандартна поведінка: вихід).
    BackHandler(enabled = nav.canPop) { nav.pop() }

    AnimatedContent(
        targetState = nav.current,
        transitionSpec = { fadeIn(tween(180)) togetherWith fadeOut(tween(120)) },
        label = "screens",
    ) { screen ->
        when (screen) {
            Screen.Home -> HomeScreen(
                role = session.role,
                code = session.code,
                family = family,
                wishes = wishes,
                syncError = syncError,
                snackbar = snackbar,
                onOpenList = { owner -> nav.push(Screen.History(owner)) },
                onLeave = vm::leavePair,
            )

            is Screen.History -> HistoryScreen(
                owner = screen.owner,
                myRole = session.role,
                wishes = wishes,
                notes = notes,
                snackbar = snackbar,
                onBack = nav::pop,
                onOpen = { nav.push(Screen.Detail(it)) },
                onAdd = { nav.push(Screen.Edit(null)) },
            )

            is Screen.Detail -> DetailScreen(
                wish = wishes.firstOrNull { it.id == screen.wishId },
                note = notes[screen.wishId],
                myUid = uid,
                snackbar = snackbar,
                onBack = nav::pop,
                onEdit = { nav.push(Screen.Edit(screen.wishId)) },
                onDelete = { id -> vm.deleteWish(id) { nav.pop() } },
                onSetDone = vm::setDone,
                onSaveNote = vm::saveNote,
            )

            is Screen.Edit -> EditScreen(
                wish = screen.wishId?.let { id -> wishes.firstOrNull { it.id == id } },
                isNew = screen.wishId == null,
                saving = saving,
                snackbar = snackbar,
                onBack = nav::pop,
                onSave = { draft -> vm.saveWish(screen.wishId, draft) { nav.pop() } },
            )
        }
    }
}
