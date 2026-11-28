package com.bimmerfix.data

import androidx.room.*
import kotlinx.coroutines.flow.Flow

@Entity(tableName = "series")
data class SeriesEntity(@PrimaryKey val id: String, val name: String)

@Dao
interface SeriesDao {
    @Query("SELECT * FROM series ORDER BY name")
    fun observeAll(): Flow<List<SeriesEntity>>
}

@Database(entities = [SeriesEntity::class], version = 1, exportSchema = true)
abstract class KnowledgeDatabase : RoomDatabase() {
    abstract fun seriesDao(): SeriesDao
}
