package com.family.wishes.data

import com.google.firebase.FirebaseNetworkException
import com.google.firebase.firestore.FirebaseFirestoreException
import kotlinx.coroutines.TimeoutCancellationException

private const val NO_NETWORK = "Немає зв’язку з інтернетом. Спробуйте ще раз."

fun Throwable.toUserMessage(): String = when (this) {
    is UserFacingException -> message ?: "Щось пішло не так"
    is TimeoutCancellationException, is FirebaseNetworkException -> NO_NETWORK
    is FirebaseFirestoreException -> when (code) {
        FirebaseFirestoreException.Code.UNAVAILABLE -> NO_NETWORK
        FirebaseFirestoreException.Code.PERMISSION_DENIED ->
            "Немає доступу до хмари. Перевірте, що правила Firestore опубліковані, а ви є учасником пари."
        else -> "Помилка хмари (${code.name})"
    }
    else -> "Помилка: ${message ?: javaClass.simpleName}"
}
