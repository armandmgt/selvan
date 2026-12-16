package fr.armandmgt.selvan.main

import android.content.Intent
import androidx.activity.ComponentActivity
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import fr.armandmgt.selvan.auth.AuthSession
import fr.armandmgt.selvan.auth.AuthState
import kotlinx.coroutines.launch

enum class AuthDestination { Stay, Login, Tabs }

/**
 * Swaps the task root when [AuthSession.state] says so, so the auth state is the
 * only thing that decides which root is on screen. A 426 always shows
 * [UpdateRequiredActivity].
 */
fun ComponentActivity.observeAuthState(
    authSession: AuthSession,
    signedOut: AuthDestination,
    signedIn: AuthDestination,
) {
    lifecycleScope.launch {
        repeatOnLifecycle(Lifecycle.State.STARTED) {
            authSession.state.collect { state ->
                val target = when (state) {
                    AuthState.UpdateRequired -> UpdateRequiredActivity::class.java
                    AuthState.SignedOut -> signedOut.activityClass()
                    AuthState.SignedIn -> signedIn.activityClass()
                } ?: return@collect
                startActivity(
                    Intent(this@observeAuthState, target).apply {
                        flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK
                    }
                )
                finish()
            }
        }
    }
}

private fun AuthDestination.activityClass(): Class<out ComponentActivity>? = when (this) {
    AuthDestination.Stay -> null
    AuthDestination.Login -> LoginActivity::class.java
    AuthDestination.Tabs -> MainActivity::class.java
}
