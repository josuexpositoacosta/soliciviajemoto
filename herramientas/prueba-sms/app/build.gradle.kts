plugins {
    id("com.android.application")
}

android {
    namespace = "com.josuexpositoacosta.pruebasms"
    compileSdk = 36
    defaultConfig {
        applicationId = "com.josuexpositoacosta.pruebasms"
        minSdk = 24
        targetSdk = 36
        versionCode = 1
        versionName = "1.0"
    }
}

dependencies {
    implementation("com.google.android.gms:play-services-auth-api-phone:18.3.1")
    testImplementation("junit:junit:4.13.2")
}
