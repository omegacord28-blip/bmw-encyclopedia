package com.bmwencyclopedia.ui.components

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.outlined.Star
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import coil.compose.AsyncImage
import com.bmwencyclopedia.AppGraph
import com.bmwencyclopedia.data.Angle
import com.bmwencyclopedia.data.CarModel
import com.bmwencyclopedia.data.GalleryImage
import com.bmwencyclopedia.ui.theme.BmwBlueDark
import com.bmwencyclopedia.ui.theme.BmwBlueLight
import com.bmwencyclopedia.ui.theme.MRed
import com.bmwencyclopedia.ui.theme.StarYellow

@Composable
fun StarButton(isFavorite: Boolean, onClick: () -> Unit, modifier: Modifier = Modifier) {
    IconButton(onClick = onClick, modifier = modifier.size(52.dp)) {
        Icon(
            imageVector = if (isFavorite) Icons.Filled.Star else Icons.Outlined.Star,
            contentDescription = if (isFavorite) "Прибрати з вибраного" else "Додати у вибране",
            tint = if (isFavorite) StarYellow else MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.size(30.dp),
        )
    }
}

@Composable
fun CodeChip(text: String) {
    Surface(color = MaterialTheme.colorScheme.primaryContainer, shape = RoundedCornerShape(8.dp)) {
        Text(
            text,
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 3.dp),
            color = MaterialTheme.colorScheme.onPrimaryContainer,
            style = MaterialTheme.typography.labelLarge,
            fontWeight = FontWeight.SemiBold,
        )
    }
}

/** Значок «M» з трьома смужками (світло-синя, темно-синя, червона). */
@Composable
fun MBadge() {
    Surface(color = Color(0xFF111A2B), shape = RoundedCornerShape(8.dp), border = BorderStroke(1.dp, BmwBlueDark)) {
        Row(
            modifier = Modifier.padding(start = 8.dp, end = 6.dp, top = 3.dp, bottom = 3.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Text("M", color = Color.White, fontWeight = FontWeight.ExtraBold, style = MaterialTheme.typography.labelLarge)
            MStripes(height = 14.dp)
        }
    }
}

@Composable
fun MStripes(height: androidx.compose.ui.unit.Dp = 24.dp) {
    Row(horizontalArrangement = Arrangement.spacedBy(2.dp)) {
        listOf(BmwBlueLight, BmwBlueDark, MRed).forEach {
            Box(Modifier.width(4.dp).height(height).background(it))
        }
    }
}

fun pickThumb(images: List<GalleryImage>): String? =
    (images.firstOrNull { it.angle == Angle.FRONT } ?: images.firstOrNull())?.url

/** Мініатюра моделі: перше фото галереї (завантажується з Commons і кешується). */
@Composable
fun ModelThumb(model: CarModel, modifier: Modifier = Modifier) {
    val gallery = AppGraph.gallery
    val url by produceState<String?>(initialValue = gallery.cached(model)?.let { pickThumb(it) }, model.id) {
        if (value == null) value = pickThumb(gallery.load(model))
    }
    Box(modifier.background(MaterialTheme.colorScheme.surfaceVariant), contentAlignment = Alignment.Center) {
        val u = url
        if (u != null) {
            AsyncImage(
                model = u,
                contentDescription = model.name,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize(),
            )
        } else {
            Text(model.code, color = MaterialTheme.colorScheme.onSurfaceVariant, fontWeight = FontWeight.Bold)
        }
    }
}

@Composable
fun ModelCard(
    model: CarModel,
    isFavorite: Boolean,
    onToggleFavorite: () -> Unit,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val shape = RoundedCornerShape(20.dp)
    Card(
        modifier = modifier.fillMaxWidth().clip(shape).clickable(onClick = onClick),
        shape = shape,
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline.copy(alpha = 0.5f)),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            ModelThumb(model, Modifier.width(132.dp).height(108.dp))
            Column(Modifier.weight(1f).padding(horizontal = 14.dp, vertical = 10.dp)) {
                Text(
                    model.name,
                    style = MaterialTheme.typography.titleMedium,
                    fontWeight = FontWeight.Bold,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
                Spacer(Modifier.height(4.dp))
                Text(model.yearsLabel, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Spacer(Modifier.height(6.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    CodeChip(model.code)
                    if (model.hasM) MBadge()
                }
            }
            StarButton(isFavorite = isFavorite, onClick = onToggleFavorite)
        }
    }
}
