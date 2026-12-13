package com.aicompanion.app.ai_companion

import com.google.ai.edge.litertlm.Backend
import com.google.ai.edge.litertlm.BackendType
import com.google.ai.edge.litertlm.Content
import com.google.ai.edge.litertlm.Contents
import com.google.ai.edge.litertlm.EngineConfig
import com.google.ai.edge.litertlm.Modality
import com.google.ai.edge.litertlm.ModelInfo
import com.google.ai.edge.litertlm.SupportedModalities
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ImageInferenceApiTest {

    @Test
    fun testContentImageFileInstantiation() {
        val testPath = "/data/user/0/com.aicompanion.app/cache/test_image.jpg"
        val imageContent = Content.ImageFile(testPath)

        assertEquals(testPath, imageContent.absolutePath)
        assertNotNull(imageContent)
    }

    @Test
    fun testContentsCompositionWithImageAndPrompt() {
        val testPath = "/data/user/0/com.aicompanion.app/cache/test_image.jpg"
        val prompt = "Describe what is visible in this image."

        val imageContent = Content.ImageFile(testPath)
        val textContent = Content.Text(prompt)

        val contents = Contents.of(imageContent, textContent)

        assertEquals(2, contents.contents.size)
        assertTrue(contents.contents[0] is Content.ImageFile)
        assertTrue(contents.contents[1] is Content.Text)

        val retrievedImage = contents.contents[0] as Content.ImageFile
        val retrievedText = contents.contents[1] as Content.Text

        assertEquals(testPath, retrievedImage.absolutePath)
        assertEquals(prompt, retrievedText.text)
    }

    @Test
    fun testSupportedModalitiesContract() {
        val modalities = SupportedModalities(
            text = true,
            vision = true,
            audio = false,
            video = false
        )

        assertTrue(modalities.text)
        assertTrue(modalities.vision)
        assertFalse(modalities.audio)
        assertFalse(modalities.video)
    }

    @Test
    fun testModelInfoContractMethodSignatures() {
        val methods = ModelInfo::class.java.methods.map { it.name }
        assertTrue("inputModalities must exist in ModelInfo", methods.contains("inputModalities"))
        assertTrue("maxVisionTokenBudget must exist in ModelInfo", methods.contains("maxVisionTokenBudget"))
        assertTrue("maxContextTokens must exist in ModelInfo", methods.contains("maxContextTokens"))
        assertTrue("supportedBackends must exist in ModelInfo", methods.contains("supportedBackends"))
    }

    @Test
    fun testModelLifecycleStatesEnum() {
        val states = ModelLifecycleState.values().map { it.name }
        assertTrue(states.contains("UNINITIALIZED"))
        assertTrue(states.contains("MODEL_LOADING"))
        assertTrue(states.contains("TEXT_READY"))
        assertTrue(states.contains("MODEL_UNLOADING"))
    }

    @Test
    fun testVisionStatesEnum() {
        val states = VisionState.values().map { it.name }
        assertTrue(states.contains("UNINITIALIZED"))
        assertTrue(states.contains("VISION_INITIALIZING"))
        assertTrue(states.contains("VISION_READY"))
        assertTrue(states.contains("VISION_FAILED"))
        assertTrue(states.contains("VISION_UNSUPPORTED"))
    }

    @Test
    fun testEngineConfigVisionBackendConstruction() {
        val modelPath = "/mock/gemma-4-E2B-it.litertlm"
        val cacheDir = "/mock/cache/litertlm_cache"

        // Test configuration with visionBackend = GPU
        val gpuConfig = EngineConfig(
            modelPath = modelPath,
            backend = Backend.CPU(),
            visionBackend = Backend.GPU(),
            maxNumImages = 3,
            cacheDir = cacheDir
        )

        assertEquals(modelPath, gpuConfig.modelPath)
        assertEquals("CPU", gpuConfig.backend.name)
        assertNotNull(gpuConfig.visionBackend)
        assertEquals("GPU", gpuConfig.visionBackend?.name)
        assertEquals(Integer.valueOf(3), gpuConfig.maxNumImages)
        assertEquals(cacheDir, gpuConfig.cacheDir)

        // Test configuration with visionBackend = CPU fallback
        val cpuConfig = EngineConfig(
            modelPath = modelPath,
            backend = Backend.CPU(),
            visionBackend = Backend.CPU(),
            maxNumImages = 3,
            cacheDir = cacheDir
        )
        assertEquals("CPU", cpuConfig.visionBackend?.name)

        // Test text-only configuration (visionBackend = null)
        val textOnlyConfig = EngineConfig(
            modelPath = modelPath,
            backend = Backend.CPU()
        )
        assertNull(textOnlyConfig.visionBackend)
    }

    @Test
    fun testModalityEnumAndBackendTypeMappings() {
        assertEquals(Modality.TEXT, Modality.valueOf("TEXT"))
        assertEquals(Modality.VISION, Modality.valueOf("VISION"))
        assertEquals(BackendType.GPU, BackendType.valueOf("GPU"))
        assertEquals(BackendType.CPU, BackendType.valueOf("CPU"))
    }
}
