package dev.roozbahani.trailmetrics.data.settings

import android.content.SharedPreferences

/** [real], with hooks around its string reads and writes; a hook may throw, as failing storage would. */
internal class HookedSharedPreferences(private val real: SharedPreferences) : SharedPreferences by real {
    var afterRead: () -> Unit = {}
    var beforeWrite: () -> Unit = {}
    var afterWrite: () -> Unit = {}

    override fun getString(key: String?, defValue: String?): String? =
        real.getString(key, defValue).also { afterRead() }

    override fun edit(): SharedPreferences.Editor = HookedEditor(real.edit())

    private inner class HookedEditor(
        private val editor: SharedPreferences.Editor
    ) : SharedPreferences.Editor by editor {
        override fun putString(key: String?, value: String?): SharedPreferences.Editor = apply {
            editor.putString(key, value)
        }

        override fun apply() {
            beforeWrite()
            editor.apply()
            afterWrite()
        }
    }
}
