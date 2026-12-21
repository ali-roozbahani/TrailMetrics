package dev.roozbahani.trailmetrics.feature.route

import dev.roozbahani.trailmetrics.domain.model.ActivityType

/**
 * Generate route as the panel allows it: with a type chosen, because the type decides the directions call's travel
 * mode. Chooses Running first when no type is chosen yet; a type the test chose stays.
 */
internal fun RouteViewModel.clickGenerateRoute() {
    if (state.value.selectedActivityType == null) {
        onAction(RouteAction.ActivityTypeSelected(ActivityType.Running))
    }
    onAction(RouteAction.GenerateRouteClicked)
}
