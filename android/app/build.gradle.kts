import java.util.Properties

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Reuse the existing release key. Never fall back to a debug or unsigned APK.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}

val validateReleaseSigning = tasks.register("validateReleaseSigning") {
    group = "verification"
    description = "Require the existing release keystore and signing credentials."
    doLast {
        check(keystorePropertiesFile.isFile) {
            "Release signing requires android/key.properties and the original release keystore. " +
                "Restore them securely; do not generate a replacement key."
        }
        val missing = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
            .filter { keystoreProperties.getProperty(it).isNullOrBlank() }
        check(missing.isEmpty()) {
            "Release signing properties missing: ${missing.joinToString()}."
        }
        check(file(keystoreProperties.getProperty("storeFile")).isFile) {
            "The configured original release keystore is missing. Restore it before building."
        }
    }
}

tasks.configureEach {
    if (name == "preReleaseBuild" || name == "validateSigningRelease") {
        dependsOn(validateReleaseSigning)
    }
}

android {
    namespace = "com.roomiehisab_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        applicationId = "com.roomiehisab_app"
        // Keep the installed Flutter SDK's supported minimum.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = keystoreProperties.getProperty("storeFile")
                    ?.takeIf { it.isNotBlank() }?.let { file(it) }
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

// Keep directly installed release APKs small. App bundles are left alone: the
// store already sends each phone only the libraries it needs.
val buildsBundle = gradle.startParameter.taskNames.any { it.contains("bundle", ignoreCase = true) }
if (!buildsBundle) {
    androidComponents {
        onVariants(selector().withBuildType("release")) { variant ->
            // Compress native libraries inside the APK.
            variant.packaging.jniLibs.useLegacyPackaging.set(true)
            // Phones are ARM; x86_64 is for emulators. Per-ABI builds keep it,
            // because there it has an APK of its own.
            if (!project.hasProperty("split-per-abi")) {
                variant.packaging.jniLibs.excludes.add("lib/x86_64/**")
            }
        }
    }
}

flutter {
    source = "../.."
}
