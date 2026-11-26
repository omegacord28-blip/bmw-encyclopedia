package com.bmwencyclopedia

import android.app.Application
import coil.ImageLoader
import coil.ImageLoaderFactory
import coil.disk.DiskCache
import coil.memory.MemoryCache
import com.bmwencyclopedia.data.FavoritesStore
import com.bmwencyclopedia.data.GalleryRepository
import com.bmwencyclopedia.data.ModelRepository
import okhttp3.OkHttpClient
import java.util.concurrent.TimeUnit

/** Простий сервіс-локатор: усі сховища створюються один раз при старті застосунку. */
object AppGraph {
    lateinit var http: OkHttpClient
    lateinit var models: ModelRepository
    lateinit var favorites: FavoritesStore
    lateinit var gallery: GalleryRepository
}

class BmwApp : Application(), ImageLoaderFactory {

    override fun onCreate() {
        super.onCreate()
        // Wikimedia вимагає осмисленого User-Agent від клієнтів.
        AppGraph.http = OkHttpClient.Builder()
            .connectTimeout(15, TimeUnit.SECONDS)
            .readTimeout(30, TimeUnit.SECONDS)
            .addInterceptor { chain ->
                chain.proceed(
                    chain.request().newBuilder()
                        .header("User-Agent", "BMWEncyclopediaApp/1.0 (Android; offline car encyclopedia)")
                        .build()
                )
            }
            .build()
        AppGraph.models = ModelRepository(this)
        AppGraph.favorites = FavoritesStore(this)
        AppGraph.gallery = GalleryRepository(this, AppGraph.http)
    }

    /** Coil: великий дисковий кеш і ігнорування Cache-Control — перегляд фото працює офлайн. */
    override fun newImageLoader(): ImageLoader =
        ImageLoader.Builder(this)
            .okHttpClient(AppGraph.http)
            .memoryCache { MemoryCache.Builder(this).maxSizePercent(0.25).build() }
            .diskCache {
                DiskCache.Builder()
                    .directory(cacheDir.resolve("image_cache"))
                    .maxSizeBytes(512L * 1024 * 1024)
                    .build()
            }
            .respectCacheHeaders(false)
            .crossfade(true)
            .build()
}
