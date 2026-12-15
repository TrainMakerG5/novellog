import com.android.build.api.instrumentation.AsmClassVisitorFactory
import com.android.build.api.instrumentation.ClassContext
import com.android.build.api.instrumentation.ClassData
import com.android.build.api.instrumentation.InstrumentationParameters
import com.android.build.api.instrumentation.InstrumentationScope
import org.objectweb.asm.ClassVisitor
import org.objectweb.asm.MethodVisitor
import org.objectweb.asm.Opcodes
import org.objectweb.asm.tree.FieldInsnNode
import org.objectweb.asm.tree.MethodInsnNode
import org.objectweb.asm.tree.MethodNode

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

abstract class FlutterInputConnectionFix : AsmClassVisitorFactory<InstrumentationParameters.None> {
    override fun isInstrumentable(classData: ClassData): Boolean =
        classData.className == "io.flutter.plugin.editing.InputConnectionAdaptor"

    override fun createClassVisitor(
        classContext: ClassContext,
        nextClassVisitor: ClassVisitor,
    ): ClassVisitor = object : ClassVisitor(Opcodes.ASM9, nextClassVisitor) {
        override fun visitMethod(
            access: Int,
            name: String,
            descriptor: String,
            signature: String?,
            exceptions: Array<out String>?,
        ): MethodVisitor {
            val nextMethod = super.visitMethod(access, name, descriptor, signature, exceptions)
            if (name != "closeConnection" || descriptor != "()V") return nextMethod

            return object : MethodNode(Opcodes.ASM9, access, name, descriptor, signature, exceptions) {
                override fun visitEnd() {
                    val code = instructions.filter { it.opcode >= 0 }
                    val redundantDecrements = code.windowed(9).filter { sequence ->
                        val endBatch = sequence[0] as? MethodInsnNode
                        val readDepth = sequence[4] as? FieldInsnNode
                        val writeDepth = sequence[7] as? FieldInsnNode
                        endBatch?.opcode == Opcodes.INVOKEVIRTUAL &&
                            endBatch.owner == "io/flutter/plugin/editing/InputConnectionAdaptor" &&
                            endBatch.name == "endBatchEdit" && endBatch.desc == "()Z" &&
                            sequence[1].opcode == Opcodes.POP &&
                            sequence[2].opcode == Opcodes.ALOAD &&
                            sequence[3].opcode == Opcodes.DUP &&
                            readDepth?.opcode == Opcodes.GETFIELD &&
                            readDepth.owner == endBatch.owner &&
                            readDepth.name == "batchEditNestDepth" && readDepth.desc == "I" &&
                            sequence[5].opcode == Opcodes.ICONST_1 &&
                            sequence[6].opcode == Opcodes.ISUB &&
                            writeDepth?.opcode == Opcodes.PUTFIELD &&
                            writeDepth.owner == readDepth.owner &&
                            writeDepth.name == readDepth.name && writeDepth.desc == "I" &&
                            sequence[8].opcode == Opcodes.GOTO
                    }
                    // endBatchEdit() が深さを減らすので、直後の重複した減算だけを取り除きます。
                    redundantDecrements.singleOrNull()?.subList(2, 8)?.forEach(instructions::remove)
                    accept(nextMethod)
                }
            }
        }
    }
}

android {
    namespace = "com.novellog.novellog"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.novellog.novellog"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        externalNativeBuild {
            cmake {
                arguments += "-DANDROID_SUPPORT_FLEXIBLE_PAGE_SIZES=ON"
                targets += "novellog_git"
            }
        }
    }

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
            version = "3.22.1"
        }
    }
}

androidComponents {
    onVariants { variant ->
        variant.instrumentation.transformClassesWith(
            FlutterInputConnectionFix::class.java,
            InstrumentationScope.ALL,
        ) {}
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
