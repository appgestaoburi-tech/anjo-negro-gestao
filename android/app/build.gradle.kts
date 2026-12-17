
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("com.google.gms.google-services")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.anjonegro.gestao"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.anjonegro.gestao"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

// O ícone é gerado a partir de icon/launcher_icon.jpg.b64 (texto) para o
// repositório não depender de PNG binário: antes de compilar, esta tarefa
// decodifica a imagem-fonte e escreve os ic_launcher de cada densidade.
val launcherIconSource = layout.projectDirectory.file("icon/launcher_icon.jpg.b64")
val launcherResDir = layout.projectDirectory.dir("src/main/res")

val generateLauncherIcons by tasks.registering {
    val legacySizes = mapOf(
        "mdpi" to 48, "hdpi" to 72, "xhdpi" to 96,
        "xxhdpi" to 144, "xxxhdpi" to 192,
    )
    val foregroundSizes = mapOf(
        "mdpi" to 108, "hdpi" to 162, "xhdpi" to 216,
        "xxhdpi" to 324, "xxxhdpi" to 432,
    )
    inputs.file(launcherIconSource)
    outputs.files(
        legacySizes.keys.map { launcherResDir.file("mipmap-$it/ic_launcher.png") } +
            foregroundSizes.keys.map {
                launcherResDir.file("mipmap-$it/ic_launcher_foreground.png")
            },
    )
    doLast {
        val encoded = launcherIconSource.asFile.readText().replace(Regex("\\s"), "")
        val bytes = java.util.Base64.getDecoder().decode(encoded)
        val source = javax.imageio.ImageIO.read(java.io.ByteArrayInputStream(bytes))
            ?: error("Não foi possível ler icon/launcher_icon.jpg.b64")

        fun scaled(size: Int, contentScale: Double, alpha: Boolean):
            java.awt.image.BufferedImage {
            val type = if (alpha) {
                java.awt.image.BufferedImage.TYPE_INT_ARGB
            } else {
                java.awt.image.BufferedImage.TYPE_INT_RGB
            }
            val image = java.awt.image.BufferedImage(size, size, type)
            val graphics = image.createGraphics()
            graphics.setRenderingHint(
                java.awt.RenderingHints.KEY_INTERPOLATION,
                java.awt.RenderingHints.VALUE_INTERPOLATION_BICUBIC,
            )
            graphics.setRenderingHint(
                java.awt.RenderingHints.KEY_RENDERING,
                java.awt.RenderingHints.VALUE_RENDER_QUALITY,
            )
            if (!alpha) {
                graphics.color = java.awt.Color(5, 5, 5)
                graphics.fillRect(0, 0, size, size)
            }
            val inner = (size * contentScale).toInt()
            val offset = (size - inner) / 2
            graphics.drawImage(source, offset, offset, inner, inner, null)
            graphics.dispose()
            return image
        }

        fun write(image: java.awt.image.BufferedImage, path: String) {
            val file = launcherResDir.file(path).asFile
            file.parentFile.mkdirs()
            check(javax.imageio.ImageIO.write(image, "png", file)) {
                "Não foi possível gerar $path"
            }
        }

        legacySizes.forEach { (density, size) ->
            write(scaled(size, 1.0, alpha = false), "mipmap-$density/ic_launcher.png")
        }
        // Margem extra no primeiro plano para o recorte do ícone adaptativo
        // (círculo, squircle etc.) não cortar asas nem o nome da logo.
        foregroundSizes.forEach { (density, size) ->
            write(
                scaled(size, 0.90, alpha = true),
                "mipmap-$density/ic_launcher_foreground.png",
            )
        }
    }
}

tasks.configureEach {
    if ((name.startsWith("merge") && name.endsWith("Resources")) || name == "preBuild") {
        dependsOn(generateLauncherIcons)
    }
}
