package com.family.wishes

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.family.wishes.data.Family
import com.family.wishes.data.LocalStore
import com.family.wishes.data.PrivateNote
import com.family.wishes.data.Role
import com.family.wishes.data.Session
import com.family.wishes.data.Wish
import com.family.wishes.data.WishDraft
import com.family.wishes.data.WishRepository
import com.family.wishes.data.toUserMessage
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.retryWhen
import kotlinx.coroutines.launch

class AppViewModel(app: Application) : AndroidViewModel(app) {
    private val store = LocalStore(app)
    private val repo = WishRepository()

    private val _session = MutableStateFlow(store.load())
    val session: StateFlow<Session?> = _session.asStateFlow()

    private val _uid = MutableStateFlow(repo.currentUid())
    val uid: StateFlow<String?> = _uid.asStateFlow()

    private val _authError = MutableStateFlow<String?>(null)
    val authError: StateFlow<String?> = _authError.asStateFlow()

    private val _family = MutableStateFlow<Family?>(null)
    val family: StateFlow<Family?> = _family.asStateFlow()

    private val _wishes = MutableStateFlow<List<Wish>>(emptyList())
    val wishes: StateFlow<List<Wish>> = _wishes.asStateFlow()

    private val _notes = MutableStateFlow<Map<String, PrivateNote>>(emptyMap())
    val notes: StateFlow<Map<String, PrivateNote>> = _notes.asStateFlow()

    private val _syncError = MutableStateFlow<String?>(null)
    val syncError: StateFlow<String?> = _syncError.asStateFlow()

    private val _setupBusy = MutableStateFlow(false)
    val setupBusy: StateFlow<Boolean> = _setupBusy.asStateFlow()

    private val _setupError = MutableStateFlow<String?>(null)
    val setupError: StateFlow<String?> = _setupError.asStateFlow()

    private val _saving = MutableStateFlow(false)
    val saving: StateFlow<Boolean> = _saving.asStateFlow()

    private val _messages = MutableSharedFlow<String>(extraBufferCapacity = 8)
    val messages: SharedFlow<String> = _messages.asSharedFlow()

    init {
        signIn()
        // Підписки на хмару живуть, поки відомі і сесія (роль + код), і uid.
        viewModelScope.launch {
            combine(_session, _uid) { s, u -> if (s != null && u != null) s to u else null }
                .distinctUntilChanged()
                .collectLatest { pair ->
                    _family.value = null
                    _wishes.value = emptyList()
                    _notes.value = emptyMap()
                    _syncError.value = null
                    if (pair != null) {
                        val (s, u) = pair
                        coroutineScope {
                            launch { repo.observeFamily(s.code).resilient().collect { _family.value = it; _syncError.value = null } }
                            launch { repo.observeWishes(s.code).resilient().collect { _wishes.value = it; _syncError.value = null } }
                            launch { repo.observeNotes(s.code, u).resilient().collect { _notes.value = it } }
                        }
                    }
                }
        }
    }

    private fun <T> Flow<T>.resilient(): Flow<T> = retryWhen { cause, attempt ->
        _syncError.value = cause.toUserMessage()
        delay((2_000L * (attempt + 1)).coerceAtMost(15_000L))
        true
    }

    // ---------- Вхід ----------

    fun signIn() {
        if (_uid.value != null) return
        viewModelScope.launch {
            _authError.value = null
            try {
                _uid.value = repo.ensureSignedIn()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _authError.value = e.toUserMessage()
            }
        }
    }

    // ---------- Пара ----------

    fun clearSetupError() { _setupError.value = null }

    fun createPair(role: Role) = setup { uid ->
        Session(role, repo.createFamily(role, uid))
    }

    fun joinPair(role: Role, code: String) = setup { uid ->
        Session(role, repo.joinFamily(role, code, uid))
    }

    private fun setup(block: suspend (uid: String) -> Session) {
        if (_setupBusy.value) return
        viewModelScope.launch {
            _setupBusy.value = true
            _setupError.value = null
            try {
                val uid = _uid.value ?: repo.ensureSignedIn().also { _uid.value = it }
                val s = block(uid)
                store.save(s)
                _session.value = s
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _setupError.value = e.toUserMessage()
            } finally {
                _setupBusy.value = false
            }
        }
    }

    /** Лише локально забуває роль і код; місце в парі та бажання лишаються в хмарі. */
    fun leavePair() {
        store.clear()
        _session.value = null
    }

    // ---------- Бажання ----------

    fun saveWish(wishId: String?, draft: WishDraft, onSaved: () -> Unit) {
        val s = _session.value ?: return
        val u = _uid.value ?: return
        launchWrite(busy = true) {
            if (wishId == null) repo.createWish(s.code, s.role, u, draft) else repo.updateWish(s.code, wishId, draft)
            onSaved()
        }
    }

    fun deleteWish(wishId: String, onDeleted: () -> Unit) {
        val s = _session.value ?: return
        launchWrite(busy = true) {
            repo.deleteWish(s.code, wishId)
            onDeleted()
        }
    }

    fun setDone(wishId: String, done: Boolean) {
        val s = _session.value ?: return
        launchWrite { repo.setDone(s.code, wishId, done) }
    }

    fun saveNote(wishId: String, note: String, planned: Boolean, announce: Boolean) {
        val s = _session.value ?: return
        val u = _uid.value ?: return
        launchWrite {
            repo.saveNote(s.code, u, wishId, note.trim(), planned)
            if (announce) _messages.tryEmit("🔒 Нотатку збережено (її бачите лише ви)")
        }
    }

    private fun launchWrite(busy: Boolean = false, block: suspend () -> Unit) {
        viewModelScope.launch {
            if (busy) _saving.value = true
            try {
                block()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _messages.tryEmit(e.toUserMessage())
            } finally {
                if (busy) _saving.value = false
            }
        }
    }
}
