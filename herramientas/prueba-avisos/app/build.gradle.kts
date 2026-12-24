plugins {
    id("com.android.application")
}

android {
    namespace = "com.josuexpositoacosta.pruebaavisos"
    compileSdk = 36
    defaultConfig {
        applicationId = "com.josuexpositoacosta.pruebaavisos"
        minSdk = 24
        targetSdk = 36
        versionCode = 1
        versionName = "1.0"
    }
}

dependencies {
    implementation("com.google.firebase:firebase-messaging:26.0.3")
}
