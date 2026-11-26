package com.bmwencyclopedia.data

import android.content.Context
import android.os.Build
import android.text.Html
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONObject
import java.io.File
import java.util.concurrent.ConcurrentHashMap

@Serializable
enum class Angle(val label: String, val searchWord: String) {
    FRONT("Спереду", "front"),
    REAR("Ззаду", "rear"),
    SIDE("Збоку", "side"),
    INTERIOR("Салон", "interior"),
    OTHER("Загальний вигляд", ""),
}

@Serializable
data class GalleryImage(
    val angle: Angle,
    val url: String,
    val title: String,
    val author: String,
    val license: String,
    val pageUrl: String,
)

@Serializable
private data class GalleryCache(val ts: Long, val images: List<GalleryImage>)

private data class Candidate(
    val title: String,
    val url: String,
    val width: Int,
    val height: Int,
    val author: String,
    val license: String,
    val pageUrl: String,
) {
    val landscape: Boolean get() = width >= height
}

/**
 * Фото беруться з Wikimedia Commons (вільні ліцензії).
 *
 * 1. Якщо в JSON моделі є готові посилання (`img`) — використовуються вони.
 * 2. Інакше шукаємо через Commons API: спершу в категоріях моделі, потім пошуком
 *    за кожним ракурсом (спереду / ззаду / збоку / салон). Результат кешується на диск
 *    (працює офлайн), самі зображення кешує Coil.
 */
class GalleryRepository(context: Context, private val http: OkHttpClient) {

    private val memory = ConcurrentHashMap<String, List<GalleryImage>>()
    private val locks = ConcurrentHashMap<String, Mutex>()
    private val semaphore = Semaphore(3)
    private val dir = File(context.filesDir, "gallery").apply { mkdirs() }
    private val json = Json { ignoreUnknownKeys = true }

    fun cached(model: CarModel): List<GalleryImage>? = memory[model.id]

    suspend fun load(model: CarModel): List<GalleryImage> {
        memory[model.id]?.let { return it }
        val lock = locks.getOrPut(model.id) { Mutex() }
        return lock.withLock {
            memory[model.id]?.let { return@withLock it }
            val result = loadInternal(model)
            if (result.isNotEmpty()) memory[model.id] = result
            result
        }
    }

    // ---------- кеш ----------

    private suspend fun loadInternal(model: CarModel): List<GalleryImage> {
        if (model.img.isNotEmpty()) return model.img.map { it.toGalleryImage() }

        val file = File(dir, "${model.id}.json")
        val cached = withContext(Dispatchers.IO) { readCache(file) }
        val fresh = cached != null && System.currentTimeMillis() - cached.ts < MAX_AGE_MS
        if (cached != null && cached.images.isNotEmpty() && fresh) return cached.images

        val fetched = try {
            semaphore.withPermit { withContext(Dispatchers.IO) { fetch(model) } }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            emptyList()
        }
        if (fetched.isNotEmpty()) {
            withContext(Dispatchers.IO) { writeCache(file, fetched) }
            return fetched
        }
        return cached?.images.orEmpty()
    }

    private fun readCache(file: File): GalleryCache? = try {
        if (file.exists()) json.decodeFromString<GalleryCache>(file.readText()) else null
    } catch (e: Exception) {
        null
    }

    private fun writeCache(file: File, images: List<GalleryImage>) {
        try {
            file.writeText(json.encodeToString(GalleryCache.serializer(), GalleryCache(System.currentTimeMillis(), images)))
        } catch (_: Exception) {
        }
    }

    private fun Photo.toGalleryImage() = GalleryImage(
        angle = when (angle.lowercase()) {
            "front" -> Angle.FRONT
            "rear" -> Angle.REAR
            "side" -> Angle.SIDE
            "interior" -> Angle.INTERIOR
            else -> Angle.OTHER
        },
        url = url,
        title = title,
        author = author.ifBlank { "невідомий автор" },
        license = license.ifBlank { "вільна ліцензія" },
        pageUrl = pageUrl,
    )

    // ---------- Commons API ----------

    private fun fetch(model: CarModel): List<GalleryImage> {
        val cats = model.cat.ifEmpty { listOf("BMW ${model.code}") }
        val q = model.q ?: "BMW ${model.code}"
        val matchTokens = model.match.ifEmpty { listOf(model.code) }.map { it.lowercase() }

        val pool = LinkedHashMap<String, Candidate>()
        for (c in cats) {
            parse(
                api(
                    "generator" to "categorymembers",
                    "gcmtitle" to "Category:$c",
                    "gcmtype" to "file",
                    "gcmlimit" to "50",
                )
            ).forEach { pool.putIfAbsent(it.title, it) }
        }

        val used = HashSet<String>()
        val chosen = LinkedHashMap<Angle, Candidate>()

        fun best(list: List<Candidate>): Candidate? =
            list.filter { it.title !in used }
                .sortedWith(compareByDescending<Candidate> { it.landscape }.thenByDescending { it.width })
                .firstOrNull()

        for (a in MAIN_ANGLES) {
            best(pool.values.filter { angleOf(it.title) == a })?.let {
                chosen[a] = it
                used += it.title
            }
        }

        for (a in MAIN_ANGLES) {
            if (a in chosen) continue
            // 1) пошук усередині категорії (включно з підкатегоріями)
            val deep = parse(
                api(
                    "generator" to "search",
                    "gsrnamespace" to "6",
                    "gsrlimit" to "15",
                    "gsrsearch" to "deepcategory:\"${cats.first()}\" ${a.searchWord} filetype:bitmap",
                )
            ).filter { !isBad(it.title) && angleOf(it.title) == a }
            var pick = best(deep)
            // 2) загальний пошук за назвою моделі
            if (pick == null) {
                val text = parse(
                    api(
                        "generator" to "search",
                        "gsrnamespace" to "6",
                        "gsrlimit" to "15",
                        "gsrsearch" to "$q ${a.searchWord} filetype:bitmap",
                    )
                ).filter { c ->
                    val t = c.title.lowercase()
                    !isBad(t) && angleOf(t) == a && matchTokens.any { t.contains(it) }
                }
                pick = best(text)
            }
            if (pick != null) {
                chosen[a] = pick
                used += pick.title
            }
        }

        val result = ArrayList<GalleryImage>()
        for (a in MAIN_ANGLES) chosen[a]?.let { result += it.toImage(a) }

        // Додаткові фото з категорії
        val extras = pool.values
            .filter { it.title !in used && !isBad(it.title) && it.landscape }
            .sortedByDescending { it.width }
            .take(if (result.size < 4) 4 else 3)
        for (c in extras) result += c.toImage(angleOf(c.title) ?: Angle.OTHER)

        if (result.isEmpty()) {
            parse(
                api(
                    "generator" to "search",
                    "gsrnamespace" to "6",
                    "gsrlimit" to "20",
                    "gsrsearch" to "$q filetype:bitmap",
                )
            ).filter { c ->
                val t = c.title.lowercase()
                !isBad(t) && matchTokens.any { t.contains(it) }
            }.take(4).forEach { result += it.toImage(angleOf(it.title) ?: Angle.OTHER) }
        }
        return result.distinctBy { it.url }
    }

    private fun Candidate.toImage(angle: Angle) = GalleryImage(angle, url, title, author, license, pageUrl)

    private fun api(vararg extra: Pair<String, String>): JSONObject? {
        val builder = "https://commons.wikimedia.org/w/api.php".toHttpUrl().newBuilder()
            .addQueryParameter("format", "json")
            .addQueryParameter("formatversion", "2")
            .addQueryParameter("action", "query")
            .addQueryParameter("prop", "imageinfo")
            .addQueryParameter("iiprop", "url|mime|size|extmetadata")
            .addQueryParameter("iiurlwidth", "1280")
            .addQueryParameter("iiextmetadatafilter", "Artist|LicenseShortName")
        extra.forEach { (k, v) -> builder.addQueryParameter(k, v) }
        val request = Request.Builder().url(builder.build()).build()
        return try {
            http.newCall(request).execute().use { r ->
                if (!r.isSuccessful) null else JSONObject(r.body?.string().orEmpty())
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            null
        }
    }

    private fun parse(root: JSONObject?): List<Candidate> {
        val pages = root?.optJSONObject("query")?.optJSONArray("pages") ?: return emptyList()
        val list = ArrayList<Pair<Int, Candidate>>()
        for (i in 0 until pages.length()) {
            val p = pages.optJSONObject(i) ?: continue
            val info = p.optJSONArray("imageinfo")?.optJSONObject(0) ?: continue
            val mime = info.optString("mime")
            if (mime != "image/jpeg" && mime != "image/png") continue
            val width = info.optInt("width")
            val height = info.optInt("height")
            if (width < 640) continue
            val url = info.optString("thumburl").ifBlank { info.optString("url") }
            if (url.isBlank()) continue
            val meta = info.optJSONObject("extmetadata")
            val author = cleanHtml(meta?.optJSONObject("Artist")?.optString("value").orEmpty())
            val license = cleanHtml(meta?.optJSONObject("LicenseShortName")?.optString("value").orEmpty())
            list += p.optInt("index", i) to Candidate(
                title = p.optString("title").removePrefix("File:"),
                url = url,
                width = width,
                height = height,
                author = author.ifBlank { "невідомий автор" }.take(70),
                license = license.ifBlank { "вільна ліцензія" },
                pageUrl = info.optString("descriptionurl"),
            )
        }
        return list.sortedBy { it.first }.map { it.second }
    }

    private fun cleanHtml(s: String): String {
        if (s.isBlank()) return ""
        val text = if (Build.VERSION.SDK_INT >= 24) {
            Html.fromHtml(s, Html.FROM_HTML_MODE_LEGACY).toString()
        } else {
            @Suppress("DEPRECATION")
            Html.fromHtml(s).toString()
        }
        return text.replace(Regex("\\s+"), " ").trim()
    }

    companion object {
        private const val MAX_AGE_MS = 14L * 24 * 3600 * 1000
        private val MAIN_ANGLES = listOf(Angle.FRONT, Angle.REAR, Angle.SIDE, Angle.INTERIOR)

        private val INTERIOR = Regex("\\b(interior|interieur|innenraum|innenansicht|cockpit|dashboard|cabin|inside|seats?|innen)\\b")
        private val FRONT = Regex("\\b(front|vorne|vorderansicht|frontansicht)\\b")
        private val REAR = Regex("\\b(rear|back|heck|hinten|heckansicht)\\b")
        private val SIDE = Regex("\\b(side|profile|seite|seitenansicht|seitlich)\\b")
        private val BAD = Regex(
            "\\b(engine|motor|wheels?|rims?|logo|emblem|badge|key|map|drawing|diagram|blueprint|brochure|poster|" +
                "advert\\w*|tyres?|tires?|crash|wreck|accident|taillights?|headlights?|detail|undercarriage|chassis|exhaust)\\b"
        )

        fun isBad(title: String): Boolean {
            val t = title.lowercase()
            return !INTERIOR.containsMatchIn(t) && BAD.containsMatchIn(t)
        }

        /** Визначає ракурс за назвою файлу. */
        fun angleOf(title: String): Angle? {
            val t = title.lowercase()
            if (INTERIOR.containsMatchIn(t)) return Angle.INTERIOR
            val hits = listOf(
                Angle.FRONT to FRONT.find(t)?.range?.first,
                Angle.REAR to REAR.find(t)?.range?.first,
                Angle.SIDE to SIDE.find(t)?.range?.first,
            ).filter { it.second != null }
            return hits.minByOrNull { it.second!! }?.first
        }
    }
}
