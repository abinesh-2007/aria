"""
ARIA Voice 2.0 — Multilingual Audio Generation Script
Evaluates AI4Bharat Indic Parler-TTS across English, Tamil, Tanglish, Hindi, and Hinglish.
Supports custom CLI utterances and batch generation across candidate speaker voices and emotional styles.
"""

import os
import sys
import time
import argparse
import json
from pathlib import Path

# Ensure Hugging Face cache stays on Drive A: to protect Drive C:
BASE_DIR = Path(__file__).resolve().parent
HF_CACHE_DIR = BASE_DIR / ".hf_cache"
SAMPLES_DIR = BASE_DIR / "samples"
RESULTS_DIR = BASE_DIR / "results"

os.environ["HF_HOME"] = str(HF_CACHE_DIR)
os.environ["TRANSFORMERS_CACHE"] = str(HF_CACHE_DIR)

# Preset Multilingual Sentences for ARIA Evaluation
TEST_PROMPTS = {
    "en": [
        ("en_01", "Hey! I'm Aria, your little AI buddy!"),
        ("en_02", "How was your day? Tell me everything!"),
        ("en_03", "I'm right here. Want to talk about what happened?"),
    ],
    "ta": [
        ("ta_01", "ஹேய்! நான் உன் ஆரியா! இன்னைக்கு எப்படி இருக்க?"),
        ("ta_02", "என்னாச்சு? ஏன் சோகமா இருக்க? என்கிட்ட சொல்லு."),
        ("ta_03", "வாவ்! இது ரொம்ப சந்தோஷமான விஷயம்!"),
    ],
    "tanglish": [
        ("tanglish_01", "Hey! Naan un Aria da! Inniki epdi irukka?"),
        ("tanglish_02", "Enna aachu? Romba sad ah irukkiya?"),
        ("tanglish_03", "Semma! Namma inniku fun pannalama?"),
    ],
    "hi": [
        ("hi_01", "अरे! मैं तुम्हारी आरिया हूँ! आज कैसे हो?"),
        ("hi_02", "क्या हुआ? तुम उदास क्यों हो?"),
        ("hi_03", "वाह! ये तो बहुत अच्छी बात है!"),
    ],
    "hinglish": [
        ("hinglish_01", "Arre yaar! Main Aria hoon! Aaj kaise ho?"),
        ("hinglish_02", "Aaj mood off hai kya? Baat karni hai?"),
        ("hinglish_03", "Wow! That's amazing yaar! I'm so happy for you!"),
    ],
}

# Emotion & Style Prompt Templates
STYLE_DESCRIPTIONS = {
    "neutral": "{speaker} speaks in a friendly, clear, and moderate tone with very clean audio and no background noise.",
    "happy": "{speaker} speaks with high energy, a warm cheerful smile, and an excited, enthusiastic tone with crystal clear audio.",
    "gentle": "{speaker} speaks in a soft, gentle, comforting, and slow, soothing voice with very clean audio.",
    "playful": "{speaker} delivers a playful, lively, and energetic conversational tone with clear audio.",
    "calm": "{speaker} speaks in a calm, thoughtful, and steady explanatory pace with clear articulation and no background noise.",
}

# Speaker Candidates
SPEAKERS = {
    "unified": "Jaya",       # Target candidate tested across all languages
    "en_ref": "Mary",        # English official reference voice
    "ta_ref": "Jaya",        # Tamil official reference voice
    "hi_ref": "Divya",       # Hindi official reference voice
}


class IndicParlerTtsEngine:
    """Manages loading, tokenization, and generation for Indic Parler-TTS."""

    def __init__(self, model_name="ai4bharat/indic-parler-tts", device=None, use_fp16=True):
        self.model_name = model_name
        self.use_fp16 = use_fp16
        self.device = device or self._detect_device()
        self.model = None
        self.tokenizer = None
        self.description_tokenizer = None
        self.sampling_rate = 44100
        self.load_time_sec = 0.0

    def _detect_device(self):
        import torch
        if torch.cuda.is_available():
            dev = "cuda:0"
            gpu_name = torch.cuda.get_device_name(0)
            vram_mb = torch.cuda.get_device_properties(0).total_memory / (1024 * 1024)
            print(f"[Engine] CUDA detected: {gpu_name} ({vram_mb:.0f} MB VRAM)")
            return dev
        print("[Engine] No CUDA available. Falling back to CPU.")
        return "cpu"

    def load(self):
        """Loads the model and tokenizers once into memory."""
        import torch
        from transformers import AutoTokenizer
        from parler_tts import ParlerTTSForConditionalGeneration

        print(f"\n[Engine] Loading model '{self.model_name}' on {self.device}...")
        start_time = time.time()

        try:
            # 1. Load Main Model
            dtype = torch.float16 if (self.device.startswith("cuda") and self.use_fp16) else torch.float32
            self.model = ParlerTTSForConditionalGeneration.from_pretrained(
                self.model_name,
                torch_dtype=dtype,
            ).to(self.device)

            self.sampling_rate = getattr(self.model.config, "sampling_rate", 44100)

            # 2. Load Spoken Text Tokenizer
            print("[Engine] Loading prompt text tokenizer...")
            self.tokenizer = AutoTokenizer.from_pretrained(self.model_name)

            # 3. Load Description / Acoustic Style Tokenizer
            description_tok_name = getattr(
                self.model.config,
                "prompt_tokenizer_name",
                getattr(getattr(self.model.config, "text_encoder", None), "_name_or_path", "google/flan-t5-large")
            )
            print(f"[Engine] Loading voice description tokenizer from '{description_tok_name}'...")
            self.description_tokenizer = AutoTokenizer.from_pretrained(description_tok_name)

            self.load_time_sec = time.time() - start_time
            print(f"[Engine] Model loaded successfully in {self.load_time_sec:.2f} seconds.")
            return True

        except Exception as e:
            self.load_time_sec = time.time() - start_time
            err_msg = str(e)
            print(f"\n[Engine ERROR] Failed to load model: {type(e).__name__}: {err_msg}", file=sys.stderr)
            if "gated" in err_msg.lower() or "401" in err_msg or "restricted" in err_msg.lower():
                print("\n=======================================================", file=sys.stderr)
                print("ACTION REQUIRED: Gated Repository Access", file=sys.stderr)
                print("1. Visit: https://huggingface.co/ai4bharat/indic-parler-tts", file=sys.stderr)
                print("2. Accept the model terms and license on Hugging Face.", file=sys.stderr)
                print("3. Run: huggingface-cli login", file=sys.stderr)
                print("=======================================================\n", file=sys.stderr)
            return False

    def generate(self, text, description, output_path=None):
        """
        Synthesizes speech audio for a single sentence.
        Returns metadata dict with synthesis metrics.
        """
        import torch
        import soundfile as sf

        if self.model is None:
            raise RuntimeError("Model is not loaded. Call engine.load() first.")

        start_time = time.time()
        start_vram = torch.cuda.memory_allocated(0) / (1024 * 1024) if self.device.startswith("cuda") else 0.0

        try:
            # Tokenize description (style/speaker)
            desc_inputs = self.description_tokenizer(
                description,
                return_tensors="pt"
            ).input_ids.to(self.device)

            # Tokenize spoken prompt text
            prompt_inputs = self.tokenizer(
                text,
                return_tensors="pt"
            ).input_ids.to(self.device)

            # Generate audio tokens
            with torch.no_grad():
                generation = self.model.generate(
                    input_ids=desc_inputs,
                    prompt_input_ids=prompt_inputs
                )

            # Extract audio array
            audio_arr = generation.cpu().numpy().squeeze()
            duration_sec = len(audio_arr) / float(self.sampling_rate)
            synth_time = time.time() - start_time
            rtf = synth_time / duration_sec if duration_sec > 0 else 0.0

            end_vram = torch.cuda.memory_allocated(0) / (1024 * 1024) if self.device.startswith("cuda") else 0.0
            peak_vram = torch.cuda.max_memory_allocated(0) / (1024 * 1024) if self.device.startswith("cuda") else 0.0

            # Save WAV file if requested
            if output_path:
                out_p = Path(output_path)
                out_p.parent.mkdir(parents=True, exist_ok=True)
                sf.write(str(out_p), audio_arr, self.sampling_rate)
                file_size = out_p.stat().st_size
            else:
                file_size = 0

            return {
                "success": True,
                "text": text,
                "description": description,
                "output_path": str(output_path) if output_path else None,
                "sample_rate": self.sampling_rate,
                "audio_samples": len(audio_arr),
                "duration_sec": round(duration_sec, 3),
                "synthesis_time_sec": round(synth_time, 3),
                "real_time_factor": round(rtf, 3),
                "file_size_bytes": file_size,
                "peak_vram_mb": round(peak_vram, 1),
                "device": self.device,
            }

        except torch.cuda.OutOfMemoryError as oom:
            torch.cuda.empty_cache()
            print(f"[CUDA OOM] Out of GPU memory during generation: {oom}", file=sys.stderr)
            return {
                "success": False,
                "error": "CUDA Out Of Memory",
                "text": text,
                "description": description,
            }
        except Exception as e:
            print(f"[Generation Error] {type(e).__name__}: {e}", file=sys.stderr)
            return {
                "success": False,
                "error": f"{type(e).__name__}: {str(e)}",
                "text": text,
                "description": description,
            }


def build_description(speaker="Jaya", emotion="neutral"):
    template = STYLE_DESCRIPTIONS.get(emotion, STYLE_DESCRIPTIONS["neutral"])
    return template.format(speaker=speaker)


def run_all_presets(engine):
    """Generates all standard benchmark samples across languages, speakers, and styles."""
    SAMPLES_DIR.mkdir(parents=True, exist_ok=True)
    RESULTS_DIR.mkdir(parents=True, exist_ok=True)

    results = []
    print("\n" + "=" * 60)
    print("RUNNING MULTILINGUAL & CROSS-SPEAKER BENCHMARK SUITE")
    print("=" * 60)

    # 1. Test Unified Candidate Voice (Jaya) across all 5 language modes
    print("\n--- Part 1: Unified Candidate Voice (Jaya) Across Languages ---")
    for lang, items in TEST_PROMPTS.items():
        for tag, text in items:
            desc = build_description("Jaya", "neutral")
            out_file = SAMPLES_DIR / f"unified_jaya_{tag}_neutral.wav"
            print(f"Generating [{lang.upper()}] ({tag}): {text[:40]}...")
            meta = engine.generate(text, desc, out_file)
            meta["category"] = "unified_voice_cross_language"
            meta["language"] = lang
            meta["speaker"] = "Jaya"
            meta["emotion"] = "neutral"
            results.append(meta)

    # 2. Test Reference Voices (English: Mary, Tamil: Jaya, Hindi: Divya)
    print("\n--- Part 2: Language-Specific Reference Voices Comparison ---")
    ref_configs = [
        ("en", "Mary", TEST_PROMPTS["en"][0]),
        ("ta", "Jaya", TEST_PROMPTS["ta"][0]),
        ("hi", "Divya", TEST_PROMPTS["hi"][0]),
    ]
    for lang, spk, (tag, text) in ref_configs:
        desc = build_description(spk, "neutral")
        out_file = SAMPLES_DIR / f"ref_{spk.lower()}_{tag}_neutral.wav"
        print(f"Generating Ref [{spk}] on {lang}: {text[:40]}...")
        meta = engine.generate(text, desc, out_file)
        meta["category"] = "language_reference_comparison"
        meta["language"] = lang
        meta["speaker"] = spk
        meta["emotion"] = "neutral"
        results.append(meta)

    # 3. Test Expressive Speech Delivery Styles on Unified Voice (Jaya)
    print("\n--- Part 3: Emotional Delivery Styles (Jaya) ---")
    expressive_styles = ["happy", "gentle", "playful", "calm"]
    exp_text = "Hey! I'm Aria, your little AI buddy!"
    for style in expressive_styles:
        desc = build_description("Jaya", style)
        out_file = SAMPLES_DIR / f"expression_jaya_{style}.wav"
        print(f"Generating Emotion [{style}]...")
        meta = engine.generate(exp_text, desc, out_file)
        meta["category"] = "emotional_expression"
        meta["language"] = "en"
        meta["speaker"] = "Jaya"
        meta["emotion"] = style
        results.append(meta)

    # Save Results
    results_path = RESULTS_DIR / "generation_manifest.json"
    with open(results_path, "w", encoding="utf-8") as f:
        json.dump(results, f, indent=2, ensure_ascii=False)
    print(f"\nAll benchmark samples completed! Manifest saved to: {results_path}")
    return results


def main():
    parser = argparse.ArgumentParser(description="ARIA Voice 2.0 Indic Parler-TTS Generator")
    parser.add_argument("--text", type=str, help="Spoken text to synthesize")
    parser.add_argument("--speaker", type=str, default="Jaya", help="Speaker name (e.g. Jaya, Mary, Divya)")
    parser.add_argument("--emotion", type=str, default="neutral", choices=list(STYLE_DESCRIPTIONS.keys()))
    parser.add_argument("--description", type=str, help="Custom style description override")
    parser.add_argument("--output", type=str, help="Output WAV file path")
    parser.add_argument("--device", type=str, default=None, help="Device to use ('cuda:0' or 'cpu')")
    parser.add_argument("--all-presets", action="store_true", help="Generate all standard benchmark samples")
    args = parser.parse_args()

    engine = IndicParlerTtsEngine(device=args.device)
    loaded = engine.load()
    if not loaded:
        sys.exit(1)

    if args.all_presets:
        run_all_presets(engine)
        return

    if not args.text:
        print("Please provide --text or --all-presets. Use --help for usage.")
        return

    desc = args.description or build_description(args.speaker, args.emotion)
    out_file = args.output or (SAMPLES_DIR / f"sample_{int(time.time())}.wav")
    meta = engine.generate(args.text, desc, out_file)
    print(json.dumps(meta, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
