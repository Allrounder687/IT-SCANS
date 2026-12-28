package com.syeds.itscans

import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.pdf.PdfDocument
import android.graphics.pdf.PdfRenderer
import android.media.ExifInterface
import android.net.Uri
import android.os.ParcelFileDescriptor
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.io.InputStream
import java.io.IOException
import kotlin.math.max
import kotlin.math.roundToInt

/** Writes an entire recovered scanner result before adding it to the Dart recovery queue. */
internal class RecoveredScanStore(
    private val scansDir: File,
    private val prefs: SharedPreferences,
    private val queueKey: String,
    private val openUri: (Uri) -> InputStream,
) {
    data class SavedScan(val file: File, val pageCount: Int)

    /** A normal PDF and a single JPEG retain their original bytes and file type. */
    fun persist(
        pdfUri: Uri?,
        pdfPageCount: Int,
        imageUris: List<Uri>,
        timestamp: Long = System.currentTimeMillis(),
    ): SavedScan {
        require(pdfUri != null || imageUris.isNotEmpty()) { "No recovered PDF or page images" }
        check(scansDir.isDirectory || scansDir.mkdirs()) { "Cannot create recovered scans directory" }

        val isPdf = pdfUri != null || imageUris.size > 1
        val extension = if (isPdf) ".pdf" else ".jpg"
        // Reserve a unique name and write on the same filesystem as the final file.
        val staging = File.createTempFile("scan_${timestamp}_", ".part", scansDir)
        val destFile = File(scansDir, staging.name.removeSuffix(".part") + extension)
        var renamed = false
        var queueWriteAttempted = false
        try {
            val pageCount = when {
                pdfUri != null -> {
                    copyUri(pdfUri, staging)
                    pdfPageCount.coerceAtLeast(1)
                }
                imageUris.size == 1 -> {
                    copyUri(imageUris.single(), staging)
                    1
                }
                else -> writeImagesPdf(imageUris, staging)
            }
            check(staging.length() > 0) { "Recovered scan file is empty" }

            // Construct the new queue before publishing the complete file. Never replace an
            // unreadable existing queue, and never expose a half-written document to Dart.
            val array = JSONArray(prefs.getString(queueKey, "[]") ?: "[]")
            array.put(JSONObject().apply {
                put("filePath", destFile.absolutePath)
                put("pageCount", pageCount)
                put("timestamp", timestamp)
            })
            check(!destFile.exists() && staging.renameTo(destFile)) { "Cannot publish recovered scan file" }
            renamed = true
            queueWriteAttempted = true
            // Commit synchronously: a recovery result is not successful until the queue write
            // finishes. Should the commit fail, keep the complete file because SharedPreferences
            // can already have published the entry in memory (and the disk outcome is uncertain).
            check(prefs.edit().putString(queueKey, array.toString()).commit()) {
                "Cannot persist recovered scans queue; complete recovery file retained"
            }
            return SavedScan(destFile, pageCount)
        } finally {
            staging.delete()
            if (renamed && !queueWriteAttempted) destFile.delete()
        }
    }

    private fun copyUri(uri: Uri, destination: File) {
        openUri(uri).use { input ->
            FileOutputStream(destination).use { output ->
                input.copyTo(output)
                output.fd.sync()
            }
        }
    }

    private fun writeImagesPdf(uris: List<Uri>, destination: File): Int {
        // An image that cannot be opened or decoded fails the ENTIRE recovery, instead of
        // silently dropping it and publishing a misleading page count. No original is deleted.
        val document = PdfDocument()
        try {
            uris.forEachIndexed { index, uri ->
                val orientation = readOrientation(uri)
                val bitmap = openUri(uri).use { input -> BitmapFactory.decodeStream(input) }
                    ?: throw IOException("Unable to decode recovered image page ${index + 1}")
                val swapped = orientation in ExifInterface.ORIENTATION_TRANSPOSE..ExifInterface.ORIENTATION_ROTATE_270
                val orientedWidth = if (swapped) bitmap.height else bitmap.width
                val orientedHeight = if (swapped) bitmap.width else bitmap.height
                // PDF units are points. Preserve aspect ratio and original bitmap pixels; a
                // roughly A4-long edge avoids enormous physical paper sizes from raw pixel units.
                val scale = 842.0 / max(orientedWidth, orientedHeight)
                val width = (orientedWidth * scale).roundToInt().coerceAtLeast(1)
                val height = (orientedHeight * scale).roundToInt().coerceAtLeast(1)
                val page = document.startPage(PdfDocument.PageInfo.Builder(width, height, index + 1).create())
                try {
                    page.canvas.drawColor(Color.WHITE)
                    drawImage(page.canvas, bitmap, width.toFloat(), height.toFloat(), orientation)
                } finally {
                    document.finishPage(page)
                }
                // Do not prematurely recycle the bitmap: the native PDF drawing backend may
                // retain its pixels until the document is written/closed.
            }
            FileOutputStream(destination).use { output ->
                document.writeTo(output)
                output.fd.sync()
            }
        } finally {
            document.close()
        }
        // Reopen the on-disk result using Android's independent PDF renderer to ensure the
        // page count matches every source URI, before publishing or queuing the document.
        val descriptor = ParcelFileDescriptor.open(destination, ParcelFileDescriptor.MODE_READ_ONLY)
        val renderer = try {
            PdfRenderer(descriptor)
        } catch (error: Throwable) {
            descriptor.close()
            throw error
        }
        try {
            check(renderer.pageCount == uris.size) { "Recovered PDF page count does not match source images" }
            return renderer.pageCount
        } finally {
            renderer.close()
        }
    }

    private fun readOrientation(uri: Uri): Int = try {
        openUri(uri).use { input ->
            ExifInterface(input).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
        }
    } catch (_: IOException) {
        // JPEGs without usable EXIF can still be valid images. Decode below validates pixels.
        ExifInterface.ORIENTATION_NORMAL
    }

    private fun drawImage(canvas: Canvas, bitmap: Bitmap, w: Float, h: Float, orientation: Int) {
        // Map three source corners to the correctly oriented PDF page corners. Using a canvas
        // matrix avoids allocating another full-sized bitmap for rotation or reflection.
        val source = floatArrayOf(0f, 0f, bitmap.width.toFloat(), 0f, 0f, bitmap.height.toFloat())
        val target = when (orientation) {
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> floatArrayOf(w, 0f, 0f, 0f, w, h)
            ExifInterface.ORIENTATION_ROTATE_180 -> floatArrayOf(w, h, 0f, h, w, 0f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> floatArrayOf(0f, h, w, h, 0f, 0f)
            ExifInterface.ORIENTATION_TRANSPOSE -> floatArrayOf(0f, 0f, 0f, h, w, 0f)
            ExifInterface.ORIENTATION_ROTATE_90 -> floatArrayOf(w, 0f, w, h, 0f, 0f)
            ExifInterface.ORIENTATION_TRANSVERSE -> floatArrayOf(w, h, w, 0f, 0f, h)
            ExifInterface.ORIENTATION_ROTATE_270 -> floatArrayOf(0f, h, 0f, 0f, w, h)
            else -> floatArrayOf(0f, 0f, w, 0f, 0f, h)
        }
        val matrix = Matrix()
        check(matrix.setPolyToPoly(source, 0, target, 0, 3)) { "Cannot orient recovered image" }
        canvas.drawBitmap(bitmap, matrix, Paint(Paint.FILTER_BITMAP_FLAG))
    }
}
