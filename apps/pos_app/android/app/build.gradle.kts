plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The release key (apps/pos_app/README.md, "The release key"): the keystore's file, its password and the
// key's name, each from a Gradle property (-Ppos.android.keystore=..., or ~/.gradle/gradle.properties) or,
// where there is none, from the environment (CI takes them from the repository's secrets). The key's own
// password is the keystore's unless said.
// With none of them given, the release is signed with the debug key, as it always was: a build without the
// key still builds, and CI goes on working until the secrets are there. With only some of them given the
// build stops: an APK quietly signed with the wrong key installs over nothing.
fun releaseKey(property: String, env: String): String? =
    (providers.gradleProperty(property).orNull ?: providers.environmentVariable(env).orNull)?.takeIf { it.isNotBlank() }

val keystorePath = releaseKey("pos.android.keystore", "POS_ANDROID_KEYSTORE")
val keystorePassword = releaseKey("pos.android.keystorePassword", "POS_ANDROID_KEYSTORE_PASSWORD")
val keyName = releaseKey("pos.android.keyAlias", "POS_ANDROID_KEY_ALIAS")
val keyOwnPassword = releaseKey("pos.android.keyPassword", "POS_ANDROID_KEY_PASSWORD")
val hasReleaseKey = keystorePath != null && keystorePassword != null && keyName != null
if (!hasReleaseKey && listOf(keystorePath, keystorePassword, keyName, keyOwnPassword).any { it != null }) {
    throw GradleException(
        "The release key is given in part. It takes all three: POS_ANDROID_KEYSTORE (the keystore's file), " +
            "POS_ANDROID_KEYSTORE_PASSWORD and POS_ANDROID_KEY_ALIAS, or none of them for the debug key.",
    )
}
// A keystore that is named and is not there stops the build that would sign with it: a release. Before, it
// stopped every build, as soon as Gradle read this file: with the key's place in ~/.gradle/gradle.properties
// and the keystore on a drive that is not plugged in, a debug build (flutter run), a clean and the IDE's own
// reading of the project stopped here too.
if (hasReleaseKey && !file(keystorePath!!).isFile) {
    val ofThisApp = "${project.path}:"
    gradle.taskGraph.whenReady {
        if (allTasks.any { it.path.startsWith(ofThisApp) && it.name.contains("Release") }) {
            throw GradleException("The release key's keystore is not there: ${file(keystorePath)}")
        }
    }
}

android {
    namespace = "org.chinasky.pos_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "org.chinasky.pos_app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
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
                storeFile = file(keystorePath!!)
                storePassword = keystorePassword
                keyAlias = keyName
                keyPassword = keyOwnPassword ?: keystorePassword
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (hasReleaseKey) "release" else "debug")
            // R8 (code and resources) is turned on for this build type by Flutter's Gradle plugin, which also
            // takes proguard-rules.pro beside this file. Nothing to switch on here.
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
