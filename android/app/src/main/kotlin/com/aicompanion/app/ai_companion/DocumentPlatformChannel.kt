package com.aicompanion.app.ai_companion

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream

/**
 * Native platform channel handling document selection via Storage Access Framework
 * and scanned PDF page rasterization using hardware-accelerated Android PdfRenderer.
 */
class DocumentPlatformChannel(
    private val context: Context,
    private var activityProvider: (() -> Activity?)? = null
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL_NAME = "com.aicompanion.app/document_engine"
        const val REQUEST_CODE_PICK_PDF = 4101
        const val REQUEST_CODE_PICK_TEXT = 4102
        private const val TAG = "DocumentPlatformChannel"
    }

    private val scope = CoroutineScope(Dispatchers.Main)
    private var pendingPickResult: MethodChannel.Result? = null

    fun register(messenger: BinaryMessenger) {
        val channel = MethodChannel(messenger, CHANNEL_NAME)
        channel.setMethodCallHandler(this)
    }

    fun setActivityProvider(provider: () -> Activity?) {
        activityProvider = provider
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pickPdfDocument" -> {
                val activity = activityProvider?.invoke()
                if (activity == null) {
                    result.error("NO_ACTIVITY", "Host activity is not available", null)
                    return
                }

                pendingPickResult = result
                try {
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "application/pdf"
                    }
                    activity.startActivityForResult(intent, REQUEST_CODE_PICK_PDF)
                } catch (e: Exception) {
                    pendingPickResult = null
                    Log.e(TAG, "Error launching document picker: ${e.message}", e)
                    result.error("PICKER_ERROR", e.message, null)
                }
            }

            "pickTextDocument" -> {
                val activity = activityProvider?.invoke()
                if (activity == null) {
                    result.error("NO_ACTIVITY", "Host activity is not available", null)
                    return
                }

                pendingPickResult = result
                try {
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "text/*"
                        putExtra(
                            Intent.EXTRA_MIME_TYPES,
                            arrayOf("text/plain", "text/markdown", "text/csv", "application/json")
                        )
                    }
                    activity.startActivityForResult(intent, REQUEST_CODE_PICK_TEXT)
                } catch (e: Exception) {
                    pendingPickResult = null
                    Log.e(TAG, "Error launching text document picker: ${e.message}", e)
                    result.error("PICKER_ERROR", e.message, null)
                }
            }

            "renderPdfPage" -> {
                val pdfPath = call.argument<String>("pdfPath") ?: ""
                val pageIndex = call.argument<Int>("pageIndex") ?: 0
                val maxDimension = call.argument<Int>("maxDimension") ?: 1024

                scope.launch {
                    val res = renderPageAsync(pdfPath, pageIndex, maxDimension)
                    if (res.containsKey("error")) {
                        result.error(
                            res["errorCode"]?.toString() ?: "RENDER_ERROR",
                            res["error"]?.toString(),
                            null
                        )
                    } else {
                        result.success(res)
                    }
                }
            }

            "getPdfPageCount" -> {
                val pdfPath = call.argument<String>("pdfPath") ?: ""
                scope.launch {
                    val count = getPageCountAsync(pdfPath)
                    result.success(count)
                }
            }

            "clearDocumentCache" -> {
                val docsDir = File(context.cacheDir, "documents")
                if (docsDir.exists()) {
                    docsDir.deleteRecursively()
                    docsDir.mkdirs()
                }
                result.success(true)
            }

            else -> result.notImplemented()
        }
    }

    fun handleActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_CODE_PICK_PDF && requestCode != REQUEST_CODE_PICK_TEXT) {
            return false
        }

        val currentResult = pendingPickResult
        pendingPickResult = null

        if (currentResult == null) return true

        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            currentResult.success(null)
            return true
        }

        val uri: Uri = data.data!!
        scope.launch {
            try {
                val pickedData = withContext(Dispatchers.IO) {
                    var displayName = "document_${System.currentTimeMillis()}.pdf"
                    var sizeBytes = 0L

                    try {
                        context.contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                            if (cursor.moveToFirst()) {
                                val nameIdx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                                if (nameIdx >= 0) displayName = cursor.getString(nameIdx)
                                val sizeIdx = cursor.getColumnIndex(OpenableColumns.SIZE)
                                if (sizeIdx >= 0) sizeBytes = cursor.getLong(sizeIdx)
                            }
                        }
                    } catch (e: Exception) {
                        Log.w(TAG, "Could not resolve metadata for URI: ${e.message}")
                    }

                    val docsDir = File(context.cacheDir, "documents").apply { if (!exists()) mkdirs() }
                    val sanitizedName = displayName.replace("[^a-zA-Z0-9._-]".toRegex(), "_")
                    val destFile = File(docsDir, "picked_${System.currentTimeMillis()}_$sanitizedName")

                    context.contentResolver.openInputStream(uri)?.use { input ->
                        FileOutputStream(destFile).use { output ->
                            input.copyTo(output)
                        }
                    }

                    val finalSize = if (sizeBytes > 0) sizeBytes else destFile.length()

                    mapOf(
                        "path" to destFile.absolutePath,
                        "name" to displayName,
                        "size" to finalSize
                    )
                }
                currentResult.success(pickedData)
            } catch (e: Exception) {
                Log.e(TAG, "Failed to copy picked PDF: ${e.message}", e)
                currentResult.error("COPY_ERROR", "Failed to load document: ${e.message}", null)
            }
        }
        return true
    }

    private suspend fun renderPageAsync(
        pdfPath: String,
        pageIndex: Int,
        maxDimension: Int
    ): Map<String, Any> = withContext(Dispatchers.IO) {
        val file = File(pdfPath)
        if (!file.exists()) {
            return@withContext mapOf(
                "errorCode" to "FILE_NOT_FOUND",
                "error" to "PDF file does not exist: $pdfPath"
            )
        }

        var pfd: ParcelFileDescriptor? = null
        var renderer: PdfRenderer? = null
        var page: PdfRenderer.Page? = null
        try {
            pfd = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
            try {
                renderer = PdfRenderer(pfd)
            } catch (sec: SecurityException) {
                return@withContext mapOf(
                    "errorCode" to "PASSWORD_PROTECTED",
                    "error" to "This PDF is password protected. Please provide an unencrypted document."
                )
            }

            val pageCount = renderer.pageCount
            if (pageIndex < 0 || pageIndex >= pageCount) {
                return@withContext mapOf(
                    "errorCode" to "INVALID_PAGE",
                    "error" to "Requested page index $pageIndex is out of range (total pages: $pageCount)"
                )
            }

            page = renderer.openPage(pageIndex)
            val origW = page.width
            val origH = page.height

            val scale = minOf(
                maxDimension.toFloat() / origW.coerceAtLeast(1),
                maxDimension.toFloat() / origH.coerceAtLeast(1)
            ).coerceAtMost(2.0f)

            val targetW = (origW * scale).toInt().coerceAtLeast(1)
            val targetH = (origH * scale).toInt().coerceAtLeast(1)

            val bitmap = Bitmap.createBitmap(targetW, targetH, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            canvas.drawColor(Color.WHITE)

            page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)

            val docsDir = File(context.cacheDir, "documents").apply { if (!exists()) mkdirs() }
            val outFile = File(docsDir, "scanned_p${pageIndex + 1}_${System.currentTimeMillis()}.jpg")

            FileOutputStream(outFile).use { out ->
                bitmap.compress(Bitmap.CompressFormat.JPEG, 85, out)
            }
            bitmap.recycle()

            Log.i(TAG, "Rendered PDF page ${pageIndex + 1}/$pageCount -> ${outFile.name} (${targetW}x${targetH})")

            mapOf(
                "imagePath" to outFile.absolutePath,
                "width" to targetW,
                "height" to targetH,
                "pageNumber" to (pageIndex + 1),
                "pageCount" to pageCount
            )
        } catch (e: Exception) {
            Log.e(TAG, "Error rendering PDF page $pageIndex: ${e.message}", e)
            mapOf(
                "errorCode" to "RENDER_FAILED",
                "error" to (e.message ?: "Failed to render PDF page")
            )
        } finally {
            page?.close()
            renderer?.close()
            pfd?.close()
        }
    }

    private suspend fun getPageCountAsync(pdfPath: String): Int = withContext(Dispatchers.IO) {
        val file = File(pdfPath)
        if (!file.exists()) return@withContext 0
        var pfd: ParcelFileDescriptor? = null
        var renderer: PdfRenderer? = null
        try {
            pfd = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
            renderer = PdfRenderer(pfd)
            renderer.pageCount
        } catch (e: Exception) {
            Log.w(TAG, "Could not open PDF with PdfRenderer: ${e.message}")
            0
        } finally {
            renderer?.close()
            pfd?.close()
        }
    }
}
