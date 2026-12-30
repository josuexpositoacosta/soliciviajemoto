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
        versionCode = 2
        versionName = "1.1"
    }
}

dependencies {
    implementation("com.google.firebase:firebase-messaging:26.0.3")
}
