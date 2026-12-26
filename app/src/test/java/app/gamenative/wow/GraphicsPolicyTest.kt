package app.gamenative.wow

import app.gamenative.ui.screen.wow.DXVK_CACHED
import app.gamenative.ui.screen.wow.DXVK_PATCHED
import app.gamenative.ui.screen.wow.DXVK_STANDARD
import app.gamenative.ui.screen.wow.GpuProfile
import app.gamenative.ui.screen.wow.dxwrapperConfig
import app.gamenative.ui.screen.wow.graphicsDriverConfig
import app.gamenative.ui.screen.wow.graphicsEnvironment
import com.winlator.core.KeyValueSet
import com.winlator.core.envvars.EnvVars
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class GraphicsPolicyTest {
    @get:Rule val temp = TemporaryFolder()

    /** Adrenos without a profile of their own, by the label they should get. */
    private val otherAdreno = mapOf("Adreno" to "Adreno", "Adreno 710" to "Adreno (TM) 710", "Adreno 720" to "Adreno (TM) 720",
        "Adreno 732" to "Adreno (TM) 732").mapValues { GpuProfile.forRenderer(it.value, 34) }
    private val adreno = listOf(GpuProfile.ADRENO_722, GpuProfile.ADRENO_740, GpuProfile.ADRENO_750, GpuProfile.ADRENO_8XX,
        GpuProfile.ADRENO_830, GpuProfile.ADRENO_840, GpuProfile.ADRENO_85X, GpuProfile.QUEST) + otherAdreno.values
    private val panVkMali = GpuProfile.forRenderer("Mali-G715 MC7", 34)
    private val oldMali = GpuProfile.forRenderer("Mali-G78", 30)
    private val immortalis = GpuProfile.forRenderer("Immortalis-G925", 35)
    private val xclipse = GpuProfile.forRenderer("Samsung Xclipse 940", 34, hardware = "samsung")
    private val powerVr = GpuProfile.forRenderer("PowerVR B-Series BXM-8-256", 33)
    private val unknown = listOf("", "Unknown", "SwiftShader", "Somali-G78").map { GpuProfile.forRenderer(it, 34) }
    private val all = adreno + listOf(panVkMali, oldMali, immortalis, xclipse, powerVr) + unknown

    @Test fun automaticWrapperFollowsTheGpuVendor() {
        adreno.forEach { assertEquals(it.label, STANDARD_WRAPPER, resolveWrapper(it, GraphicsWrapper.AUTO)) }
        listOf(panVkMali, oldMali, immortalis, xclipse, powerVr).forEach {
            assertEquals(it.label, GAMENATIVE_WRAPPER, resolveWrapper(it, GraphicsWrapper.AUTO))
        }
        unknown.forEach { assertEquals(it.label, STANDARD_WRAPPER, resolveWrapper(it, GraphicsWrapper.AUTO)) }
    }

    @Test fun onlyThePhonesOwnDriverCanBeTooOld() {
        fun vulkan(minor: Int, patch: Int = 0) = (1 shl 22) or (minor shl 12) or patch
        fun warns(gpu: GpuProfile, driver: String?, api: Int): Boolean {
            val plan = planGraphics(temp.root, gpu, driver, GraphicsWrapper.AUTO, emptyMap(), "OnePlus")
            return isDriverTooOld(plan.driver, api)
        }
        // The OnePlus Pad: its own driver has 1.1.177, and PanVK is a choice there.
        val oneplusPad = GpuProfile.forRenderer("Mali-G710 MC10", 36)
        assertTrue(warns(oneplusPad, null, vulkan(1, 177)))
        assertTrue(warns(oneplusPad, GraphicsDrivers.SYSTEM, vulkan(1, 177)))
        assertFalse(warns(oneplusPad, GraphicsDrivers.PANVK, vulkan(1, 177)))
        assertTrue(warns(oldMali, null, vulkan(2)))
        assertFalse(warns(panVkMali, null, vulkan(3)))
        assertFalse(warns(powerVr, null, vulkan(4, 344)))
        // Automatic is Turnip here, whatever the phone's own driver has.
        assertFalse(warns(GpuProfile.ADRENO_740, null, vulkan(1, 128)))
        assertTrue(warns(GpuProfile.ADRENO_722, null, vulkan(1, 128)))
        assertFalse("unknown", warns(oneplusPad, null, 0))
    }

    @Test fun manualWrapperWinsOnEveryGpuAndDriver() {
        val withDrivers = all + all.map { GraphicsDrivers.applyTo(temp.root, it, GraphicsDrivers.SYSTEM) } +
            GraphicsDrivers.applyTo(temp.root, panVkMali, GraphicsDrivers.PANVK)
        withDrivers.forEach {
            assertEquals(STANDARD_WRAPPER, resolveWrapper(it, GraphicsWrapper.STANDARD))
            assertEquals(GAMENATIVE_WRAPPER, resolveWrapper(it, GraphicsWrapper.GAMENATIVE))
        }
    }

    @Test fun computeAndCacheOnlyWithGameNative() {
        for (gpu in all) for (choice in GraphicsWrapper.values()) {
            val config = KeyValueSet(graphicsDriverConfig(gpu, choice))
            val label = "${gpu.label} $choice"
            assertEquals(label, gpu.driver, config.get("version"))
            assertEquals(label, "auto", config.get("bcnEmulation"))
            val compute = resolveWrapper(gpu, choice) == GAMENATIVE_WRAPPER
            assertEquals(label, if (compute) "1" else "", config.get("bcnEmulationCache"))
            assertEquals(label, if (compute) "compute" else "", config.get("bcnEmulationType"))
            assertEquals(label, gpu.isMali, config.getBoolean("mali", false))
        }
        assertEquals(graphicsDriverConfig(GpuProfile.ADRENO_740), graphicsDriverConfig(GpuProfile.ADRENO_740, GraphicsWrapper.AUTO))
    }

    @Test fun turnipDriversAndFlagsAreAdrenoOnly() {
        adreno.forEach {
            assertTrue(it.label, canUseTurnip(it))
            val turnip = it.driver != GraphicsDrivers.SYSTEM
            assertEquals(it.label, turnip, graphicsEnvironment(it, "samsung").contains("FD_DEV_FEATURES="))
            assertEquals(it.label, turnip, graphicsEnvironment(it, "samsung").contains("TU_DEBUG="))
            assertFalse(it.label, graphicsEnvironment(it, "Google").contains("FD_DEV_FEATURES="))
        }
        (all - adreno.toSet()).forEach {
            assertFalse(it.label, canUseTurnip(it))
            val env = graphicsEnvironment(it, "samsung")
            assertFalse(it.label, env.contains("FD_DEV_FEATURES") || env.contains("TU_DEBUG"))
            assertEquals(it.label, !it.isMali, env.contains("MESA_VK_WSI_PRESENT_MODE=mailbox"))
            assertEquals(it.label, GraphicsDrivers.SYSTEM, GraphicsDrivers.applyTo(temp.root, it, "Turnip-WoW-26.3.2-kgsl").driver)
        }
    }

    @Test fun onlyPhonesWithoutASnapdragonAreToldSo() {
        mapOf("Mali-G715" to "Google Tensor G3", "Xclipse 940" to "Samsung s5e9945", "PowerVR D-Series" to "Google Tensor G5", "" to "").forEach { (renderer, soc) ->
            assertTrue(renderer, showsNotSnapdragonNotice(GpuProfile.forRenderer(renderer, 34), soc))
        }
        adreno.forEach { assertFalse(it.label, showsNotSnapdragonNotice(it, "")) }
        val unsupportedAdreno = GpuProfile.forRenderer("Adreno (TM) 619", 34).copy(supported = false)
        assertFalse(unsupportedAdreno.isAdreno)
        assertFalse("named by its GPU", showsNotSnapdragonNotice(unsupportedAdreno, ""))
        val unnamed = GpuProfile.forRenderer("", 34)
        listOf("QTI SM6375 qcom", "Qualcomm SM8550", "unknown qcom").forEach { assertFalse(it, showsNotSnapdragonNotice(unnamed, it)) }
    }

    @Test fun panVkOnlyOnEligibleMali() {
        assertTrue(canUsePanVk(panVkMali))
        assertTrue(canUsePanVk(immortalis))
        (all - setOf(panVkMali, immortalis)).forEach {
            assertFalse(it.label, canUsePanVk(it))
            assertEquals(it.label, it.driver, GraphicsDrivers.applyTo(temp.root, it, GraphicsDrivers.PANVK).driver)
        }
    }

    @Test fun automaticDriverStaysPerProfileExceptMali() {
        adreno.forEach { assertEquals(it.label, it, GraphicsDrivers.applyTo(temp.root, it, null)) }
        listOf(panVkMali, oldMali, immortalis).forEach {
            assertEquals(it.label, GraphicsDrivers.SYSTEM, GraphicsDrivers.applyTo(temp.root, it, null).driver)
            assertEquals(it.label, GraphicsDrivers.SYSTEM, GraphicsDrivers.applyTo(temp.root, it, "not/a driver").driver)
        }
        assertEquals(GpuProfile.ADRENO_740, GraphicsDrivers.applyTo(temp.root, GpuProfile.ADRENO_740, "Missing"))
        assertEquals(GraphicsDrivers.SYSTEM, GraphicsDrivers.applyTo(temp.root, GpuProfile.ADRENO_740, GraphicsDrivers.SYSTEM).driver)
    }

    private val everything = mapOf(
        GraphicsOption.RENDER to "gmem", GraphicsOption.LRZ to "off", GraphicsOption.UBWC to "off", GraphicsOption.BCN to "none",
        GraphicsOption.TEXTURE_CACHE to "off", GraphicsOption.MEMORY to "4096", GraphicsOption.SHADER_CACHE to "off", GraphicsOption.SHADER_HUD to "on",
        GraphicsOption.DXVK to "patched",
    )

    private fun plan(
        gpu: GpuProfile,
        driver: String? = null,
        saved: Map<GraphicsOption, String> = emptyMap(),
        wrapper: GraphicsWrapper = GraphicsWrapper.AUTO,
        manufacturer: String = "samsung",
    ) = planGraphics(temp.root, gpu, driver, wrapper, saved, manufacturer)

    private fun GraphicsPlan.env(name: String) = EnvVars(env).get(name)

    /** Installs a driver under [id]. A second build keeps its [declared] name but gets a longer ID. */
    private fun addDriver(
        id: String,
        library: String = "libvulkan_freedreno.so",
        description: String = "",
        declared: String = id,
        bytes: ByteArray = fakeLibrary(),
    ) {
        val folder = File(temp.root, id).apply { mkdirs() }
        File(folder, "meta.json").writeText("""{"name":"$declared","libraryName":"$library","description":"$description"}""")
        File(folder, library).writeBytes(bytes)
    }

    /** Writes the receipt a catalog download of [build] leaves behind. */
    private fun addReceipt(id: String, build: String) {
        val sha256 = TurnipCatalog.options(GpuProfile.ADRENO_740, 4096).first { it.name == build }.sha256
        File(temp.root, "$id/.forevergo-archive-sha256").writeText(sha256)
    }

    private fun GraphicsPlan.renderModes() = choices.getValue(GraphicsOption.RENDER)

    @Test fun automaticPlanKeepsTheProfileSettings() {
        all.forEach { gpu ->
            val selected = GraphicsDrivers.applyTo(temp.root, gpu, null)
            val plan = plan(gpu)
            assertEquals(gpu.label, selected.driver, plan.driver)
            assertEquals(gpu.label, resolveWrapper(gpu, GraphicsWrapper.AUTO), plan.wrapper)
            assertEquals(gpu.label, graphicsDriverConfig(selected), plan.config)
            assertEquals(gpu.label, graphicsEnvironment(selected, "samsung"), plan.env)
            assertEquals(gpu.label, "false", plan.env("MESA_SHADER_CACHE_DISABLE"))
            assertFalse(gpu.label, plan.env.contains("DXVK_HUD"))
            assertTrue(gpu.label, plan.overrides.isEmpty())
        }
        assertEquals("noconform", plan(GpuProfile.ADRENO_740).env("TU_DEBUG"))
        assertEquals("noconform,sysmem", plan(GpuProfile.ADRENO_840).env("TU_DEBUG"))
    }

    @Test fun overridesReachTheEnvironmentAndConfig() {
        val tuned = plan(GpuProfile.ADRENO_740, saved = everything, wrapper = GraphicsWrapper.GAMENATIVE)
        assertEquals(everything - GraphicsOption.DXVK, tuned.overrides)
        assertEquals("noconform,gmem,nolrz", tuned.env("TU_DEBUG"))
        assertEquals("", tuned.env("FD_DEV_FEATURES"))
        assertEquals("true", tuned.env("MESA_SHADER_CACHE_DISABLE"))
        assertEquals("compiler", tuned.env("DXVK_HUD"))
        val config = KeyValueSet(tuned.config)
        assertEquals("none", config.get("bcnEmulation"))
        assertEquals("0", config.get("bcnEmulationCache"))
        assertEquals("4096", config.get("maxDeviceMemory"))
        assertTrue(tuned.summary, tuned.summary.contains("render:gmem") && tuned.summary.endsWith("unused=dxvk:patched"))
    }

    @Test fun switchingToSystemDropsEveryTurnipFlag() {
        adreno.forEach { gpu ->
            val system = plan(gpu, GraphicsDrivers.SYSTEM, everything)
            assertEquals(gpu.label, GraphicsDrivers.SYSTEM, system.driver)
            assertFalse(gpu.label, system.env.contains("TU_DEBUG") || system.env.contains("FD_DEV_FEATURES"))
            assertEquals(gpu.label, "false", system.env("MESA_SHADER_CACHE_DISABLE"))
            listOf(GraphicsOption.RENDER, GraphicsOption.LRZ, GraphicsOption.UBWC).forEach {
                assertTrue("${gpu.label} $it", system.choices.getValue(it).isEmpty())
                assertFalse("${gpu.label} $it", it in system.overrides)
            }
            assertTrue(gpu.label, system.summary.contains("unused=render:gmem"))
        }
    }

    @Test fun renderModesAreNeverOfferedOn8xxOrUnknownBuilds() {
        addDriver("My Turnip")
        for (mode in GraphicsOption.RENDER.overrides) {
            val saved = mapOf(GraphicsOption.RENDER to mode)
            for (gpu in listOf(GpuProfile.ADRENO_8XX, GpuProfile.ADRENO_830, GpuProfile.ADRENO_840)) for (driver in listOf(null, "My Turnip")) {
                val tuned = plan(gpu, driver, saved)
                assertEquals(driver ?: gpu.driver, tuned.driver)
                assertTrue(gpu.label, tuned.renderModes().isEmpty())
                assertEquals(gpu.label, "noconform,sysmem", tuned.env("TU_DEBUG"))
            }
            val custom = plan(GpuProfile.ADRENO_740, "My Turnip", saved)
            assertEquals("My Turnip", custom.driver)
            assertTrue(custom.renderModes().isEmpty())
            assertEquals("noconform", custom.env("TU_DEBUG"))
        }
    }

    @Test fun detected740And750OfferBothRenderModesOnTrustedDrivers() {
        val build = "Turnip v27.0.0-R4"
        // A second build of a catalog driver gets part of its fingerprint in the name.
        val second = "$build-0123456789ab"
        addDriver(build)
        addDriver(second, declared = build)
        listOf(build, second).forEach { addReceipt(it, build) }
        for (gpu in listOf(GpuProfile.forRenderer("Adreno (TM) 740", 35), GpuProfile.forRenderer("Adreno (TM) 750", 35))) {
            for (driver in listOf(null, build, second)) for (mode in listOf("sysmem", "gmem")) {
                val tuned = plan(gpu, driver, mapOf(GraphicsOption.RENDER to mode))
                assertEquals(driver ?: gpu.driver, tuned.driver)
                assertEquals(gpu.label, listOf("sysmem", "gmem"), tuned.renderModes())
                assertEquals(gpu.label, "noconform,$mode", tuned.env("TU_DEBUG"))
            }
        }
        // The same build isn't for the 8xx, so it falls back to the profile's driver.
        assertEquals(GpuProfile.ADRENO_840.driver, plan(GpuProfile.ADRENO_840, build).driver)
    }

    @Test fun importsNamedLikeACatalogBuildStayUsableWithoutRenderModes() {
        val build = "Turnip v27.0.0-R4"
        val second = "$build-0123456789ab"
        val saved = mapOf(GraphicsOption.RENDER to "gmem")
        fun check(id: String) = listOf(GpuProfile.ADRENO_740, GpuProfile.ADRENO_750).forEach { gpu ->
            val tuned = plan(gpu, id, saved)
            assertEquals(id, tuned.driver)
            assertTrue(id, tuned.renderModes().isEmpty())
            assertEquals(id, "noconform", tuned.env("TU_DEBUG"))
        }
        for (id in listOf(build, second)) {
            addDriver(id, declared = build)
            check(id)
            // The receipt of another catalog build doesn't count.
            addReceipt(id, "Turnip v27.0.0-R1")
            check(id)
        }
    }

    @Test fun otherAdrenosKeepThe740SettingsWithoutItsNameOrRenderModes() {
        val build = "Turnip v27.0.0-R4"
        addDriver(build)
        addReceipt(build, build)
        otherAdreno.forEach { (label, gpu) ->
            assertEquals(label, gpu.label)
            assertFalse(label, gpu.edition.contains("740"))
            assertNotEquals(label, GpuProfile.ADRENO_740, gpu)
            assertEquals(label, GpuProfile.ADRENO_740, gpu.copy(label = GpuProfile.ADRENO_740.label, edition = GpuProfile.ADRENO_740.edition))
            for (driver in listOf(null, build)) for (mode in GraphicsOption.RENDER.overrides) {
                val tuned = plan(gpu, driver, mapOf(GraphicsOption.RENDER to mode))
                assertEquals(label, driver ?: GpuProfile.ADRENO_740.driver, tuned.driver)
                assertTrue(label, tuned.renderModes().isEmpty())
                assertEquals(label, "noconform", tuned.env("TU_DEBUG"))
            }
        }
    }

    @Test fun aBrokenLibraryFallsBackToTheProfileDriver() {
        listOf("My Turnip", "Turnip v27.0.0-R4").forEach { name ->
            addDriver(name)
            assertEquals(name, plan(GpuProfile.ADRENO_740, name).driver)
            addDriver(name, bytes = "elf".toByteArray())
            assertEquals(name, GpuProfile.ADRENO_740.driver, plan(GpuProfile.ADRENO_740, name).driver)
        }
    }

    @Test fun gen8BuildsAlwaysRunWithoutLrz() {
        addDriver("Turnip Gen8 V41")
        listOf(emptyMap<GraphicsOption, String>(), everything).forEach { saved ->
            val plan = plan(GpuProfile.ADRENO_830, "Turnip Gen8 V41", saved)
            assertEquals("noconform,sysmem,nolrz", plan.env("TU_DEBUG"))
            assertTrue(plan.choices.getValue(GraphicsOption.LRZ).isEmpty())
        }
        assertEquals("noconform,sysmem", plan(GpuProfile.ADRENO_830).env("TU_DEBUG"))
    }

    @Test fun onlyMesaBuildsGetMesaOptions() {
        addDriver("Qualcomm 800", library = "vulkan.adreno.so")
        val vendor = plan(GpuProfile.ADRENO_840, "Qualcomm 800", everything)
        assertEquals("Qualcomm 800", vendor.driver)
        assertFalse(vendor.env.contains("TU_DEBUG") || vendor.env.contains("FD_DEV_FEATURES"))
        assertEquals("false", vendor.env("MESA_SHADER_CACHE_DISABLE"))
        addDriver("Build 12", library = "vulkan.ad08XX.so", description = "Mesa Turnip")
        assertEquals("noconform,sysmem", plan(GpuProfile.ADRENO_840, "Build 12").env("TU_DEBUG"))

        val panVk = plan(panVkMali, GraphicsDrivers.PANVK, everything)
        assertEquals("true", panVk.env("MESA_SHADER_CACHE_DISABLE"))
        assertFalse(panVk.env.contains("TU_DEBUG") || panVk.env.contains("FD_DEV_FEATURES"))
    }

    @Test fun samsungHintAndTextureOptionsFollowTheDeviceAndWrapper() {
        assertTrue(plan(GpuProfile.ADRENO_750, manufacturer = "Google").choices.getValue(GraphicsOption.UBWC).isEmpty())
        assertEquals(listOf("off"), plan(GpuProfile.ADRENO_750).choices[GraphicsOption.UBWC])
        assertTrue(plan(GpuProfile.ADRENO_750).choices.getValue(GraphicsOption.TEXTURE_CACHE).isEmpty())
        (all - adreno.toSet()).forEach { gpu ->
            val tuned = plan(gpu, saved = everything)
            assertEquals(gpu.label, listOf("full"), tuned.choices[GraphicsOption.BCN])
            assertEquals(gpu.label, "auto", KeyValueSet(tuned.config).get("bcnEmulation"))
            assertEquals(gpu.label, tuned.wrapper == GAMENATIVE_WRAPPER, GraphicsOption.TEXTURE_CACHE in tuned.overrides)
        }
    }

    @Test fun memoryLimitNeverRaisesTheQuestCap() {
        fun memory(value: String) = KeyValueSet(plan(GpuProfile.QUEST, saved = mapOf(GraphicsOption.MEMORY to value)).config).get("maxDeviceMemory")
        assertEquals(listOf("1024"), plan(GpuProfile.QUEST).choices[GraphicsOption.MEMORY])
        assertEquals("1024", memory("1024"))
        listOf("1536", "2048", "4096").forEach { assertEquals("1536", memory(it)) }
        assertEquals("1536", KeyValueSet(graphicsDriverConfig(GpuProfile.QUEST, options = mapOf(GraphicsOption.MEMORY to "4096"))).get("maxDeviceMemory"))
    }

    @Test fun theMemoryLimitForLowRamIsOnlyADefault() {
        fun memory(gpu: GpuProfile, ramCapMb: Int, chosen: String? = null): String {
            val saved = chosen?.let { mapOf(GraphicsOption.MEMORY to it) }.orEmpty()
            return KeyValueSet(planGraphics(temp.root, gpu, null, GraphicsWrapper.AUTO, saved, "samsung", ramCapMb).config).get("maxDeviceMemory")
        }
        assertEquals("", memory(GpuProfile.ADRENO_740, 0))
        assertEquals("2048", memory(GpuProfile.ADRENO_740, 2048))
        GraphicsOption.MEMORY.overrides.forEach { assertEquals(it, memory(GpuProfile.ADRENO_740, 2048, it)) }
        assertEquals("1536", memory(GpuProfile.QUEST, 2048))
        assertEquals("1536", memory(GpuProfile.forRenderer("PowerVR C-Series CXTP-48-1536 MC1", 37), 1536))
    }

    /** Drivers and render modes are matched on the whole profile, so the limit must not be a part of it. */
    @Test fun theMemoryLimitForLowRamChangesNothingElse() {
        val profiles = listOf(GpuProfile.ADRENO_740, GpuProfile.ADRENO_750, GpuProfile.ADRENO_840, GpuProfile.ADRENO_85X, panVkMali)
        for (gpu in profiles) {
            val normal = plan(gpu, saved = everything - GraphicsOption.MEMORY)
            val lowRam = planGraphics(temp.root, gpu, null, GraphicsWrapper.AUTO, everything - GraphicsOption.MEMORY, "samsung", 2048)
            assertEquals(gpu.label, normal.copy(config = "${normal.config},maxDeviceMemory=2048"), lowRam)
        }
    }

    @Test fun powerVrCapsVideoMemoryAndUsesGameNativeWrapper() {
        val pixel11 = GpuProfile.forRenderer("PowerVR C-Series CXTP-48-1536 MC1", 37)
        val p = plan(pixel11)
        assertEquals(GAMENATIVE_WRAPPER, p.wrapper)
        assertEquals(GraphicsDrivers.SYSTEM, p.driver)
        assertEquals(DXVK_PATCHED, p.dxvk)
        assertTrue(p.summary.contains("dxvk=$DXVK_PATCHED"))
        assertEquals("1", p.env("WRAPPER_DXVK_IMAGINATION_TILER"))
        assertEquals("2048", KeyValueSet(p.config).get("maxDeviceMemory"))
        assertEquals(listOf("1024", "1536"), p.choices[GraphicsOption.MEMORY])
        assertEquals("2048", KeyValueSet(plan(pixel11, saved = mapOf(GraphicsOption.MEMORY to "4096")).config).get("maxDeviceMemory"))
        assertEquals("1536", KeyValueSet(plan(pixel11, saved = mapOf(GraphicsOption.MEMORY to "1536")).config).get("maxDeviceMemory"))
    }

    private fun automaticKind(gpu: GpuProfile) = driverKind(gpu.copy(driver = plan(gpu).driver))

    /** 2.4.1 in both cases, but a driver that isn't Mesa's needs the build that keeps compiled pipelines. */
    private fun standardDxvk(gpu: GpuProfile) = if (automaticKind(gpu) == DriverKind.OTHER) DXVK_CACHED else DXVK_STANDARD

    @Test fun automaticDxvkIsPatchedOnlyOnPowerVr() {
        val pixel11 = GpuProfile.forRenderer("PowerVR C-Series CXTP-48-1536 MC1", 37)
        assertEquals(DXVK_PATCHED, plan(pixel11).dxvk)
        assertEquals(DXVK_PATCHED, plan(powerVr).dxvk)
        (all - powerVr).forEach { assertEquals(it.label, standardDxvk(it), plan(it).dxvk) }
        for (gpu in all + pixel11) {
            assertEquals(gpu.label, if (gpu.isPowerVr) listOf("standard", "patched") else emptyList(), plan(gpu).choices[GraphicsOption.DXVK])
            assertEquals(gpu.label, standardDxvk(gpu), plan(gpu, saved = mapOf(GraphicsOption.DXVK to "standard")).dxvk)
            assertEquals(gpu.label, plan(gpu).dxvk, resolveDxvk(gpu, "2.7.1", automaticKind(gpu)))
            assertTrue(gpu.label, "dxvk=${plan(gpu).dxvk} " in plan(gpu).summary)
        }
        assertTrue(GraphicsTuning.decode("dxvk=2.7.1").isEmpty())
    }

    @Test fun otherGpusNeverGetThePatchedDxvkOrTheTilerFlag() {
        for (gpu in all - powerVr) for (saved in listOf(emptyMap(), mapOf(GraphicsOption.DXVK to "patched"))) {
            val p = plan(gpu, saved = saved)
            assertFalse(gpu.label, gpu.isPowerVr)
            assertEquals(gpu.label, standardDxvk(gpu), p.dxvk)
            assertTrue(gpu.label, p.overrides.isEmpty())
            assertEquals(gpu.label, if (saved.isEmpty()) "none" else "dxvk:patched", p.summary.substringAfter("unused="))
            assertFalse(gpu.label, "WRAPPER_DXVK_IMAGINATION_TILER" in p.env)
        }
    }

    @Test fun tilerFlagFollowsThePatchedDxvkOnPowerVr() {
        assertEquals("1", plan(powerVr, saved = mapOf(GraphicsOption.DXVK to "patched")).env("WRAPPER_DXVK_IMAGINATION_TILER"))
        assertFalse("WRAPPER_DXVK_IMAGINATION_TILER" in plan(powerVr, saved = mapOf(GraphicsOption.DXVK to "standard")).env)
    }

    /** The literals are what 0.0.1-beta.3 launched with. Only a driver that isn't Mesa's has changed since: it keeps its pipelines now. */
    @Test fun automaticLaunchIsUnchangedFromBeta3() {
        val common = "WRAPPER_MAX_IMAGE_COUNT=0 ZINK_DESCRIPTORS=lazy ZINK_DEBUG=compact,deck_emu MESA_SHADER_CACHE_DISABLE=false " +
            "MESA_SHADER_CACHE_MAX_SIZE=512MB mesa_glthread=true WINEESYNC=0"
        val end = " VKD3D_SHADER_MODEL=6_0 PULSE_LATENCY_MSEC=144"
        val settings = "adrenotoolsTurnip=1,resourceType=buffer,bcnEmulation=auto,quality=high"
        fun check(gpu: GpuProfile, env: String, config: String, dxvk: String = "2.4.1-wow-aarch64-test") = plan(gpu, manufacturer = "nubia").let {
            assertEquals(gpu.label, common + env + end, it.env)
            assertEquals(gpu.label, config, it.config)
            assertEquals(gpu.label, "version=$dxvk-1", dxwrapperConfig(it))
        }
        val mailbox = " MESA_VK_WSI_PRESENT_MODE=mailbox"
        check(GpuProfile.ADRENO_740, "$mailbox TU_DEBUG=noconform", "version=Turnip-WoW-26.3.2-kgsl,$settings")
        check(GpuProfile.ADRENO_840, "$mailbox TU_DEBUG=noconform,sysmem", "version=Turnip-V32-kgsl-RP6sched,$settings")
        val cache = " DXVK_VK_PIPELINE_CACHE=1"
        val forceSync = " MESA_VK_WSI_DEBUG=forcesync"
        check(GpuProfile.QUEST, mailbox + cache, "version=System,$settings,maxDeviceMemory=1536", DXVK_CACHED)
        check(oldMali, forceSync + cache, "version=System,$settings,bcnEmulationType=compute,bcnEmulationCache=1,gpuName=Device,mali=1", DXVK_CACHED)
    }

    @Test fun maliSystemDriverUsesForceSyncOnlyForNonMesaDriver() {
        assertEquals("forcesync", plan(oldMali).env("MESA_VK_WSI_DEBUG"))
        assertEquals("forcesync", plan(immortalis).env("MESA_VK_WSI_DEBUG"))
        assertFalse(plan(panVkMali, GraphicsDrivers.PANVK).env.contains("MESA_VK_WSI_DEBUG"))
        assertFalse(plan(GpuProfile.ADRENO_740).env.contains("MESA_VK_WSI_DEBUG"))
        assertFalse(plan(powerVr).env.contains("MESA_VK_WSI_DEBUG"))
    }

    @Test fun memoryCapReachesDxvkOnlyWithPatched() {
        val patched = GraphicsOption.DXVK to "patched"
        val standard = GraphicsOption.DXVK to "standard"
        val memory = GraphicsOption.MEMORY to "1024"
        fun check(expected: String, gpu: GpuProfile, vararg saved: Pair<GraphicsOption, String>) =
            assertEquals(expected, dxwrapperConfig(plan(gpu, saved = mapOf(*saved))))
        check("version=$DXVK_PATCHED-1,maxDeviceMemory=2048", powerVr)
        check("version=$DXVK_PATCHED-1,maxDeviceMemory=1024", powerVr, memory)
        check("version=$DXVK_CACHED-1", powerVr, standard, memory)
        check("version=$DXVK_STANDARD-1", GpuProfile.ADRENO_740, memory)
        check("version=$DXVK_STANDARD-1", GpuProfile.ADRENO_740, patched, memory)
    }

    @Test fun vkPipelineCacheIsEnabledOnlyForNonMesaDrivers() {
        // System / proprietary Vulkan drivers (Quest 3, Adreno 722/850, Mali System, Xclipse, PowerVR, custom vendor .so)
        listOf(GpuProfile.QUEST, GpuProfile.ADRENO_722, GpuProfile.ADRENO_85X, oldMali, immortalis, xclipse, powerVr).forEach { gpu ->
            assertEquals(gpu.label, "1", plan(gpu).env("DXVK_VK_PIPELINE_CACHE"))
        }
        val system = plan(GpuProfile.ADRENO_740, GraphicsDrivers.SYSTEM)
        assertEquals("1", system.env("DXVK_VK_PIPELINE_CACHE"))
        assertEquals(DXVK_CACHED, system.dxvk)
        assertFalse(plan(GpuProfile.ADRENO_740, GraphicsDrivers.SYSTEM, everything).env.contains("DXVK_VK_PIPELINE_CACHE"))

        // Mesa drivers (Turnip and PanVK) already persist shaders via mesa_shader_cache_db
        listOf(GpuProfile.ADRENO_740, GpuProfile.ADRENO_750, GpuProfile.ADRENO_830, GpuProfile.ADRENO_840).forEach { gpu ->
            assertFalse(gpu.label, plan(gpu).env.contains("DXVK_VK_PIPELINE_CACHE"))
        }
        val panVk = plan(panVkMali, GraphicsDrivers.PANVK)
        assertFalse(panVk.env.contains("DXVK_VK_PIPELINE_CACHE"))
        assertEquals(DXVK_STANDARD, panVk.dxvk)
    }

    @Test fun adreno830And840AreNamedButKeepThe8xxSettings() {
        for (profile in listOf(GpuProfile.ADRENO_830, GpuProfile.ADRENO_840)) {
            assertEquals(GpuProfile.ADRENO_8XX, profile.copy(label = GpuProfile.ADRENO_8XX.label, edition = GpuProfile.ADRENO_8XX.edition))
            assertEquals(TurnipCatalog.options(GpuProfile.ADRENO_8XX, 4096), TurnipCatalog.options(profile, 4096))
        }
        fun detect(renderer: String, soc: String = "", hardware: String = "") = GpuProfile.forRenderer(renderer, 35, soc, hardware)
        assertEquals(GpuProfile.ADRENO_830, detect("", "SM8750"))
        assertEquals(GpuProfile.ADRENO_830, detect("", hardware = "sun"))
        assertEquals(GpuProfile.ADRENO_840, detect("", "SM8850"))
        assertEquals(GpuProfile.ADRENO_8XX, detect("", "SM8845"))
        assertEquals(GpuProfile.ADRENO_8XX, detect("", "SM8735", "sun"))
        // The renderer wins over the chip and the board.
        assertEquals(GpuProfile.ADRENO_840, detect("Adreno (TM) 840", "SM8750", "sun"))
        assertEquals(GpuProfile.ADRENO_830, detect("Adreno (TM) 830", "SM8850"))
        assertEquals(GpuProfile.ADRENO_8XX, detect("Adreno (TM) 829", "SM8850"))
        assertEquals(GpuProfile.ADRENO_740, detect("Adreno (TM) 740", "SM8750", "sun"))
        assertEquals(GpuProfile.ADRENO_750, detect("", "SM8650"))
        assertEquals(otherAdreno["Adreno 710"], detect("Adreno (TM) 710", "SM8550"))
        assertEquals(otherAdreno["Adreno 732"], detect("Adreno (TM) 732", "SM8650", "sun"))
        // Without a model in the renderer, the chip says which one it is.
        assertEquals(GpuProfile.ADRENO_740, detect("", "SM8550"))
        assertEquals(GpuProfile.ADRENO_740, detect("Adreno", "SM8550"))
        assertEquals(otherAdreno["Adreno"], detect("Adreno"))
        assertFalse(detect("").supported)
    }
}
