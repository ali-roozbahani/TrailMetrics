package dev.roozbahani.trailmetrics.core.designsystem.theme

import androidx.compose.ui.graphics.Color

// The color tokens of design/tokens.json, one line per token and theme, named after the token.

internal val PrimaryLight = Color(0xFF1B6D24)
internal val PrimaryDark = Color(0xFF88D982)

internal val OnPrimaryLight = Color(0xFFFFFFFF)
internal val OnPrimaryDark = Color(0xFF003909)

internal val PrimaryContainerLight = Color(0xFFA3F69C)
internal val PrimaryContainerDark = Color(0xFF005312)

internal val OnPrimaryContainerLight = Color(0xFF002204)
internal val OnPrimaryContainerDark = Color(0xFFA3F69C)

internal val SecondaryLight = Color(0xFF52634F)
internal val SecondaryDark = Color(0xFFBACCB3)

internal val OnSecondaryLight = Color(0xFFFFFFFF)
internal val OnSecondaryDark = Color(0xFF253423)

internal val SecondaryContainerLight = Color(0xFFD6E8CE)
internal val SecondaryContainerDark = Color(0xFF3B4B38)

internal val OnSecondaryContainerLight = Color(0xFF111F0F)
internal val OnSecondaryContainerDark = Color(0xFFD6E8CE)

internal val TertiaryLight = Color(0xFF38656A)
internal val TertiaryDark = Color(0xFFA0CFD4)

internal val OnTertiaryLight = Color(0xFFFFFFFF)
internal val OnTertiaryDark = Color(0xFF00363B)

internal val TertiaryContainerLight = Color(0xFFBCEBF0)
internal val TertiaryContainerDark = Color(0xFF1F4D52)

internal val OnTertiaryContainerLight = Color(0xFF002023)
internal val OnTertiaryContainerDark = Color(0xFFBCEBF0)

internal val ErrorLight = Color(0xFFBA1A1A)
internal val ErrorDark = Color(0xFFFFB4AB)

internal val OnErrorLight = Color(0xFFFFFFFF)
internal val OnErrorDark = Color(0xFF690005)

internal val ErrorContainerLight = Color(0xFFFFDAD6)
internal val ErrorContainerDark = Color(0xFF93000A)

internal val OnErrorContainerLight = Color(0xFF410002)
internal val OnErrorContainerDark = Color(0xFFFFB4AB)

internal val BackgroundLight = Color(0xFFFCFDF6)
internal val BackgroundDark = Color(0xFF1A1C19)

internal val OnBackgroundLight = Color(0xFF1A1C19)
internal val OnBackgroundDark = Color(0xFFE2E3DD)

internal val SurfaceLight = Color(0xFFFCFDF6)
internal val SurfaceDark = Color(0xFF1A1C19)

internal val OnSurfaceLight = Color(0xFF1A1C19)
internal val OnSurfaceDark = Color(0xFFE2E3DD)

internal val SurfaceVariantLight = Color(0xFFDEE5D8)
internal val SurfaceVariantDark = Color(0xFF424940)

internal val OnSurfaceVariantLight = Color(0xFF424940)
internal val OnSurfaceVariantDark = Color(0xFFC2C9BD)

internal val OutlineLight = Color(0xFF72796F)
internal val OutlineDark = Color(0xFF8C9388)

internal val OutlineVariantLight = Color(0xFFC2C9BD)
internal val OutlineVariantDark = Color(0xFF424940)

internal val InverseSurfaceLight = Color(0xFF2F312D)
internal val InverseSurfaceDark = Color(0xFFE2E3DD)

internal val InverseOnSurfaceLight = Color(0xFFF0F1EB)
internal val InverseOnSurfaceDark = Color(0xFF2F312D)

internal val InversePrimaryLight = Color(0xFF88D982)
internal val InversePrimaryDark = Color(0xFF1B6D24)

internal val SurfaceContainerLowestLight = Color(0xFFFFFFFF)
internal val SurfaceContainerLowestDark = Color(0xFF0C0F0C)

internal val SurfaceContainerLowLight = Color(0xFFF3F4EE)
internal val SurfaceContainerLowDark = Color(0xFF1A1C19)

internal val SurfaceContainerLight = Color(0xFFEEEEE8)
internal val SurfaceContainerDark = Color(0xFF1E201D)

internal val SurfaceContainerHighLight = Color(0xFFE8E9E2)
internal val SurfaceContainerHighDark = Color(0xFF282B27)

internal val SurfaceContainerHighestLight = Color(0xFFE2E3DD)
internal val SurfaceContainerHighestDark = Color(0xFF333531)

internal val WarningLight = Color(0xFFF4BF2A)
internal val WarningDark = Color(0xFFF4BF2A)

internal val OnWarningLight = Color(0xFF3F2E00)
internal val OnWarningDark = Color(0xFF3F2E00)

internal val WarningContainerLight = Color(0xFFFFDF99)
internal val WarningContainerDark = Color(0xFF5A4300)

internal val OnWarningContainerLight = Color(0xFF251A00)
internal val OnWarningContainerDark = Color(0xFFFFDF99)

internal val WarningTextLight = Color(0xFF7A5900)
internal val WarningTextDark = Color(0xFFFFDF99)

internal val WaypointLight = Color(0xFFC62828)
internal val WaypointDark = Color(0xFFC62828)

internal val LocationLight = Color(0xFF1A73E8)
internal val LocationDark = Color(0xFF4F93FA)

internal val ScrimLight = Color(0xFF000000)
internal val ScrimDark = Color(0xFF000000)

/**
 * The white outline of the map pins and of the location's arrow, the same in both themes. It has no token, and
 * `onPrimary` cannot stand in for it: that role is dark green in the dark theme.
 */
val MapOutlineWhite = Color(0xFFFFFFFF)
