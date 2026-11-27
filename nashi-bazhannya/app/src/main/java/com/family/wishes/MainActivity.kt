package com.family.wishes

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.Surface
import androidx.compose.ui.Modifier
import com.family.wishes.ui.WishesRoot
import com.family.wishes.ui.theme.WishesTheme

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        setContent {
            WishesTheme {
                Surface(modifier = Modifier.fillMaxSize()) {
                    WishesRoot()
                }
            }
        }
    }
}
