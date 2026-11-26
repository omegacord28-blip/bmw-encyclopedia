package com.bmwencyclopedia.ui.home

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Star
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bmwencyclopedia.AppGraph
import com.bmwencyclopedia.data.Era
import com.bmwencyclopedia.data.pluralModels
import com.bmwencyclopedia.ui.components.MStripes
import com.bmwencyclopedia.ui.components.ModelCard
import com.bmwencyclopedia.ui.theme.BmwBlue
import com.bmwencyclopedia.ui.theme.BmwBlueLight

@Composable
fun HomeScreen(
    onEra: (Era) -> Unit,
    onMModels: () -> Unit,
    onFavorites: () -> Unit,
    onModel: (String) -> Unit,
) {
    val repo = AppGraph.models
    val favs by AppGraph.favorites.ids.collectAsState()
    var query by rememberSaveable { mutableStateOf("") }
    val searching = query.isNotBlank()
    val results = if (searching) repo.search(query) else emptyList()

    Scaffold(containerColor = MaterialTheme.colorScheme.background) { padding ->
        LazyColumn(
            modifier = Modifier.padding(padding),
            contentPadding = PaddingValues(horizontal = 16.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            item {
                Column(
                    Modifier
                        .fillMaxWidth()
                        .background(
                            Brush.linearGradient(listOf(Color(0xFF0F3E80), Color(0xFF0D1015))),
                            RoundedCornerShape(24.dp),
                        )
                        .padding(20.dp)
                ) {
                    Text(
                        buildAnnotatedString {
                            withStyle(SpanStyle(color = BmwBlueLight, fontWeight = FontWeight.ExtraBold)) { append("BMW") }
                            append(" Енциклопедія")
                        },
                        fontSize = 32.sp,
                        fontWeight = FontWeight.Bold,
                        color = Color.White,
                    )
                    Spacer(Modifier.height(6.dp))
                    Text(
                        "Усі моделі від Dixi 3/15 (1929) до сьогодні: двигуни, історія, фото.",
                        color = Color(0xFFC9D6E8),
                        fontSize = 15.sp,
                    )
                    Spacer(Modifier.height(16.dp))
                    FilledTonalButton(
                        onClick = onFavorites,
                        modifier = Modifier.fillMaxWidth().height(56.dp),
                        shape = RoundedCornerShape(16.dp),
                    ) {
                        Icon(Icons.Filled.Star, null, Modifier.size(24.dp))
                        Spacer(Modifier.size(10.dp))
                        Text("Вибране (${favs.size})", fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
                    }
                }
            }

            item {
                OutlinedTextField(
                    value = query,
                    onValueChange = { query = it },
                    modifier = Modifier.fillMaxWidth(),
                    singleLine = true,
                    shape = RoundedCornerShape(16.dp),
                    placeholder = { Text("Пошук моделі: E30, M3, 507, X5…") },
                    leadingIcon = { Icon(Icons.Filled.Search, null) },
                    trailingIcon = {
                        if (searching) {
                            IconButton(onClick = { query = "" }) { Icon(Icons.Filled.Close, "Очистити") }
                        }
                    },
                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                )
            }

            if (!searching) {
                item {
                    Text(
                        "Оберіть епоху",
                        style = MaterialTheme.typography.titleLarge,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier.padding(top = 4.dp),
                    )
                }
                items(Era.entries.chunked(2), key = { it.first().id }) { pair ->
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        pair.forEach { era ->
                            EraButton(
                                era = era,
                                count = repo.byEra(era).size,
                                onClick = { onEra(era) },
                                modifier = Modifier.weight(1f),
                            )
                        }
                    }
                }
                item {
                    OutlinedButton(
                        onClick = onMModels,
                        modifier = Modifier.fillMaxWidth().height(64.dp),
                        shape = RoundedCornerShape(18.dp),
                    ) {
                        MStripes(height = 26.dp)
                        Spacer(Modifier.size(12.dp))
                        Column {
                            Text("Усі M-версії", fontSize = 18.sp, fontWeight = FontWeight.Bold)
                            Text(
                                pluralModels(repo.mModels().size) + " з версіями BMW M",
                                fontSize = 13.sp,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                }
            } else {
                item {
                    Text(
                        if (results.isEmpty()) "Нічого не знайдено" else "Знайдено: ${pluralModels(results.size)}",
                        style = MaterialTheme.typography.titleMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                items(results, key = { it.id }) { m ->
                    ModelCard(
                        model = m,
                        isFavorite = m.id in favs,
                        onToggleFavorite = { AppGraph.favorites.toggle(m.id) },
                        onClick = { onModel(m.id) },
                    )
                }
            }
        }
    }
}

@Composable
private fun EraButton(era: Era, count: Int, onClick: () -> Unit, modifier: Modifier = Modifier) {
    Button(
        onClick = onClick,
        modifier = modifier.height(88.dp),
        shape = RoundedCornerShape(18.dp),
        colors = ButtonDefaults.buttonColors(containerColor = BmwBlue, contentColor = Color.White),
        contentPadding = PaddingValues(horizontal = 12.dp, vertical = 8.dp),
    ) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Text(era.label, fontSize = 18.sp, fontWeight = FontWeight.Bold)
            Spacer(Modifier.height(2.dp))
            Text(pluralModels(count), fontSize = 13.sp, color = Color(0xFFD6E6FF))
        }
    }
}
