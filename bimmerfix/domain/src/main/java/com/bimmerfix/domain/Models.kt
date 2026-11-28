package com.bimmerfix.domain

data class EngineSpec(
    val name: String,
    val displacementCc: Int?,
    val cylinders: Int?,
    val powerPs: Int?,
    val torqueNm: Int?,
    val fuel: Fuel,
    val years: String?,
    val note: String?,
)

enum class Fuel { PETROL, DIESEL, ELECTRIC, OTHER }

data class Generation(
    val id: String,
    val series: String,      // "5 Series", "X5", "i4" ...
    val code: String,        // F10
    val name: String,
    val yearFrom: Int,
    val yearTo: Int?,
    val body: String,
    val history: String,
    val engines: List<EngineSpec>,
    val verification: Verification = Verification.NEEDS_REVIEW,
    val source: String = "Reference data compiled by the app author from open sources; not verified against BMW documents",
)

data class GarageCar(
    val id: String,
    val generationId: String,
    val engineName: String,
)

enum class Probability { HIGH, MEDIUM, LOW }
data class Localized(val en: String, val uk: String) {
    fun get(lang: String) = if (lang == "uk") uk else en
}
data class FaultCause(val probability: Probability, val text: Localized)
data class FaultCode(
    val code: String,
    val system: String,
    val severity: String,
    val title: Localized,
    val causes: List<FaultCause>,
    val steps: List<Localized>,
    val source: String,
    val verification: Verification,
)
