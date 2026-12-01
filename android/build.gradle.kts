allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

// Flutter integration_test pulls androidx.test:runner:1.2+ (dynamic). Dynamic
// ranges need maven-metadata.xml; pin exact artifacts so Gradle can use cache /
// Google Maven without failing DNS to repo.maven.apache.org.
subprojects {
    configurations.configureEach {
        resolutionStrategy {
            force(
                "androidx.test:runner:1.2.0",
                "androidx.test:rules:1.2.0",
                "androidx.test.ext:junit:1.1.1",
                "androidx.test.espresso:espresso-core:3.2.0",
            )
        }
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
