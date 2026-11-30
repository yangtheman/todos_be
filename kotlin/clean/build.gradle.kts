plugins {
    kotlin("jvm") version "2.4.21"
    // Generates serializers for @Serializable classes (the JSON response DTOs).
    kotlin("plugin.serialization") version "2.4.21"
    application
}

repositories {
    mavenCentral()
}

val ktorVersion = "3.2.0"

dependencies {
    implementation("io.ktor:ktor-server-core:$ktorVersion")
    implementation("io.ktor:ktor-server-netty:$ktorVersion")
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.9.0")
    implementation("ch.qos.logback:logback-classic:1.5.18")
    // Storage adapters: plain JDBC over SQLite, and a pooled Redis client.
    implementation("org.xerial:sqlite-jdbc:3.54.1.0")
    implementation("redis.clients:jedis:7.1.0")

    testImplementation(kotlin("test"))
    testImplementation(platform("org.junit:junit-bom:5.11.4"))
    testImplementation("org.junit.jupiter:junit-jupiter")
    testRuntimeOnly("org.junit.platform:junit-platform-launcher")
}

kotlin {
    jvmToolchain(21)
}

application {
    mainClass.set("todos.MainKt")
}

tasks.test {
    useJUnitPlatform()
}
