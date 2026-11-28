package com.bimmerfix.data

import android.content.Context
import androidx.room.Room
import dagger.Module
import dagger.Provides
import dagger.hilt.InstallIn
import dagger.hilt.android.qualifiers.ApplicationContext
import dagger.hilt.components.SingletonComponent
import javax.inject.Singleton

@Module
@InstallIn(SingletonComponent::class)
object DataModule {
    // Етап 1: тут буде createFromAsset("bimmerfix.db") (prepopulated база знань).
    @Provides @Singleton
    fun knowledgeDb(@ApplicationContext ctx: Context): KnowledgeDatabase =
        Room.databaseBuilder(ctx, KnowledgeDatabase::class.java, "knowledge.db").build()
}
