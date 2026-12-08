package io.github.ccch1mneyyy.dsh_app.runtime

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PromptInstructionOverridesTest {
    private fun text(
        root: File,
        overrides: Map<String, GuestSetup.SectionOverride> = emptyMap(),
        phoneControl: Boolean = true,
        visualReplies: Boolean = true,
        english: Boolean = false,
    ) = GuestSetup.composeInstructions(
        root,
        phoneStorage = false,
        phoneControl = phoneControl,
        visualReplies = visualReplies,
        directEngine = false,
        english = english,
        overrides = overrides,
    )

    @Test fun defaultsKeepTheMarkerAndTheSectionOrder() {
        val root = kotlin.io.path.createTempDirectory("prompt-default").toFile()
        try {
            val value = text(root)
            assertTrue(value.startsWith("<!-- dsh-app:managed"))
            val order = listOf("# 运行环境", "## 可视化回复", "## 手机操控", "## 本机诊断")
            var at = -1
            for (heading in order) {
                val next = value.indexOf(heading, at + 1)
                assertTrue("missing $heading", next > at)
                at = next
            }
        } finally {
            root.deleteRecursively()
        }
    }

    @Test fun aDisabledSectionIsOmitted() {
        val root = kotlin.io.path.createTempDirectory("prompt-disabled").toFile()
        try {
            val value = text(root, mapOf(GuestSetup.SECTION_DSH_UI to GuestSetup.SectionOverride(enabled = false)))
            assertFalse(value.contains("## 可视化回复"))
            assertTrue(value.contains("## 手机操控"))
        } finally {
            root.deleteRecursively()
        }
    }

    @Test fun customTextReplacesOnlyThatSection() {
        val root = kotlin.io.path.createTempDirectory("prompt-custom").toFile()
        try {
            val value = text(
                root,
                mapOf(GuestSetup.SECTION_PHONE to GuestSetup.SectionOverride(text = "# 自定义手机规则\n- 只走这一条。")),
            )
            assertTrue(value.contains("# 自定义手机规则"))
            assertFalse(value.contains("mcp__phone__* 操作手机"))
            assertTrue(value.contains("## 本机诊断"))
        } finally {
            root.deleteRecursively()
        }
    }

    @Test fun unavailableSectionsAreStillPreviewedButFlagged() {
        val root = kotlin.io.path.createTempDirectory("prompt-preview").toFile()
        try {
            val sections = GuestSetup.previewSections(
                root,
                phoneStorage = false,
                phoneControl = false,
                visualReplies = false,
                directEngine = false,
                english = false,
                overrides = mapOf(
                    GuestSetup.SECTION_DSH_UI to GuestSetup.SectionOverride(text = "自定义"),
                ),
            )
            val dshUi = sections.single { it["id"] == GuestSetup.SECTION_DSH_UI }
            assertEquals(false, dshUi["available"])
            assertEquals("自定义", dshUi["text"])
            val phone = sections.single { it["id"] == GuestSetup.SECTION_PHONE }
            assertEquals(false, phone["available"])
            assertNull(phone["text"])
        } finally {
            root.deleteRecursively()
        }
    }

    @Test fun overridesRoundTripAndUnknownEntriesAreIgnored() {
        val encoded = GuestSetup.encodeOverrides(
            mapOf(
                GuestSetup.SECTION_ENVIRONMENT to GuestSetup.SectionOverride(enabled = false),
                GuestSetup.SECTION_DIAGNOSTICS to GuestSetup.SectionOverride(text = "  诊断  "),
                "unknown" to GuestSetup.SectionOverride(text = "ignored"),
            ),
        )
        val parsed = GuestSetup.parseOverrides(encoded)
        assertEquals(setOf(GuestSetup.SECTION_ENVIRONMENT, GuestSetup.SECTION_DIAGNOSTICS), parsed.keys)
        assertEquals(false, parsed.getValue(GuestSetup.SECTION_ENVIRONMENT).enabled)
        assertEquals("  诊断  ", parsed.getValue(GuestSetup.SECTION_DIAGNOSTICS).text)
        assertTrue(GuestSetup.parseOverrides("not json").isEmpty())
    }
}
