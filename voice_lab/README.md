# ARIA Voice 2.0 — Multilingual Voice Prototype Lab (`voice_lab`)

**Status:** Research & Evaluation Prototype (Isolated from ARIA Production App)  
**Target Architecture:** `ai4bharat/indic-parler-tts`  
**Host Application:** ARIA Offline-First AI Companion (`A:\app`)  

---

## 1. Purpose & Scope

This laboratory evaluates whether **AI4Bharat Indic Parler-TTS** can provide a unified, natural, emotionally expressive voice for ARIA across:
1. **English** (US / Indian English)
2. **Tamil** (Script)
3. **Tanglish** (Romanized Tamil code-switching)
4. **Hindi** (Devanagari script)
5. **Hinglish** (Romanized Hindi code-switching)

### Safety & Isolation Boundaries:
- **Zero modification to production ARIA code**: Flutter files, Sherpa-ONNX, and Android native TTS fallback remain untouched.
- **Dedicated Python Virtual Environment**: All dependencies run in `A:\app\voice_lab\.venv`.
- **Dedicated Drive A: Cache**: Model weights (~3.5 GB) and pip wheels are stored in `A:\app\voice_lab\.hf_cache` to protect Drive C:.
- **Research Evaluation Only**: Desktop inference does not imply immediate Android mobile feasibility.

---

## 2. Directory Structure

```
A:\app\voice_lab/
├── .venv/                     # Dedicated Python 3.13 + PyTorch CUDA 12.6 venv
├── .hf_cache/                 # Isolated Hugging Face model cache (Drive A:)
├── .pip_cache/                # Isolated pip wheel cache
├── README.md                  # This overview
├── setup_instructions.md      # Step-by-step setup and HF authentication guide
├── requirements.txt           # Pinned dependency manifest
├── generate_samples.py        # Standalone audio generation script
├── benchmark.py               # Latency, memory, and RTF benchmarking script
├── check_access.py            # Diagnostic script for Hugging Face access check
├── index.html                 # Offline HTML listening & comparison player
├── samples/                   # Generated WAV audio files
├── results/                   # Benchmark JSON outputs and metrics
└── reports/                   # Performance and listening review logs
```

---

## 3. Candidate Voice Profiles

Indic Parler-TTS controls speakers and prosody via text descriptions.

| Speaker Name | Primary Language | Role in Evaluation |
|---|---|---|
| **Jaya** | Tamil / Indic Multilingual | **Unified Voice Candidate**: Tested across English, Tamil, and Hindi for cross-language identity |
| **Mary** | English | Language Reference Baseline for English |
| **Divya** | Hindi | Language Reference Baseline for Hindi |

### Delivery Styles Tested:
- **Neutral & Friendly**
- **Happy & Excited**
- **Gentle & Comforting**
- **Playful & Energetic**
- **Calm & Explanatory**

---

## 4. Hardware Baseline Detected

- **CPU:** 13th Gen Intel Core i5-13420H (8 cores / 12 logical processors)
- **RAM:** 16 GB DDR (16.4 GB total, ~4.2 GB free)
- **GPU:** NVIDIA GeForce RTX 3050 6GB Laptop GPU (6144 MiB VRAM)
- **CUDA:** 13.1 driver / CUDA 12.6 PyTorch runtime
- **Storage:** Drive A: 148 GB Free (Cache target) | Drive C: 6.6 GB Free (Protected)
