# Private AI Chats

Local chat history, cloud GPU inference only when you need it.

This repo runs Open WebUI locally and connects it to a temporary cloud Ollama
server through an SSH tunnel. Your chats stay in your local Docker volume; the
GPU server can be destroyed when you are done.

## What You Get

- Local Open WebUI at `http://localhost:3000`
- Cloud Ollama on RunPod or Vast.ai
- Private SSH tunnel on local port `11435`
- Simple scripts to start, stop, and pull models

## Requirements

- Docker with the Compose plugin
- `ssh`, `curl`, and `jq`
- One cloud provider CLI:
  - RunPod: install `runpodctl`
  - Vast.ai: install `vastai`, for example with `python3 -m pip install vastai`

Provider CLIs can be installed globally or placed in `bin/` locally. The `bin/`
directory is ignored by git.

## Start The Local UI

```bash
docker compose up -d
```

Open:

```text
http://localhost:3000
```

Open WebUI is configured to call:

```text
http://host.docker.internal:11435
```

When no cloud tunnel is running, model calls fail, but old chats remain visible.

## Profiles

Profiles live in `config/*.env`.

```text
runpod-light   RTX 4090 class, good for 8B-14B models
runpod-heavy   H100 80GB class, intended for 70B models
vast-light     RTX 4090 class on Vast.ai
vast-heavy     >=70 GB VRAM offers on Vast.ai
```

Use one running profile at a time. Open WebUI expects one Ollama tunnel on local
port `11435`.

## First-Time Provider Setup

RunPod:

```bash
scripts/runpod-doctor.sh
```

Vast.ai:

```bash
scripts/vast-doctor.sh --profile vast-light
```

Check local requirements for a profile:

```bash
scripts/doctor.sh --profile vast-light
```

Secrets and local state are stored in ignored directories such as
`.runpod-home/`, `.vast-config/`, `.vast-cache/`, and `state/`.

## Daily Use

Start a cloud server, pull the profile's configured model, and open the tunnel:

```bash
scripts/start-ai.sh --profile vast-light
```

Then chat in Open WebUI.

Stop the tunnel and destroy the cloud instance:

```bash
scripts/stop-ai.sh --profile vast-light
```

This is the important command for stopping hourly cloud billing.

## Pull Another Model

With a server already running:

```bash
scripts/pull-model.sh --profile vast-light qwen2.5-coder:14b
```

The old script name still exists:

```bash
scripts/switch-model.sh --profile vast-light qwen2.5-coder:14b
```

## Search Vast.ai Offers

Preview matching Vast.ai offers before renting:

```bash
scripts/search-offers.sh --profile vast-light
scripts/search-offers.sh --profile vast-heavy
```

Vast charges for GPU time, disk, and bandwidth. Large model downloads use
bandwidth; normal text chat is usually tiny by comparison. Always destroy the
instance when you are done.

## Configuring Models And Hardware

Edit the matching profile in `config/`.

The most common setting is:

```bash
OLLAMA_MODEL=llama3.1:8b
```

Model names should be valid Ollama model names. Check the model exists before
starting an expensive server.

For hardware, adjust provider-specific fields such as:

```bash
RUNPOD_GPU_ID='NVIDIA GeForce RTX 4090'
VAST_SEARCH_QUERY='gpu_name=RTX_4090 num_gpus=1 rentable=true verified=true direct_port_count>=1 inet_down>=200 cuda_vers>=12.4 disk_space>=100'
```

For large models, prefer offers with enough VRAM and good download speed.

## Script Reference

Public scripts:

```text
scripts/start-ai.sh       start cloud server, pull model, open tunnel
scripts/stop-ai.sh        close tunnel and destroy cloud server
scripts/pull-model.sh     pull another model onto the running server
scripts/search-offers.sh  list matching Vast.ai offers
scripts/doctor.sh         check local tools for a profile
```

Provider setup helpers:

```text
scripts/runpod-doctor.sh
scripts/vast-doctor.sh
```

Advanced/compatibility scripts are kept because they are useful while
developing:

```text
scripts/attach-ai.sh
scripts/switch-model.sh
scripts/runpod-create-template.sh
scripts/vast-create-template.sh
scripts/vast-search.sh
```
