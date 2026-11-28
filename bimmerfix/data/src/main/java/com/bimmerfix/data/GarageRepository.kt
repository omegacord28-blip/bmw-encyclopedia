package com.bimmerfix.data

import android.content.Context
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import com.bimmerfix.domain.GarageCar
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import javax.inject.Inject
import javax.inject.Singleton

private val Context.store by preferencesDataStore(name = "garage")

data class GarageState(val cars: List<GarageCar>, val activeId: String?) {
    val active get() = cars.firstOrNull { it.id == activeId } ?: cars.firstOrNull()
}

/** Дані користувача — окремо від бази знань (DataStore). */
@Singleton
class GarageRepository @Inject constructor(@ApplicationContext private val ctx: Context) {
    private val carsKey = stringPreferencesKey("cars")
    private val activeKey = stringPreferencesKey("active")

    val state: Flow<GarageState> = ctx.store.data.map { p ->
        val arr = JSONArray(p[carsKey] ?: "[]")
        val cars = (0 until arr.length()).map {
            val o = arr.getJSONObject(it)
            GarageCar(o.getString("id"), o.getString("gen"), o.getString("eng"))
        }
        GarageState(cars, p[activeKey])
    }

    suspend fun add(generationId: String, engineName: String) = ctx.store.edit { p ->
        val arr = JSONArray(p[carsKey] ?: "[]")
        val id = UUID.randomUUID().toString()
        arr.put(JSONObject().put("id", id).put("gen", generationId).put("eng", engineName))
        p[carsKey] = arr.toString()
        p[activeKey] = id
    }

    suspend fun select(id: String) = ctx.store.edit { it[activeKey] = id }

    suspend fun remove(id: String) = ctx.store.edit { p ->
        val arr = JSONArray(p[carsKey] ?: "[]")
        val kept = JSONArray()
        for (i in 0 until arr.length()) if (arr.getJSONObject(i).getString("id") != id) kept.put(arr.get(i))
        p[carsKey] = kept.toString()
        if (p[activeKey] == id) p.remove(activeKey)
    }
}
