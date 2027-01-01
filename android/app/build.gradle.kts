import groovy.json.JsonSlurper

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

    // Avisos con la app cerrada: los valores de Firebase salen de android/app/google-services.json, que no está en el repositorio. Sin él,
    // o si no trae esta app, se compila igual y los avisos no arrancan. Con estos nombres los busca la librería al abrir.
    buildFeatures { resValues = true }
    file("google-services.json").takeIf { it.exists() }?.let { archivo ->
        val datos = JsonSlurper().parse(archivo) as Map<*, *>
        val proyecto = datos["project_info"] as Map<*, *>
        val app = (datos["client"] as List<*>).map { it as Map<*, *> }.firstOrNull {
            val info = it["client_info"] as Map<*, *>
            (info["android_client_info"] as? Map<*, *>)?.get("package_name") == "com.josuexpositoacosta.soliciviajemoto"
        }
        if (app == null) {
            logger.warn("google-services.json no trae com.josuexpositoacosta.soliciviajemoto: esta APK va sin avisos de Firebase")
        } else {
            defaultConfig.run {
                resValue("string", "google_app_id", (app["client_info"] as Map<*, *>)["mobilesdk_app_id"] as String)
                resValue("string", "google_api_key", ((app["api_key"] as List<*>).first() as Map<*, *>)["current_key"] as String)
                resValue("string", "gcm_defaultSenderId", proyecto["project_number"] as String)
                resValue("string", "project_id", proyecto["project_id"] as String)
            }
        }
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
    // Avisos con la app cerrada (AvisosFirebase.kt).
    implementation("com.google.firebase:firebase-messaging:26.0.3")
    // Solo para las pruebas de android/app/src/test: no va en la APK.
    testImplementation("junit:junit:4.13.2")
}

flutter {
    source = "../.."
}
