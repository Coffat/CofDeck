package com.cofdeck.android

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AmbientPolicyTest {
    @Test fun disabledAmbientNeverDims() {
        assertFalse(AmbientPolicy().shouldDim(enabled = false, idleSeconds = 3600))
    }

    @Test fun enabledAmbientDimsOnlyAfterConfiguredIdlePeriod() {
        val policy = AmbientPolicy(dimAfterSeconds = 120)
        assertFalse(policy.shouldDim(enabled = true, idleSeconds = 119))
        assertTrue(policy.shouldDim(enabled = true, idleSeconds = 120))
    }
}
