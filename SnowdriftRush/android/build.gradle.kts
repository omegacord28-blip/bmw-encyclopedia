plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

val gdxVersion = "1.12.1"

android {
    namespace = "snowrush.android"
    compileSdk = 34

    defaultConfig {
        applicationId = "game.snowdriftrush"
        minSdk = 24
        targetSdk = 34
        versionCode = 1
        versionName = "1.0"
    }

    buildTypes {
        release {
            isMinifyEnabled = false
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }

    sourceSets["main"].jniLibs.srcDir(layout.buildDirectory.dir("generated/natives"))

    packaging {
        jniLibs.useLegacyPackaging = true
    }
}

// libGDX keeps its native .so files inside "natives-*" jars: unpack them per ABI.
val natives by configurations.creating

dependencies {
    implementation(project(":core"))
    implementation("com.badlogicgames.gdx:gdx-backend-android:$gdxVersion")
    natives("com.badlogicgames.gdx:gdx-platform:$gdxVersion:natives-armeabi-v7a")
    natives("com.badlogicgames.gdx:gdx-platform:$gdxVersion:natives-arm64-v8a")
    natives("com.badlogicgames.gdx:gdx-platform:$gdxVersion:natives-x86")
    natives("com.badlogicgames.gdx:gdx-platform:$gdxVersion:natives-x86_64")
}

val copyAndroidNatives by tasks.registering {
    val outDir = layout.buildDirectory.dir("generated/natives")
    val jars = natives
    inputs.files(jars)
    outputs.dir(outDir)
    doLast {
        val root = outDir.get().asFile
        root.deleteRecursively()
        jars.files.forEach { jar ->
            val abi = jar.name.substringAfter("natives-").removeSuffix(".jar")
            copy {
                from(zipTree(jar)) { include("*.so") }
                into(File(root, abi))
            }
        }
    }
}

tasks.named("preBuild") { dependsOn(copyAndroidNatives) }
