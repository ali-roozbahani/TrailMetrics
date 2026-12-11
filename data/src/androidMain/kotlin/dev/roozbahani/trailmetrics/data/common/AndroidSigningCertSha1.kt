package dev.roozbahani.trailmetrics.data.common

/**
 * The SHA-1 fingerprint of the certificate that signs the running build, sent as `X-Android-Cert` so that a key with an
 * Android-apps restriction accepts the request. The app binds it from its build type (`androidApp/app`): `data` has no
 * build types, and the debug and release builds are signed by different certificates.
 */
data class AndroidSigningCertSha1(val value: String)
