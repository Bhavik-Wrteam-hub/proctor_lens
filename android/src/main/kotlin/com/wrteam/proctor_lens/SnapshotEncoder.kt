package com.wrteam.proctor_lens

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.graphics.Rect
import android.graphics.YuvImage
import java.io.ByteArrayOutputStream
import kotlin.math.max

/** Turns a camera picture into an upright JPEG that is small enough to send. */
internal object SnapshotEncoder {
    fun encode(
        nv21: ByteArray,
        width: Int,
        height: Int,
        rotation: Int,
        isMirrored: Boolean,
        maxSide: Int,
        quality: Int,
    ): ByteArray {
        require(width > 0 && height > 0 && nv21.size >= width * height * 3 / 2) {
            "The picture is not complete"
        }
        val full = ByteArrayOutputStream()
        YuvImage(nv21, ImageFormat.NV21, width, height, null)
            .compressToJpeg(Rect(0, 0, width, height), 95, full)
        val bytes = full.toByteArray()
        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
            ?: error("The picture cannot be read")

        val scale = (maxSide.toFloat() / max(width, height)).coerceAtMost(1f)
        val matrix = Matrix().apply {
            postScale(if (isMirrored) -scale else scale, scale)
            postRotate(rotation.toFloat())
        }
        val upright = Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
        val small = ByteArrayOutputStream()
        upright.compress(Bitmap.CompressFormat.JPEG, quality.coerceIn(1, 100), small)
        if (upright !== bitmap) upright.recycle()
        bitmap.recycle()
        return small.toByteArray()
    }
}
