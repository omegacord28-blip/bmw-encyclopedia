package com.family.wishes.ui.screens

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.family.wishes.data.Wish
import com.family.wishes.data.WishDraft
import com.family.wishes.data.WishType
import com.family.wishes.ui.Base64Image
import com.family.wishes.ui.WishesTopBar
import com.family.wishes.util.ImageCodec
import com.family.wishes.util.isValidLink
import com.family.wishes.util.normalizeLink
import com.family.wishes.util.pretty
import com.family.wishes.util.toUtcMillis
import com.family.wishes.util.utcMillisToLocalDate
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun EditScreen(
    wish: Wish?,
    isNew: Boolean,
    saving: Boolean,
    snackbar: SnackbarHostState,
    onBack: () -> Unit,
    onSave: (WishDraft) -> Unit,
) {
    // Редагувати неіснуюче бажання (видалили на іншому телефоні) не можна.
    if (!isNew && wish == null) {
        LaunchedEffect(Unit) { onBack() }
        return
    }

    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val key = wish?.id ?: "new"

    var typeKey by rememberSaveable(key) { mutableStateOf((wish?.type ?: WishType.WISH).key) }
    var title by rememberSaveable(key) { mutableStateOf(wish?.title.orEmpty()) }
    var description by rememberSaveable(key) { mutableStateOf(wish?.description.orEmpty()) }
    var link by rememberSaveable(key) { mutableStateOf(wish?.link.orEmpty()) }
    var dateMillis by rememberSaveable(key) { mutableStateOf(wish?.targetDate?.toUtcMillis()) }
    var triedSave by rememberSaveable(key) { mutableStateOf(false) }
    // base64 картинки завеликий для saved state — тримаємо лише в памʼяті.
    var image by remember(key) { mutableStateOf(wish?.imageBase64.orEmpty()) }
    var processing by remember { mutableStateOf(false) }
    var showDatePicker by rememberSaveable { mutableStateOf(false) }

    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) {
            scope.launch {
                processing = true
                try {
                    image = withContext(Dispatchers.Default) { ImageCodec.compressToBase64(context, uri) }
                } catch (e: Exception) {
                    snackbar.showSnackbar("Не вдалося обробити картинку")
                } finally {
                    processing = false
                }
            }
        }
    }

    val titleMissing = title.isBlank()
    val linkInvalid = !isValidLink(link)
    val type = WishType.fromKey(typeKey)

    Scaffold(
        topBar = { WishesTopBar(title = if (isNew) "Нове бажання" else "Редагування", onBack = onBack) },
        snackbarHost = { SnackbarHost(snackbar) },
    ) { padding ->
        Column(
            modifier = Modifier.padding(padding).imePadding().verticalScroll(rememberScrollState()).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                WishType.entries.forEach { t ->
                    FilterChip(
                        selected = t == type,
                        onClick = { typeKey = t.key },
                        label = { Text("${t.emoji} ${t.label}", maxLines = 1) },
                        modifier = Modifier.weight(1f),
                    )
                }
            }

            OutlinedTextField(
                value = title,
                onValueChange = { title = it },
                label = { Text("Назва *") },
                singleLine = true,
                isError = triedSave && titleMissing,
                supportingText = { if (triedSave && titleMissing) Text("Введіть назву") },
                modifier = Modifier.fillMaxWidth(),
            )
            OutlinedTextField(
                value = description,
                onValueChange = { description = it },
                label = { Text("Опис") },
                minLines = 3,
                modifier = Modifier.fillMaxWidth(),
            )
            OutlinedTextField(
                value = link,
                onValueChange = { link = it },
                label = { Text("Посилання") },
                singleLine = true,
                isError = linkInvalid,
                supportingText = { if (linkInvalid) Text("Схоже, це не посилання") },
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri),
                modifier = Modifier.fillMaxWidth(),
            )

            // Картинка
            Text("Картинка", style = MaterialTheme.typography.titleSmall)
            if (image.isNotEmpty()) {
                Base64Image(
                    base64 = image,
                    targetPx = 600,
                    modifier = Modifier.fillMaxWidth().heightIn(max = 240.dp).clip(RoundedCornerShape(16.dp)),
                    contentScale = ContentScale.Fit,
                )
            }
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                OutlinedButton(
                    onClick = { picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) },
                    enabled = !processing,
                ) { Text(if (image.isEmpty()) "🖼 Обрати з галереї" else "🖼 Замінити") }
                if (image.isNotEmpty()) {
                    TextButton(onClick = { image = "" }, enabled = !processing) { Text("Прибрати") }
                }
                if (processing) CircularProgressIndicator(modifier = Modifier.height(24.dp))
            }

            // Бажана дата
            Text("Бажана дата (необовʼязково)", style = MaterialTheme.typography.titleSmall)
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                OutlinedButton(onClick = { showDatePicker = true }) {
                    Text("📅 " + (dateMillis?.utcMillisToLocalDate()?.pretty() ?: "Обрати дату"))
                }
                if (dateMillis != null) {
                    TextButton(onClick = { dateMillis = null }) { Text("Без дати") }
                }
            }

            Spacer(Modifier.height(8.dp))
            Button(
                onClick = {
                    triedSave = true
                    if (!titleMissing && !linkInvalid) {
                        onSave(
                            WishDraft(
                                type = type,
                                title = title.trim(),
                                description = description.trim(),
                                link = normalizeLink(link),
                                imageBase64 = image,
                                targetDate = dateMillis?.utcMillisToLocalDate(),
                            )
                        )
                    }
                },
                enabled = !saving && !processing,
                modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp),
            ) {
                if (saving) {
                    CircularProgressIndicator(modifier = Modifier.height(20.dp), strokeWidth = 2.dp)
                } else {
                    Text(if (isNew) "Додати бажання" else "Зберегти")
                }
            }
            Spacer(Modifier.height(24.dp))
        }
    }

    if (showDatePicker) {
        val state = rememberDatePickerState(initialSelectedDateMillis = dateMillis)
        DatePickerDialog(
            onDismissRequest = { showDatePicker = false },
            confirmButton = {
                TextButton(onClick = {
                    dateMillis = state.selectedDateMillis
                    showDatePicker = false
                }) { Text("Обрати") }
            },
            dismissButton = { TextButton(onClick = { showDatePicker = false }) { Text("Скасувати") } },
        ) {
            DatePicker(state = state)
        }
    }
}
