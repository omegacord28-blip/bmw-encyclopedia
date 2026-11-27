package com.family.wishes.data

import java.security.SecureRandom

/** 6-символьний код пари без схожих символів (0/O, 1/I). */
object CodeGenerator {
    const val LENGTH = 6
    const val ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
    private val random = SecureRandom()

    fun generate(): String = buildString {
        repeat(LENGTH) { append(ALPHABET[random.nextInt(ALPHABET.length)]) }
    }

    fun isValid(code: String): Boolean = code.length == LENGTH && code.all { it in ALPHABET }
}
