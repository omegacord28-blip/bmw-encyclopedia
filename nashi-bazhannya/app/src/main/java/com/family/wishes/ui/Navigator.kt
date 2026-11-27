package com.family.wishes.ui

import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.saveable.listSaver
import com.family.wishes.data.Role

/** Екрани простого стека навігації. */
sealed interface Screen {
    data object Home : Screen
    data class History(val owner: Role) : Screen
    data class Detail(val wishId: String) : Screen
    data class Edit(val wishId: String?) : Screen

    fun encode(): String = when (this) {
        Home -> "home"
        is History -> "history:${owner.key}"
        is Detail -> "detail:$wishId"
        is Edit -> "edit:${wishId.orEmpty()}"
    }

    companion object {
        fun decode(s: String): Screen {
            val kind = s.substringBefore(':')
            val arg = s.substringAfter(':', "")
            return when (kind) {
                "history" -> History(Role.fromKey(arg) ?: Role.HUSBAND)
                "detail" -> Detail(arg)
                "edit" -> Edit(arg.ifEmpty { null })
                else -> Home
            }
        }
    }
}

/** Мінімальний стек екранів; зберігається при повороті екрана та відновленні процесу. */
class Navigator(initial: List<Screen> = listOf(Screen.Home)) {
    val stack = mutableStateListOf<Screen>().apply { addAll(initial.ifEmpty { listOf(Screen.Home) }) }

    val current: Screen get() = stack.last()
    val canPop: Boolean get() = stack.size > 1

    fun push(screen: Screen) { stack.add(screen) }

    fun pop() {
        if (stack.size > 1) stack.removeAt(stack.lastIndex)
    }

    companion object {
        val Saver = listSaver<Navigator, String>(
            save = { nav -> nav.stack.map { it.encode() } },
            restore = { saved -> Navigator(saved.map { Screen.decode(it) }) },
        )
    }
}
