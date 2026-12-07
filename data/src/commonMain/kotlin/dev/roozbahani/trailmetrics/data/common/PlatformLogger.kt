package dev.roozbahani.trailmetrics.data.common

import dev.roozbahani.trailmetrics.domain.util.Logger
import org.koin.core.scope.Scope

/** The platform's [Logger], built in a Koin definition: the Android one reads whether the app is debuggable. */
expect fun Scope.createLogger(): Logger
