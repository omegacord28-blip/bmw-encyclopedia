package com.bmwencyclopedia.data

import android.content.Context
import kotlinx.serialization.json.Json

/** Завантажує всі моделі з assets/models/*.json. */
class ModelRepository(context: Context) {

    private val json = Json { ignoreUnknownKeys = true }

    val all: List<CarModel> = load(context)
    private val byId: Map<String, CarModel> = all.associateBy { it.id }
    private val haystacks: Map<String, String> = all.associate { it.id to haystack(it) }

    private fun load(context: Context): List<CarModel> {
        val files = context.assets.list("models").orEmpty().filter { it.endsWith(".json") }.sorted()
        return files.flatMap { file ->
            val text = context.assets.open("models/$file").bufferedReader().use { it.readText() }
            json.decodeFromString<List<CarModel>>(text)
        }
    }

    fun get(id: String): CarModel? = byId[id]

    fun byEra(era: Era): List<CarModel> =
        all.filter { Era.of(it.yearFrom) == era }.sortedWith(compareBy({ it.yearFrom }, { it.name }))

    fun mModels(): List<CarModel> =
        all.filter { it.hasM }.sortedWith(compareBy({ it.yearFrom }, { it.name }))

    fun search(query: String): List<CarModel> {
        val tokens = query.trim().split(Regex("\\s+")).map { norm(it) }.filter { it.isNotEmpty() }
        if (tokens.isEmpty()) return emptyList()
        val whole = norm(query)
        return all.filter { m ->
            val h = haystacks.getValue(m.id)
            tokens.all { h.contains(it) }
        }.sortedWith(
            compareBy<CarModel>(
                { if (norm(it.name).contains(whole) || norm(it.code) == whole) 0 else 1 },
                { it.yearFrom },
            )
        )
    }

    private fun haystack(m: CarModel): String = norm(
        buildString {
            append(m.name).append(' ').append(m.code).append(' ').append(m.series).append(' ')
            append(m.yearFrom).append(' ')
            m.eng.forEach { append(it.name).append(' ') }
            m.m.forEach { append(it.name).append(' ') }
        }
    )

    companion object {
        // Кириличні літери, схожі на латинські, відображаємо в латиницю (щоб «Е30» знаходило «E30»).
        private val lookalikes = mapOf(
            'а' to 'a', 'в' to 'b', 'е' to 'e', 'і' to 'i', 'к' to 'k', 'м' to 'm',
            'н' to 'h', 'о' to 'o', 'р' to 'p', 'с' to 'c', 'т' to 't', 'х' to 'x',
        )

        fun norm(s: String): String {
            val sb = StringBuilder(s.length)
            for (ch in s.lowercase()) {
                if (ch.isLetterOrDigit()) sb.append(lookalikes[ch] ?: ch)
            }
            return sb.toString()
        }
    }
}
