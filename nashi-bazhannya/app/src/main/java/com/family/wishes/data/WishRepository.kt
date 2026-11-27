package com.family.wishes.data

import com.google.android.gms.tasks.Task
import com.google.firebase.Timestamp
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.CollectionReference
import com.google.firebase.firestore.DocumentSnapshot
import com.google.firebase.firestore.FirebaseFirestore
import com.google.firebase.firestore.Source
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withTimeout
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset
import java.util.Date

class WishRepository(
    private val db: FirebaseFirestore = FirebaseFirestore.getInstance(),
    private val auth: FirebaseAuth = FirebaseAuth.getInstance(),
) {
    private val families: CollectionReference get() = db.collection("families")

    private fun wishes(code: String) = families.document(code).collection("wishes")

    private fun notes(code: String, uid: String) =
        families.document(code).collection("private").document(uid).collection("notes")

    // ---------- Авторизація ----------

    fun currentUid(): String? = auth.currentUser?.uid

    suspend fun ensureSignedIn(): String {
        currentUid()?.let { return it }
        return withTimeout(NET_TIMEOUT_MS) {
            auth.signInAnonymously().await().user?.uid
                ?: throw UserFacingException("Не вдалося увійти. Спробуйте ще раз.")
        }
    }

    // ---------- Пара ----------

    /** Створює пару, одразу займаючи своє місце. Повертає код пари. */
    suspend fun createFamily(role: Role, uid: String): String = withTimeout(NET_TIMEOUT_MS) {
        repeat(8) {
            val code = CodeGenerator.generate()
            val ref = families.document(code)
            if (!ref.get(Source.SERVER).await().exists()) {
                val data = mapOf<String, Any?>(
                    "husbandUid" to if (role == Role.HUSBAND) uid else null,
                    "wifeUid" to if (role == Role.WIFE) uid else null,
                    "createdAt" to Timestamp.now(),
                )
                ref.set(data).await()
                return@withTimeout code
            }
        }
        throw UserFacingException("Не вдалося згенерувати вільний код. Спробуйте ще раз.")
    }

    /** Займає вільне місце в парі за кодом. Повертає нормалізований код. */
    suspend fun joinFamily(role: Role, rawCode: String, uid: String): String = withTimeout(NET_TIMEOUT_MS) {
        val code = rawCode.trim().uppercase()
        if (!CodeGenerator.isValid(code)) {
            throw UserFacingException("Код має складатися з ${CodeGenerator.LENGTH} символів (літери й цифри).")
        }
        val ref = families.document(code)
        val snap = ref.get(Source.SERVER).await()
        if (!snap.exists()) throw UserFacingException("Пару з таким кодом не знайдено.")

        val husband = snap.getString("husbandUid")
        val wife = snap.getString("wifeUid")
        val mySeat = if (role == Role.HUSBAND) husband else wife
        val otherSeat = if (role == Role.HUSBAND) wife else husband
        when {
            mySeat == uid -> Unit // повторний вхід на тому самому телефоні
            otherSeat == uid ->
                throw UserFacingException("У цій парі ви вже обрали іншу роль. Оберіть «${role.partner.title}».")
            mySeat != null ->
                throw UserFacingException("Місце «${role.title}» у цій парі вже зайняте.")
            else -> ref.update(role.seatField, uid).await()
        }
        code
    }

    fun observeFamily(code: String): Flow<Family?> = callbackFlow {
        val reg = families.document(code).addSnapshotListener { snap, err ->
            if (err != null) {
                close(err)
            } else if (snap != null) {
                trySend(
                    if (snap.exists()) Family(code, snap.getString("husbandUid"), snap.getString("wifeUid")) else null
                )
            }
        }
        awaitClose { reg.remove() }
    }

    // ---------- Бажання ----------

    fun observeWishes(code: String): Flow<List<Wish>> = callbackFlow {
        val reg = wishes(code).addSnapshotListener { snap, err ->
            if (err != null) {
                close(err)
            } else if (snap != null) {
                trySend(snap.documents.mapNotNull { it.toWish() })
            }
        }
        awaitClose { reg.remove() }
    }

    suspend fun createWish(code: String, role: Role, uid: String, draft: WishDraft) {
        val data = draft.toMap() + mapOf<String, Any?>(
            "ownerUid" to uid,
            "ownerRole" to role.key,
            "createdAt" to Timestamp.now(),
            "done" to false,
            "doneAt" to null,
        )
        wishes(code).document().set(data).awaitOrPending()
    }

    suspend fun updateWish(code: String, wishId: String, draft: WishDraft) {
        wishes(code).document(wishId).update(draft.toMap()).awaitOrPending()
    }

    suspend fun deleteWish(code: String, wishId: String) {
        wishes(code).document(wishId).delete().awaitOrPending()
    }

    suspend fun setDone(code: String, wishId: String, done: Boolean) {
        val data = mapOf<String, Any?>(
            "done" to done,
            "doneAt" to if (done) Timestamp.now() else null,
        )
        wishes(code).document(wishId).update(data).awaitOrPending()
    }

    // ---------- Приватні нотатки ----------

    fun observeNotes(code: String, uid: String): Flow<Map<String, PrivateNote>> = callbackFlow {
        val reg = notes(code, uid).addSnapshotListener { snap, err ->
            if (err != null) {
                close(err)
            } else if (snap != null) {
                trySend(
                    snap.documents.associate { d ->
                        d.id to PrivateNote(d.id, d.getString("note").orEmpty(), d.getBoolean("planned") == true)
                    }
                )
            }
        }
        awaitClose { reg.remove() }
    }

    suspend fun saveNote(code: String, uid: String, wishId: String, note: String, planned: Boolean) {
        val ref = notes(code, uid).document(wishId)
        if (note.isBlank() && !planned) {
            ref.delete().awaitOrPending()
        } else {
            ref.set(
                mapOf<String, Any?>("note" to note, "planned" to planned, "updatedAt" to Timestamp.now())
            ).awaitOrPending()
        }
    }

    // ---------- Допоміжне ----------

    private fun WishDraft.toMap(): Map<String, Any?> = mapOf(
        "title" to title,
        "description" to description,
        "link" to link,
        "imageBase64" to imageBase64,
        "type" to type.key,
        "targetDate" to targetDate?.let { Timestamp(Date(it.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli())) },
    )

    private fun DocumentSnapshot.toWish(): Wish? {
        val role = Role.fromKey(getString("ownerRole")) ?: return null
        val owner = getString("ownerUid") ?: return null
        return Wish(
            id = id,
            ownerUid = owner,
            ownerRole = role,
            title = getString("title").orEmpty(),
            description = getString("description").orEmpty(),
            link = getString("link").orEmpty(),
            imageBase64 = getString("imageBase64").orEmpty(),
            type = WishType.fromKey(getString("type")),
            targetDate = getTimestamp("targetDate")?.let {
                Instant.ofEpochMilli(it.toDate().time).atZone(ZoneOffset.UTC).toLocalDate()
            },
            createdAt = getTimestamp("createdAt")?.toDate()?.time ?: 0L,
            done = getBoolean("done") == true,
            doneAt = getTimestamp("doneAt")?.toDate()?.time,
        )
    }

    /**
     * Чекає підтвердження сервера до 8 с. Офлайн запис лишається в локальній черзі Firestore
     * й відправиться, щойно зʼявиться звʼязок, тому таймаут не вважаємо помилкою.
     */
    private suspend fun Task<Void>.awaitOrPending() {
        try {
            withTimeout(WRITE_WAIT_MS) { await() }
        } catch (_: TimeoutCancellationException) {
            // запис у черзі
        }
    }

    private companion object {
        const val NET_TIMEOUT_MS = 15_000L
        const val WRITE_WAIT_MS = 8_000L
    }
}
