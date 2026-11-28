package com.bimmerfix

import android.os.Bundle
import androidx.activity.compose.setContent
import androidx.appcompat.app.AppCompatActivity
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import com.bimmerfix.core.theme.BimmerFixTheme
import dagger.hilt.android.AndroidEntryPoint

/** AppCompatActivity потрібна для per-app мови (AppCompatDelegate.setApplicationLocales). */
@AndroidEntryPoint
class MainActivity : AppCompatActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        installSplashScreen()
        super.onCreate(savedInstanceState)
        setContent { BimmerFixTheme { BimmerFixNav() } }
    }
}
