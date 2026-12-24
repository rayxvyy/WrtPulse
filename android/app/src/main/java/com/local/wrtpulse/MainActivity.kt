package com.local.wrtpulse

import android.os.Bundle
import android.os.Build
import androidx.activity.compose.setContent
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.fragment.app.FragmentActivity
import androidx.lifecycle.ViewModelProvider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.*
import androidx.compose.ui.graphics.Color
import androidx.compose.foundation.isSystemInDarkTheme
import java.util.concurrent.Executor

class MainActivity : FragmentActivity() {
    private lateinit var store: RouterStore
    private var unlocked by mutableStateOf(false)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        store = ViewModelProvider(this)[RouterStore::class.java]
        setContent {
            val isDark = when (store.activeProfile.appearance) {
                "dark" -> true
                "light" -> false
                else -> isSystemInDarkTheme()
            }
            MaterialTheme(colorScheme = if (isDark) darkColorScheme(
                primary = Color(0xFF61A7FF),
                secondary = Color(0xFF6BD9C8),
                background = Color(0xFF090E16),
                surface = Color(0xFF111A27)
            ) else lightColorScheme(primary = Color(0xFF1769C2))) {
                WrtPulseRoot(
                    store = store,
                    unlocked = unlocked,
                    requestUnlock = ::authenticate
                )
            }
        }
    }

    private fun authenticate() {
        val manager = BiometricManager.from(this)
        val authenticators = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            BiometricManager.Authenticators.BIOMETRIC_STRONG or BiometricManager.Authenticators.DEVICE_CREDENTIAL
        } else {
            BiometricManager.Authenticators.BIOMETRIC_STRONG
        }
        if (manager.canAuthenticate(authenticators) != BiometricManager.BIOMETRIC_SUCCESS) {
            unlocked = true
            return
        }
        val prompt = BiometricPrompt(this, Executor { command -> runOnUiThread(command) }, object : BiometricPrompt.AuthenticationCallback() {
            override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                unlocked = true
            }
        })
        val info = BiometricPrompt.PromptInfo.Builder()
            .setTitle("Unlock WrtPulse")
            .setSubtitle("Authenticate to manage your OpenWrt router")
            .setAllowedAuthenticators(authenticators)
            .build()
        prompt.authenticate(info)
    }
}
