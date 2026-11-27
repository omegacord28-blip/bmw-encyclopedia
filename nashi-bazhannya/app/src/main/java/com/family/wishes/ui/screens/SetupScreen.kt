package com.family.wishes.ui.screens

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.family.wishes.AppViewModel
import com.family.wishes.data.CodeGenerator
import com.family.wishes.data.Role

/** Перший запуск: роль → «Створити пару» або «Приєднатися за кодом». */
@Composable
fun SetupScreen(vm: AppViewModel) {
    var roleKey by rememberSaveable { mutableStateOf<String?>(null) }
    val role = Role.fromKey(roleKey)
    val busy by vm.setupBusy.collectAsStateWithLifecycle()
    val error by vm.setupError.collectAsStateWithLifecycle()

    BackHandler(enabled = role != null && !busy) {
        roleKey = null
        vm.clearSetupError()
    }

    Column(
        modifier = Modifier.fillMaxSize().systemBarsPadding().verticalScroll(rememberScrollState()).padding(24.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        Text("💞", fontSize = 64.sp)
        Text("Наші бажання", style = MaterialTheme.typography.headlineLarge, fontWeight = FontWeight.Bold)
        Text(
            "Спільний список бажань для двох",
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Spacer(Modifier.height(32.dp))

        if (role == null) {
            RoleStep(onPick = { roleKey = it.key })
        } else {
            PairStep(
                role = role,
                busy = busy,
                error = error,
                onChangeRole = { roleKey = null; vm.clearSetupError() },
                onCreate = { vm.createPair(role) },
                onJoin = { code -> vm.joinPair(role, code) },
            )
        }
    }
}

@Composable
private fun RoleStep(onPick: (Role) -> Unit) {
    Text("Хто ви?", style = MaterialTheme.typography.titleLarge)
    Spacer(Modifier.height(16.dp))
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        RoleCard("🤵", Role.HUSBAND, Modifier.weight(1f), onPick)
        RoleCard("👰", Role.WIFE, Modifier.weight(1f), onPick)
    }
}

@Composable
private fun RoleCard(emoji: String, role: Role, modifier: Modifier, onPick: (Role) -> Unit) {
    Card(
        onClick = { onPick(role) },
        modifier = modifier,
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.primaryContainer),
    ) {
        Column(
            modifier = Modifier.fillMaxWidth().padding(vertical = 28.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Text(emoji, fontSize = 48.sp)
            Spacer(Modifier.height(8.dp))
            Text(role.title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
        }
    }
}

@Composable
private fun PairStep(
    role: Role,
    busy: Boolean,
    error: String?,
    onChangeRole: () -> Unit,
    onCreate: () -> Unit,
    onJoin: (String) -> Unit,
) {
    var code by rememberSaveable { mutableStateOf("") }

    Row(verticalAlignment = Alignment.CenterVertically) {
        Text("Ви: ${role.title}", style = MaterialTheme.typography.titleMedium)
        TextButton(onClick = onChangeRole, enabled = !busy) { Text("змінити") }
    }
    Spacer(Modifier.height(16.dp))

    Button(onClick = onCreate, enabled = !busy, modifier = Modifier.fillMaxWidth().height(56.dp)) {
        Text("✨ Створити пару")
    }
    Text(
        "Отримаєте код, який треба передати партнеру",
        style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier.padding(top = 4.dp),
    )

    Spacer(Modifier.height(24.dp))
    Row(verticalAlignment = Alignment.CenterVertically) {
        HorizontalDivider(modifier = Modifier.weight(1f))
        Text("  або  ", color = MaterialTheme.colorScheme.onSurfaceVariant)
        HorizontalDivider(modifier = Modifier.weight(1f))
    }
    Spacer(Modifier.height(24.dp))

    OutlinedTextField(
        value = code,
        onValueChange = { input ->
            code = input.uppercase().filter { it in 'A'..'Z' || it in '0'..'9' }.take(CodeGenerator.LENGTH)
        },
        label = { Text("Код пари") },
        singleLine = true,
        enabled = !busy,
        keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Characters),
        textStyle = MaterialTheme.typography.titleLarge.copy(textAlign = TextAlign.Center, letterSpacing = 4.sp),
        modifier = Modifier.fillMaxWidth(),
    )
    Spacer(Modifier.height(12.dp))
    OutlinedButton(
        onClick = { onJoin(code) },
        enabled = !busy && code.length == CodeGenerator.LENGTH,
        modifier = Modifier.fillMaxWidth().height(56.dp),
    ) { Text("🔑 Приєднатися за кодом") }

    Spacer(Modifier.height(16.dp))
    if (busy) CircularProgressIndicator()
    if (error != null) {
        Text(error, color = MaterialTheme.colorScheme.error, textAlign = TextAlign.Center)
    }
}
