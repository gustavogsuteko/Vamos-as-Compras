import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing comes from android/key.properties or, when that file does not
// exist, from environment variables (used by CI). Neither is committed.
val keyProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

fun signingValue(property: String, variable: String): String? =
    (keyProperties.getProperty(property) ?: System.getenv(variable))?.takeIf { it.isNotBlank() }

val releaseSigning = mapOf(
    "storeFile" to signingValue("storeFile", "ANDROID_KEYSTORE_PATH"),
    "storePassword" to signingValue("storePassword", "ANDROID_KEYSTORE_PASSWORD"),
    "keyAlias" to signingValue("keyAlias", "ANDROID_KEY_ALIAS"),
    "keyPassword" to signingValue("keyPassword", "ANDROID_KEY_PASSWORD"),
)
val missingSigning = releaseSigning.filterValues { it == null }.keys
val hasReleaseKey = missingSigning.isEmpty()

// A half-filled configuration must not quietly fall back to the debug key: the
// phone would refuse the resulting APK as an update.
if (!hasReleaseKey && missingSigning.size < releaseSigning.size) {
    throw GradleException("Assinatura release incompleta. Falta: ${missingSigning.joinToString()}")
}
if (!hasReleaseKey) {
    logger.warn(
        "AVISO: sem key.properties nem ANDROID_KEYSTORE_*; o APK release será assinado com a chave de DEBUG.",
    )
}

android {
    namespace = "br.com.vamosascompras.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "br.com.vamosascompras.app"
        // Firebase and image_picker need 24, which is also the Flutter default.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                // Relative paths are resolved from the android/ folder.
                storeFile = rootProject.file(releaseSigning.getValue("storeFile")!!)
                storePassword = releaseSigning.getValue("storePassword")
                keyAlias = releaseSigning.getValue("keyAlias")
                keyPassword = releaseSigning.getValue("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (hasReleaseKey) "release" else "debug")
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
