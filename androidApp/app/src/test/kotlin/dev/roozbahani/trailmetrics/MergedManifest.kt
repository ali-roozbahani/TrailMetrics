package dev.roozbahani.trailmetrics

import org.w3c.dom.Element
import java.io.File
import java.util.Properties
import javax.xml.parsers.DocumentBuilderFactory

/**
 * The elements of the merged manifest that AGP hands to the unit tests (`test_config.properties`,
 * `android_merged_manifest`). For an attribute that Robolectric's manifest parser does not read into
 * `ApplicationInfo` (`android:dataExtractionRules`, `android:enableOnBackInvokedCallback`). The config file is read
 * through the system class loader: Robolectric's sandbox class loader does not see it.
 */
internal object MergedManifest {

    const val ANDROID_NS = "http://schemas.android.com/apk/res/android"
    private const val TEST_CONFIG = "com/android/tools/test_config.properties"

    fun applicationElement(): Element = element("application")

    /** The app's only Activity. */
    fun mainActivityAttribute(name: String): String = element("activity") {
        it.getAttributeNS(ANDROID_NS, "name") == "dev.roozbahani.trailmetrics.MainActivity"
    }.getAttributeNS(ANDROID_NS, name)

    private fun element(tag: String, isWanted: (Element) -> Boolean = { true }): Element {
        val config = Properties().apply {
            val stream = checkNotNull(ClassLoader.getSystemResourceAsStream(TEST_CONFIG)) { "$TEST_CONFIG missing" }
            stream.use { load(it) }
        }
        val manifest = File(checkNotNull(config.getProperty("android_merged_manifest")) { "no merged manifest" })
        val factory = DocumentBuilderFactory.newInstance().apply { isNamespaceAware = true }
        val document = factory.newDocumentBuilder().parse(manifest)
        val elements = document.getElementsByTagName(tag)
        return (0 until elements.length).map { elements.item(it) as Element }.first(isWanted)
    }

    fun applicationAttribute(name: String): String = applicationElement().getAttributeNS(ANDROID_NS, name)
}
