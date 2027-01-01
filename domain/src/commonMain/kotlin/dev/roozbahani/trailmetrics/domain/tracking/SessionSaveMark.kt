package dev.roozbahani.trailmetrics.domain.tracking

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Whether the held session is being saved as an activity. The screen that saves it calls [begin] before the save and
 * [end] after it, whatever its result. A control outside that screen (the notification, the Live Activity) cannot see
 * the save: a session it resumed meanwhile would record on although it is saved, and could be saved a second time.
 */
class SessionSaveMark internal constructor() {
    private val _isRunning = MutableStateFlow(false)
    val isRunning: StateFlow<Boolean> = _isRunning.asStateFlow()

    fun begin() {
        _isRunning.value = true
    }

    fun end() {
        _isRunning.value = false
    }
}
