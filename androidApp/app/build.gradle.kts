import com.android.build.api.variant.HostTestBuilder
import com.google.firebase.crashlytics.buildtools.gradle.CrashlyticsExtension
import com.google.gms.googleservices.GoogleServicesPlugin.MissingGoogleServicesStrategy
import java.util.Properties

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlinx.serialization)
    alias(libs.plugins.kover)
    alias(libs.plugins.google.services)
    alias(libs.plugins.firebase.crashlytics)
}

// Crash reporting (Firebase Crashlytics) is on only when the owner's google-services.json is in this module's
// directory (git-ignored). Without it the build warns instead of failing, no Firebase app is initialised and
// nothing is reported: the gate and CI build without it.
// With the file, only the release build reports: the debug and benchmark builds switch Crashlytics' and Firebase
// Sessions' collection off in their manifest (`crashReportingEnabled` below), so a developer's own crashes never reach the
// Firebase project. The owner's manual checks switch it on in a debug build with the Gradle property
// `trailmetrics.crashReportingInDebug=true`, given on the command line (-P...) or in the user's own
// ~/.gradle/gradle.properties, never in a file of the repository.
val crashReportingInDebug = providers.gradleProperty("trailmetrics.crashReportingInDebug").orNull == "true"

// The Crashlytics plugin uploads the release build's R8 mapping file to the Firebase project, which needs the owner's
// google-services.json: without it (CI, the gate, an agent) the upload task has no app id and fails the build.
val hasGoogleServices = file("google-services.json").exists()

googleServices {
    missingGoogleServicesStrategy = MissingGoogleServicesStrategy.WARN
}

val localProperties = Properties().apply {
    val localPropertiesFile = rootProject.file("local.properties")
    if (localPropertiesFile.exists()) {
        load(localPropertiesFile.inputStream())
    }
}

android {
    namespace = "dev.roozbahani.trailmetrics"
    compileSdk {
        version = release(37) {
            minorApiLevel = 1
        }
    }

    defaultConfig {
        applicationId = "dev.roozbahani.trailmetrics"
        minSdk = 26
        targetSdk = 37
        // A plain integer, raised by 1 for each release uploaded to Play (Play refuses a versionCode it has seen).
        versionCode = 1
        // "1.0" until the owner changes it.
        versionName = "1.0"

        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"

        manifestPlaceholders["MAPS_API_KEY"] = localProperties.getProperty("MAPS_API_KEY", "")
    }

    // The SHA-1 of the certificate that signs each build type, which the directions request sends as X-Android-Cert
    // (data's AndroidSigningCertSha1, bound in appModule): a key with an Android-apps restriction refuses any other.
    // The values come from local.properties only, never from the repository.
    val debugCertSha1 = localProperties.getProperty("ANDROID_CERT_SHA1", "")
    val releaseCertSha1 = localProperties.getProperty("ANDROID_CERT_SHA1_RELEASE", "")

    buildTypes {
        debug {
            manifestPlaceholders["crashReportingEnabled"] = crashReportingInDebug.toString()
            buildConfigField("String", "ANDROID_CERT_SHA1", "\"$debugCertSha1\"")
        }
        release {
            manifestPlaceholders["crashReportingEnabled"] = "true"
            // Play App Signing re-signs the bundle, so this is the app signing key's SHA-1 (Play Console, App signing).
            buildConfigField("String", "ANDROID_CERT_SHA1", "\"$releaseCertSha1\"")
            // R8 (shrinking, optimization, obfuscation) and resource shrinking. AGP 9.2's `optimization { enable }`
            // needs the experimental `android.r8.gradual.support` flag, so this uses the stable minify DSL.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "src/main/keepRules/rules.keep")
            configure<CrashlyticsExtension> { mappingFileUploadEnabled = hasGoogleServices }
        }
        // Only for androidApp/benchmark: the Macrobenchmark (docs/performance/android-cold-start.md) and
        // MinifiedAppSmokeTest. The release build type as it is (R8 on, the same keep rules), signed with the debug
        // key so that it installs, and profileable so that the benchmark can trace it. Never shipped.
        create("benchmark") {
            initWith(getByName("release"))
            signingConfig = signingConfigs.getByName("debug")
            // Signed with the debug key, so it sends the debug SHA-1, not the release one it would inherit.
            buildConfigField("String", "ANDROID_CERT_SHA1", "\"$debugCertSha1\"")
            matchingFallbacks += listOf("release")
            isProfileable = true
            // A benchmark run on a developer's device never reports to the Firebase project.
            manifestPlaceholders["crashReportingEnabled"] = "false"
            configure<CrashlyticsExtension> { mappingFileUploadEnabled = false }
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }
    buildFeatures {
        compose = true
        buildConfig = true
    }

    // The unit tests run on the JVM under Robolectric and read this module's manifest and resources.
    testOptions {
        unitTests {
            isIncludeAndroidResources = true
        }
    }
}

// The benchmark build type is for the Macrobenchmark only: its host tests would run the same Robolectric
// suite a third time.
androidComponents {
    beforeVariants(selector().withBuildType("benchmark")) { variant ->
        variant.hostTests[HostTestBuilder.UNIT_TEST_TYPE]?.enable = false
    }
}

dependencies {
    implementation(project(":core"))
    implementation(project(":domain"))
    implementation(project(":data"))
    implementation(project(":shared"))
    implementation(project(":androidApp:core-ui"))
    implementation(project(":androidApp:feature-route"))
    implementation(project(":androidApp:feature-tracking"))
    implementation(project(":androidApp:feature-history"))

    implementation(platform(libs.androidx.compose.bom))
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.compose.material3)
    implementation(libs.androidx.compose.ui)
    implementation(libs.androidx.compose.ui.graphics)
    implementation(libs.androidx.compose.ui.tooling.preview)
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.lifecycle.runtime.ktx)

    // Koin
    implementation(platform(libs.koin.bom))
    implementation(libs.koin.android)
    implementation(libs.koin.androidx.compose)

    // Crash, ANR and non-fatal reports (Firebase Crashlytics, no Analytics)
    implementation(platform(libs.firebase.bom))
    implementation(libs.firebase.crashlytics)

    // Navigation
    implementation(libs.androidx.navigation.compose)
    implementation(libs.kotlinx.serialization.json)

    // Icons
    implementation(libs.androidx.compose.material.icons.extended)

    testImplementation(project(":androidApp:core-testing"))
    testImplementation(libs.junit)
    testImplementation(libs.kotlin.test)
    testImplementation(libs.kotlinx.coroutines.test)
    testImplementation(libs.robolectric)
    testImplementation(platform(libs.androidx.compose.bom))
    testImplementation(libs.androidx.compose.ui.test.junit4)
    testImplementation(libs.androidx.compose.ui.test.manifest)
    androidTestImplementation(platform(libs.androidx.compose.bom))
    androidTestImplementation(libs.androidx.compose.ui.test.junit4)
    androidTestImplementation(libs.androidx.espresso.core)
    androidTestImplementation(libs.androidx.junit)
    androidTestImplementation(libs.androidx.test.uiautomator)
    androidTestImplementation(libs.kotlin.test)
    // The UI-test seam (FakeEdgesRule) closes the stopped Koin graph's Room database; data keeps Room as an
    // implementation dependency, so this test source set names it (owner decision of 2026-12-09).
    androidTestImplementation(libs.androidx.room.runtime)

    debugImplementation(libs.androidx.compose.ui.test.manifest)
    debugImplementation(libs.androidx.compose.ui.tooling)
}

// Coverage regression gate (`koverVerify`, run by scripts/pre-push-check.sh and CI): a floor a
// little below this module's measured line coverage from its own tests. This module is
// the app shell (Application, Koin start, `MainActivity` with the nav host, bottom bar and nav types).
// The number is this module's entry in config/kover-floors.properties (key: the directory name),
// which scripts/check-kover-floors.sh lets only go up; no file, no entry or no integer fails the build.
val koverFloorsFile = layout.settingsDirectory.file("config/kover-floors.properties")
val koverFloor: Int = run {
    val text = providers.fileContents(koverFloorsFile).asText.orNull
        ?: throw GradleException("${koverFloorsFile.asFile} is missing: it holds the Kover floor of $path")
    val value = text.lines().filter { it.substringBefore('=').trim() == projectDir.name && !it.startsWith("#") }
        .singleOrNull()?.substringAfter('=', "")
        ?: throw GradleException("${koverFloorsFile.asFile} needs one entry '${projectDir.name}' (Kover floor of $path)")
    value.trim().toIntOrNull()?.takeIf { it in 0..100 }
        ?: throw GradleException("${koverFloorsFile.asFile}: '${projectDir.name}=$value' is not an integer from 0 to 100")
}
kover {
    reports {
        verify {
            rule {
                minBound(koverFloor)
            }
        }
    }
}
