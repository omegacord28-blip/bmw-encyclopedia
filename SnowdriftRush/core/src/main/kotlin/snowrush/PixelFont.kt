package snowrush

import com.badlogic.gdx.Gdx
import com.badlogic.gdx.graphics.Color
import com.badlogic.gdx.graphics.Texture
import com.badlogic.gdx.graphics.g2d.NinePatch
import com.badlogic.gdx.graphics.g2d.SpriteBatch
import com.badlogic.gdx.graphics.g2d.TextureRegion
import com.badlogic.gdx.utils.Disposable

/** Parsed `font.txt` metrics (pure data, unit-testable). */
class FontData(text: String) {
    class Glyph(val x: Int, val y: Int, val w: Int, val h: Int, val xoff: Float, val yoff: Float, val adv: Float)
    class Icon(val x: Int, val y: Int, val w: Int, val h: Int)

    val glyphs = HashMap<Char, Glyph>()
    val icons = HashMap<String, Icon>()
    var px = 96f
    var cap = 70f

    init {
        for (line in text.lines()) {
            val p = line.trim().split(" ")
            when (p[0]) {
                "m" -> { px = p[1].toFloat(); cap = p[2].toFloat() }
                "g" -> glyphs[p[1].toInt().toChar()] = Glyph(p[2].toInt(), p[3].toInt(), p[4].toInt(), p[5].toInt(), p[6].toFloat(), p[7].toFloat(), p[8].toFloat())
                "i" -> icons[p[1]] = Icon(p[2].toInt(), p[3].toInt(), p[4].toInt(), p[5].toInt())
            }
        }
    }
}

/**
 * Smooth antialiased UI font (Inter Bold, pre-rendered into an atlas, Latin + Ukrainian) with icons and
 * rounded panels. The old pixel-font API is kept: `scale` is such that capital letters are 7 * scale px tall.
 */
class PixelFont : Disposable {
    private lateinit var data: FontData
    private lateinit var texture: Texture
    private val regions = HashMap<Char, TextureRegion>()
    private val iconRegions = HashMap<String, TextureRegion>()
    private lateinit var white: TextureRegion
    private lateinit var patch: NinePatch

    fun build() {
        data = FontData(Gdx.files.internal("font.txt").readString("UTF-8"))
        texture = Texture(Gdx.files.internal("font.png"), true)
        texture.setFilter(Texture.TextureFilter.MipMapLinearLinear, Texture.TextureFilter.Linear)
        for ((c, g) in data.glyphs) if (g.w > 0) regions[c] = TextureRegion(texture, g.x, g.y, g.w, g.h)
        for ((n, i) in data.icons) iconRegions[n] = TextureRegion(texture, i.x, i.y, i.w, i.h)
        val wr = data.icons.getValue("white")
        white = TextureRegion(texture, wr.x + 4, wr.y + 4, 8, 8)
        val r = data.icons.getValue("round")
        patch = NinePatch(TextureRegion(texture, r.x, r.y, r.w, r.h), 24, 24, 24, 24)
    }

    private fun unit(scale: Float) = 7f * scale / data.cap

    private fun glyph(c: Char): FontData.Glyph? = data.glyphs[c] ?: data.glyphs['?']

    fun width(text: String, scale: Float): Float {
        val u = unit(scale)
        var w = 0f
        for (c in text) w += (glyph(c)?.adv ?: 0f) * u
        return w
    }

    fun height(scale: Float) = 7f * scale

    /** Draws with the baseline-left corner of the text at (x, y). */
    fun draw(batch: SpriteBatch, text: String, x: Float, y: Float, scale: Float, color: Color) {
        batch.setColor(color)
        val u = unit(scale)
        var cx = x
        for (c in text) {
            val g = glyph(c) ?: continue
            val r = regions[if (data.glyphs.containsKey(c)) c else '?']
            if (r != null) batch.draw(r, cx + g.xoff * u, y + g.yoff * u, g.w * u, g.h * u)
            cx += g.adv * u
        }
    }

    fun drawCentered(batch: SpriteBatch, text: String, cx: Float, y: Float, scale: Float, color: Color) =
        draw(batch, text, cx - width(text, scale) / 2f, y, scale, color)

    fun drawRight(batch: SpriteBatch, text: String, rx: Float, y: Float, scale: Float, color: Color) =
        draw(batch, text, rx - width(text, scale), y, scale, color)

    /** Text with a soft dark drop shadow, for readability on top of the 3D view. */
    fun drawShadow(batch: SpriteBatch, text: String, x: Float, y: Float, scale: Float, color: Color) {
        val o = max(1f, scale * 0.7f)
        draw(batch, text, x + o, y - o, scale, SHADOW)
        draw(batch, text, x, y, scale, color)
    }

    fun rect(batch: SpriteBatch, x: Float, y: Float, w: Float, h: Float, color: Color) {
        batch.setColor(color)
        batch.draw(white, x, y, w, h)
    }

    /** Rounded panel with corner radius [r] px. */
    fun round(batch: SpriteBatch, x: Float, y: Float, w: Float, h: Float, r: Float, color: Color) {
        val rr = minOf(r, w / 2f, h / 2f)
        patch.setColor(color)
        batch.setColor(1f, 1f, 1f, 1f)   // NinePatch multiplies by the batch colour
        patch.leftWidth = rr; patch.rightWidth = rr; patch.topHeight = rr; patch.bottomHeight = rr
        patch.draw(batch, x, y, w, h)
    }

    /** Icon (arrowL, arrowR, pause, circle) centred at (cx, cy). */
    fun icon(batch: SpriteBatch, name: String, cx: Float, cy: Float, size: Float, color: Color) {
        val r = iconRegions[name] ?: return
        batch.setColor(color)
        batch.draw(r, cx - size / 2f, cy - size / 2f, size, size)
    }

    override fun dispose() { texture.dispose() }

    private fun max(a: Float, b: Float) = if (a > b) a else b

    companion object {
        val SHADOW = Color(0f, 0.02f, 0.08f, 0.6f)
    }
}
