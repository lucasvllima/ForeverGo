import java.util.Properties
import java.io.FileInputStream

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.compose.compiler)
    alias(libs.plugins.dagger.hilt)
    alias(libs.plugins.jetbrains.kotlin.android)
    alias(libs.plugins.jetbrains.serialization)
    alias(libs.plugins.kotlinter)
    alias(libs.plugins.ksp)
    alias(libs.plugins.secrets.gradle)
}

val keystorePropertiesFile = rootProject.file("app/keystores/keystore.properties")
val keystoreProperties: Properties? = if (keystorePropertiesFile.exists()) {
    Properties().apply {
        load(FileInputStream(keystorePropertiesFile))
    }
} else null

/** Escapes a value for use inside a Java string literal in BuildConfig. */
fun javaString(value: String) = value.trim().replace("\\", "\\\\").replace("\"", "\\\"")

val localProperties = Properties().apply {
    rootProject.file("local.properties").takeIf { it.exists() }?.inputStream()?.use { load(it) }
}

/** An API key from `-P<name>=...` (wins, so a build can blank a key) or else local.properties. */
fun apiKey(name: String): String = providers.gradleProperty(name).orNull ?: localProperties.getProperty(name, "")

// The secrets plugin turns every local.properties entry into an unquoted BuildConfig field, which breaks
// string keys. Ours are added below as proper string fields instead.
secrets {
    ignoreList.add("CURSEFORGE_API_KEY")
    localProperties.stringPropertyNames()
        .filter { it.startsWith("CURSEFORGE_") && it != "CURSEFORGE_API_KEY" }
        .forEach { ignoreList.add(it) }
}

android {
    namespace = "app.gamenative"
    compileSdk = 36

    // https://developer.android.com/ndk/downloads
    ndkVersion = "27.3.13750724"

    signingConfigs {
        create("release") {
            if (keystoreProperties != null) {
                storeFile = file(keystoreProperties["storeFile"].toString())
                storePassword = keystoreProperties["storePassword"].toString()
                keyAlias = keystoreProperties["keyAlias"].toString()
                keyPassword = keystoreProperties["keyPassword"].toString()
            }
        }
    }

    defaultConfig {
        applicationId = "app.wowforeverytouch"

        minSdk = 26

        manifestPlaceholders["screenOrientation"] = "sensorLandscape"
        buildConfigField("boolean", "XR_BUILD", "false")
        val githubRepo = providers.gradleProperty("foreverGoRepo").orNull ?: "racha/ForeverGo"
        buildConfigField("String", "GITHUB_REPO", "\"${javaString(githubRepo)}\"")

        versionCode = 133
        versionName = "0.0.1-beta.5.5"

        // Key wins (direct), else proxy, else GitHub only.
        val curseForgeKey = apiKey("CURSEFORGE_API_KEY")
        buildConfigField("String", "CURSEFORGE_API_KEY", "\"${javaString(curseForgeKey)}\"")
        val curseForgeProxy = apiKey("CURSEFORGE_PROXY").trim().trimEnd('/')
        buildConfigField("String", "CURSEFORGE_PROXY", "\"${javaString(curseForgeProxy)}\"")
        // -Pdev: the dev build, installed next to the normal app with its own package and logcat logging.
        val dev = providers.gradleProperty("dev").isPresent
        buildConfigField("boolean", "DEV", "$dev")
        // Package of the renamed app allowed to import these settings. -Pdev installs beside it.
        val newPackage = if (dev) "app.forevergo.dev" else "app.forevergo"
        buildConfigField("String", "NEW_PACKAGE", "\"${javaString(newPackage)}\"")
        manifestPlaceholders["appLabel"] = if (dev) "ForeverGo Dev" else "@string/app_name"
        if (dev) {
            applicationIdSuffix = ".dev"
            versionCode = 230
            versionName = "0.0.1-beta.5.5"
            versionNameSuffix = "-test.1-dev"
        }
        val iconValue = if (dev) "@mipmap/ic_launcher_dev" else "@mipmap/ic_launcher"
        val iconRoundValue = if (dev) "@mipmap/ic_launcher_dev" else "@mipmap/ic_launcher_round"
        manifestPlaceholders.putAll(
            mapOf(
                "icon" to iconValue,
                "roundIcon" to iconRoundValue,
            ),
        )

        ndk {
            //abiFilters.addAll(listOf("arm64-v8a", "armeabi-v7a"))
        }

        // Localization support - specify which languages to include
        resourceConfigurations += listOf(
            "en",      // English (default)
            "es",      // Spanish
            "da",      // Danish
            "pt-rBR",  // Portuguese (Brazilian)
            "zh-rTW",  // Traditional Chinese
            "zh-rCN",  // Simplified Chinese
            "fr",      // French
            "de",      // German
            "uk",      // Ukrainian
            "it",      // Italian
            "ro",      // Română
            "pl",      // Polish
            "ru",      // Russian
            "ko",      // Korean
            "ja",      // Japanese
            // TODO: Add more languages here using the ISO 639-1 locale code with regional qualifiers (e.g., "pt-rPT" for European Portuguese)
        )

        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        vectorDrawables {
            useSupportLibrary = true
        }

        proguardFiles(
            // getDefaultProguardFile("proguard-android-optimize.txt"),
            getDefaultProguardFile("proguard-android.txt"),
            "proguard-rules.pro",
        )
    }

    flavorDimensions += "androidApi"
    productFlavors {
        create("modern") {
            dimension = "androidApi"
            minSdk = 29
            targetSdk = 36
            ndk.abiFilters += listOf("arm64-v8a")
            buildConfigField("boolean", "MODERN_ANDROID", "true")
            buildConfigField("String", "PRELOAD_BIONIC_SO", "\"libredirect-bionic-wx.so\"")
        }
    }

    buildTypes {
        debug {
            isDebuggable = true
            isMinifyEnabled = false
            isShrinkResources = false
            signingConfig = signingConfigs.getByName(if (keystoreProperties != null) "release" else "debug")
        }
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            signingConfig = signingConfigs.getByName(if (keystoreProperties != null) "release" else "debug")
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
            excludes += "/DebugProbesKt.bin"
            excludes += "/junit/runner/smalllogo.gif"
            excludes += "/junit/runner/logo.gif"
            excludes += "/META-INF/versions/9/OSGI-INF/MANIFEST.MF"
        }
        jniLibs {
            // 'extractNativeLibs' was not enough to keep the jniLibs and
            // the libs went missing after adding on-demand feature delivery
            useLegacyPackaging = true
        }
    }
    testOptions {
        unitTests {
            isIncludeAndroidResources = true
            all {
                it.maxHeapSize = "4g"
                it.testLogging { events("started", "failed") }
            }
        }
    }

    lint {
        // Locale files ship full AndroidX appcompat (abc_*) translations that aren't in the
        // default locale. These extra translations are harmless and pre-existing; without this
        // the release-only lintVital pass fails on 150+ ExtraTranslation errors.
        disable += "ExtraTranslation"
    }

    // Configure Assets to be used in different variants
    sourceSets {
        if (providers.gradleProperty("dev").isPresent) {
            getByName("main").java.srcDir("src/dev/java")
            getByName("test").java.srcDir("src/testDev/java")
            // A source set takes one manifest, so the Dev one goes to the build types, which have none of their own.
            listOf("debug", "release").forEach { getByName(it).manifest.srcFile("src/dev/AndroidManifest.xml") }
        }
        getByName("modern") {
            assets {
                srcDirs("src/modern/assets")
            }
        }
    }

    kotlinter {
        ignoreFormatFailures  = false
    }

}

dependencies {
    implementation(libs.okhttp)
    implementation(libs.androidsvg)

    // Winlator
    implementation(libs.bundles.winlator)
    implementation(libs.zstd.jni) { artifact { type = "aar" } }
    implementation(libs.xz)

    // Jetpack Compose
    implementation(platform(libs.androidx.compose.bom))
    implementation(libs.bundles.compose)
    debugImplementation(libs.androidx.ui.tooling)

    // Support
    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.lifecycle.runtime.ktx)
    implementation(libs.datastore.preferences)
    implementation(libs.jetbrains.kotlinx.json)
    implementation(libs.kotlin.coroutines)
    implementation(libs.timber)

    // Hilt
    implementation(libs.bundles.hilt)

    // KSP (Hilt)
    ksp(libs.bundles.ksp)


    // Memory Leak Detection
    // debugImplementation("com.squareup.leakcanary:leakcanary-android:3.0-alpha-8")

    // Testing
    androidTestImplementation(platform(libs.androidx.compose.bom))
    androidTestImplementation(libs.androidx.espresso.core)
    androidTestImplementation(libs.androidx.junit)
    androidTestImplementation(libs.androidx.runner)
    androidTestImplementation(libs.androidx.ui.test.junit4)
    debugImplementation(libs.androidx.ui.test.manifest)
    testImplementation(libs.junit)
    testImplementation(libs.robolectric)
    testImplementation(libs.mockito.core)
    testImplementation(libs.mockito.kotlin)
    testImplementation(libs.mockk)
    testImplementation(libs.androidx.ui.test.junit4)
    testImplementation(libs.zstd.jni)
    testImplementation(libs.orgJson)
    testImplementation(libs.mockwebserver)
}
