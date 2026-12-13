plugins {
    id("com.android.application")
    id("kotlin-android")
    id("org.jetbrains.kotlin.plugin.serialization")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.aicompanion.app.ai_companion"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    val diagnosticNoListener =
        project.findProperty("diagnosticNoListener")?.toString()?.toBoolean() == true

    buildFeatures {
        buildConfig = true
    }

    if (diagnosticNoListener) {
        sourceSets.getByName("main").manifest.srcFile("src/diagnostic/AndroidManifest.xml")
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.aicompanion.app.ai_companion"
        // Minimum Android SDK configured for modern on-device AI and companion robot hardware support
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        buildConfigField(
            "boolean",
            "SYSTEM_MEDIA_SYNC_ENABLED",
            (!diagnosticNoListener).toString()
        )
        externalNativeBuild {
            cmake {
                cppFlags += "-std=c++17"
            }
        }
    }

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
            version = "3.22.1"
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("debug")
        }
    }

    packaging {
        jniLibs {
            pickFirsts += "lib/*/libonnxruntime.so"
        }
    }

    sourceSets {
        getByName("main") {
            jniLibs.srcDir(layout.buildDirectory.dir("generated/ortJniLibs"))
        }
    }
}

val ortAarConfig by configurations.creating

val extractOrtNativeLibs by tasks.registering(Copy::class) {
    val ortAar = ortAarConfig.resolve().firstOrNull {
        it.name.startsWith("onnxruntime-android-") && it.name.endsWith(".aar")
    }
    if (ortAar != null) {
        from(zipTree(ortAar)) {
            include("jni/**/libonnxruntime.so")
            eachFile {
                path = path.removePrefix("jni/")
            }
            includeEmptyDirs = false
        }
    }
    into(layout.buildDirectory.dir("generated/ortJniLibs"))
}

tasks.matching {
    it.name.startsWith("merge") &&
        (it.name.endsWith("NativeLibs") || it.name.endsWith("JniLibFolders"))
}.configureEach {
    dependsOn(extractOrtNativeLibs)
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
        freeCompilerArgs.add("-Xskip-metadata-version-check")
    }
}

configurations.all {
    resolutionStrategy {
        force(
            "androidx.test:runner:1.6.2",
            "androidx.test:rules:1.6.1",
            "androidx.test.espresso:espresso-core:3.6.1"
        )
    }
}

dependencies {
    implementation("androidx.core:core-ktx:1.13.1")
    implementation("com.google.ai.edge.litertlm:litertlm-android:0.19.0")
    implementation("com.microsoft.onnxruntime:onnxruntime-android:1.20.0")
    ortAarConfig("com.microsoft.onnxruntime:onnxruntime-android:1.20.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1")
    // Development-only embedded SearchMob engine dependencies (AGPL-3.0 isolated from release)
    debugImplementation("com.squareup.okhttp3:okhttp:4.12.1")
    debugImplementation("org.jsoup:jsoup:1.23.2")
    debugImplementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.8.0")
    debugImplementation("commons-codec:commons-codec:1.23.0")
    testImplementation("junit:junit:4.13.2")
    androidTestImplementation("androidx.test.ext:junit:1.2.1")
    androidTestImplementation("androidx.test:runner:1.6.2")
}

flutter {
    source = "../.."
}
