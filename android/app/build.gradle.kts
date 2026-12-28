plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.josuexpositoacosta.soliciviajemoto"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    // El mapa se lee por trozos dentro del APK: tiene que ir sin comprimir.
    androidResources { noCompress += "pmtiles" }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.josuexpositoacosta.soliciviajemoto"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // La app se actualiza ella misma, con un permiso que Google Play no admite para esto. Su versión se compila sin él:
    //   flutter build appbundle --android-project-arg play=true
    // Todo lo que cambia es ese permiso: la app mira si lo lleva y, si no, manda a Google Play (docs/16-actualizar.md).
    if (providers.gradleProperty("play").orNull != "true") {
        sourceSets.getByName("release").manifest.srcFile("src/actualizar/AndroidManifest.xml")
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // Para leer la ubicación sin el cuadro de Google (CanalGps.kt). La misma versión que ya trae geolocator_android: si
    // se cambia una, mirar la otra.
    implementation("com.google.android.gms:play-services-location:21.2.0")
    // Para esperar el SMS del pago sin permiso de leer mensajes (EsperaSms.kt).
    implementation("com.google.android.gms:play-services-auth-api-phone:18.3.1")
}

flutter {
    source = "../.."
}
