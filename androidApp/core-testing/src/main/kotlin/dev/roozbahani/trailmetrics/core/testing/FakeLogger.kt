package dev.roozbahani.trailmetrics.core.testing

import dev.roozbahani.trailmetrics.domain.util.Logger

/** Keeps every message passed to [debug] in [messages], and every one passed to [error] in [errors]. */
class FakeLogger : Logger {
    val messages = mutableListOf<String>()
    val errors = mutableListOf<String>()

    override fun debug(tag: String, message: String) {
        messages += message
    }

    override fun error(tag: String, message: String) {
        errors += message
    }
}
