import java.io.File

plugins {
  id("com.android.application")
  id("org.jetbrains.kotlin.android")
  id("org.jetbrains.kotlin.plugin.compose")
  id("org.jetbrains.kotlin.plugin.serialization")
}

// Single version source of truth shared with macOS, Linux, server, and iOS.
fun readWorkspaceVersion(): String {
  val cargo = rootProject.file("../Cargo.toml")
  val match = Regex("""(?m)^version\s*=\s*"(\d+\.\d+\.\d+)"""").find(cargo.readText())
    ?: error("Could not read [workspace.package].version from ../Cargo.toml")
  return match.groupValues[1]
}

fun computeVersionCode(version: String): Int {
  val override = project.findProperty("versionCode")?.toString()?.toIntOrNull()
  if (override != null) return override
  val parts = version.split(".").map { it.toInt() }
  return parts[0] * 10000 + parts[1] * 100 + parts[2]
}

val cheersVersion = readWorkspaceVersion()

android {
  namespace = "com.xorvo.cheers"
  compileSdk = 35

  defaultConfig {
    applicationId = "com.xorvo.cheers"
    minSdk = 26
    targetSdk = 35
    versionCode = computeVersionCode(cheersVersion)
    versionName = cheersVersion

    testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    vectorDrawables {
      useSupportLibrary = true
    }
  }

  signingConfigs {
    val storePath = System.getenv("ANDROID_KEYSTORE_PATH")
    if (!storePath.isNullOrBlank() && File(storePath).exists()) {
      create("release") {
        storeFile = File(storePath)
        storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
        keyAlias = System.getenv("ANDROID_KEY_ALIAS")
        keyPassword = System.getenv("ANDROID_KEY_PASSWORD")
      }
    }
  }

  buildTypes {
    release {
      isMinifyEnabled = false
      proguardFiles(
        getDefaultProguardFile("proguard-android-optimize.txt"),
        "proguard-rules.pro",
      )
      signingConfigs.findByName("release")?.let { signingConfig = it }
    }
  }

  compileOptions {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
  }

  kotlinOptions {
    jvmTarget = "17"
  }

  buildFeatures {
    compose = true
    buildConfig = true
  }

  packaging {
    resources {
      excludes += "/META-INF/{AL2.0,LGPL2.1}"
    }
  }

  testOptions {
    unitTests.isReturnDefaultValues = true
  }
}

dependencies {
  val composeBom = platform("androidx.compose:compose-bom:2024.12.01")
  implementation(composeBom)
  implementation("androidx.compose.ui:ui")
  implementation("androidx.compose.ui:ui-graphics")
  implementation("androidx.compose.ui:ui-tooling-preview")
  implementation("androidx.compose.material3:material3")
  implementation("androidx.compose.material:material-icons-extended")
  implementation("androidx.activity:activity-compose:1.9.3")
  implementation("androidx.core:core-ktx:1.15.0")
  implementation("androidx.lifecycle:lifecycle-runtime-ktx:2.8.7")
  implementation("androidx.lifecycle:lifecycle-runtime-compose:2.8.7")
  implementation("androidx.lifecycle:lifecycle-process:2.8.7")
  implementation("androidx.work:work-runtime-ktx:2.10.0")

  // Network & JSON
  implementation("com.squareup.okhttp3:okhttp:4.12.0")
  implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.7.3")
  implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")

  // Offline QR scanner (zero Play Services dependency)
  val cameraVersion = "1.4.1"
  implementation("androidx.camera:camera-core:$cameraVersion")
  implementation("androidx.camera:camera-camera2:$cameraVersion")
  implementation("androidx.camera:camera-lifecycle:$cameraVersion")
  implementation("androidx.camera:camera-view:$cameraVersion")
  implementation("com.google.zxing:core:3.5.3")

  testImplementation("junit:junit:4.13.2")
  testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.9.0")
  testImplementation("com.squareup.okhttp3:mockwebserver:4.12.0")

  debugImplementation("androidx.compose.ui:ui-tooling")
}
