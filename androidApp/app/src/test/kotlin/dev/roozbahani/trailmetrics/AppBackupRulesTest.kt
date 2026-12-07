package dev.roozbahani.trailmetrics

import android.app.Application
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.w3c.dom.Element
import org.xmlpull.v1.XmlPullParser
import java.io.File
import java.util.Properties
import javax.xml.parsers.DocumentBuilderFactory
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * Nothing of the app's data is backed up or transferred to another device (owner decision of 2026-12-07), on every
 * API level the app supports: `android:allowBackup="false"` (API 26 to 30, and cloud backup on 31 and later);
 * `data_extraction_rules.xml`, which excludes every domain and includes nothing for cloud backup and for
 * device-to-device transfer on API 31 and later (`allowBackup` alone does not stop the transfer there); and
 * `backup_rules.xml` (`android:fullBackupContent`, API 26 to 30), which excludes every domain too, in case backup is
 * ever allowed again. A section without rules backs up everything, so each rule set must exclude every domain.
 *
 * The manifest is the merged one, so a library that turned backup on would fail here too.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = Application::class) // not TrailMetricsApplication: it would start the real Koin
class AppBackupRulesTest {

    private val application: Application = RuntimeEnvironment.getApplication()

    private val applicationInfo: ApplicationInfo =
        application.packageManager.getApplicationInfo(application.packageName, PackageManager.GET_META_DATA)

    /** Every domain the backup rule files accept (Auto Backup docs, "XML config syntax"). */
    private val allDomains = setOf(
        "root", "file", "database", "sharedpref", "external",
        "device_root", "device_file", "device_database", "device_sharedpref",
    )

    @Test
    fun `the manifest switches backup off`() {
        assertEquals(0, applicationInfo.flags and ApplicationInfo.FLAG_ALLOW_BACKUP)
    }

    @Test
    fun `the merged manifest points at both rule files`() {
        // Robolectric's manifest parser fills neither ApplicationInfo.dataExtractionRulesRes nor, with backup off,
        // fullBackupContent, so this reads the merged manifest that AGP hands to the unit tests
        // (test_config.properties, android_merged_manifest).
        val application = mergedManifestApplicationElement()
        assertEquals("false", application.getAttributeNS(ANDROID_NS, "allowBackup"))
        assertEquals("@xml/data_extraction_rules", application.getAttributeNS(ANDROID_NS, "dataExtractionRules"))
        assertEquals("@xml/backup_rules", application.getAttributeNS(ANDROID_NS, "fullBackupContent"))
    }

    @Test
    fun `cloud backup on API 31 and later excludes every domain and includes nothing`() {
        assertExcludesEverything(sections(R.xml.data_extraction_rules).getValue("cloud-backup"))
    }

    @Test
    fun `device-to-device transfer on API 31 and later excludes every domain and includes nothing`() {
        assertExcludesEverything(sections(R.xml.data_extraction_rules).getValue("device-transfer"))
    }

    @Test
    fun `the data extraction rules have exactly the two sections`() {
        assertEquals(setOf("cloud-backup", "device-transfer"), sections(R.xml.data_extraction_rules).keys)
    }

    @Test
    fun `backup on API 26 to 30 excludes every domain and includes nothing`() {
        assertExcludesEverything(sections(R.xml.backup_rules).getValue(FULL_BACKUP_CONTENT))
    }

    private fun mergedManifestApplicationElement(): Element {
        val config = Properties().apply {
            val stream = checkNotNull(ClassLoader.getSystemResourceAsStream(TEST_CONFIG)) { "$TEST_CONFIG missing" }
            stream.use { load(it) }
        }
        val manifest = File(checkNotNull(config.getProperty("android_merged_manifest")) { "no merged manifest" })
        val factory = DocumentBuilderFactory.newInstance().apply { isNamespaceAware = true }
        val document = factory.newDocumentBuilder().parse(manifest)
        return document.getElementsByTagName("application").item(0) as Element
    }

    private fun assertExcludesEverything(rules: List<Rule>) {
        assertEquals(emptyList(), rules.filter { it.tag != "exclude" }, "a rule other than exclude")
        val excludedWhole = rules.filter { it.path == "." }.map { it.domain }.toSet()
        assertEquals(allDomains, excludedWhole, "the domains excluded as a whole")
        assertTrue(rules.all { it.domain in allDomains }, "an unknown domain in $rules")
    }

    private companion object {
        const val ANDROID_NS = "http://schemas.android.com/apk/res/android"
        const val TEST_CONFIG = "com/android/tools/test_config.properties"
        const val FULL_BACKUP_CONTENT = "full-backup-content"
    }

    private data class Rule(val tag: String, val domain: String?, val path: String?)

    /**
     * The rules of each section of the XML resource, keyed by the section's tag: `cloud-backup` and `device-transfer`
     * below `data-extraction-rules`, or `full-backup-content` itself, whose rules sit directly below the root.
     */
    private fun sections(xmlRes: Int): Map<String, List<Rule>> {
        val result = linkedMapOf<String, MutableList<Rule>>()
        val parser = application.resources.getXml(xmlRes)
        var rulesDepth = 3
        var section: String? = null
        while (parser.next() != XmlPullParser.END_DOCUMENT) {
            if (parser.eventType != XmlPullParser.START_TAG) continue
            val depth = parser.depth
            when {
                depth == 1 && parser.name == FULL_BACKUP_CONTENT -> {
                    rulesDepth = 2
                    section = parser.name.also { result[it] = mutableListOf() }
                }
                depth == rulesDepth ->
                    result.getValue(checkNotNull(section) { "a rule outside a section" }).add(parser.rule())
                depth == 2 -> section = parser.name.also { result[it] = mutableListOf() }
            }
        }
        return result
    }

    private fun XmlPullParser.rule() =
        Rule(name, getAttributeValue(null, "domain"), getAttributeValue(null, "path"))
}
