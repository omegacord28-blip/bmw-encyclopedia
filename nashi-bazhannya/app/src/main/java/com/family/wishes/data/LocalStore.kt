package com.family.wishes.data

import android.content.Context

/** Роль і код пари зберігаються локально, щоб більше не питати. */
class LocalStore(context: Context) {
    private val prefs = context.getSharedPreferences("wishes_prefs", Context.MODE_PRIVATE)

    fun load(): Session? {
        val role = Role.fromKey(prefs.getString(KEY_ROLE, null)) ?: return null
        val code = prefs.getString(KEY_CODE, null)?.takeIf { it.isNotBlank() } ?: return null
        return Session(role, code)
    }

    fun save(session: Session) {
        prefs.edit().putString(KEY_ROLE, session.role.key).putString(KEY_CODE, session.code).apply()
    }

    fun clear() {
        prefs.edit().clear().apply()
    }

    private companion object {
        const val KEY_ROLE = "role"
        const val KEY_CODE = "code"
    }
}
