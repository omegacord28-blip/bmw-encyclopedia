package com.bimmerfix.data

import android.content.Context
import com.bimmerfix.domain.*
import dagger.hilt.android.qualifiers.ApplicationContext
import org.json.JSONObject
import javax.inject.Inject
import javax.inject.Singleton

@Singleton
class CodesRepository @Inject constructor(@ApplicationContext private val ctx: Context) {
    val all: List<FaultCode> by lazy {
        val text = ctx.assets.open("fault_codes.json").bufferedReader().use { it.readText() }
        val arr = org.json.JSONArray(text)
        (0 until arr.length()).map { arr.getJSONObject(it).toCode() }
    }

    fun find(code: String) = all.firstOrNull { it.code.equals(code, true) }

    /** Пошук за кодом або за текстом (en + uk). */
    fun search(q: String): List<FaultCode> {
        val s = q.trim().lowercase()
        if (s.isEmpty()) return all
        return all.filter {
            it.code.lowercase().contains(s) || it.title.en.lowercase().contains(s) ||
                it.title.uk.lowercase().contains(s) ||
                it.causes.any { c -> c.text.en.lowercase().contains(s) || c.text.uk.lowercase().contains(s) }
        }
    }

    private fun JSONObject.loc(): Localized = Localized(getString("en"), getString("uk"))

    private fun JSONObject.toCode(): FaultCode {
        val causes = getJSONArray("causes").let { a ->
            (0 until a.length()).map {
                val o = a.getJSONObject(it)
                FaultCause(Probability.valueOf(o.getString("p")), o.loc())
            }
        }
        val steps = getJSONArray("steps").let { a -> (0 until a.length()).map { a.getJSONObject(it).loc() } }
        val t = getJSONObject("title")
        return FaultCode(
            getString("code"), getString("system"), getString("severity"),
            Localized(t.getString("en"), t.getString("uk")), causes, steps,
            getString("source"), Verification.valueOf(getString("verification")),
        )
    }
}
