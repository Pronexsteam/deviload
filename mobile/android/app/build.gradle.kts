import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

/** Everything a release needs to be signed comes from the environment; nothing about the key is in the repository. */
val storePath: String? = providers.environmentVariable("ANDROID_KEYSTORE_FILE").orNull

android {
    namespace = "com.pronexsteam.devilmusic"
    compileSdk = 36
    buildToolsVersion = "36.0.0"

    defaultConfig {
        // The id of the first Android app: a release signed with the same key updates it in place and keeps its data.
        applicationId = "dev.devilmusic.androidproof"
        minSdk = 26
        targetSdk = 36
        versionCode = 110
        versionName = "1.1.0"
        ndk { abiFilters += "arm64-v8a" }
    }
    signingConfigs {
        if (storePath != null) create("release") {
            storeFile = file(storePath)
            storePassword = providers.environmentVariable("ANDROID_KEYSTORE_PASSWORD").get()
            keyAlias = providers.environmentVariable("ANDROID_KEY_ALIAS").get()
            keyPassword = providers.environmentVariable("ANDROID_KEY_PASSWORD").get()
        }
    }
    buildTypes {
        debug {
            // Installs beside the released app instead of replacing it.
            applicationIdSuffix = ".next"
            versionNameSuffix = "-trial"
        }
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            signingConfig = signingConfigs.findByName("release")
        }
        // The release's code (shrunk, not debuggable) signed for a trial: what is given out to be tried.
        create("trial") {
            initWith(getByName("release"))
            applicationIdSuffix = ".next"
            versionNameSuffix = "-trial"
            signingConfig = signingConfigs.getByName("debug")
            matchingFallbacks += "release"
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    buildFeatures { compose = true; buildConfig = true }
    // The libraries lie packed in the APK: with Python they would make its download half as big again.
    packaging { jniLibs.useLegacyPackaging = true }
    packaging { resources.excludes += setOf("META-INF/{AL2.0,LGPL2.1}", "META-INF/*.version", "kotlin/**", "DebugProbesKt.bin") }
    testOptions {
        unitTests {
            isReturnDefaultValues = true
            isIncludeAndroidResources = true
            all {
                // Pictures of the real screens (ScreensTest) need the core built for this computer: CORE_FOLDER names it.
                val core = providers.environmentVariable("CORE_FOLDER").orNull
                if (core != null) { it.systemProperty("jna.library.path", core); it.systemProperty("core", core) } else it.exclude("**/ScreensTest*")
                providers.environmentVariable("SHOTS").orNull?.let { folder -> it.systemProperty("shots", folder) }
                it.systemProperty("robolectric.graphicsMode", "NATIVE")
                providers.environmentVariable("M2").orNull?.let { folder -> it.systemProperty("maven.repo.local", folder) }
                it.maxHeapSize = "3g"
                it.setForkEvery(1)      // the core starts once in a process and keeps its first folder
                it.jvmArgs("--add-exports=java.base/jdk.internal.ref=ALL-UNNAMED")      // the cleaner of Android 13 on a computer
                it.testLogging { exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL; events("failed", "standardOut") }
            }
        }
    }
    lint { disable += "MissingTranslation"; abortOnError = true; checkReleaseBuilds = false }
}

kotlin { compilerOptions { jvmTarget.set(JvmTarget.JVM_17) } }

dependencies {
    val compose = "1.9.4"
    val media3 = "1.9.4"
    val camera = "1.6.2"
    implementation("androidx.compose.ui:ui:$compose")
    implementation("androidx.compose.foundation:foundation:$compose")
    implementation("androidx.compose.animation:animation:$compose")
    implementation("androidx.compose.material3:material3:1.4.0")
    implementation("androidx.activity:activity-compose:1.11.0")
    implementation("androidx.core:core-ktx:1.17.0")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.9.4")
    implementation("androidx.media3:media3-exoplayer:$media3")
    implementation("androidx.media3:media3-exoplayer-hls:$media3")
    implementation("androidx.media3:media3-session:$media3")
    implementation("androidx.media3:media3-muxer:$media3")
    // The camera and the reader of the computer's code.
    implementation("androidx.camera:camera-camera2:$camera")
    implementation("androidx.camera:camera-lifecycle:$camera")
    implementation("androidx.camera:camera-view:$camera")
    implementation("com.google.zxing:core:3.6.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
    implementation("net.java.dev.jna:jna:5.18.1@aar")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.robolectric:robolectric:4.18.1")
    testImplementation("androidx.compose.ui:ui-test-junit4:$compose")
    testImplementation("net.java.dev.jna:jna:5.18.1")
    debugImplementation("androidx.compose.ui:ui-test-manifest:$compose")
}
