package com.bimmerfix.domain

import org.junit.Assert.assertEquals
import org.junit.Test

class VerificationTest {
    @Test fun hasThreeStatuses() = assertEquals(3, Verification.values().size)
}
