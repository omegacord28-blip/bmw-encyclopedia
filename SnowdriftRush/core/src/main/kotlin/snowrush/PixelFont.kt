package snowrush

import com.badlogic.gdx.graphics.Color
import com.badlogic.gdx.graphics.Pixmap
import com.badlogic.gdx.graphics.Texture
import com.badlogic.gdx.graphics.g2d.SpriteBatch
import com.badlogic.gdx.graphics.g2d.TextureRegion
import com.badlogic.gdx.utils.Disposable

/** Data for the 5x7 pixel font (Latin, digits, Ukrainian capitals). Pure data, no GL: unit-testable. */
object GlyphData {
    private const val RAW = """
A 01110 10001 10001 11111 10001 10001 10001
B 11110 10001 10001 11110 10001 10001 11110
C 01110 10001 10000 10000 10000 10001 01110
D 11110 10001 10001 10001 10001 10001 11110
E 11111 10000 10000 11110 10000 10000 11111
F 11111 10000 10000 11110 10000 10000 10000
G 01110 10001 10000 10111 10001 10001 01111
H 10001 10001 10001 11111 10001 10001 10001
I 01110 00100 00100 00100 00100 00100 01110
J 00111 00010 00010 00010 00010 10010 01100
K 10001 10010 10100 11000 10100 10010 10001
L 10000 10000 10000 10000 10000 10000 11111
M 10001 11011 10101 10101 10001 10001 10001
N 10001 11001 10101 10011 10001 10001 10001
O 01110 10001 10001 10001 10001 10001 01110
P 11110 10001 10001 11110 10000 10000 10000
Q 01110 10001 10001 10001 10101 10010 01101
R 11110 10001 10001 11110 10100 10010 10001
S 01111 10000 10000 01110 00001 00001 11110
T 11111 00100 00100 00100 00100 00100 00100
U 10001 10001 10001 10001 10001 10001 01110
V 10001 10001 10001 10001 10001 01010 00100
W 10001 10001 10001 10101 10101 11011 10001
X 10001 10001 01010 00100 01010 10001 10001
Y 10001 10001 01010 00100 00100 00100 00100
Z 11111 00001 00010 00100 01000 10000 11111
0 01110 10001 10011 10101 11001 10001 01110
1 00100 01100 00100 00100 00100 00100 01110
2 01110 10001 00001 00010 00100 01000 11111
3 11110 00001 00001 01110 00001 00001 11110
4 00010 00110 01010 10010 11111 00010 00010
5 11111 10000 11110 00001 00001 10001 01110
6 00110 01000 10000 11110 10001 10001 01110
7 11111 00001 00010 00100 01000 01000 01000
8 01110 10001 10001 01110 10001 10001 01110
9 01110 10001 10001 01111 00001 00010 01100
. 00000 00000 00000 00000 00000 01100 01100
, 00000 00000 00000 00000 01100 00100 01000
: 00000 01100 01100 00000 01100 01100 00000
- 00000 00000 00000 11111 00000 00000 00000
+ 00000 00100 00100 11111 00100 00100 00000
/ 00001 00010 00010 00100 01000 01000 10000
% 11001 11010 00010 00100 01000 01011 10011
! 00100 00100 00100 00100 00100 00000 00100
? 01110 10001 00001 00010 00100 00000 00100
' 00100 00100 01000 00000 00000 00000 00000
( 00010 00100 01000 01000 01000 00100 00010
) 01000 00100 00010 00010 00010 00100 01000
< 00010 00100 01000 10000 01000 00100 00010
> 01000 00100 00010 00001 00010 00100 01000
= 00000 00000 11111 00000 11111 00000 00000
* 00000 10101 01110 11111 01110 10101 00000
Б 11111 10000 10000 11110 10001 10001 11110
Г 11111 10000 10000 10000 10000 10000 10000
Ґ 00001 11111 10000 10000 10000 10000 10000
Д 00110 01010 01010 01010 01010 11111 10001
Є 01110 10001 10000 11110 10000 10001 01110
Ж 10101 10101 10101 01110 10101 10101 10101
З 11110 00001 00001 01110 00001 00001 11110
И 10001 10001 10011 10101 11001 10001 10001
Ї 01010 00000 01110 00100 00100 00100 01110
Й 01010 10001 10011 10101 11001 10001 10001
Л 00111 01001 01001 01001 01001 01001 10001
П 11111 10001 10001 10001 10001 10001 10001
Ф 00100 01110 10101 10101 10101 01110 00100
Ц 10010 10010 10010 10010 10010 11111 00001
Ч 10001 10001 10001 01111 00001 00001 00001
Ш 10101 10101 10101 10101 10101 10101 11111
Щ 10101 10101 10101 10101 10101 11111 00001
Ь 10000 10000 10000 11110 10001 10001 11110
Ю 10010 10101 10101 11101 10101 10101 10010
Я 01111 10001 10001 01111 00101 01001 10001
"""

    /** Cyrillic capitals that look exactly like a Latin glyph reuse it. */
    private const val ALIAS_FROM = "АВЕІКМНОРСТХУ"
    private const val ALIAS_TO = "ABEIKMHOPCTXY"

    val glyphs: Map<Char, IntArray> by lazy {
        val map = HashMap<Char, IntArray>()
        for (line in RAW.trim().lines()) {
            val parts = line.trim().split(" ")
            if (parts.size != 8) continue
            map[parts[0][0]] = IntArray(7) { parts[it + 1].toInt(2) }
        }
        for (i in ALIAS_FROM.indices) map[ALIAS_FROM[i]] = map.getValue(ALIAS_TO[i])
        map[' '] = IntArray(7)
        map
    }

    fun normalize(c: Char): Char = c.uppercaseChar()
}

/** Procedural bitmap font: builds its own texture, so the game needs no asset files. */
class PixelFont : Disposable {
    private val regions = HashMap<Char, TextureRegion>()
    private lateinit var texture: Texture
    private var atlas: Pixmap? = null
    private lateinit var whitePixel: TextureRegion

    fun build() {
        val chars = GlyphData.glyphs.keys.toList()
        val cols = 16
        val rows = (chars.size + cols) / cols + 1
        val pm = Pixmap(cols * 6, rows * 8, Pixmap.Format.RGBA8888)
        pm.setColor(0f, 0f, 0f, 0f); pm.fill()
        pm.setColor(Color.WHITE)
        for ((i, ch) in chars.withIndex()) {
            val cx = (i % cols) * 6; val cy = (i / cols) * 8
            val g = GlyphData.glyphs.getValue(ch)
            for (r in 0 until 7) for (c in 0 until 5) if ((g[r] shr (4 - c)) and 1 == 1) pm.drawPixel(cx + c, cy + r)
        }
        // a solid white pixel in the last cell for rectangles
        val wx = (cols - 1) * 6; val wy = (rows - 1) * 8
        for (yy in 0 until 4) for (xx in 0 until 4) pm.drawPixel(wx + xx, wy + yy)
        // managed texture: libGDX re-uploads the pixmap if the Android GL context is lost
        atlas = pm
        texture = Texture(com.badlogic.gdx.graphics.glutils.PixmapTextureData(pm, null, false, false, true))
        texture.setFilter(Texture.TextureFilter.Nearest, Texture.TextureFilter.Nearest)
        for ((i, ch) in chars.withIndex()) regions[ch] = TextureRegion(texture, (i % cols) * 6, (i / cols) * 8, 5, 7)
        whitePixel = TextureRegion(texture, wx + 1, wy + 1, 2, 2)
    }

    fun width(text: String, scale: Float) = text.length * 6f * scale - scale
    fun height(scale: Float) = 7f * scale

    /** Draws with the lower-left corner of the text at (x, y). */
    fun draw(batch: SpriteBatch, text: String, x: Float, y: Float, scale: Float, color: Color) {
        batch.setColor(color)
        var cx = x
        for (ch in text) {
            val r = regions[GlyphData.normalize(ch)]
            if (r != null && ch != ' ') batch.draw(r, cx, y, 5f * scale, 7f * scale)
            cx += 6f * scale
        }
    }

    fun drawCentered(batch: SpriteBatch, text: String, cx: Float, y: Float, scale: Float, color: Color) =
        draw(batch, text, cx - width(text, scale) / 2f, y, scale, color)

    fun drawRight(batch: SpriteBatch, text: String, rx: Float, y: Float, scale: Float, color: Color) =
        draw(batch, text, rx - width(text, scale), y, scale, color)

    /** Text with a dark drop shadow, for readability on top of the 3D view. */
    fun drawShadow(batch: SpriteBatch, text: String, x: Float, y: Float, scale: Float, color: Color) {
        draw(batch, text, x + scale, y - scale, scale, SHADOW)
        draw(batch, text, x, y, scale, color)
    }

    fun rect(batch: SpriteBatch, x: Float, y: Float, w: Float, h: Float, color: Color) {
        batch.setColor(color)
        batch.draw(whitePixel, x, y, w, h)
    }

    override fun dispose() { texture.dispose(); atlas?.dispose(); atlas = null }

    companion object {
        val SHADOW = Color(0f, 0f, 0.05f, 0.75f)
    }
}
