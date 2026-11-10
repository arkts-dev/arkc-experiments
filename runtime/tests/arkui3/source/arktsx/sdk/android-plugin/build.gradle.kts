plugins {
    `kotlin-dsl`
    `java-gradle-plugin`
    `maven-publish`
    kotlin("plugin.serialization") version "2.1.0"
}

group = "arktsx"
version = "0.2.0"

java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
    withSourcesJar()
}

kotlin {
    jvmToolchain(17)
}

dependencies {
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.7.3")
    implementation("org.yaml:snakeyaml:2.3")
    // AGP is needed at compile time to access BaseExtension.sourceSets when
    // wiring generated resource directories into the consumer's :app module.
    // compileOnly so the plugin doesn't pin a specific AGP version at runtime;
    // consumers bring their own AGP via their settings.gradle.kts.
    compileOnly("com.android.tools.build:gradle:9.0.1")
}

gradlePlugin {
    plugins {
        create("arktsAndroidSettings") {
            id = "arkts.android"
            implementationClass = "com.arkts.android.plugin.ArktsAndroidSettingsPlugin"
            displayName = "ArkTS Android Settings Plugin"
            description = "Discovers ArkTS workspace and includes dependency packages as Gradle subprojects."
        }
        create("arktsAndroidApp") {
            id = "arkts.android.app"
            implementationClass = "com.arkts.android.plugin.ArktsAndroidAppPlugin"
            displayName = "ArkTS Android App Plugin"
            description = "Auto-wires ArkTS dependency modules, applies com.android.library to each, " +
                "and bundles ArkTS resources into :app via the SDK's android-bundle-resources script."
        }
    }
}

// ---------------------------------------------------------------------------
// Stub Javadoc JAR
// ---------------------------------------------------------------------------
// Kotlin plugins don't produce meaningful Javadoc without Dokka. We publish
// an empty placeholder JAR so consumers that expect a -javadoc.jar (and
// tooling that validates its presence) are satisfied without paying the
// Dokka build cost.
val stubJavadocJar by tasks.registering(Jar::class) {
    archiveClassifier.set("javadoc")
    // Intentionally empty.
}

// ---------------------------------------------------------------------------
// Publishing
// ---------------------------------------------------------------------------

val nexusBaseUrl = "https://nexus.cn.bz-openlab.ru:10443/repository"
val nexusReleasesUrl = uri("$nexusBaseUrl/maven-releases")
val nexusSnapshotsUrl = uri("$nexusBaseUrl/maven-snapshots")

// Lazy environment variable providers. Using providers.environmentVariable
// keeps credential resolution lazy — non-publish tasks (compileKotlin, etc.)
// don't need OPENLAB_* to be set, so we must not touch them during
// configuration.
val openlabUsername = providers.environmentVariable("OPENLAB_USERNAME")
val openlabPassword = providers.environmentVariable("OPENLAB_PASSWORD")

publishing {
    // java-gradle-plugin + maven-publish auto-registers the `pluginMaven`
    // publication (the plugin's main artifact) plus one marker publication
    // per declared plugin id (`*PluginMarkerMaven`). The registration is
    // deferred until after `gradlePlugin { plugins { ... } }` is evaluated,
    // so we use `withType` (which iterates lazily) rather than `named(...)`
    // (which would fail at configuration time).
    publications {
        withType<MavenPublication> {
            // POM metadata applied to every publication (including markers).
            pom {
                name.set("ArkTS Android Plugin")
                description.set("Gradle plugins that integrate ArkTS workspace packages with Android builds.")
                url.set("https://gitee.com/rri_opensource/arkui3")
                inceptionYear.set("2026")
                licenses {
                    license {
                        name.set("Apache License, Version 2.0")
                        url.set("https://www.apache.org/licenses/LICENSE-2.0.txt")
                        distribution.set("repo")
                    }
                }
                developers {
                    developer {
                        id.set("arktsx-team")
                        name.set("ArkTS Team")
                        email.set("noreply@arktsx.dev")
                        organization.set("Huawei Device Co., Ltd.")
                        organizationUrl.set("https://gitee.com/rri_opensource/arkui3")
                    }
                }
                scm {
                    url.set("https://gitee.com/rri_opensource/arkui3")
                    connection.set("scm:git:https://gitee.com/rri_opensource/arkui3.git")
                    developerConnection.set("scm:git:ssh://gitee.com/rri_opensource/arkui3.git")
                }
            }

            // The main `pluginMaven` publication additionally gets the stub
            // javadoc JAR. Sources JAR is already wired via
            // java.withSourcesJar() and attached automatically.
            if (name == "pluginMaven") {
                artifact(stubJavadocJar.get())
            }
        }
    }

    repositories {
        mavenLocal()

        maven {
            name = "Nexus"
            url = if (project.version.toString().endsWith("-SNAPSHOT")) {
                nexusSnapshotsUrl
            } else {
                nexusReleasesUrl
            }
            credentials {
                // Use empty string when env vars are missing so Gradle's
                // task-input validation is satisfied. A `doFirst` below
                // throws a clear error before any HTTP call is made.
                username = openlabUsername.getOrElse("")
                password = openlabPassword.getOrElse("")
            }
            authentication {
                create<BasicAuthentication>("basic")
            }
        }
    }
}

// Fail loudly and clearly when a Nexus publish task is invoked without
// credentials configured. This runs at execution time (not configuration),
// so other tasks like compileKotlin and publishToMavenLocal work fine
// without the env vars. We filter by repository name inside doFirst so
// mavenLocal publishes aren't blocked by the credential check.
tasks.withType<org.gradle.api.publish.maven.tasks.PublishToMavenRepository>().configureEach {
    doFirst {
        val targetRepo = repository?.name
        if (targetRepo == "Nexus") {
            // Treat both unset and set-but-empty as missing — Gradle's
            // providers.environmentVariable().isPresent returns true for
            // an empty string, which would otherwise let the publish
            // proceed and fail with a confusing 401.
            val username = openlabUsername.orNull
            val password = openlabPassword.orNull
            if (username.isNullOrBlank() || password.isNullOrBlank()) {
                throw GradleException(
                    "OPENLAB_USERNAME and OPENLAB_PASSWORD environment variables are required " +
                        "to publish to Nexus. Export them before running publish tasks."
                )
            }
        }
    }
}
