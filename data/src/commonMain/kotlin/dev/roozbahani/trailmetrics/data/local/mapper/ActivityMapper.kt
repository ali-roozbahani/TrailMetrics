package dev.roozbahani.trailmetrics.data.local.mapper

import dev.roozbahani.trailmetrics.data.local.entity.ActivityEntity
import dev.roozbahani.trailmetrics.data.local.entity.ActivitySummaryRow
import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.ActivitySummary

fun ActivityEntity.toDomain(): ActivityRecord = ActivityRecord(
    id = id,
    activityType = activityType,
    startedAtEpochMillis = startedAtEpochMillis,
    endedAtEpochMillis = endedAtEpochMillis,
    distanceMeters = distanceMeters,
    durationMillis = durationMillis,
    averageSpeedMetersPerSecond = averageSpeedMetersPerSecond,
    calories = calories,
    plannedRoutePoints = plannedRoutePoints,
    actualPath = actualPath,
    snapshotFilePath = snapshotFilePath,
    actualPathSegmentStarts = actualPathSegmentStarts
)

fun ActivitySummaryRow.toDomain(): ActivitySummary = ActivitySummary(
    id = id,
    activityType = activityType,
    startedAtEpochMillis = startedAtEpochMillis,
    distanceMeters = distanceMeters,
    durationMillis = durationMillis,
    calories = calories,
    snapshotFilePath = snapshotFilePath
)

fun ActivityRecord.toEntity(): ActivityEntity = ActivityEntity(
    id = id,
    activityType = activityType,
    startedAtEpochMillis = startedAtEpochMillis,
    endedAtEpochMillis = endedAtEpochMillis,
    distanceMeters = distanceMeters,
    durationMillis = durationMillis,
    averageSpeedMetersPerSecond = averageSpeedMetersPerSecond,
    calories = calories,
    plannedRoutePoints = plannedRoutePoints,
    actualPath = actualPath,
    snapshotFilePath = snapshotFilePath,
    actualPathSegmentStarts = actualPathSegmentStarts
)
