package com.bimmerfix

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.bimmerfix.data.*
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import javax.inject.Inject

@HiltViewModel
class MainViewModel @Inject constructor(
    val catalog: CatalogRepository,
    val codes: CodesRepository,
    private val garage: GarageRepository,
) : ViewModel() {

    /** null = ще завантажується. */
    val garageState: StateFlow<GarageState?> =
        garage.state.stateIn(viewModelScope, SharingStarted.Eagerly, null)

    init {
        viewModelScope.launch(Dispatchers.Default) { catalog.generations; codes.all }
    }

    fun addCar(generationId: String, engine: String) = viewModelScope.launch { garage.add(generationId, engine) }
    fun select(id: String) = viewModelScope.launch { garage.select(id) }
    fun remove(id: String) = viewModelScope.launch { garage.remove(id) }
}
