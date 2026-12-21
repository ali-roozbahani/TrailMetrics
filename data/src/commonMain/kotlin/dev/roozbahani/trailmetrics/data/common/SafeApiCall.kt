package dev.roozbahani.trailmetrics.data.common

import kotlinx.coroutines.CancellationException

/** The status of a Google API response that carries its result. */
const val GOOGLE_API_STATUS_OK = "OK"

/** The status of a Google API response that found nothing for the request: an answer, with an empty result. */
const val GOOGLE_API_STATUS_ZERO_RESULTS = "ZERO_RESULTS"

// Rethrows CancellationException and wraps any other Exception in Result.failure, so callers get a
// Result instead of a thrown exception. A status outside [acceptedStatuses] is a failure that names it; a caller
// that tells an empty answer apart from an error accepts that answer's status too.
@Suppress("TooGenericExceptionCaught")
suspend inline fun <R : GoogleApiResponse> safeApiCall(
    acceptedStatuses: Set<String> = setOf(GOOGLE_API_STATUS_OK),
    crossinline apiCall: suspend () -> R
): Result<R> =
    try {
        val response = apiCall()
        if (response.status !in acceptedStatuses) {
            Result.failure(IllegalArgumentException("API returned status: ${response.status}"))
        } else {
            Result.success(response)
        }
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        Result.failure(e)
    }

interface GoogleApiResponse {
    val status: String
}
