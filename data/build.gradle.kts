import com.codingfeline.buildkonfig.compiler.FieldSpec.Type.STRING
import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import java.util.Properties

plugins {
    alias(libs.plugins.jetbrains.kotlin.multiplatform)
    alias(libs.plugins.android.kotlin.multiplatform.library)
    alias(libs.plugins.ksp)
    alias(libs.plugins.kotlinx.serialization)
    alias(libs.plugins.room)
    alias(libs.plugins.buildkonfig)
    alias(libs.plugins.kover)
}

val localProperties = Properties().apply {
    val localPropertiesFile = rootProject.file("local.properties")
    if (localPropertiesFile.exists()) {
        load(localPropertiesFile.inputStream())
    }
}

room3 {
    schemaDirectory("$projectDir/schemas")
}

kotlin {
    android {
        namespace = "dev.roozbahani.trailmetrics.data"
        compileSdk = 37
        minSdk = 26
        compilerOptions {
            jvmTarget.set(JvmTarget.JVM_11)
        }
        androidResources {
            enable = true
        }
        // The host tests read the module's string resources (the restart notices).
        withHostTestBuilder {}.configure { isIncludeAndroidResources = true }
    }

    iosArm64()
    iosSimulatorArm64()

    targets.all {
        compilations.all {
            compileTaskProvider.configure {
                compilerOptions {
                    freeCompilerArgs.add("-Xexpect-actual-classes")
                }
            }
        }
    }

    sourceSets {
        commonMain.dependencies {
            implementation(project(":domain"))
            implementation(libs.kotlinx.coroutines.core)
            implementation(libs.kotlinx.serialization.json)
            implementation(libs.androidx.room.runtime)
            implementation(libs.ktor.client.core)
            implementation(libs.ktor.client.content.negotiation)
            implementation(libs.ktor.serialization.kotlinx.json)
            implementation(project.dependencies.platform(libs.koin.bom))
            implementation(libs.koin.core)
            implementation(libs.androidx.sqlite.bundled)
        }
        commonTest.dependencies {
            implementation(libs.kotlin.test)
            implementation(libs.kotlinx.coroutines.test)
            implementation(libs.ktor.client.mock)
        }
        androidMain.dependencies {
            implementation(libs.androidx.core.ktx)
            api(libs.androidx.lifecycle.service) // TrackingService extends LifecycleService: its supertype is part of the public API
            implementation(libs.kotlinx.coroutines.android)
            implementation(libs.play.services.location)
            implementation(libs.ktor.client.okhttp)
            implementation(libs.koin.android)
        }
        iosMain.dependencies {
            implementation(libs.ktor.client.darwin)
        }
        getByName("androidHostTest") {
            dependencies {
                implementation(libs.junit)
                implementation(libs.kotlinx.coroutines.test)
                implementation(libs.robolectric)
                implementation(libs.androidx.test.core)
            }
        }
    }
}

dependencies {
    add("kspAndroid", libs.androidx.room.compiler)
    add("kspIosArm64", libs.androidx.room.compiler)
    add("kspIosSimulatorArm64", libs.androidx.room.compiler)
}

buildkonfig {
    packageName = "dev.roozbahani.trailmetrics.data"

    // Each platform calls the directions service with its own key (owner decision of 2026-12-08), so each key can carry
    // its own restrictions and quota: DIRECTIONS_API_KEY_ANDROID and DIRECTIONS_API_KEY_IOS in local.properties. A
    // platform whose key is not set falls back to the shared DIRECTIONS_API_KEY, the setup of a debug build.
    val sharedDirectionsKey = localProperties.getProperty("DIRECTIONS_API_KEY", "")
    fun directionsKey(platformProperty: String): String = localProperties.getProperty(platformProperty, sharedDirectionsKey)

    defaultConfigs {
        buildConfigField(STRING, "DIRECTIONS_API_KEY", sharedDirectionsKey)
        buildConfigField(STRING, "ANDROID_CERT_SHA1", "")
    }

    targetConfigs {
        create("android") {
            buildConfigField(STRING, "DIRECTIONS_API_KEY", directionsKey("DIRECTIONS_API_KEY_ANDROID"))
            buildConfigField(
                STRING,
                "ANDROID_CERT_SHA1",
                localProperties.getProperty("ANDROID_CERT_SHA1", "")
            )
        }
        listOf("iosArm64", "iosSimulatorArm64").forEach { iosTarget ->
            create(iosTarget) {
                buildConfigField(STRING, "DIRECTIONS_API_KEY", directionsKey("DIRECTIONS_API_KEY_IOS"))
            }
        }
    }
}

// Coverage regression gate (`koverVerify`, run by scripts/pre-push-check.sh and CI): a floor a
// little below this module's measured line coverage from its own host tests (generated code excluded). Room's
// KSP output and BuildKonfig are excluded here only, so the root merged report still shows raw
// numbers. Kover can't measure the iOS test run.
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
        filters {
            excludes {
                classes(
                    "dev.roozbahani.trailmetrics.data.BuildKonfig",
                    "dev.roozbahani.trailmetrics.data.local.dao.ActivityDao_Impl",
                    "dev.roozbahani.trailmetrics.data.local.dao.ActivityDao_Impl$*",
                    "dev.roozbahani.trailmetrics.data.local.database.TrailMetricsDatabase_Impl",
                    "dev.roozbahani.trailmetrics.data.local.database.TrailMetricsDatabase_Impl$*",
                    "dev.roozbahani.trailmetrics.data.local.database.TrailMetricsDatabaseConstructor",
                )
            }
        }
        verify {
            rule {
                minBound(koverFloor)
            }
        }
    }
}

afterEvaluate {
    tasks.matching {
        it.name.startsWith("lint") || it.name.startsWith("generate") && it.name.contains(
            "LintModel"
        )
    }.configureEach {
        tasks.findByName("kspAndroidHostTest")?.let { kspTask ->
            mustRunAfter(kspTask)
        }
    }
}
