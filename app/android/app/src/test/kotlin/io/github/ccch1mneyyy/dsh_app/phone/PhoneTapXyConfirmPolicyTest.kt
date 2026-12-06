package io.github.ccch1mneyyy.dsh_app.phone

import org.junit.Assert.*
import org.junit.Test

class PhoneTapXyConfirmPolicyTest {
    private val configured = PhonePolicies(
        denyPackages = listOf("denied.app"),
        confirmEveryWritePackages = listOf("confirmed.app"),
        confirmMode = ConfirmMode.TASK,
        unlocks = PhoneUnlocks(ownApp = true),
        alwaysAllowEnabled = true,
        alwaysAllowPackages = listOf("allowed.app"),
        autoDismissEnabled = false,
        tapXyConfirm = true,
    )

    @Test fun newAndOlderStoredPoliciesFollowOrdinaryTapsByDefault() {
        assertFalse(PhonePolicies().tapXyConfirm)
        assertFalse(PhonePolicies.fromMap(null).tapXyConfirm)
        assertFalse(PhonePolicies.fromMap(emptyMap<String, Any?>()).tapXyConfirm)
        val older = configured.toMap() - "tapXyConfirm"
        assertEquals(configured.copy(tapXyConfirm = false), PhonePolicies.fromMap(older))
    }

    @Test fun absentAndMalformedFlagsKeepTheCurrentChoice() {
        for (enabled in listOf(false, true)) {
            val base = configured.copy(tapXyConfirm = enabled)
            assertEquals(base, PhonePolicies.fromMap(null, base))
            assertEquals(base, PhonePolicies.fromMap(emptyMap<String, Any?>(), base))
            for (value in listOf(null, "true", "false", 0, 1, emptyList<Any>(), emptyMap<String, Any>())) {
                assertEquals(base, PhonePolicies.fromMap(mapOf("tapXyConfirm" to value), base))
            }
        }
    }

    @Test fun explicitBooleanUpdatesOnlyTheCoordinateFlag() {
        for (enabled in listOf(false, true)) {
            val updated = PhonePolicies.fromMap(mapOf("tapXyConfirm" to enabled), configured)
            assertEquals(configured.copy(tapXyConfirm = enabled), updated)
            assertEquals(enabled, updated.toMap()["tapXyConfirm"])
            val stored = Json.parse(Json.write(updated.toMap())) as Map<*, *>
            assertEquals(updated, PhonePolicies.fromMap(stored))
        }
    }

    @Test fun unrelatedUpdatesKeepTheCoordinateChoice() {
        val updated = PhonePolicies.fromMap(mapOf("confirmMode" to "always"), configured)
        assertEquals(configured.copy(confirmMode = ConfirmMode.ALWAYS), updated)
        assertTrue(updated.tapXyConfirm)
    }

    @Test fun changingTheCoordinateFlagWhileBusyDoesNotLiftAHardRule() {
        for (enabled in listOf(false, true)) {
            val updated = PhonePolicies.update(mapOf("tapXyConfirm" to enabled), configured) {
                error("No hard rule was lifted")
            }
            assertEquals(configured.copy(tapXyConfirm = enabled), updated)
        }
        assertNull(PhonePolicies.update(mapOf("unlocks" to mapOf("secretFields" to true)), configured) { true })
    }
}
