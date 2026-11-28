pluginManagement {
    repositories { google(); mavenCentral(); gradlePluginPortal() }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories { google(); mavenCentral() }
}
rootProject.name = "BimmerFix"
include(":app", ":core", ":domain", ":data",
    ":feature-home", ":feature-garage", ":feature-codes", ":feature-reference", ":feature-settings")
