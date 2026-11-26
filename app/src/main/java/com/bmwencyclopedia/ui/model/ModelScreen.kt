package com.bmwencyclopedia.ui.model

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import com.bmwencyclopedia.AppGraph
import com.bmwencyclopedia.data.CarModel
import com.bmwencyclopedia.data.Engine
import com.bmwencyclopedia.data.GalleryImage
import com.bmwencyclopedia.data.MVersion
import com.bmwencyclopedia.data.formatCc
import com.bmwencyclopedia.data.formatLiters
import com.bmwencyclopedia.data.hpToKw
import com.bmwencyclopedia.ui.components.CodeChip
import com.bmwencyclopedia.ui.components.MBadge
import com.bmwencyclopedia.ui.components.MStripes
import com.bmwencyclopedia.ui.components.StarButton
import com.bmwencyclopedia.ui.theme.BmwBlue
import com.bmwencyclopedia.ui.theme.BmwBlueDark
import com.bmwencyclopedia.ui.theme.BmwBlueLight
import com.bmwencyclopedia.ui.theme.MRed

private sealed interface GalleryState {
    data object Loading : GalleryState
    data object Empty : GalleryState
    data class Ready(val images: List<GalleryImage>) : GalleryState
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ModelScreen(modelId: String, onBack: () -> Unit, onOpenPhoto: (Int) -> Unit) {
    val model = AppGraph.models.get(modelId)
    val favs by AppGraph.favorites.ids.collectAsState()

    Scaffold(
        containerColor = MaterialTheme.colorScheme.background,
        topBar = {
            TopAppBar(
                title = {
                    Text(model?.name ?: "Модель", maxLines = 1, overflow = TextOverflow.Ellipsis, fontWeight = FontWeight.Bold)
                },
                navigationIcon = {
                    IconButton(onClick = onBack, modifier = Modifier.size(56.dp)) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, "Назад", Modifier.size(28.dp))
                    }
                },
                actions = {
                    if (model != null) {
                        StarButton(isFavorite = model.id in favs, onClick = { AppGraph.favorites.toggle(model.id) })
                    }
                },
                colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.background),
            )
        },
    ) { padding ->
        if (model == null) {
            Box(Modifier.padding(padding).fillMaxSize(), contentAlignment = Alignment.Center) {
                Text("Модель не знайдено")
            }
        } else {
            ModelContent(model, onOpenPhoto, Modifier.padding(padding))
        }
    }
}

@Composable
private fun ModelContent(model: CarModel, onOpenPhoto: (Int) -> Unit, modifier: Modifier = Modifier) {
    Column(
        modifier = modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(bottom = 32.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Header(model)
        PhotoGallery(model, onOpenPhoto)

        Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            if (model.isM) MCarBanner()

            Section("Історія створення") { BodyText(model.hist) }
            Section("Тип кузова") { BodyText(model.body) }

            if (model.eng.isNotEmpty()) {
                Section("Двигуни") {
                    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        model.eng.forEach { EngineCard(it) }
                    }
                }
            }
            if (model.tr.isNotEmpty()) {
                Section("Коробки передач") { Bullets(model.tr) }
            }
            if (model.acc != null || model.top != null) {
                Section("Динаміка") { Stats(model.acc, model.top) }
            }

            if (model.m.isNotEmpty()) MSection(model)

            Section("Інтер'єр") { BodyText(model.interior) }
            if (model.facts.isNotEmpty()) {
                Section("Цікаві факти") { Bullets(model.facts) }
            }

            Text(
                "Технічні дані подано за відкритими джерелами; значення залежать від ринку й року випуску. " +
                    "Знак ≈ означає орієнтовне значення. Фото — Wikimedia Commons (вільні ліцензії), автор і ліцензія вказані під фото.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(top = 8.dp),
            )
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Header(model: CarModel) {
    Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(model.name, fontSize = 26.sp, fontWeight = FontWeight.ExtraBold, lineHeight = 30.sp)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            CodeChip(model.code)
            Chip(model.yearsLabel)
            Chip(model.series)
            if (model.hasM) MBadge()
        }
    }
}

@Composable
private fun Chip(text: String) {
    Surface(color = MaterialTheme.colorScheme.surfaceVariant, shape = RoundedCornerShape(8.dp)) {
        Text(
            text,
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 3.dp),
            style = MaterialTheme.typography.labelLarge,
            color = MaterialTheme.colorScheme.onSurface,
        )
    }
}

// ---------- Галерея ----------

@Composable
private fun PhotoGallery(model: CarModel, onOpenPhoto: (Int) -> Unit) {
    var attempt by remember { mutableIntStateOf(0) }
    val state by produceState<GalleryState>(GalleryState.Loading, model.id, attempt) {
        value = GalleryState.Loading
        val images = AppGraph.gallery.load(model)
        value = if (images.isEmpty()) GalleryState.Empty else GalleryState.Ready(images)
    }

    when (val s = state) {
        GalleryState.Loading -> Box(Modifier.fillMaxWidth().height(200.dp), contentAlignment = Alignment.Center) {
            CircularProgressIndicator(color = BmwBlue)
        }

        GalleryState.Empty -> Column(
            Modifier.fillMaxWidth().padding(horizontal = 16.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text(
                "Фото недоступні. Перевірте підключення до інтернету — після першого завантаження вони зберігаються для офлайн-перегляду.",
                textAlign = TextAlign.Center,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Button(onClick = { attempt++ }, modifier = Modifier.height(52.dp)) { Text("Спробувати ще раз") }
        }

        is GalleryState.Ready -> LazyRow(
            contentPadding = PaddingValues(horizontal = 16.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            itemsIndexed(s.images) { index, img ->
                PhotoCard(img, onClick = { onOpenPhoto(index) })
            }
        }
    }
}

@Composable
private fun PhotoCard(img: GalleryImage, onClick: () -> Unit) {
    Column(Modifier.width(300.dp)) {
        AsyncImage(
            model = img.url,
            contentDescription = img.angle.label,
            contentScale = ContentScale.Crop,
            modifier = Modifier
                .fillMaxWidth()
                .height(200.dp)
                .clip(RoundedCornerShape(18.dp))
                .background(MaterialTheme.colorScheme.surfaceVariant)
                .clickable(onClick = onClick),
        )
        Spacer(Modifier.height(6.dp))
        Text(img.angle.label, fontWeight = FontWeight.SemiBold, color = BmwBlueLight)
        Text(
            "${img.author} · ${img.license}",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

// ---------- Блоки ----------

@Composable
private fun Section(title: String, content: @Composable () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.width(4.dp).height(22.dp).background(BmwBlue, RoundedCornerShape(2.dp)))
            Spacer(Modifier.width(10.dp))
            Text(title, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
        }
        content()
    }
}

@Composable
private fun BodyText(text: String) {
    Card(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(16.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
    ) {
        Text(text, modifier = Modifier.padding(16.dp), style = MaterialTheme.typography.bodyLarge, lineHeight = 24.sp)
    }
}

@Composable
private fun Bullets(items: List<String>) {
    Card(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(16.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
    ) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            items.forEach {
                Row {
                    Text("•", color = BmwBlueLight, fontWeight = FontWeight.Bold, modifier = Modifier.width(18.dp))
                    Text(it, style = MaterialTheme.typography.bodyLarge, lineHeight = 22.sp)
                }
            }
        }
    }
}

@Composable
private fun Stats(acc: String?, top: String?) {
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        StatTile("Розгін 0–100 км/год", acc ?: "—", Modifier.weight(1f))
        StatTile("Макс. швидкість", top ?: "—", Modifier.weight(1f))
    }
}

@Composable
private fun StatTile(label: String, value: String, modifier: Modifier = Modifier) {
    Card(
        modifier = modifier,
        shape = RoundedCornerShape(16.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceVariant),
    ) {
        Column(Modifier.padding(14.dp)) {
            Text(label, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Spacer(Modifier.height(4.dp))
            Text(value, fontSize = 17.sp, fontWeight = FontWeight.Bold, color = BmwBlueLight)
        }
    }
}

@Composable
private fun EngineCard(e: Engine, modifier: Modifier = Modifier) {
    Card(
        modifier = modifier.fillMaxWidth(),
        shape = RoundedCornerShape(16.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceVariant),
    ) {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(e.name, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
            if (e.years != null) {
                Text(e.years, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            Spacer(Modifier.height(4.dp))
            if (e.displacementCc != null) {
                SpecRow("Об'єм", "${formatLiters(e.displacementCc)} (${formatCc(e.displacementCc)})")
            }
            if (e.cylinders != null) {
                SpecRow("Циліндри", if (e.layout != null) "${e.cylinders} (${e.layout})" else "${e.cylinders}")
            } else if (e.layout != null) {
                SpecRow("Тип", e.layout)
            }
            SpecRow("Потужність", "${e.hp} к.с. (${hpToKw(e.hp)} кВт)")
            SpecRow("Крутний момент", e.torqueNm?.let { "$it Н·м" } ?: "—")
            SpecRow("Паливо", e.fuel)
            if (e.note != null) {
                Spacer(Modifier.height(2.dp))
                Text(e.note, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

@Composable
private fun SpecRow(label: String, value: String) {
    Row(Modifier.fillMaxWidth()) {
        Text(label, modifier = Modifier.weight(0.42f), color = MaterialTheme.colorScheme.onSurfaceVariant, fontSize = 14.sp)
        Text(value, modifier = Modifier.weight(0.58f), fontWeight = FontWeight.SemiBold, fontSize = 14.sp)
    }
}

// ---------- M-версії ----------

@Composable
private fun MCarBanner() {
    Row(
        Modifier
            .fillMaxWidth()
            .background(Color(0xFF0F1626), RoundedCornerShape(16.dp))
            .padding(14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        MStripes(height = 32.dp)
        Spacer(Modifier.width(12.dp))
        Text(
            "Цей автомобіль створено підрозділом BMW M (BMW Motorsport GmbH).",
            fontWeight = FontWeight.SemiBold,
        )
    }
}

@Composable
private fun MSection(model: CarModel) {
    Card(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(20.dp),
        colors = CardDefaults.cardColors(containerColor = Color(0xFF0F1626)),
        border = BorderStroke(1.5.dp, Brush.horizontalGradient(listOf(BmwBlueLight, BmwBlueDark, MRed))),
    ) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                MStripes(height = 30.dp)
                Spacer(Modifier.width(12.dp))
                Column {
                    Text("M-версії", fontSize = 22.sp, fontWeight = FontWeight.ExtraBold, color = Color.White)
                    Text("Спортивні версії від BMW M", style = MaterialTheme.typography.bodySmall, color = BmwBlueLight)
                }
            }
            model.m.forEachIndexed { index, v ->
                if (index > 0) Box(Modifier.fillMaxWidth().height(1.dp).background(Color(0xFF2A3447)))
                MVersionBlock(v)
            }
        }
    }
}

@Composable
private fun MVersionBlock(v: MVersion) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(v.name, fontSize = 19.sp, fontWeight = FontWeight.Bold, color = Color.White)
        Text(v.years, color = BmwBlueLight, style = MaterialTheme.typography.labelLarge)
        Text(v.desc, style = MaterialTheme.typography.bodyLarge, lineHeight = 22.sp)
        v.eng.forEach { EngineCard(it) }
        if (v.tr.isNotEmpty()) {
            Text("Коробки: " + v.tr.joinToString("; "), style = MaterialTheme.typography.bodyMedium)
        }
        if (v.acc != null || v.top != null) Stats(v.acc, v.top)
        if (v.facts.isNotEmpty()) Bullets(v.facts)
    }
}
