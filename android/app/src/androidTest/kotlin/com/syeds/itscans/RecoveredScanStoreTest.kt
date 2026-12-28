package com.syeds.itscans

import android.content.Context
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.pdf.PdfDocument
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.ParcelFileDescriptor
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.json.JSONArray
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.io.FileInputStream
import java.util.UUID

@RunWith(AndroidJUnit4::class)
class RecoveredScanStoreTest {
    private lateinit var context: Context
    private lateinit var root: File
    private lateinit var scans: File
    private lateinit var prefs: SharedPreferences
    private lateinit var prefsName: String
    private lateinit var store: RecoveredScanStore
    private val queueKey = "recovered_scans"

    @Before
    fun setUp() {
        context = InstrumentationRegistry.getInstrumentation().targetContext
        root = File(context.cacheDir, "recovered-scan-test-${UUID.randomUUID()}").apply { mkdirs() }
        scans = File(root, "scans")
        prefsName = "recovered_scan_test_${UUID.randomUUID()}"
        prefs = context.getSharedPreferences(prefsName, Context.MODE_PRIVATE)
        store = RecoveredScanStore(scans, prefs, queueKey) { uri -> FileInputStream(File(requireNotNull(uri.path))) }
    }

    @After
    fun tearDown() {
        // Every test uses unique scratch storage/preferences, never actual user scans.
        context.deleteSharedPreferences(prefsName)
        root.deleteRecursively()
    }

    @Test
    fun jpegOnlyFrontBack_reopensBothPagesInOriginalOrder() {
        val front = jpeg("FRONT", Color.RED, 320, 240)
        val back = jpeg("BACK", Color.BLUE, 240, 320)
        val saved = store.persist(null, 0, listOf(Uri.fromFile(front), Uri.fromFile(back)), 123L)

        assertTrue(saved.file.exists())
        assertEquals("pdf", saved.file.extension)
        assertEquals(2, saved.pageCount)
        val queue = JSONArray(prefs.getString(queueKey, "[]"))
        assertEquals(1, queue.length())
        val entry = queue.getJSONObject(0)
        assertEquals(saved.file.absolutePath, entry.getString("filePath"))
        assertEquals(2, entry.getInt("pageCount"))
        assertEquals(123L, entry.getLong("timestamp"))
        // Independently render the actual queued PDF, not just inspect metadata. Each
        // source has a different color and aspect ratio, proving ordering and content.
        val renderer = reopen(File(entry.getString("filePath")))
        try {
            assertEquals(2, renderer.pageCount)
            assertPage(renderer, 0, Color.RED, landscape = true)
            assertPage(renderer, 1, Color.BLUE, landscape = false)
        } finally {
            renderer.close()
        }
        assertTrue(front.exists())
        assertTrue(back.exists())
        assertEquals(listOf(saved.file), scans.listFiles()?.toList())
    }

    @Test
    fun singleJpeg_remainsOriginalJpegWithOnePage() {
        val source = jpeg("FRONT", Color.RED, 320, 240)
        val saved = store.persist(null, 0, listOf(Uri.fromFile(source)))
        assertEquals("jpg", saved.file.extension)
        assertEquals(1, saved.pageCount)
        assertArrayEquals(source.readBytes(), saved.file.readBytes())
        assertEquals(1, JSONArray(prefs.getString(queueKey, "[]")).getJSONObject(0).getInt("pageCount"))
    }

    @Test
    fun existingTwoPagePdf_copiedByteForByteAndPreferredOverImages() {
        val original = File(root, "existing.pdf")
        val pdf = PdfDocument()
        try {
            for ((index, color) in listOf(Color.RED, Color.BLUE).withIndex()) {
                val page = pdf.startPage(PdfDocument.PageInfo.Builder(320, 240, index + 1).create())
                page.canvas.drawColor(color)
                pdf.finishPage(page)
            }
            original.outputStream().use { pdf.writeTo(it) }
        } finally {
            pdf.close()
        }
        val saved = store.persist(Uri.fromFile(original), 2, listOf(Uri.fromFile(File(root, "missing.jpg"))))
        assertEquals(2, saved.pageCount)
        assertEquals("pdf", saved.file.extension)
        assertArrayEquals(original.readBytes(), saved.file.readBytes())
        val renderer = reopen(saved.file)
        try {
            assertEquals(2, renderer.pageCount)
            assertPage(renderer, 0, Color.RED, landscape = true)
            assertPage(renderer, 1, Color.BLUE, landscape = true)
        } finally {
            renderer.close()
        }
    }

    @Test
    fun corruptSecondPage_doesNotPublishPartialPdfOrModifyExistingQueue() {
        val initial = jpeg("PREVIOUS", Color.GREEN, 320, 240)
        val previous = store.persist(null, 0, listOf(Uri.fromFile(initial)))
        val previousQueue = prefs.getString(queueKey, "[]")
        val front = jpeg("FRONT", Color.RED, 320, 240)
        val corrupt = File(root, "BACK.jpg").apply { writeBytes(byteArrayOf(1, 2, 3)) }
        try {
            store.persist(null, 0, listOf(Uri.fromFile(front), Uri.fromFile(corrupt)))
            fail("Recovery must not report success when a source page cannot be decoded")
        } catch (_: Exception) {
            // Both the old queue and complete old file should remain untouched.
        }
        assertEquals(previousQueue, prefs.getString(queueKey, "[]"))
        assertTrue(previous.file.exists())
        assertEquals(listOf(previous.file), scans.listFiles()?.toList())
        assertTrue(front.exists())
        assertTrue(corrupt.exists())
    }

    private fun jpeg(label: String, color: Int, width: Int, height: Int): File {
        val file = File(root, "$label.jpg")
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        try {
            val canvas = Canvas(bitmap)
            canvas.drawColor(color)
            val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                this.color = Color.WHITE
                textSize = 26f
            }
            canvas.drawText(label, 12f, 36f, textPaint)
            file.outputStream().use { assertTrue(bitmap.compress(Bitmap.CompressFormat.JPEG, 97, it)) }
        } finally {
            bitmap.recycle()
        }
        return file
    }

    private fun reopen(file: File): PdfRenderer = PdfRenderer(ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY))

    private fun assertPage(renderer: PdfRenderer, index: Int, expectedColor: Int, landscape: Boolean) {
        val page = renderer.openPage(index)
        try {
            assertEquals(landscape, page.width > page.height)
            val bitmap = Bitmap.createBitmap(page.width, page.height, Bitmap.Config.ARGB_8888)
            try {
                page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                val actual = bitmap.getPixel(bitmap.width * 3 / 4, bitmap.height * 3 / 4)
                // Allow small JPEG and color conversion errors; the fixture colors are distinct.
                assertTrue(kotlin.math.abs(Color.red(actual) - Color.red(expectedColor)) < 35)
                assertTrue(kotlin.math.abs(Color.green(actual) - Color.green(expectedColor)) < 35)
                assertTrue(kotlin.math.abs(Color.blue(actual) - Color.blue(expectedColor)) < 35)
                assertFalse(actual == Color.WHITE)
            } finally {
                bitmap.recycle()
            }
        } finally {
            page.close()
        }
    }
}
