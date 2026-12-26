package app.gamenative.utils

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AppUpdaterTest {

    @Test
    fun isNewer_higherPatch_returnsTrue() {
        assertTrue(AppUpdater.isNewer("v2.1.3", "2.1.2"))
    }

    @Test
    fun isNewer_higherMinor_returnsTrue() {
        assertTrue(AppUpdater.isNewer("2.2.0", "2.1.2"))
    }

    @Test
    fun isNewer_higherMajor_returnsTrue() {
        assertTrue(AppUpdater.isNewer("v3.0.0", "2.1.2"))
    }

    @Test
    fun isNewer_betaBuilds() {
        assertTrue(AppUpdater.isNewer("v0.0.1-beta.2", "0.0.1-beta.1"))
        assertFalse(AppUpdater.isNewer("v0.0.1-beta.1", "0.0.1-beta.1"))
        assertTrue(AppUpdater.isNewer("v0.0.1", "0.0.1-beta.3"))
        assertTrue(AppUpdater.isNewer("v0.0.2-beta.1", "0.0.1"))
    }

    @Test
    fun isNewer_betaSubversions_compareEveryNumber() {
        val ordered = listOf("3", "4", "4.1", "4.2", "4.10", "5").map { "0.0.1-beta.$it" }
        ordered.zipWithNext().forEach { (older, newer) ->
            assertTrue("$newer > $older", AppUpdater.isNewer("v$newer", older))
            assertFalse("$older > $newer", AppUpdater.isNewer("v$older", newer))
        }
        assertFalse(AppUpdater.isNewer("v0.0.1-beta.4.0", "0.0.1-beta.4"))
        assertTrue(AppUpdater.isNewer("v0.0.1", "0.0.1-beta.4.1+401"))
    }

    @Test
    fun isNewer_beta5_afterEveryBeta4() {
        assertTrue(AppUpdater.isNewer("v0.0.1-beta.5+500", "0.0.1-beta.4.5"))
        assertFalse(AppUpdater.isNewer("v0.0.1-beta.5+500", "0.0.1-beta.5"))
        assertFalse(AppUpdater.isNewer("v0.0.1-beta.4.5+405", "0.0.1-beta.5"))
        assertTrue(beta3IsNewer("v0.0.1-beta.5+500", "0.0.1-beta.3"))

        val json = """{"tag_name":"v0.0.1-beta.5+500","assets":[{"name":"ForeverGo-v0.0.1-beta.5+500.apk","browser_download_url":"https://example.com/a.apk"}]}"""
        assertEquals("0.0.1-beta.5", AppUpdater.parseRelease(json, "0.0.1-beta.4.5")?.version)
        assertEquals(null, AppUpdater.parseRelease(json, "0.0.1-beta.5"))
    }

    @Test
    fun isNewer_everyPublishedRelease_seesEveryLaterOne() {
        val tags = listOf(
            "v0.0.1-beta.4.1+401", "v0.0.1-beta.4.2+402", "v0.0.1-beta.4.3+403", "v0.0.1-beta.4.4+404", "v0.0.1-beta.4.5+405",
            "v0.0.1-beta.5+500", "v0.0.1-beta.5.5+505",
        )
        // release.yml: versionName is the tag without the v and the +digits.
        val versions = tags.map { it.removePrefix("v").substringBefore('+') }
        tags.forEachIndexed { t, tag ->
            versions.forEachIndexed { v, version -> assertEquals("$tag offered to $version", t > v, AppUpdater.isNewer(tag, version)) }
            (1..3).forEach { assertTrue("$tag offered to beta $it", beta3IsNewer(tag, "0.0.1-beta.$it")) }
        }
    }

    @Test
    fun isTestBuild_onlyDevVersions() {
        assertTrue(AppUpdater.isTestBuild("0.0.1-beta.4-test.3-dev"))
        assertFalse(AppUpdater.isTestBuild("0.0.1-beta.5"))
    }

    @Test
    fun isNewer_buildMetadataIsIgnored() {
        assertFalse(AppUpdater.isNewer("v0.0.1-beta.4.1+401", "0.0.1-beta.4.1"))
        assertFalse(AppUpdater.isNewer("v0.0.1-beta.4.1", "0.0.1-beta.4.1+401"))
        assertTrue(AppUpdater.isNewer("v0.0.1-beta.4.2+402", "0.0.1-beta.4.1+401"))
        assertTrue(AppUpdater.isNewer("v0.0.1-beta.5", "0.0.1-beta.4.1+401"))
        assertFalse(AppUpdater.isNewer("v0.0.1+401", "0.0.1"))
    }

    @Test
    fun parseRelease_hidesBuildMetadataFromTheVersion() {
        val json = """{"tag_name":"v0.0.1-beta.4.1+401","assets":[{"name":"ForeverGo-v0.0.1-beta.4.1+401.apk","browser_download_url":"https://example.com/a.apk"}]}"""
        assertEquals("0.0.1-beta.4.1", AppUpdater.parseRelease(json, "0.0.1-beta.4")?.version)
    }

    @Test
    fun isNewer_devBuild_isNeverOffered() {
        listOf("0.0.1-beta.4-dev", "0.0.1-beta.3-alpha.3-dev", "0.0.1-beta.4.1+401-dev").forEach {
            assertFalse(AppUpdater.isNewer("v0.0.1-beta.4.2+402", it))
            assertFalse(AppUpdater.isNewer("v0.0.1-beta.5", it))
            assertFalse(AppUpdater.isNewer("v0.0.1", it))
        }
    }

    // The comparison beta 1-3 shipped with and keep forever.
    private fun beta3IsNewer(latest: String, current: String): Boolean {
        fun parse(v: String): Triple<List<Int>, Boolean, Long?> {
            val body = v.trimStart('v', 'V')
            val cut = body.indexOfAny(charArrayOf('-', '_', '+'))
            val core = (if (cut < 0) body else body.take(cut)).split('.').mapNotNull { it.toIntOrNull() }
            if (cut < 0) return Triple(core, true, null)
            return Triple(core, false, body.substring(cut + 1).takeLastWhile { it.isDigit() }.toLongOrNull())
        }

        val (lCore, lRelease, lBuild) = parse(latest)
        val (cCore, cRelease, cBuild) = parse(current)
        for (i in 0 until maxOf(lCore.size, cCore.size)) {
            val lv = lCore.getOrElse(i) { 0 }
            val cv = cCore.getOrElse(i) { 0 }
            if (lv != cv) return lv > cv
        }
        if (lRelease != cRelease) return lRelease
        val latestBuild = lBuild ?: return false
        val currentBuild = cBuild ?: return false
        return latestBuild > currentBuild
    }

    @Test
    fun beta1To3_acceptBeta4AndItsSubversions() {
        (1..3).forEach {
            assertTrue(beta3IsNewer("v0.0.1-beta.4", "0.0.1-beta.$it"))
            assertTrue(beta3IsNewer("v0.0.1-beta.4.1+401", "0.0.1-beta.$it"))
        }
    }

    @Test
    fun isNewer_sameVersion_returnsFalse() {
        assertFalse(AppUpdater.isNewer("v2.1.2", "2.1.2"))
        assertFalse(AppUpdater.isNewer("2.1.2", "2.1.2"))
    }

    @Test
    fun isNewer_olderVersion_returnsFalse() {
        assertFalse(AppUpdater.isNewer("v2.1.1", "2.1.2"))
        assertFalse(AppUpdater.isNewer("1.9.9", "2.1.2"))
    }

    @Test
    fun isNewer_extraSegments_comparesCorrectly() {
        assertTrue(AppUpdater.isNewer("v2.1.2.1", "2.1.2"))
        assertFalse(AppUpdater.isNewer("2.1", "2.1.2"))
    }

    @Test
    fun isNewer_handlesPrereleaseSuffix() {
        assertFalse(AppUpdater.isNewer("v2.1.2-beta1", "2.1.2"))
        assertTrue(AppUpdater.isNewer("v2.1.3-rc1", "2.1.2"))
    }

    @Test
    fun isNewer_forevergoBuild_higherSuffixIsNewer() {
        assertTrue(AppUpdater.isNewer("1.5.0-forevergo.55", "1.5.0-forevergo.54"))
        assertFalse(AppUpdater.isNewer("1.5.0-forevergo.54", "1.5.0-forevergo.55"))
    }

    @Test
    fun isNewer_plainRelease_beatsSuffixedBuild() {
        assertTrue(AppUpdater.isNewer("1.5.0", "1.5.0-forevergo.55"))
        assertFalse(AppUpdater.isNewer("1.5.0-forevergo.55", "1.5.0"))
    }

    @Test
    fun isNewer_higherCore_beatsLowerCoreWithSuffix() {
        assertTrue(AppUpdater.isNewer("1.5.1-forevergo.1", "1.5.0"))
        assertFalse(AppUpdater.isNewer("1.5.0", "1.5.1-forevergo.1"))
    }

    @Test
    fun isNewer_equalForevergoBuild_returnsFalse() {
        assertFalse(AppUpdater.isNewer("1.5.0-forevergo.55", "1.5.0-forevergo.55"))
        assertFalse(AppUpdater.isNewer("v1.5.0-forevergo.55", "1.5.0-forevergo.55"))
    }

    @Test
    fun isNewer_vPrefixedTags_followSameRules() {
        assertTrue(AppUpdater.isNewer("v1.5.0-forevergo.55", "v1.5.0-forevergo.54"))
        assertTrue(AppUpdater.isNewer("v1.5.0", "v1.5.0-forevergo.55"))
        assertTrue(AppUpdater.isNewer("v1.5.1-forevergo.1", "v1.5.0"))
        assertFalse(AppUpdater.isNewer("v1.5.0-forevergo.54", "V1.5.0-forevergo.55"))
    }

    @Test
    fun parseRelease_validNewReleaseWithApk_parsesSuccessfully() {
        val json = """
            {
                "tag_name": "v2.1.3",
                "name": "WoW Forever v2.1.3",
                "body": "Bug fixes and improvements",
                "assets": [
                    {
                        "name": "WoW-Forever.apk",
                        "browser_download_url": "https://github.com/jaredgei/wow-forever-android/releases/download/v2.1.3/WoW-Forever.apk",
                        "size": 160000000
                    }
                ]
            }
        """.trimIndent()

        val release = AppUpdater.parseRelease(json, "2.1.2")

        assertNotNull(release)
        assertEquals("2.1.3", release?.version)
        assertEquals("WoW Forever v2.1.3", release?.name)
        assertEquals("Bug fixes and improvements", release?.notes)
        assertEquals("https://github.com/jaredgei/wow-forever-android/releases/download/v2.1.3/WoW-Forever.apk", release?.downloadUrl)
        assertEquals(160000000L, release?.sizeBytes)
    }

    @Test
    fun parseRelease_sameOrOlderVersion_returnsNull() {
        val json = """
            {
                "tag_name": "v2.1.2",
                "name": "WoW Forever v2.1.2",
                "body": "Existing release",
                "assets": [
                    {
                        "name": "WoW-Forever.apk",
                        "browser_download_url": "https://github.com/jaredgei/wow-forever-android/releases/download/v2.1.2/WoW-Forever.apk",
                        "size": 160000000
                    }
                ]
            }
        """.trimIndent()

        assertNull(AppUpdater.parseRelease(json, "2.1.2"))
    }

    @Test
    fun parseRelease_noApkAsset_returnsNull() {
        val json = """
            {
                "tag_name": "v2.1.3",
                "name": "WoW Forever v2.1.3",
                "body": "Source only release",
                "assets": [
                    {
                        "name": "source.tar.gz",
                        "browser_download_url": "https://example.com/source.tar.gz",
                        "size": 5000
                    }
                ]
            }
        """.trimIndent()

        assertNull(AppUpdater.parseRelease(json, "2.1.2"))
    }

    @Test
    fun parseRelease_invalidJson_returnsNull() {
        assertNull(AppUpdater.parseRelease("not-json", "2.1.2"))
    }

    @Test
    fun fallbackApkName_matchesReleaseAsset() {
        assertEquals("ForeverGo-v0.0.1-beta.1.apk", AppUpdater.fallbackApkName("v0.0.1-beta.1"))
    }

    @Test
    fun tagFromLatestRedirect_readsTag() {
        assertEquals("v1.0.8", AppUpdater.tagFromLatestRedirect("https://github.com/YoruDev-Ryland/WoWForeverywhere/releases/tag/v1.0.8"))
    }

    @Test
    fun tagFromLatestRedirect_noTag_returnsNull() {
        assertNull(AppUpdater.tagFromLatestRedirect("https://github.com/YoruDev-Ryland/WoWForeverywhere/releases"))
        assertNull(AppUpdater.tagFromLatestRedirect(null))
    }
}
