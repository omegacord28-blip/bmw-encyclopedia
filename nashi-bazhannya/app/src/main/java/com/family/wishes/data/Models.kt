package com.family.wishes.data

import java.time.LocalDate

enum class Role(val key: String, val title: String, val genitive: String, val seatField: String) {
    HUSBAND("husband", "Чоловік", "чоловіка", "husbandUid"),
    WIFE("wife", "Дружина", "дружини", "wifeUid");

    val partner: Role get() = if (this == HUSBAND) WIFE else HUSBAND

    companion object {
        fun fromKey(key: String?): Role? = entries.firstOrNull { it.key == key }
    }
}

enum class WishType(val key: String, val emoji: String, val label: String) {
    WISH("wish", "✨", "Бажання"),
    GIFT("gift", "🎁", "Подарунок"),
    EXPERIENCE("experience", "🎢", "Враження");

    companion object {
        fun fromKey(key: String?): WishType = entries.firstOrNull { it.key == key } ?: WISH
    }
}

data class Session(val role: Role, val code: String)

data class Family(val code: String, val husbandUid: String?, val wifeUid: String?) {
    val isComplete: Boolean get() = husbandUid != null && wifeUid != null
}

data class Wish(
    val id: String,
    val ownerUid: String,
    val ownerRole: Role,
    val title: String,
    val description: String,
    val link: String,
    val imageBase64: String,
    val type: WishType,
    val targetDate: LocalDate?,
    val createdAt: Long,
    val done: Boolean,
    val doneAt: Long?,
)

/** Дані форми створення/редагування бажання. */
data class WishDraft(
    val type: WishType,
    val title: String,
    val description: String,
    val link: String,
    val imageBase64: String,
    val targetDate: LocalDate?,
)

/** Приватна нотатка автора до бажання партнера. Бачить лише автор. */
data class PrivateNote(val wishId: String, val note: String, val planned: Boolean)

/** Помилка з готовим текстом для користувача. */
class UserFacingException(message: String) : Exception(message)
