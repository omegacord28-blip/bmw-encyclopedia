package com.bmwencyclopedia.data

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import java.util.Locale

/** Двигун (довідкові значення; к.с. — метричні, PS). */
@Serializable
data class Engine(
    @SerialName("n") val name: String,
    @SerialName("cc") val displacementCc: Int? = null,
    @SerialName("cyl") val cylinders: Int? = null,
    @SerialName("lay") val layout: String? = null,
    @SerialName("hp") val hp: Int,
    @SerialName("nm") val torqueNm: Int? = null,
    @SerialName("fuel") val fuel: String = "бензин",
    @SerialName("y") val years: String? = null,
    @SerialName("note") val note: String? = null,
)

/** Фото, збережене безпосередньо в JSON (формується скриптом tools/resolve_commons.py). */
@Serializable
data class Photo(
    @SerialName("a") val angle: String,
    @SerialName("u") val url: String,
    @SerialName("t") val title: String = "",
    @SerialName("au") val author: String = "",
    @SerialName("lic") val license: String = "",
    @SerialName("p") val pageUrl: String = "",
)

/** M-версія моделі. */
@Serializable
data class MVersion(
    val name: String,
    val years: String,
    val desc: String,
    val eng: List<Engine> = emptyList(),
    val tr: List<String> = emptyList(),
    val acc: String? = null,
    val top: String? = null,
    val facts: List<String> = emptyList(),
)

@Serializable
data class CarModel(
    val id: String,
    val name: String,
    val series: String,
    val code: String,
    @SerialName("from") val yearFrom: Int,
    @SerialName("to") val yearTo: Int? = null,
    val body: String,
    val hist: String,
    @SerialName("int") val interior: String,
    val facts: List<String> = emptyList(),
    val eng: List<Engine> = emptyList(),
    val tr: List<String> = emptyList(),
    val acc: String? = null,
    val top: String? = null,
    /** true — увесь автомобіль є продуктом M-підрозділу (напр., M1). */
    val isM: Boolean = false,
    val m: List<MVersion> = emptyList(),
    /** Категорії Wikimedia Commons (без префікса "Category:"). */
    val cat: List<String> = emptyList(),
    /** Пошуковий запит для Commons. */
    val q: String? = null,
    /** Підрядки (нижній регістр), що мають бути в назві файлу при пошуку. */
    val match: List<String> = emptyList(),
    val img: List<Photo> = emptyList(),
) {
    val hasM: Boolean get() = isM || m.isNotEmpty()

    val yearsLabel: String
        get() = when {
            yearTo == null -> "$yearFrom – зараз"
            yearTo == yearFrom -> "$yearFrom"
            else -> "$yearFrom–$yearTo"
        }
}

enum class Era(val id: String, val label: String, val range: IntRange) {
    E1("e1", "1929–1945", 0..1945),
    E2("e2", "1950–1960-ті", 1946..1969),
    E3("e3", "1970-ті", 1970..1979),
    E4("e4", "1980-ті", 1980..1989),
    E5("e5", "1990-ті", 1990..1999),
    E6("e6", "2000-ні", 2000..2009),
    E7("e7", "2010-ні", 2010..2019),
    E8("e8", "2020-ні", 2020..2099);

    companion object {
        fun of(year: Int): Era = entries.first { year in it.range }
        fun byId(id: String?): Era? = entries.firstOrNull { it.id == id }
    }
}

// ---------- Форматування ----------

private val UK: Locale = Locale.forLanguageTag("uk-UA")

fun formatLiters(cc: Int): String = String.format(UK, "%.1f л", cc / 1000.0)

fun formatCc(cc: Int): String = String.format(UK, "%,d см³", cc)

fun hpToKw(hp: Int): Int = Math.round(hp * 0.7355).toInt()

fun pluralModels(n: Int): String {
    val m100 = n % 100
    val m10 = n % 10
    val word = if (m100 in 11..14) "моделей" else when (m10) {
        1 -> "модель"
        2, 3, 4 -> "моделі"
        else -> "моделей"
    }
    return "$n $word"
}
