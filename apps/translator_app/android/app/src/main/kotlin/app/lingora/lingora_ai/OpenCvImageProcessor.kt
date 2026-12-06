package app.lingora.lingora_ai

import org.opencv.android.OpenCVLoader
import org.opencv.core.Core
import org.opencv.core.CvType
import org.opencv.core.Mat
import org.opencv.core.MatOfPoint
import org.opencv.core.MatOfPoint2f
import org.opencv.core.Point
import org.opencv.core.Scalar
import org.opencv.core.Size
import org.opencv.imgcodecs.Imgcodecs
import org.opencv.imgproc.Imgproc
import org.opencv.photo.Photo
import java.io.File
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Offline native OpenCV 4.10.0 image processor for static photo translation:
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
        initialized = runCatching { OpenCVLoader.initLocal() }.getOrDefault(false)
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
        val src = Imgcodecs.imread(imagePath, Imgcodecs.IMREAD_COLOR)
        check(!src.empty()) { "Could not decode image for inpainting: $imagePath" }
        val mask = Mat.zeros(src.rows(), src.cols(), CvType.CV_8UC1)
        val dilated = Mat()
        val dst = Mat()
        var kernel: Mat? = null
        try {
            val polys = ArrayList<MatOfPoint>(polygons.size)
            try {
                for (poly in polygons) {
                    if (poly.size < 3) continue
                    val pts = poly.map { (x, y) ->
                        Point(
                            x.coerceIn(0.0, (src.cols() - 1).toDouble()),
                            y.coerceIn(0.0, (src.rows() - 1).toDouble()),
                        )
                    }
                    polys.add(MatOfPoint(*pts.toTypedArray()))
                }
                if (polys.isNotEmpty()) {
                    Imgproc.fillPoly(mask, polys, Scalar(255.0))
                }
            } finally {
                polys.forEach { it.release() }
            }

            val k = (dilatePx.coerceIn(1, 32) * 2) + 1
            kernel = Imgproc.getStructuringElement(
                Imgproc.MORPH_ELLIPSE,
                Size(k.toDouble(), k.toDouble()),
            )
            Imgproc.dilate(mask, dilated, kernel)

            val clampedRadius = radius.coerceIn(1.0, 20.0)
            Photo.inpaint(src, dilated, dst, clampedRadius, Photo.INPAINT_TELEA)

            File(outputPath).parentFile?.mkdirs()
            check(Imgcodecs.imwrite(outputPath, dst)) {
                "Failed to write inpainted image to $outputPath"
            }
            return outputPath
        } finally {
            kernel?.release()
            dst.release()
            dilated.release()
            mask.release()
            src.release()
        }
    }

    fun correctIllumination(
        imagePath: String,
        outputPath: String,
        clipLimit: Double = 2.4,
    ): String {
        check(ensureInitialized()) { "OpenCV native backend unavailable." }
        val src = Imgcodecs.imread(imagePath, Imgcodecs.IMREAD_COLOR)
        check(!src.empty()) { "Could not decode image for illumination correction: $imagePath" }
        val lab = Mat()
        val enhanced = Mat()
        val channels = ArrayList<Mat>(3)
        val claheL = Mat()
        try {
            Imgproc.cvtColor(src, lab, Imgproc.COLOR_BGR2Lab)
            Core.split(lab, channels)
            if (channels.size == 3) {
                val clahe = Imgproc.createCLAHE(
                    clipLimit.coerceIn(1.0, 6.0),
                    Size(8.0, 8.0),
                )
                clahe.apply(channels[0], claheL)
                channels[0].release()
                channels[0] = claheL
                Core.merge(channels, lab)
                Imgproc.cvtColor(lab, enhanced, Imgproc.COLOR_Lab2BGR)
            } else {
                src.copyTo(enhanced)
            }
            File(outputPath).parentFile?.mkdirs()
            check(Imgcodecs.imwrite(outputPath, enhanced)) {
                "Failed to write illumination-corrected image to $outputPath"
            }
            return outputPath
        } finally {
            for (c in channels) {
                if (c !== claheL) c.release()
            }
            claheL.release()
            enhanced.release()
            lab.release()
            src.release()
        }
    }

    fun deskewPerspective(
        imagePath: String,
        quad: List<Pair<Double, Double>>,
        outputPath: String,
    ): String {
        check(ensureInitialized()) { "OpenCV native backend unavailable." }
        require(quad.size == 4) { "Perspective deskew requires exactly 4 quad corners." }
        val src = Imgcodecs.imread(imagePath, Imgcodecs.IMREAD_COLOR)
        check(!src.empty()) { "Could not decode image for perspective deskew: $imagePath" }
        val ordered = orderQuad(quad)
        val widthTop = hypot(ordered[1].x - ordered[0].x, ordered[1].y - ordered[0].y)
        val widthBottom = hypot(ordered[2].x - ordered[3].x, ordered[2].y - ordered[3].y)
        val heightRight = hypot(ordered[2].x - ordered[1].x, ordered[2].y - ordered[1].y)
        val heightLeft = hypot(ordered[3].x - ordered[0].x, ordered[3].y - ordered[0].y)
        val outWidth = max(1, max(widthTop, widthBottom).roundToInt())
        val outHeight = max(1, max(heightRight, heightLeft).roundToInt())

        val srcPts = MatOfPoint2f(*ordered.toTypedArray())
        val dstPts = MatOfPoint2f(
            Point(0.0, 0.0),
            Point((outWidth - 1).toDouble(), 0.0),
            Point((outWidth - 1).toDouble(), (outHeight - 1).toDouble()),
            Point(0.0, (outHeight - 1).toDouble()),
        )
        val transform = Imgproc.getPerspectiveTransform(srcPts, dstPts)
        val warped = Mat()
        try {
            Imgproc.warpPerspective(
                src,
                warped,
                transform,
                Size(outWidth.toDouble(), outHeight.toDouble()),
                Imgproc.INTER_CUBIC,
            )
            File(outputPath).parentFile?.mkdirs()
            check(Imgcodecs.imwrite(outputPath, warped)) {
                "Failed to write deskewed image to $outputPath"
            }
            return outputPath
        } finally {
            warped.release()
            transform.release()
            dstPts.release()
            srcPts.release()
            src.release()
        }
    }

    private fun orderQuad(raw: List<Pair<Double, Double>>): List<Point> {
        val pts = raw.map { (x, y) -> Point(x, y) }
        val tl = pts.minBy { it.x + it.y }
        val br = pts.maxBy { it.x + it.y }
        val tr = pts.minBy { it.y - it.x }
        val bl = pts.maxBy { it.y - it.x }
        return listOf(tl, tr, br, bl)
    }
}
