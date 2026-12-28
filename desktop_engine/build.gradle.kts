plugins {
    kotlin("jvm") version "2.4.0"
}

repositories { mavenCentral() }

// Рушій спільний з Android: ці файли не залежать від Android SDK.
val shared = "../android/app/src/main/kotlin/io/github/otantalum/toloka_client"
sourceSets.main {
    kotlin.srcDir(shared)
}
val sharedFiles = setOf("TorrentStreamer.kt", "PieceStore.kt", "StreamServer.kt", "SideFiles.kt", "VideoCache.kt")
val sharedDirectory = file(shared).canonicalFile
kotlin.sourceSets.main {
    kotlin.exclude { it.file.parentFile.canonicalFile == sharedDirectory && it.name !in sharedFiles }
}

val natives by configurations.creating

dependencies {
    // Та сама версія, що й в android/app/build.gradle.kts.
    val libtorrent = "2.1.0-39"
    implementation("org.libtorrent4j:libtorrent4j:$libtorrent")
    implementation("org.json:json:20250517")
    testImplementation(kotlin("test"))
    natives("org.libtorrent4j:libtorrent4j-windows:$libtorrent")
    natives("org.libtorrent4j:libtorrent4j-linux:$libtorrent")
}

tasks.test {
    useJUnitPlatform()
    // Справжній libtorrent: тести качають файл від роздавача в цьому ж процесі.
    val library = layout.buildDirectory.dir("test-native").get().asFile
    val archives = natives
    val binary = if (windows) "lib/x86_64/libtorrent4j.dll" else "lib/x86_64/libtorrent4j.so"
    doFirst { copy { from(archives.map { zipTree(it) }) { include(binary); eachFile { path = name } }; into(library) } }
    systemProperty("libtorrent4j.jni.path", "$library/${binary.substringAfterLast('/')}")
    // Без цього Java в контейнері без локалі псує кирилицю в іменах файлів.
    if (!windows) environment("LC_ALL", "C.UTF-8")
    // Тут тест HTTPS-трекера лишає свій сертифікат. На Android це робить Certificates.kt.
    environment("SSL_CERT_FILE", layout.buildDirectory.file("test-certificate.pem").get().asFile.path)
    testLogging { events("passed", "failed"); exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL }
}

kotlin { compilerOptions { jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17 } }
java { targetCompatibility = JavaVersion.VERSION_17 }

val windows = System.getProperty("os.name").startsWith("Windows")

/**
 * Мінімальна Java: на комп'ютері користувача її може не бути. Без java.logging
 * libtorrent4j зависає на першій же помилці, яку хоче записати.
 */
val runtime by tasks.registering(Exec::class) {
    val target = layout.buildDirectory.dir("runtime").get().asFile
    outputs.dir(target)
    doFirst { target.deleteRecursively() }
    val home = System.getProperty("java.home")
    commandLine(
        "$home/bin/jlink", "--add-modules", "java.base,java.logging", "--output", target.path,
        "--strip-debug", "--no-header-files", "--no-man-pages", "--compress", "zip-6",
    )
}

/** Готова тека `engine`, яку застосунок шукає поруч із собою. */
tasks.register<Sync>("bundle") {
    into(layout.buildDirectory.dir("engine"))
    from(runtime) { into("runtime") }
    into("lib") { from(tasks.jar, configurations.runtimeClasspath) }
    from({ natives.map { zipTree(it) } }) {
        include(if (windows) "lib/x86_64/*.dll" else "lib/x86_64/*.so")
        eachFile { path = "lib/$name" }
        includeEmptyDirs = false
    }
}
