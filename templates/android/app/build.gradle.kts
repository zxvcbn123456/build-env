import java.util.Properties

plugins {
    id("com.android.application")
}

// CI 里由 android.yml 从 Secrets 还原出 keystore.properties；
// 本地没有这个文件时回落到 debug 签名，保证任何时候都能出包。
val ksFile = rootProject.file("keystore.properties")
val ksProps = Properties()
if (ksFile.exists()) {
    ksFile.inputStream().use { ksProps.load(it) }
}
val hasReleaseKey = ksProps.getProperty("storeFile") != null

android {
    namespace = "com.example.hello"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.example.hello"
        minSdk = 24
        targetSdk = 35
        versionCode = 1
        versionName = "1.0"
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                storeFile = file(ksProps.getProperty("storeFile"))
                storePassword = ksProps.getProperty("storePassword")
                keyAlias = ksProps.getProperty("keyAlias")
                keyPassword = ksProps.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            signingConfig = if (hasReleaseKey) {
                signingConfigs.getByName("release")
            } else {
                // 没有密钥就用 debug 签名，产物可直接安装
                signingConfigs.getByName("debug")
            }
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}
