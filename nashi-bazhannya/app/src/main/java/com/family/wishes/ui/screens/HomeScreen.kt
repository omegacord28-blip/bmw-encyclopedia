package com.family.wishes.ui.screens

import android.content.Intent
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.family.wishes.data.Family
import com.family.wishes.data.Role
import com.family.wishes.data.Wish
import com.family.wishes.ui.WishesTopBar

@Composable
fun HomeScreen(
    role: Role,
    code: String,
    family: Family?,
    wishes: List<Wish>,
    syncError: String?,
    snackbar: SnackbarHostState,
    onOpenList: (Role) -> Unit,
    onLeave: () -> Unit,
) {
    val context = LocalContext.current
    var confirmLeave by rememberSaveable { mutableStateOf(false) }
    val partner = role.partner

    val mine = wishes.filter { it.ownerRole == role }
    val theirs = wishes.filter { it.ownerRole == partner }

    Scaffold(
        topBar = { WishesTopBar("💞 Наші бажання") },
        snackbarHost = { SnackbarHost(snackbar) },
    ) { padding ->
        Column(
            modifier = Modifier.padding(padding).verticalScroll(rememberScrollState()).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            // Код пари
            Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceVariant)) {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(16.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text("Код пари", style = MaterialTheme.typography.labelMedium)
                        Text(
                            code,
                            style = MaterialTheme.typography.headlineMedium,
                            fontWeight = FontWeight.Bold,
                            letterSpacing = 4.sp,
                            color = MaterialTheme.colorScheme.primary,
                        )
                        Text("Ви: ${role.title}", style = MaterialTheme.typography.bodySmall)
                    }
                    Button(onClick = {
                        val send = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(
                                Intent.EXTRA_TEXT,
                                "Приєднуйся до нашої пари в застосунку «Наші бажання» 💞\nМій код: $code\nТвоя роль: ${partner.title}",
                            )
                        }
                        context.startActivity(Intent.createChooser(send, "Поділитися кодом"))
                    }) {
                        Icon(Icons.Default.Share, contentDescription = null)
                        Text("  Поділитися")
                    }
                }
            }

            if (family != null && !family.isComplete) {
                Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.tertiaryContainer)) {
                    Text(
                        "⏳ ${partner.title} ще не приєднався(-лась). Надішліть код пари — він(вона) вводить його в застосунку на «Приєднатися за кодом» і обирає роль «${partner.title}».",
                        modifier = Modifier.padding(16.dp),
                        color = MaterialTheme.colorScheme.onTertiaryContainer,
                    )
                }
            }

            if (syncError != null) {
                Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.errorContainer)) {
                    Text(
                        "⚠️ $syncError",
                        modifier = Modifier.padding(16.dp),
                        color = MaterialTheme.colorScheme.onErrorContainer,
                    )
                }
            }

            // Дві великі комірки
            Row(
                modifier = Modifier.height(IntrinsicSize.Max),
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                WishCell(
                    emoji = "🎀",
                    title = "Мої бажання",
                    waiting = mine.count { !it.done },
                    done = mine.count { it.done },
                    container = MaterialTheme.colorScheme.primaryContainer,
                    content = MaterialTheme.colorScheme.onPrimaryContainer,
                    onClick = { onOpenList(role) },
                    modifier = Modifier.weight(1f).fillMaxHeight(),
                )
                WishCell(
                    emoji = "🎁",
                    title = "Бажання ${partner.genitive}",
                    waiting = theirs.count { !it.done },
                    done = theirs.count { it.done },
                    container = MaterialTheme.colorScheme.secondaryContainer,
                    content = MaterialTheme.colorScheme.onSecondaryContainer,
                    onClick = { onOpenList(partner) },
                    modifier = Modifier.weight(1f).fillMaxHeight(),
                )
            }

            Spacer(Modifier.height(8.dp))
            OutlinedButton(onClick = { confirmLeave = true }, modifier = Modifier.fillMaxWidth()) {
                Text("Вийти з пари")
            }
        }
    }

    if (confirmLeave) {
        AlertDialog(
            onDismissRequest = { confirmLeave = false },
            title = { Text("Вийти з пари?") },
            text = {
                Text(
                    "На цьому телефоні буде забуто роль і код. Бажання залишаться в хмарі — щоб повернутися, " +
                        "знову введіть код $code."
                )
            },
            confirmButton = {
                TextButton(onClick = { confirmLeave = false; onLeave() }) { Text("Вийти") }
            },
            dismissButton = {
                TextButton(onClick = { confirmLeave = false }) { Text("Скасувати") }
            },
        )
    }
}

@Composable
private fun WishCell(
    emoji: String,
    title: String,
    waiting: Int,
    done: Int,
    container: Color,
    content: Color,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Card(
        onClick = onClick,
        modifier = modifier.heightIn(min = 200.dp),
        colors = CardDefaults.cardColors(containerColor = container, contentColor = content),
    ) {
        Column(modifier = Modifier.padding(16.dp)) {
            Text(emoji, fontSize = 44.sp)
            Spacer(Modifier.height(8.dp))
            Text(title, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            Spacer(Modifier.weight(1f).heightIn(min = 16.dp))
            Text("⏳ чекають: $waiting", style = MaterialTheme.typography.bodyLarge)
            Text("✅ виконано: $done", style = MaterialTheme.typography.bodyLarge)
        }
    }
}
