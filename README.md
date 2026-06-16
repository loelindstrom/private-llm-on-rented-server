# Private AI Chats

Local chat history, cloud GPU inference on demand.

## Shape of the setup

- Open WebUI runs locally and keeps chat data in a Docker volume.
- The UI points to `http://host.docker.internal:11435`.
- `scripts/start-ai.sh` starts a cloud Ollama server, pulls a model, and opens an SSH tunnel.
- `scripts/stop-ai.sh` closes the tunnel and terminates the cloud instance.

## First-time local UI setup

1. Start the local UI:

   ```bash
   docker compose up -d open-webui
   ```

2. Open:

   ```text
   http://localhost:3000
   ```

Open WebUI is configured by `compose.yaml` to use:

```text
http://host.docker.internal:11435
```

When the cloud tunnel is down, model calls will fail but your old chats remain available.

## RunPod setup

The workspace includes a local `runpodctl` binary in `bin/runpodctl`.

1. Authenticate RunPod:

   ```bash
   scripts/runpod-doctor.sh
   ```

   Paste your RunPod API key into that terminal prompt. The key is stored under `.runpod-home/`, which is ignored by git.

Templates are optional. The default scripts create a pod directly from the configured RunPod image, install/start Ollama over SSH, and keep Ollama private behind the SSH tunnel.

## Profiles

Configs live in `config/*.env`.

- `runpod-light`: RTX 4090, good default for 8B-14B models.
- `runpod-heavy`: H100 80GB, intended for Llama 3.3 70B class models.
- `vast-light`: automated Vast.ai rental for RTX 4090 class light runs.
- `vast-heavy`: automated Vast.ai rental for >=70 GB VRAM heavy runs.
- `vast-manual`: use a Vast.ai instance you rented yourself, then paste SSH details into the config.
- `local`: default alias for the light RunPod setup.
- `heavy`: backward-compatible alias for the old heavy RunPod setup.

Open WebUI has one configured Ollama URL, so run one cloud tunnel at a time on local port `11435`.

## Daily use

Light profile, RTX 4090, default:

```bash
scripts/start-ai.sh
```

Equivalent named profile:

```bash
scripts/start-ai.sh --profile runpod-light
```

Heavy profile, H100 80GB, Llama 3.3 70B:

```bash
scripts/start-ai.sh --profile runpod-heavy
```

Equivalent explicit form:

```bash
AI_CONFIG=config/runpod-heavy.env scripts/start-ai.sh
```

This creates a RunPod pod, waits for SSH info, pulls `OLLAMA_MODEL`, and opens the local tunnel.

Stop:

```bash
scripts/stop-ai.sh
```

This closes the tunnel and deletes the RunPod pod.

Switch/pull another model on the current pod:

```bash
scripts/switch-model.sh qwen2.5-coder:14b
```

Attach to an existing pod and reopen the tunnel:

```bash
scripts/attach-ai.sh
```

## Vast.ai automated mode

Install the Vast CLI if needed:

```bash
pip install vastai
```

Authenticate once:

```bash
scripts/vast-doctor.sh
```

This stores the API key under `.vast-config/`, which is ignored by git.

Preview matching offers:

```bash
scripts/vast-search.sh --profile vast-light
scripts/vast-search.sh --profile vast-heavy
```

Start a Vast instance, wait for SSH, pull the model, and open the tunnel:

```bash
scripts/start-ai.sh --profile vast-light
scripts/start-ai.sh --profile vast-heavy
```

Stop and destroy the Vast instance:

```bash
scripts/stop-ai.sh --profile vast-light
```

Vast templates are optional. The automated profiles pass image/env/SSH settings directly to `vastai create instance`. If you want a saved template anyway:

```bash
scripts/vast-create-template.sh --profile vast-light
```

Then set `VAST_USE_TEMPLATE=1` in the matching config. The template hash is stored in `state/vast-template-hash`.

## Vast.ai manual mode

This keeps Vast support separate from the working RunPod automation.

1. Rent a Vast.ai instance with SSH access and an Ollama-capable image, for example `vastai/ollama`.
2. Copy `config/vast-manual.env` or edit it directly.
3. Fill:

   ```bash
   SSH_TARGET=root@your.vast.host
   SSH_PORT=12345
   SSH_IDENTITY_FILE=~/.ssh/your_key_if_needed
   ```

4. Start or attach the tunnel:

   ```bash
   scripts/start-ai.sh --profile vast-manual
   ```

5. Stop the local tunnel when done:

   ```bash
   scripts/stop-ai.sh --profile vast-manual
   ```

Unless `TERMINATE_COMMAND` is filled in `config/vast-manual.env`, stopping only closes the tunnel. You must stop or destroy the Vast instance in Vast's UI.

On Vast, look for offers with good `inet_down` when downloading large models. A server showing 18 MB/s is about 144 Mbps; a 40-45 GB model can take roughly 40 minutes before retries or overhead.
