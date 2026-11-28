package snowrush

import kotlin.test.Test
import kotlin.test.assertTrue

class GlyphTest {
    @Test
    fun everyUsedCharacterHasAGlyph() {
        // every character that appears in the UI strings must be drawable
        val ui = "SNOWDRIFT RUSH ГОНКА НАЛАШТУВАННЯ РЕКОРДИ ГОНКИ НА СНІГОХОДАХ ЗАВАНТАЖЕННЯ ПОЗИЦІЯ КОЛО ТРЮКИ КРАЩЕ ЧАС ЛАП " +
            "ГАЗ ГАЛЬМО ТУРБО САЛЬТО БОЧКА ПАУЗА ПРОДОВЖИТИ ПОЧАТИ ЗНОВУ ГОЛОВНЕ МЕНЮ ФІНІШ ЩЕ РАЗ СТАРТ ПАДІННЯ " +
            "КЕРУВАННЯ КНОПКИ НАХИЛ ЗВУК УВІМК ВИМК ГРАФІКА ЧІТКА ВІБРАЦІЯ НАЗАД НОВИЙ РЕКОРД ГОНЩИК МІСЦЕ ТОП ГОНОК " +
            "КМ/Г ПЕРЕМОГ ВІДНОВЛЕННЯ НА ТРАСІ 0123456789 .,:+-/%!?'()<>=* ВОВК ЛИСА ЯСЕН КРИГА БУРАН ТИ ПОДВІЙНЕ КОМБО " +
            "ЗАХИСТ ҐЄЇЙЖЦ"
        val missing = ui.uppercase().filter { GlyphData.glyphs[GlyphData.normalize(it)] == null }.toSet()
        assertTrue(missing.isEmpty(), "missing glyphs: $missing")
    }

    @Test
    fun formatsTime() {
        kotlin.test.assertEquals("01:05.50", formatTime(65.5f))
        kotlin.test.assertEquals("--:--.--", formatTime(0f))
    }
}
