import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing uses the client's upload key. The values come from
// android/key.properties (git-ignored, never committed) and the keystore
// lives outside the repository. There is deliberately NO fallback to the
// debug key: release builds fail via validateReleaseSigning below.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.isFile) {
        FileInputStream(keystorePropertiesFile).use { load(it) }
    }
}
val requiredSigningProperties =
    listOf("storePassword", "keyPassword", "keyAlias", "storeFile")

fun signingProperty(name: String): String? =
    keystoreProperties.getProperty(name)?.trim()?.takeIf { it.isNotEmpty() }

// Google Maps API key for the family map: MAPS_API_KEY from
// android/local.properties (git-ignored) or the MAPS_API_KEY environment
// variable (CI). Never committed. Empty when unset — the app then shows a
// "map not configured" notice rather than creating a map.
val localProperties = Properties().apply {
    val file = rootProject.file("local.properties")
    if (file.isFile) {
        FileInputStream(file).use { load(it) }
    }
}
val mapsApiKey: String =
    localProperties.getProperty("MAPS_API_KEY")?.trim()?.takeIf { it.isNotEmpty() }
        ?: System.getenv("MAPS_API_KEY")?.trim()
        ?: ""

android {
    namespace = "com.eyye24.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // Required by flutter_local_notifications.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.eyye24.app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["mapsApiKey"] = mapsApiKey
    }

    signingConfigs {
        create("release") {
            storeFile = signingProperty("storeFile")?.let { file(it) }
            storePassword = signingProperty("storePassword")
            keyAlias = signingProperty("keyAlias")
            keyPassword = signingProperty("keyPassword")
        }
    }

    buildTypes {
        release {
            // Upload key only — never the debug key (see validateReleaseSigning).
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

// Runs before every release build (assembleRelease, bundleRelease,
// `flutter build ... --release`, `flutter run --release`). Debug builds never
// run it, so they keep working without key.properties. Never prints secret
// values.
val validateReleaseSigning by tasks.registering {
    val propertiesFile = keystorePropertiesFile
    val missing = requiredSigningProperties.filter { signingProperty(it) == null }
    val storeFile = signingProperty("storeFile")?.let { file(it) }
    doLast {
        if (!propertiesFile.isFile) {
            throw GradleException(
                "Release signing: android/key.properties not found. Create it " +
                    "(it is git-ignored) with storePassword, keyPassword, " +
                    "keyAlias and storeFile. Release builds never fall back " +
                    "to the debug key."
            )
        }
        if (missing.isNotEmpty()) {
            throw GradleException(
                "Release signing: android/key.properties is missing or has " +
                    "empty values for: ${missing.joinToString()}."
            )
        }
        if (storeFile == null || !storeFile.isFile) {
            throw GradleException(
                "Release signing: the keystore named by storeFile in " +
                    "android/key.properties does not exist: $storeFile"
            )
        }
    }
}

tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    dependsOn(validateReleaseSigning)
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
