# AI Chat Mode Feature Module

## Purpose
Conversational AI interface supporting text, voice transcription, multimodal input (camera frames, images), and streaming token display from the local Gemma inference engine.

## Architecture
- `presentation/`: Chat screen, message bubbles, streaming response renderers.
- `domain/`: Chat session repository contract, message entity models.
- `data/`: Local chat database storage adapter.
