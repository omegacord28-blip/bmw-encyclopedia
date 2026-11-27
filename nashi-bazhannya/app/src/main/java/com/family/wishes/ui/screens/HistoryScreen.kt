package com.family.wishes.ui.screens

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.PrimaryTabRow
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Surface
import androidx.compose.material3.Tab
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.family.wishes.data.PrivateNote
import com.family.wishes.data.Role
import com.family.wishes.data.Wish
import com.family.wishes.ui.WishThumb
import com.family.wishes.ui.WishesTopBar
import com.family.wishes.util.pretty
import com.family.wishes.util.toLocalDate
import java.time.LocalDate

private val TAB_TITLES = listOf("Зараз", "Майбутнє", "Виконані")

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HistoryScreen(
    owner: Role,
    myRole: Role,
    wishes: List<Wish>,
    notes: Map<String, PrivateNote>,
    snackbar: SnackbarHostState,
    onBack: () -> Unit,
    onOpen: (String) -> Unit,
    onAdd: () -> Unit,
) {
    val mine = owner == myRole
    val today = remember { LocalDate.now() }
    var tab by rememberSaveable { mutableIntStateOf(0) }

    val all = wishes.filter { it.ownerRole == owner }
    val byNewest = compareByDescending<Wish> { it.createdAt }
    val now = all
        .filter { w -> !w.done && w.targetDate.let { it == null || !it.isAfter(today) } }
        .sortedWith(compareBy<Wish> { it.targetDate ?: LocalDate.MAX }.then(byNewest))
    val future = all
        .filter { w -> !w.done && w.targetDate.let { it != null && it.isAfter(today) } }
        .sortedWith(compareBy<Wish> { it.targetDate }.then(byNewest))
    val done = all.filter { it.done }.sortedByDescending { it.doneAt ?: 0L }
    val lists = listOf(now, future, done)

    Scaffold(
        topBar = {
            Column {
                WishesTopBar(
                    title = if (mine) "Мої бажання" else "Бажання ${owner.genitive}",
                    onBack = onBack,
                )
                PrimaryTabRow(selectedTabIndex = tab, containerColor = MaterialTheme.colorScheme.background) {
                    TAB_TITLES.forEachIndexed { i, title ->
                        Tab(
                            selected = tab == i,
                            onClick = { tab = i },
                            text = { Text("$title (${lists[i].size})", maxLines = 1) },
                        )
                    }
                }
            }
        },
        floatingActionButton = {
            if (mine) {
                FloatingActionButton(onClick = onAdd) { Icon(Icons.Default.Add, contentDescription = "Додати бажання") }
            }
        },
        snackbarHost = { SnackbarHost(snackbar) },
    ) { padding ->
        val items = lists[tab]
        if (items.isEmpty()) {
            Box(Modifier.padding(padding).fillMaxSize().padding(32.dp), contentAlignment = Alignment.Center) {
                Text(
                    emptyText(tab, mine),
                    textAlign = TextAlign.Center,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        } else {
            LazyColumn(
                modifier = Modifier.padding(padding).fillMaxSize(),
                contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 12.dp, bottom = 96.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                items(items, key = { it.id }) { wish ->
                    WishCard(
                        wish = wish,
                        today = today,
                        planned = !mine && notes[wish.id]?.planned == true,
                        onClick = { onOpen(wish.id) },
                    )
                }
            }
        }
    }
}

private fun emptyText(tab: Int, mine: Boolean): String = when (tab) {
    0 -> if (mine) "Тут поки порожньо.\nНатисніть «+», щоб додати перше бажання ✨" else "Зараз немає активних бажань"
    1 -> "Немає бажань із датою в майбутньому"
    else -> "Ще немає виконаних бажань"
}

@Composable
private fun WishCard(wish: Wish, today: LocalDate, planned: Boolean, onClick: () -> Unit) {
    val date = wish.targetDate
    val overdue = !wish.done && date != null && date.isBefore(today)

    Card(
        onClick = onClick,
        modifier = Modifier.fillMaxWidth(),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.55f)),
    ) {
        Row(
            modifier = Modifier.padding(12.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            WishThumb(wish.imageBase64, wish.type, size = 76.dp)
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                    "${wish.type.emoji} ${wish.type.label}",
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.primary,
                )
                Text(
                    wish.title,
                    style = MaterialTheme.typography.titleMedium,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
                when {
                    wish.done -> Text(
                        "✅ Виконано" + (wish.doneAt?.let { " ${it.toLocalDate().pretty()}" } ?: ""),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.primary,
                    )
                    date != null -> Text(
                        (if (overdue) "⚠️ Прострочено · " else "📅 ") + date.pretty(),
                        style = MaterialTheme.typography.bodySmall,
                        color = if (overdue) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant,
                        fontWeight = if (overdue) FontWeight.SemiBold else FontWeight.Normal,
                    )
                }
                if (planned) {
                    Surface(
                        shape = MaterialTheme.shapes.small,
                        color = MaterialTheme.colorScheme.tertiaryContainer,
                    ) {
                        Text(
                            "🔒 Ти це плануєш",
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onTertiaryContainer,
                            modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp),
                        )
                    }
                }
            }
        }
    }
}
