// Seal Speak for Android (#411): the real app, Kotlin + Jetpack Compose. See README.md.
pluginManagement {
    repositories { google(); mavenCentral(); gradlePluginPortal() }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories { google(); mavenCentral() }
}
rootProject.name = "SealSpeak"
include(":app", ":measure")
// Play Asset Delivery packs (#437): one module per speech pack, named after the pack (its folder inside the pack too).
include(":speech_parakeet_v3_int8_v1")
project(":speech_parakeet_v3_int8_v1").projectDir = file("packs/speech_parakeet_v3_int8_v1")
