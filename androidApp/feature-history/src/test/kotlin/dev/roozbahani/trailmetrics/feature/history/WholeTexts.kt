package dev.roozbahani.trailmetrics.feature.history

import androidx.activity.ComponentActivity
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.junit4.AndroidComposeTestRule
import androidx.compose.ui.text.TextLayoutResult
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/** "Large text": every text matched by [within] is whole: no line is too wide, ends in an ellipsis or splits a word. */
internal fun AndroidComposeTestRule<*, ComponentActivity>.assertTextsAreWhole(within: SemanticsMatcher) {
    val hasTextLayout = SemanticsMatcher.keyIsDefined(SemanticsActions.GetTextLayoutResult)
    val nodes = onAllNodes(within and hasTextLayout, useUnmergedTree = true).fetchSemanticsNodes()
    assertTrue(nodes.isNotEmpty(), "there are texts to check")
    nodes.forEach { node ->
        val text = node.config.getOrNull(SemanticsProperties.Text).orEmpty().joinToString("") { it.text }
        val results = mutableListOf<TextLayoutResult>()
        assertNotNull(node.config.getOrNull(SemanticsActions.GetTextLayoutResult)?.action)(results)
        val layout = results.single()
        val widest = (0 until layout.lineCount).maxOf { layout.getLineRight(it) - layout.getLineLeft(it) }
        assertTrue(widest <= layout.size.width + 1f, "\"$text\" is $widest px wide in ${layout.size}")
        assertTrue(!layout.multiParagraph.didExceedMaxLines, "\"$text\" has more lines than it may show")
        assertTrue(!layout.isLineEllipsized(layout.lineCount - 1), "\"$text\" ends in an ellipsis")
        for (line in 0 until layout.lineCount - 1) {
            val end = layout.getLineEnd(line)
            assertTrue(
                !(text[end - 1].isLetterOrDigit() && text[end].isLetterOrDigit()),
                "\"$text\" breaks inside a word at $end"
            )
        }
    }
}
