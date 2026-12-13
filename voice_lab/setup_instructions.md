# ARIA Voice 2.0 — Voice Lab Setup Instructions

This guide provides instructions to run the **Indic Parler-TTS** voice laboratory in `A:\app\voice_lab`.

---

## 1. Environment & Prerequisites

The voice lab uses an isolated Python virtual environment configured at:
```
A:\app\voice_lab\.venv
```

- **Operating System:** Windows 11
- **Python Version:** 3.13 (64-bit)
- **PyTorch:** 2.14.1+cu126 (CUDA 12.6 enabled)
- **Detected GPU:** NVIDIA GeForce RTX 3050 6GB Laptop GPU
- **Available Disk Space:**
  - Drive A: ~148 GB Free (all models and caches are stored here)
  - Drive C: ~6.6 GB Free (protected; no large caches written to C:)

---

## 2. Crucial: Hugging Face Access & Authentication

The `ai4bharat/indic-parler-tts` model repository is **GATED** on Hugging Face.

### User Action Steps:
1. Open your web browser and navigate to:
   **[https://huggingface.co/ai4bharat/indic-parler-tts](https://huggingface.co/ai4bharat/indic-parler-tts)**
2. Log in with your Hugging Face account (or create one if needed).
3. Click **"Acknowledge / Access repository"** to accept the model terms and license.
4. Generate a Hugging Face user access token (with `read` permissions) at:
   **[https://huggingface.co/settings/tokens](https://huggingface.co/settings/tokens)**
5. Open a terminal, activate the venv, and authenticate:
   ```powershell
   cd A:\app
   .\voice_lab\.venv\Scripts\Activate.ps1
   huggingface-cli login
   ```
6. When prompted, paste your Hugging Face access token. (Do not paste tokens in public logs or chat).

---

## 3. Storage & Cache Isolation

To prevent filling up Drive C: (which has only ~6.6 GB remaining), the scripts automatically set:
```powershell
$env:HF_HOME = "A:\app\voice_lab\.hf_cache"
```
The ~3.5 GB safetensors model weights and tokenizers will be downloaded directly into `A:\app\voice_lab\.hf_cache`.

---

## 4. Running Generation Scripts

### Generate All Standard Benchmark Samples
Once authenticated, generate the complete set of multilingual and emotional samples:
```powershell
cd A:\app
.\voice_lab\.venv\Scripts\python.exe voice_lab\generate_samples.py --all-presets
```

### Generate a Single Custom Utterance
```powershell
cd A:\app
.\voice_lab\.venv\Scripts\python.exe voice_lab\generate_samples.py `
  --text "Hey! I'm Aria, your little AI buddy!" `
  --speaker "Jaya" `
  --emotion "happy" `
  --output "voice_lab\samples\custom_sample.wav"
```

### Run Benchmarking Suite
```powershell
cd A:\app
.\voice_lab\.venv\Scripts\python.exe voice_lab\benchmark.py
```

---

## 5. Listening Review

Open `A:\app\voice_lab\index.html` in any web browser to play, compare, and rate the generated WAV samples offline.
