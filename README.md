# Private AI Chats

Local chat history, cloud GPU inference on demand.

## Shape of the setup

- Open WebUI runs locally and keeps chat data in a Docker volume.
- The UI points to `http://host.docker.internal:11434`, which should resolve to your machine.
- `scripts/start-ai.sh` starts/attaches to a cloud Ollama server, pulls a model, and opens an SSH tunnel from local port `11434`.
- `scripts/stop-ai.sh` closes the tunnel and terminates the cloud instance.

## First-time local UI setup

1. Copy the config template:

   ```bash
   cp config/example.env config/local.env
   ```

2. Start the local UI:

   ```bash
   docker compose up -d open-webui
   ```

3. Open:

   ```text
   http://localhost:3000
   ```

4. In Open WebUI, set the Ollama connection to:

   ```text
   http://host.docker.internal:11434
   ```

When the cloud tunnel is down, model calls will fail but your old chats remain available.

## RunPod setup

The workspace includes a local `runpodctl` binary in `bin/runpodctl`.

1. Authenticate RunPod:

   ```bash
   scripts/runpod-doctor.sh
   ```

   Paste your RunPod API key into that terminal prompt. The key is stored under `.runpod-home/`, which is ignored by git.

2. Create the private Ollama template:

   ```bash
   scripts/runpod-create-template.sh
   ```

   This uses:

   - image: `ollama/ollama:latest`
   - exposed port: `22/tcp`
   - persistent volume: `100GB` mounted at `/root/.ollama`
   - env vars for Ollama CUDA performance

   It intentionally does not expose Ollama's `11434` port publicly.

## Daily use

Start:

```bash
scripts/start-ai.sh
```

This creates a RunPod pod, waits for SSH info, pulls `OLLAMA_MODEL`, and opens the local tunnel.

Stop:

```bash
scripts/stop-ai.sh
```

This closes the tunnel and deletes the RunPod pod.
