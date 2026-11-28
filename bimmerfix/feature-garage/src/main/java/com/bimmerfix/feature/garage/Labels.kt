package com.bimmerfix.feature.garage

import androidx.compose.runtime.Composable
import androidx.compose.ui.res.stringResource
import com.bimmerfix.core.R
import com.bimmerfix.core.ui.currentLang
import com.bimmerfix.domain.Fuel
import com.bimmerfix.domain.Generation

@Composable
fun seriesLabel(series: String): String =
    if (currentLang() == "uk" && series.endsWith(" Series")) series.removeSuffix(" Series") + " серія" else series

@Composable
fun yearsLabel(g: Generation): String =
    if (g.yearTo == null) stringResource(R.string.years_now, g.yearFrom)
    else stringResource(R.string.years_range, g.yearFrom, g.yearTo!!)

@Composable
fun fuelLabel(f: Fuel): String = stringResource(
    when (f) {
        Fuel.PETROL -> R.string.fuel_petrol
        Fuel.DIESEL -> R.string.fuel_diesel
        Fuel.ELECTRIC -> R.string.fuel_electric
        Fuel.OTHER -> R.string.fuel_other
    }
)
