plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
}

// Change these three for your project.
val godotVersion = "4.7.2.stable"                                    // = your editor / export templates
val pluginName = "motion-plugin"                                     // AAR base name
val addonDir = rootProject.file("../app/addons/motion_plugin/bin")   // where export_plugin.gd looks

android {
    namespace = "com.example.motion"
    compileSdk = 36
    defaultConfig { minSdk = 24 }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
}

dependencies {
    // Provided by the Godot app at runtime: never bundle it.
    compileOnly("org.godotengine:godot:$godotVersion")
}

// `./gradlew :plugin:assemble` builds debug + release AARs and copies them into the Godot addon.
val copyAars by tasks.registering(Copy::class) {
    dependsOn("assembleDebug", "assembleRelease")
    from(layout.buildDirectory.dir("outputs/aar"))
    include("plugin-debug.aar", "plugin-release.aar")
    rename("plugin-(.*)\\.aar", "$pluginName-$1.aar")
    into(addonDir)
}
tasks.named("assemble") { finalizedBy(copyAars) }
