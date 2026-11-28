package com.bimmerfix.data

import android.content.Context
import com.bimmerfix.domain.*
import dagger.hilt.android.qualifiers.ApplicationContext
import org.json.JSONArray
import org.json.JSONObject
import javax.inject.Inject
import javax.inject.Singleton

@Singleton
class CatalogRepository @Inject constructor(@ApplicationContext private val ctx: Context) {

    /** Покоління, що випускалися з 1996 року. Завантажується один раз. */
    val generations: List<Generation> by lazy { load() }

    val series: List<String> by lazy { generations.map { it.series }.distinct() }

    fun generationsOf(series: String) = generations.filter { it.series == series }
    fun generation(id: String) = generations.firstOrNull { it.id == id }

    private fun load(): List<Generation> {
        val files = ctx.assets.list("models").orEmpty().sorted()
        val out = mutableListOf<Generation>()
        for (f in files) {
            val text = ctx.assets.open("models/$f").bufferedReader().use { it.readText() }
            val arr = JSONArray(text)
            for (i in 0 until arr.length()) {
                val o = arr.getJSONObject(i)
                val to = if (o.has("to") && !o.isNull("to")) o.getInt("to") else null
                if (to != null && to < 1996) continue
                out += o.toGeneration(to)
            }
        }
        return out.sortedWith(compareBy({ seriesOrder(it.series) }, { it.yearFrom }))
    }

    private fun seriesOrder(s: String): Int {
        val n = s.substringBefore(' ').toIntOrNull()
        return when {
            n != null -> n
            s.startsWith("X") -> 100
            s.startsWith("Z") -> 200
            else -> 300
        }
    }

    private fun JSONObject.toGeneration(to: Int?): Generation {
        val name = getString("name")
        val engines = optJSONArray("eng")?.let { a ->
            (0 until a.length()).map { a.getJSONObject(it).toEngine() }
        }.orEmpty()
        return Generation(
            id = getString("id"),
            series = seriesOf(name),
            code = getString("code"),
            name = name.removePrefix("BMW ").trim(),
            yearFrom = getInt("from"), yearTo = to,
            body = optString("body"), history = optString("hist"),
            engines = engines,
        )
    }

    private fun JSONObject.toEngine(): EngineSpec {
        val f = optString("fuel", "бензин").lowercase()
        val fuel = when {
            f.contains("дизел") -> Fuel.DIESEL
            f.contains("бенз") -> Fuel.PETROL
            f.contains("електр") -> Fuel.ELECTRIC
            else -> Fuel.OTHER
        }
        return EngineSpec(
            name = getString("n"),
            displacementCc = if (has("cc")) optInt("cc") else null,
            cylinders = if (has("cyl")) optInt("cyl") else null,
            powerPs = if (has("hp")) optInt("hp") else null,
            torqueNm = if (has("nm")) optInt("nm") else null,
            fuel = fuel,
            years = optString("y").ifBlank { null },
            note = null,
        )
    }

    companion object {
        /** "BMW 5 серії (F10/F11)" -> "5 Series"; "BMW X5 (E70)" -> "X5". */
        fun seriesOf(name: String): String {
            val n = name.removePrefix("BMW ").trim()
            Regex("^(\\d) серії").find(n)?.let { return "${it.groupValues[1]} Series" }
            return n.substringBefore(' ')
        }
    }
}
