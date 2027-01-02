plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
}

group = "com.nayeemdev.sms_inbox"
version = "1.0"

android {
    namespace = "com.nayeemdev.sms_inbox"
    compileSdk = 36

    defaultConfig {
        minSdk = 24
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}
