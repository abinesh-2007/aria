import os
import sys

# Ensure HF cache is on drive A:
os.environ["HF_HOME"] = os.path.abspath("voice_lab/.hf_cache")

print("Checking Hugging Face model access for ai4bharat/indic-parler-tts...")
try:
    from transformers import AutoTokenizer, AutoConfig
    from parler_tts import ParlerTTSForConditionalGeneration

    cfg = AutoConfig.from_pretrained("ai4bharat/indic-parler-tts")
    print(f"Config loaded successfully! Model type: {cfg.model_type}")
    print(f"Sampling rate: {getattr(cfg, 'sampling_rate', 'unknown')}")
    print(f"Prompt tokenizer name: {getattr(cfg, 'prompt_tokenizer_name', 'unknown')}")

    tokenizer = AutoTokenizer.from_pretrained("ai4bharat/indic-parler-tts")
    print(f"Main text tokenizer loaded! Vocab size: {len(tokenizer)}")

    prompt_tok_name = getattr(cfg, "prompt_tokenizer_name", "google/flan-t5-large")
    prompt_tokenizer = AutoTokenizer.from_pretrained(prompt_tok_name)
    print(f"Prompt tokenizer ({prompt_tok_name}) loaded! Vocab size: {len(prompt_tokenizer)}")

    print("\nAccess confirmed: ai4bharat/indic-parler-tts is public and accessible without gate!")
except Exception as e:
    print(f"\nError accessing model: {type(e).__name__}: {e}", file=sys.stderr)
    sys.exit(1)
