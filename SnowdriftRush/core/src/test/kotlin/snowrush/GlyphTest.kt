package snowrush

import kotlin.test.Test
import kotlin.test.assertTrue

class GlyphTest {
    private fun data(): FontData = FontData(java.io.File("../android/src/main/assets/font.txt").readText())

    @Test
    fun everyUsedCharacterHasAGlyph() {
        val ui = "SNOWDRIFT RUSH ГОНКА НАЛАШТУВАННЯ РЕКОРДИ ГОНКИ НА СНІГОХОДАХ ЗАВАНТАЖЕННЯ ПОЗИЦІЯ КОЛО ТРЮКИ КРАЩЕ ЧАС ЛАП " +
            "ГАЗ ГАЛЬМО ТУРБО САЛЬТО БОЧКА ПАУЗА ПРОДОВЖИТИ ПОЧАТИ ЗНОВУ ГОЛОВНЕ МЕНЮ ФІНІШ ЩЕ РАЗ СТАРТ ПАДІННЯ " +
            "КЕРУВАННЯ КНОПКИ НАХИЛ ЗВУК УВІМК ВИМК ЯКІСТЬ УЛЬТРА ВИСОКА СЕРЕДНЯ НАЗАД НОВИЙ РЕКОРД ГОНЩИК МІСЦЕ ТОП ГОНОК " +
            "КМ/Г ПЕРЕМОГ ВІДНОВЛЕННЯ НА ТРАСІ 0123456789 .,:+-/%!?'()<>=* ВОВК ЛИСА ЯСЕН КРИГА БУРАН ТИ ПОДВІЙНЕ КОМБО " +
            "ҐЄЇЙЖЦ абвгдеєжзиіїйклмнопрстуфхцчшщьюя"
        val d = data()
        val extra = Achievement.values().joinToString(" ") { it.title + " " + it.desc } + " " +
            Part.values().joinToString(" ") { it.label + " " + it.desc } + " " + SnowGame.HELP.joinToString(" ") { it.first + " " + it.second.joinToString(" ") } + " " + SnowGame.TIPS.joinToString(" ") + " ПІДКАЗКА ЯК ГРАТИ ШВИДКІСТЬ РОЗГІН КЕРОВАНІСТЬ ПОТЯГНИ ПАЛЬЦЕМ ПОВЕРНУТИ НАБЛИЗИТИ ТОРКНИСЬ ДЕТАЛІ + ГАРАЖ ДОСЯГНЕННЯ МОНЕТИ КУПИТИ МАКС РІВЕНЬ ОТРИМАНО"
        val missing = (ui + extra).filter { it != ' ' && d.glyphs[it] == null }.toSet()
        assertTrue(missing.isEmpty(), "missing glyphs: $missing")
        for (n in listOf("white", "round", "arrowL", "arrowR", "pause")) assertTrue(d.icons.containsKey(n), "icon $n")
    }

    @Test
    fun formatsTime() {
        kotlin.test.assertEquals("01:05.50", formatTime(65.5f))
        kotlin.test.assertEquals("--:--.--", formatTime(0f))
    }
}
