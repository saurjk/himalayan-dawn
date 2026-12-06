import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

// Your own release key, if you've made one (see README, "Building"). Never commit the signing folder.
val signingProps = Properties().apply {
    val f = rootProject.file("signing/keystore.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}

val nasProps = Properties().apply {
    val f = rootProject.file("nas.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}

fun configString(key: String, default: String = "") =
    nasProps.getProperty(key, default).replace("\\", "\\\\").replace("\"", "\\\"")

android {
    namespace = "com.rajkarnikar.tv"
    compileSdk = 34

    signingConfigs {
        create("release") {
            if (signingProps.isNotEmpty()) {
                storeFile = rootProject.file("signing/" + signingProps.getProperty("storeFile"))
                storePassword = signingProps.getProperty("storePassword")
                keyAlias = signingProps.getProperty("keyAlias")
                keyPassword = signingProps.getProperty("keyPassword")
            }
        }
    }

    buildFeatures {
        buildConfig = true
    }

    defaultConfig {
        applicationId = "com.rajkarnikar.tv"
        minSdk = 28
        targetSdk = 34
        versionCode = 1
        versionName = "1.0"

        buildConfigField("boolean", "NAS_ENABLED", nasProps.getProperty("nas.enabled", "false"))
        buildConfigField("String", "NAS_HOST", "\"${configString("nas.host", "192.168.10.111")}\"")
        buildConfigField("String", "NAS_SHARE", "\"${configString("nas.share")}\"")
        buildConfigField("String", "NAS_PATH", "\"${configString("nas.path")}\"")
        buildConfigField("String", "NAS_USERNAME", "\"${configString("nas.username")}\"")
        buildConfigField("String", "NAS_PASSWORD", "\"${configString("nas.password")}\"")
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
            // Without a keystore, fall back to the debug key so a local build still installs.
            signingConfig = signingConfigs.getByName(if (signingProps.isNotEmpty()) "release" else "debug")
        }
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions {
        jvmTarget = "17"
    }
    androidResources {
        noCompress += "jpg"
    }
}

dependencies {
    implementation("com.hierynomus:smbj:0.14.0")
    testImplementation("junit:junit:4.13.2")
}
