package com.pronexsteam.devilmusic.data

import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.text.TextUtils
import androidx.core.content.FileProvider
import androidx.core.content.res.ResourcesCompat
import androidx.core.graphics.ColorUtils
import com.pronexsteam.devilmusic.DevilApp
import com.pronexsteam.devilmusic.R
import com.pronexsteam.devilmusic.core.Track
import com.pronexsteam.devilmusic.core.artistLine
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

/** What the app hands to other apps: a card with a line of the words, a look. */
object Share {
    private fun folder(context: Context) = File(context.cacheDir, "shared").apply { deleteRecursively(); mkdirs() }

    private fun send(context: Context, file: File, kind: String) {
        val place = FileProvider.getUriForFile(context, "${context.packageName}.files", file)
        val send = Intent(Intent.ACTION_SEND).setType(kind).putExtra(Intent.EXTRA_STREAM, place).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        send.clipData = ClipData.newRawUri(null, place)
        context.startActivity(Intent.createChooser(send, null))
    }

    fun look(context: Context, look: Look) {
        DevilApp.scope.launch {
            val name = look.name.filter { it.isLetterOrDigit() || it in " -_" }.trim().ifEmpty { "Devil Music" }
            val file = withContext(Dispatchers.IO) { File(folder(context), "$name.json").apply { writeText(look.file()) } }
            send(context, file, "application/json")
        }
    }

    fun picture(context: Context, picture: Bitmap) {
        DevilApp.scope.launch {
            val file = withContext(Dispatchers.IO) { File(folder(context), "Devil Music.png").apply { outputStream().use { picture.compress(Bitmap.CompressFormat.PNG, 100, it) } } }
            send(context, file, "image/png")
        }
    }

    /** 1080 by 1350: the cover small above, the line large in the middle, all on the cover's own light. */
    fun card(context: Context, line: String, song: Track, cover: Bitmap?, colours: List<Int>, face: Look.Face): Bitmap {
        val wide = 1080; val high = 1350; val edge = 92f
        val card = Bitmap.createBitmap(wide, high, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(card)
        val light = List(3) { deep(colours.getOrNull(it) ?: Color.rgb(46, 42, 52), if (it == 0) 0.36f else 0.26f) }
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG or Paint.DITHER_FLAG)
        paint.shader = LinearGradient(0f, 0f, wide * 0.7f, high.toFloat(), intArrayOf(light[0], light[1], Color.rgb(11, 10, 12)), floatArrayOf(0f, 0.6f, 1f), Shader.TileMode.CLAMP)
        canvas.drawPaint(paint)
        paint.shader = RadialGradient(wide * 0.95f, high * 0.3f, wide * 0.9f, ColorUtils.setAlphaComponent(light[2], 190), ColorUtils.setAlphaComponent(light[2], 0), Shader.TileMode.CLAMP)
        canvas.drawPaint(paint)
        paint.shader = null

        val bold = font(context, face, true); val calm = font(context, face, false)
        val white = Color.rgb(246, 243, 241); val soft = ColorUtils.setAlphaComponent(white, 185)
        val side = 148f
        var left = edge
        if (cover != null) {
            val place = RectF(edge, edge, edge + side, edge + side)
            canvas.save(); canvas.clipPath(Path().apply { addRoundRect(place, 26f, 26f, Path.Direction.CW) }); canvas.drawBitmap(cover, null, place, paint); canvas.restore()
            left += side + 34f
        }
        val room = wide - edge - left
        val title = TextPaint(Paint.ANTI_ALIAS_FLAG).apply { typeface = bold; textSize = 46f; color = white }
        val artist = TextPaint(Paint.ANTI_ALIAS_FLAG).apply { typeface = calm; textSize = 38f; color = soft }
        canvas.drawText(TextUtils.ellipsize(song.title, title, room, TextUtils.TruncateAt.END).toString(), left, edge + side / 2 - 10f, title)
        canvas.drawText(TextUtils.ellipsize(song.artistLine, artist, room, TextUtils.TruncateAt.END).toString(), left, edge + side / 2 + 44f, artist)

        // The line is as large as the place lets it be.
        val top = edge + side + 70f; val foot = high - edge - 90f
        val text = line.trim().take(400)
        val words = TextPaint(Paint.ANTI_ALIAS_FLAG).apply { typeface = bold; color = white }
        var size = 108f
        var laid: StaticLayout
        do {
            words.textSize = size
            laid = StaticLayout.Builder.obtain(text, 0, text.length, words, (wide - edge * 2).toInt()).setLineSpacing(0f, 1.12f).setAlignment(Layout.Alignment.ALIGN_NORMAL).setBreakStrategy(Layout.BREAK_STRATEGY_BALANCED).build()
            size -= 4f
        } while (size > 40f && (laid.height > foot - top || longest(text, words) > wide - edge * 2))
        canvas.save(); canvas.translate(edge, top + (foot - top - laid.height) / 2); laid.draw(canvas); canvas.restore()

        val name = TextPaint(Paint.ANTI_ALIAS_FLAG).apply { typeface = font(context, Look.Face.standard, true); textSize = 36f; color = soft }
        canvas.drawText("Devil Music", edge, high - edge, name)
        return card
    }

    private fun longest(text: String, paint: TextPaint) = text.split(' ', '\n').maxOf { paint.measureText(it) }

    private fun font(context: Context, face: Look.Face, bold: Boolean): Typeface = when (face) {
        Look.Face.standard -> ResourcesCompat.getFont(context, if (bold) R.font.onest_bold else R.font.onest_medium)!!
        Look.Face.rounded -> ResourcesCompat.getFont(context, if (bold) R.font.nunito_bold else R.font.nunito_medium)!!
        Look.Face.serif -> Typeface.create(Typeface.SERIF, if (bold) Typeface.BOLD else Typeface.NORMAL)
        Look.Face.mono -> Typeface.create(Typeface.MONOSPACE, if (bold) Typeface.BOLD else Typeface.NORMAL)
    }

    /** The colour, not lighter than white letters allow. */
    private fun deep(colour: Int, most: Float): Int { val hsl = FloatArray(3); ColorUtils.colorToHSL(colour, hsl); hsl[2] = hsl[2].coerceAtMost(most); return ColorUtils.HSLToColor(hsl) }
}
