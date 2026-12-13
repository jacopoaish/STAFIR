plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.android)
    alias(libs.plugins.kotlin.compose)
}

val buildNumber = (System.getenv("GITHUB_RUN_NUMBER") ?: "1").toInt()

android {
    namespace = "com.stafir.app"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.stafir.app"
        minSdk = 30
        targetSdk = 35
        versionCode = buildNumber
        versionName = "0.2.$buildNumber (Fase 2)"
    }

    // Un APK per architettura: arm64 per il telefono, x86_64 solo per il test sull'emulatore in CI.
    splits {
        abi {
            isEnable = true
            reset()
            include("arm64-v8a", "x86_64")
            isUniversalApk = false
        }
    }

    signingConfigs {
        create("stafir") {
            // Chiave di firma di sviluppo (fissa, così ogni nuovo APK si installa sopra il precedente).
            storeFile = rootProject.file("keystore/stafir-release.jks")
            storePassword = "stafir-dev-2026"
            keyAlias = "stafir"
            keyPassword = "stafir-dev-2026"
        }
    }

    buildTypes {
        release {
            // R8: APK più piccolo e avvio più veloce.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            signingConfig = signingConfigs.getByName("stafir")
        }
        debug {
            signingConfig = signingConfigs.getByName("stafir")
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    buildFeatures { compose = true }
    packaging {
        resources.excludes += "/META-INF/{AL2.0,LGPL2.1}"
    }
}

dependencies {
    implementation(project(":domain"))
    implementation(project(":core"))
    implementation(project(":ai"))

    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.lifecycle.runtime)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(libs.androidx.lifecycle.viewmodel.compose)
    implementation(libs.androidx.navigation.compose)

    implementation(platform(libs.compose.bom))
    implementation(libs.compose.ui)
    implementation(libs.compose.foundation)
    implementation(libs.compose.material3)
    implementation(libs.compose.material.icons)
    implementation(libs.compose.ui.tooling.preview)

    implementation(libs.paging.compose)
    implementation(libs.work.runtime)
    implementation(libs.coil.compose)
    implementation(libs.coil.video)
    implementation(libs.media3.exoplayer)
    implementation(libs.media3.ui)
    implementation(libs.media3.transformer)
    implementation(libs.media3.effect)
    implementation(libs.coroutines.android)
    implementation(libs.exifinterface)

    testImplementation(libs.junit)
}
