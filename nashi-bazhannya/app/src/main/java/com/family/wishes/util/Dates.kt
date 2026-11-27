package com.family.wishes.util

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.util.Patterns
import android.widget.Toast
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.util.Locale

private val UK: Locale = Locale.forLanguageTag("uk-UA")
private val PRETTY: DateTimeFormatter = DateTimeFormatter.ofPattern("d MMMM yyyy", UK)

fun LocalDate.pretty(): String = format(PRETTY)

/** Мілісекунди (реальний момент) → дата в часовому поясі пристрою. */
fun Long.toLocalDate(): LocalDate = Instant.ofEpochMilli(this).atZone(ZoneId.systemDefault()).toLocalDate()

/** DatePicker Material3 віддає північ UTC обраного дня. */
fun Long.utcMillisToLocalDate(): LocalDate = Instant.ofEpochMilli(this).atZone(ZoneOffset.UTC).toLocalDate()

fun LocalDate.toUtcMillis(): Long = atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli()

/** Додає https://, якщо схеми немає. Порожній рядок лишається порожнім. */
fun normalizeLink(raw: String): String {
    val s = raw.trim()
    if (s.isEmpty()) return ""
    return if (s.contains("://")) s else "https://$s"
}

fun isValidLink(raw: String): Boolean {
    val s = normalizeLink(raw)
    return s.isEmpty() || Patterns.WEB_URL.matcher(s).matches()
}

fun openLink(context: Context, raw: String) {
    try {
        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(normalizeLink(raw))))
    } catch (_: ActivityNotFoundException) {
        Toast.makeText(context, "Не вдалося відкрити посилання", Toast.LENGTH_SHORT).show()
    }
}
