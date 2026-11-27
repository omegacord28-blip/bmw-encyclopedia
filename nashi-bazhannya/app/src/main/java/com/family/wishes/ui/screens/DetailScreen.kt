package com.family.wishes.ui.screens

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import com.family.wishes.data.PrivateNote
import com.family.wishes.data.Wish
import com.family.wishes.ui.Base64Image
import com.family.wishes.ui.WishesTopBar
import com.family.wishes.util.openLink
import com.family.wishes.util.pretty
import com.family.wishes.util.toLocalDate
import java.time.LocalDate

@Composable
fun DetailScreen(
    wish: Wish?,
    note: PrivateNote?,
    myUid: String,
    snackbar: SnackbarHostState,
    onBack: () -> Unit,
    onEdit: () -> Unit,
    onDelete: (String) -> Unit,
    onSetDone: (String, Boolean) -> Unit,
    onSaveNote: (wishId: String, note: String, planned: Boolean, announce: Boolean) -> Unit,
) {
    // Бажання могли видалити на іншому телефоні, поки ми його дивимось.
    if (wish == null) {
        LaunchedEffect(Unit) { onBack() }
        return
    }

    val context = LocalContext.current
    val mine = wish.ownerUid == myUid
    var confirmDelete by rememberSaveable { mutableStateOf(false) }
    val today = remember { LocalDate.now() }
    val overdue = !wish.done && wish.targetDate?.isBefore(today) == true

    Scaffold(
        topBar = { WishesTopBar(title = wish.type.label, onBack = onBack) },
        snackbarHost = { SnackbarHost(snackbar) },
    ) { padding ->
        Column(
            modifier = Modifier.padding(padding).verticalScroll(rememberScrollState()).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            if (wish.imageBase64.isNotEmpty()) {
                Base64Image(
                    base64 = wish.imageBase64,
                    targetPx = 900,
                    modifier = Modifier.fillMaxWidth().heightIn(max = 380.dp).clip(RoundedCornerShape(20.dp)),
                    contentScale = ContentScale.Fit,
                )
            }

            Surface(shape = MaterialTheme.shapes.small, color = MaterialTheme.colorScheme.primaryContainer) {
                Text(
                    "${wish.type.emoji} ${wish.type.label}",
                    style = MaterialTheme.typography.labelLarge,
                    color = MaterialTheme.colorScheme.onPrimaryContainer,
                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp),
                )
            }

            Text(wish.title, style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)

            if (wish.description.isNotBlank()) {
                Text(wish.description, style = MaterialTheme.typography.bodyLarge)
            }

            if (wish.link.isNotBlank()) {
                TextButton(onClick = { openLink(context, wish.link) }, modifier = Modifier.fillMaxWidth()) {
                    Text(
                        buildAnnotatedString {
                            append("🔗 ")
                            withStyle(SpanStyle(textDecoration = TextDecoration.Underline)) { append(wish.link.trim()) }
                        },
                        maxLines = 2,
                    )
                }
            }

            wish.targetDate?.let { date ->
                Text(
                    (if (overdue) "⚠️ Прострочено · " else "📅 Бажана дата: ") + date.pretty(),
                    style = MaterialTheme.typography.bodyLarge,
                    color = if (overdue) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurface,
                    fontWeight = if (overdue) FontWeight.SemiBold else FontWeight.Normal,
                )
            }

            if (wish.done) {
                Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.secondaryContainer)) {
                    Text(
                        "✅ Виконано" + (wish.doneAt?.let { " ${it.toLocalDate().pretty()}" } ?: ""),
                        modifier = Modifier.fillMaxWidth().padding(16.dp),
                        style = MaterialTheme.typography.titleMedium,
                        color = MaterialTheme.colorScheme.onSecondaryContainer,
                    )
                }
            }

            if (mine) {
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp), modifier = Modifier.fillMaxWidth()) {
                    Button(onClick = onEdit, modifier = Modifier.weight(1f)) { Text("✏️ Редагувати") }
                    OutlinedButton(
                        onClick = { confirmDelete = true },
                        modifier = Modifier.weight(1f),
                    ) { Text("🗑 Видалити", color = MaterialTheme.colorScheme.error) }
                }
            } else {
                if (wish.done) {
                    OutlinedButton(
                        onClick = { onSetDone(wish.id, false) },
                        modifier = Modifier.fillMaxWidth(),
                    ) { Text("Повернути в невиконані") }
                } else {
                    Button(
                        onClick = { onSetDone(wish.id, true) },
                        modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp),
                    ) { Text("✅ Позначити виконаним") }
                }
                PrivateNoteBlock(wishId = wish.id, note = note, onSave = onSaveNote)
            }
            Spacer(Modifier.height(24.dp))
        }
    }

    if (confirmDelete) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text("Видалити бажання?") },
            text = { Text("«${wish.title}» буде видалено в обох телефонах. Це не можна скасувати.") },
            confirmButton = {
                TextButton(onClick = { confirmDelete = false; onDelete(wish.id) }) {
                    Text("Видалити", color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text("Скасувати") } },
        )
    }
}

/** 🔒 Приватна нотатка і позначка «Беру на себе / планую». Бачить лише автор. */
@Composable
private fun PrivateNoteBlock(
    wishId: String,
    note: PrivateNote?,
    onSave: (wishId: String, note: String, planned: Boolean, announce: Boolean) -> Unit,
) {
    // Скидаємо локальний стан, коли збережене значення змінилося.
    var text by remember(wishId, note?.note) { mutableStateOf(note?.note.orEmpty()) }
    var planned by remember(wishId, note?.planned) { mutableStateOf(note?.planned == true) }
    val dirty = text.trim() != note?.note.orEmpty()

    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.tertiaryContainer.copy(alpha = 0.6f))) {
        Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(
                "🔒 Приватно — це бачите тільки ви",
                style = MaterialTheme.typography.titleSmall,
                fontWeight = FontWeight.SemiBold,
            )
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Беру на себе / планую", modifier = Modifier.weight(1f))
                Switch(
                    checked = planned,
                    onCheckedChange = {
                        planned = it
                        onSave(wishId, text, it, false)
                    },
                )
            }
            OutlinedTextField(
                value = text,
                onValueChange = { text = it },
                label = { Text("Приватна нотатка") },
                minLines = 3,
                modifier = Modifier.fillMaxWidth(),
            )
            Button(
                onClick = { onSave(wishId, text, planned, true) },
                enabled = dirty,
                modifier = Modifier.align(Alignment.End),
            ) { Text("Зберегти нотатку") }
        }
    }
}
