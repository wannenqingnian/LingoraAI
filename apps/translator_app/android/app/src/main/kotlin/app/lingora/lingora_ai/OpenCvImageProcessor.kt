package app.lingora.lingora_ai

import java.io.File

internal data class OcrEnhancementResult(
    val outputPath: String,
    val enhanced: Boolean,
    val scaleFactor: Double,
    val sharpnessScore: Double,
    val meanLuma: Double,
    val contrastStd: Double,
    val isBlurry: Boolean,
    val isSeverelyBlurry: Boolean,
    val appliedSteps: List<String>,
)

/**
 * Offline native OpenCV 4.10.0 image processor backed by statically trimmed
 * C++ modules (core, imgproc, photo, imgcodecs) inside liblingora_ai.so:
 * - Automatic image clarity assessment & adaptive OCR enhancement (upscale, CLAHE, bilateral denoise + unsharp mask)
 * - Telea inpainting background restoration over OCR text polygons
 * - Lab-space CLAHE illumination/shadow correction
 * - 4-point perspective deskewing for skewed documents/signs
 */
internal object OpenCvImageProcessor {
    @Volatile
    private var initialized = false

    @Synchronized
    fun ensureInitialized(): Boolean {
        if (initialized) return true
        initialized = runCatching {
            System.loadLibrary("lingora_ai")
            nativeEnsureOpenCv()
        }.getOrDefault(false)
        return initialized
    }

    fun inpaintTextRegions(
        imagePath: String,
        polygons: List<List<Pair<Double, Double>>>,
        outputPath: String,
        radius: Double = 5.0,
        dilatePx: Int = 8,
    ): String {
        check(ensureInitialized()) { "OpenCV native backend unavailable." }
        File(outputPath).parentFile?.mkdirs()
        val polyCounts = IntArray(polygons.size)
        var totalPairs = 0
        for ((index, poly) in polygons.withIndex()) {
            polyCounts[index] = poly.size
            totalPairs += poly.size
        }
        val flatPoints = DoubleArray(totalPairs * 2)
        var offset = 0
        for (poly in polygons) {
            for ((x, y) in poly) {
                flatPoints[offset++] = x
                flatPoints[offset++] = y
            }
        }
        return nativeInpaintTextRegions(
            imagePath = imagePath,
            flatPoints = flatPoints,
            polyCounts = polyCounts,
            outputPath = outputPath,
            radius = radius,
            dilatePx = dilatePx,
        )
    }

    fun enhanceForOcr(
        imagePath: String,
        outputPath: String,
        autoEnhance: Boolean = true,
        forceIllumination: Boolean = false,
        clipLimit: Double = 2.4,
    ): OcrEnhancementResult {
        check(ensureInitialized()) { "OpenCV native backend unavailable." }
        File(outputPath).parentFile?.mkdirs()
        val doubles = DoubleArray(4)
        val bools = BooleanArray(3)
        val payload = nativeEnhanceForOcr(
            imagePath = imagePath,
            outputPath = outputPath,
            autoEnhance = autoEnhance,
            forceIllumination = forceIllumination,
            clipLimit = clipLimit,
            outDoubles = doubles,
            outBools = bools,
        )
        val parts = payload.split('\n', limit = 2)
        val resolvedPath = parts.firstOrNull()?.takeIf { it.isNotEmpty() } ?: imagePath
        val rawSteps = if (parts.size > 1) parts[1] else ""
        val steps = if (rawSteps.isBlank()) {
            emptyList()
        } else {
            rawSteps.split(',').filter { it.isNotBlank() }
        }
        return OcrEnhancementResult(
            outputPath = resolvedPath,
            enhanced = bools[0],
            scaleFactor = doubles[0],
            sharpnessScore = doubles[1],
            meanLuma = doubles[2],
            contrastStd = doubles[3],
            isBlurry = bools[1],
            isSeverelyBlurry = bools[2],
            appliedSteps = steps,
        )
    }

    fun correctIllumination(
        imagePath: String,
        outputPath: String,
        clipLimit: Double = 2.4,
    ): String {
        check(ensureInitialized()) { "OpenCV native backend unavailable." }
        File(outputPath).parentFile?.mkdirs()
        return nativeCorrectIllumination(
            imagePath = imagePath,
            outputPath = outputPath,
            clipLimit = clipLimit,
        )
    }

    fun deskewPerspective(
        imagePath: String,
        quad: List<Pair<Double, Double>>,
        outputPath: String,
    ): String {
        check(ensureInitialized()) { "OpenCV native backend unavailable." }
        require(quad.size == 4) { "Perspective deskew requires exactly 4 quad corners." }
        File(outputPath).parentFile?.mkdirs()
        val flatQuad = DoubleArray(8)
        for (i in 0 until 4) {
            flatQuad[i * 2] = quad[i].first
            flatQuad[i * 2 + 1] = quad[i].second
        }
        return nativeDeskewPerspective(
            imagePath = imagePath,
            quad = flatQuad,
            outputPath = outputPath,
        )
    }

    private external fun nativeEnsureOpenCv(): Boolean

    private external fun nativeInpaintTextRegions(
        imagePath: String,
        flatPoints: DoubleArray,
        polyCounts: IntArray,
        outputPath: String,
        radius: Double,
        dilatePx: Int,
    ): String

    private external fun nativeEnhanceForOcr(
        imagePath: String,
        outputPath: String,
        autoEnhance: Boolean,
        forceIllumination: Boolean,
        clipLimit: Double,
        outDoubles: DoubleArray,
        outBools: BooleanArray,
    ): String

    private external fun nativeCorrectIllumination(
        imagePath: String,
        outputPath: String,
        clipLimit: Double,
    ): String

    private external fun nativeDeskewPerspective(
        imagePath: String,
        quad: DoubleArray,
        outputPath: String,
    ): String
}
