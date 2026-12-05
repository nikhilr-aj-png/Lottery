pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "EarnFlowAndroid"

include(":core:model")
include(":core:supabase")
include(":core:admin-data")
include(":core:ui")
include(":app-user")
include(":app-admin")
