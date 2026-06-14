# RunPod Next Steps

Goal: use `runpodctl` to create a private Ollama template and launch/delete pods on demand.

## 1. Authenticate

Run:

```bash
scripts/runpod-doctor.sh
```

Use a RunPod API key with enough permission to manage pods/templates.

## 2. Create the template

Run:

```bash
scripts/runpod-create-template.sh
```

If the script cannot infer the template ID, copy it from RunPod and set `RUNPOD_TEMPLATE_ID` in `config/local.env`.

## 3. Start

```bash
scripts/start-ai.sh
```

Then open:

```text
http://localhost:3000
```

## 4. Stop

```bash
scripts/stop-ai.sh
```

The stop script deletes the pod to stop GPU billing.

## Manual fallback

If the RunPod CLI output changes and parsing fails, create the pod manually and paste the SSH command into `config/local.env` using `CLOUD_MODE=manual-ssh`.

Avoid exposing Ollama's `11434` port publicly. We only need SSH.

