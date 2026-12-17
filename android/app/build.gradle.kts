import java.awt.Color
import java.awt.RenderingHints
import java.awt.image.BufferedImage
import java.io.ByteArrayInputStream
import java.util.Base64
import javax.imageio.ImageIO

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("com.google.gms.google-services")
    id("dev.flutter.flutter-gradle-plugin")
}

// Ícone gerado no build (ver generateLauncherIcons abaixo): os PNGs vão
// para o diretório de build, nunca para src/, para não colidir com as
// entradas do mergeResources.
val generatedLauncherResDir =
    layout.buildDirectory.dir("generated/launcherIcons/res")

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

    sourceSets {
        getByName("main") {
            res.directories.add(generatedLauncherResDir.get().asFile.path)
        }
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
val launcherResDir = generatedLauncherResDir.get()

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
    outputs.dir(launcherResDir)
    doLast {
        val encoded = launcherIconSource.asFile.readText().replace(Regex("\\s"), "")
        val bytes = Base64.getDecoder().decode(encoded)
        val source = ImageIO.read(ByteArrayInputStream(bytes))
            ?: error("Não foi possível ler icon/launcher_icon.jpg.b64")

        fun scaled(size: Int, contentScale: Double, alpha: Boolean):
            BufferedImage {
            val type = if (alpha) {
                BufferedImage.TYPE_INT_ARGB
            } else {
                BufferedImage.TYPE_INT_RGB
            }
            val image = BufferedImage(size, size, type)
            val graphics = image.createGraphics()
            graphics.setRenderingHint(
                RenderingHints.KEY_INTERPOLATION,
                RenderingHints.VALUE_INTERPOLATION_BICUBIC,
            )
            graphics.setRenderingHint(
                RenderingHints.KEY_RENDERING,
                RenderingHints.VALUE_RENDER_QUALITY,
            )
            if (!alpha) {
                graphics.color = Color(5, 5, 5)
                graphics.fillRect(0, 0, size, size)
            }
            val inner = (size * contentScale).toInt()
            val offset = (size - inner) / 2
            graphics.drawImage(source, offset, offset, inner, inner, null)
            graphics.dispose()
            return image
        }

        fun write(image: BufferedImage, path: String) {
            val file = launcherResDir.file(path).asFile
            file.parentFile.mkdirs()
            check(ImageIO.write(image, "png", file)) {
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
    if (name.contains("Resources") || name == "preBuild") {
        dependsOn(generateLauncherIcons)
    }
}
