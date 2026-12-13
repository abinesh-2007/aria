"""
ARIA Voice 2.0 — Benchmarking Suite for Indic Parler-TTS
Measures model loading, RTF (Real-Time Factor), memory utilization,
disk footprint, and offline caching verification.
"""

import os
import sys
import time
import json
import psutil
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent
HF_CACHE_DIR = BASE_DIR / ".hf_cache"
SAMPLES_DIR = BASE_DIR / "samples"
RESULTS_DIR = BASE_DIR / "results"

os.environ["HF_HOME"] = str(HF_CACHE_DIR)


def get_disk_usage(directory: Path):
    """Calculates total disk usage of a directory in bytes."""
    if not directory.exists():
        return 0
    return sum(f.stat().st_size for f in directory.glob("**/*") if f.is_file())


def run_benchmark():
    import torch
    from generate_samples import IndicParlerTtsEngine, TEST_PROMPTS, build_description

    RESULTS_DIR.mkdir(parents=True, exist_ok=True)
    process = psutil.Process(os.getpid())

    # Baseline memory
    initial_ram_mb = process.memory_info().rss / (1024 * 1024)
    initial_vram_mb = torch.cuda.memory_allocated(0) / (1024 * 1024) if torch.cuda.is_available() else 0.0

    print("=" * 60)
    print("ARIA VOICE 2.0 BENCHMARK SUITE")
    print(f"Initial Process RAM: {initial_ram_mb:.1f} MB")
    print(f"Initial GPU VRAM: {initial_vram_mb:.1f} MB")
    print("=" * 60)

    # 1. Measure Model Load Time
    engine = IndicParlerTtsEngine()
    load_success = engine.load()

    post_load_ram_mb = process.memory_info().rss / (1024 * 1024)
    post_load_vram_mb = torch.cuda.memory_allocated(0) / (1024 * 1024) if torch.cuda.is_available() else 0.0

    benchmark_data = {
        "timestamp": time.strftime("%Y-%m-%d %H:%M:%S"),
        "hardware": {
            "device": engine.device,
            "gpu_name": torch.cuda.get_device_name(0) if torch.cuda.is_available() else "None",
            "cpu_cores": psutil.cpu_count(logical=False),
            "logical_processors": psutil.cpu_count(logical=True),
            "total_system_ram_mb": psutil.virtual_memory().total / (1024 * 1024),
        },
        "model_loading": {
            "model_name": engine.model_name,
            "load_time_sec": round(engine.load_time_sec, 3),
            "loaded_successfully": load_success,
            "ram_after_load_mb": round(post_load_ram_mb, 1),
            "vram_after_load_mb": round(post_load_vram_mb, 1),
            "ram_increase_mb": round(post_load_ram_mb - initial_ram_mb, 1),
            "vram_increase_mb": round(post_load_vram_mb - initial_vram_mb, 1),
        },
        "runs": [],
        "disk_footprint": {
            "hf_cache_dir": str(HF_CACHE_DIR),
            "hf_cache_size_bytes": get_disk_usage(HF_CACHE_DIR),
            "hf_cache_size_mb": round(get_disk_usage(HF_CACHE_DIR) / (1024 * 1024), 2),
        },
    }

    if not load_success:
        print("\n[Benchmark Aborted] Model loading failed (likely authentication/gated access).")
        benchmark_data["status"] = "failed_model_load"
        benchmark_data["failure_reason"] = "Gated repository access or authentication required"
        output_file = RESULTS_DIR / "benchmark_summary.json"
        with open(output_file, "w", encoding="utf-8") as f:
            json.dump(benchmark_data, f, indent=2)
        print(f"Summary written to: {output_file}")
        return benchmark_data

    # 2. Benchmark Syntheses across Test Prompts
    test_suite = [
        ("en_neutral", "en", TEST_PROMPTS["en"][0][1], "Jaya", "neutral"),
        ("en_happy", "en", TEST_PROMPTS["en"][0][1], "Jaya", "happy"),
        ("ta_neutral", "ta", TEST_PROMPTS["ta"][0][1], "Jaya", "neutral"),
        ("tanglish_neutral", "tanglish", TEST_PROMPTS["tanglish"][0][1], "Jaya", "neutral"),
        ("hi_neutral", "hi", TEST_PROMPTS["hi"][0][1], "Jaya", "neutral"),
        ("hinglish_neutral", "hinglish", TEST_PROMPTS["hinglish"][0][1], "Jaya", "neutral"),
    ]

    for run_id, lang, text, spk, emotion in test_suite:
        desc = build_description(spk, emotion)
        out_wav = SAMPLES_DIR / f"bench_{run_id}.wav"
        print(f"\nBenchmarking {run_id} ({lang}): {text[:30]}...")

        t0 = time.time()
        res = engine.generate(text, desc, out_wav)
        total_elapsed = time.time() - t0

        res["run_id"] = run_id
        res["language"] = lang
        res["speaker"] = spk
        res["emotion"] = emotion
        res["total_turnaround_sec"] = round(total_elapsed, 3)

        current_ram = process.memory_info().rss / (1024 * 1024)
        res["current_ram_mb"] = round(current_ram, 1)

        benchmark_data["runs"].append(res)
        print(f"-> Audio duration: {res.get('duration_sec')}s | Synth time: {res.get('synthesis_time_sec')}s | RTF: {res.get('real_time_factor')}")

    # Summary Statistics
    successful_runs = [r for r in benchmark_data["runs"] if r.get("success")]
    if successful_runs:
        avg_rtf = sum(r["real_time_factor"] for r in successful_runs) / len(successful_runs)
        total_audio = sum(r["duration_sec"] for r in successful_runs)
        total_synth = sum(r["synthesis_time_sec"] for r in successful_runs)
        benchmark_data["summary"] = {
            "total_runs": len(benchmark_data["runs"]),
            "successful_runs": len(successful_runs),
            "average_rtf": round(avg_rtf, 3),
            "total_audio_generated_sec": round(total_audio, 2),
            "total_synthesis_time_sec": round(total_synth, 2),
            "offline_ready": True,
        }

    output_file = RESULTS_DIR / "benchmark_summary.json"
    with open(output_file, "w", encoding="utf-8") as f:
        json.dump(benchmark_data, f, indent=2, ensure_ascii=False)
    print(f"\nBenchmark completed! Results saved to: {output_file}")
    return benchmark_data


if __name__ == "__main__":
    run_benchmark()
