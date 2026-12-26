package app.gamenative.wow.product

import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Test

class GameLanguageTest {
    private fun code(tag: String) = GameLanguage.forDevice(Locale.forLanguageTag(tag)).code

    @Test
    fun chineseVariantsStartInTheirOwnScript() {
        listOf("zh-TW", "zh-HK", "zh-MO", "zh-Hant-HK", "zh-Hant-MO", "zh-Hant").forEach { assertEquals(it, "zhTW", code(it)) }
        listOf("zh-CN", "zh-SG", "zh-Hans-SG", "zh-Hans-HK", "zh").forEach { assertEquals(it, "zhCN", code(it)) }
    }

    @Test
    fun otherVariantsFallBackToTheirLanguage() {
        mapOf(
            "de-AT" to "deDE", "de" to "deDE", "fr-CA" to "frFR", "pt-PT" to "ptBR", "es-AR" to "esMX", "es-US" to "esMX", "es" to "esES", "en-AU" to "enUS",
        ).forEach { (tag, expected) -> assertEquals(tag, expected, code(tag)) }
    }

    @Test
    fun shippedVariantsAndUnshippedLanguagesStayAsBefore() {
        mapOf("de-DE" to "deDE", "en-GB" to "enGB", "es-ES" to "esES", "es-MX" to "esMX", "ko-KR" to "koKR", "pl-PL" to "enUS", "ja-JP" to "enUS")
            .forEach { (tag, expected) -> assertEquals(tag, expected, code(tag)) }
    }
}
