# AI Hub

A small service that runs AI jobs for the apps of the Home Manager suite (first user: MasterChef). It does three kinds of jobs:

| Kind | Input | Output |
|---|---|---|
| `transcribe` | one audio file (phone recording: m4a, mp3, webm, ogg, wav) | the text |
| `vision` | a prompt and 1–10 images | text, or JSON matching a schema |
| `generate` | a prompt | text, or JSON matching a schema |

The hub knows nothing about recipes. Each app sends its own prompt and JSON schema.

Jobs wait in a queue and run **one at a time**, oldest first: one machine with one GPU does one model call at a time. A client queues a job, gets an id at once, and then polls the job or receives a callback.

- Port: **4010**
- Models: **Ollama** (text and vision) and **whisper.cpp** (speech to text), both on the same machine as the hub.
- On the development laptop no models run. **Fake backends** answer instead (see "Development").

## API

All answers are JSON. If `AI_HUB_TOKEN` is set, job requests need the header `Authorization: Bearer <token>`. The health check is always open.

### `POST /api/jobs`: queue a job

Send JSON, or multipart when there are files.

| Field | Used by | Description |
|---|---|---|
| `kind` | all | `transcribe`, `vision` or `generate` |
| `prompt` | vision, generate (required) | the request to the model |
| `system` | vision, generate | the system message (role, rules, language) |
| `schema` | vision, generate | a JSON schema; the answer is then JSON that matches it. In multipart requests send it as JSON text. |
| `options` | all | model options: `temperature`, `top_p`, `top_k`, `seed`, `num_predict`, `num_ctx`. For transcribe: `prompt` (words to expect, e.g. ingredient names). |
| `file` / `files[]` | transcribe (exactly one), vision (1–10 images) | the files, multipart |
| `client` | all | the app's name, e.g. `masterchef` (for logs) |
| `callback_url` | all | the hub POSTs the finished job here (see below) |

Answer: `202` with the job (see below), or `422` with `{"errors": {"field": ["message"]}}`.

```sh
# Text in, JSON out
curl -X POST localhost:4010/api/jobs -H 'Content-Type: application/json' -d '{
  "kind": "generate", "client": "masterchef",
  "system": "Zamieniasz notatki na przepisy.",
  "prompt": "2 szklanki mąki, jajko, sól. Zagnieć ciasto.",
  "schema": {"type": "object", "required": ["title"], "properties": {"title": {"type": "string"}}}
}'

# Photos in
curl -X POST localhost:4010/api/jobs -F kind=vision -F prompt='Przepisz ten przepis.' \
  -F 'files[]=@kartka1.jpg' -F 'files[]=@kartka2.jpg' -F 'schema=<schema.json'

# A voice memo in
curl -X POST localhost:4010/api/jobs -F kind=transcribe -F file=@notatka.m4a
```

### `GET /api/jobs/:id`: the job and its result

```json
{
  "id": "19f747ec-…", "kind": "generate", "status": "succeeded", "client": "masterchef",
  "queue_position": null,
  "files": [{"filename": "kartka1.jpg", "content_type": "image/jpeg", "size": 1832211}],
  "result": {"text": "{\"title\": …}", "json": {"title": "…"}, "model": "gemma3:12b", "duration_ms": 8423},
  "error": null,
  "created_at": "…", "started_at": "…", "finished_at": "…"
}
```

- `status`: `queued` → `running` → `succeeded`, `failed` or `cancelled`.
- `queue_position`: 1 means the job runs next; `null` when the job is not waiting.
- `result.text`: the model's answer as text (for transcribe: the transcript).
- `result.json`: only with a schema. The hub parses the answer and checks it against the schema. If it does not match, the hub asks the model once more and lists the problems. If the second answer also fails, the job fails.
- `error`: why a job failed, e.g. `Ollama is not reachable at …` or `the job took longer than 15 minutes and was stopped`.

Finished jobs are kept for 7 days. Uploaded files are deleted when the job finishes.

### `DELETE /api/jobs/:id`: cancel

Takes a waiting job out of the queue, or stops a running one. Answers `409` if the job has already finished.

### Callbacks

With `callback_url`, the hub POSTs the same JSON as `GET /api/jobs/:id` to that URL when the job finishes or is cancelled. It retries a few times. Polling always works, so a lost callback only means the client learns the result at its next poll.

### `GET /api/health`

```json
{"status": "ok",
 "backends": {"llm": {"backend": "ollama", "status": "ok", "version": "…", "missing_models": []},
              "transcriber": {"backend": "whisper.cpp", "status": "ok"}},
 "queue": {"queued": 0, "running": 1}}
```

The backend `status` is `ok`, `unreachable` or `models missing` (an Ollama model is not pulled yet).

## Development

```sh
mise exec -- mix setup       # dependencies and the ai_hub_dev database
mise exec -- mix phx.server  # http://localhost:4010
mise exec -- mix precommit   # warnings, formatting, tests
```

In development and tests the **fake backends** answer. They take 1.5 s, like a model, so apps can show their waiting state.

- **Fake transcribe:** returns a fixed Polish text with the file name.
- **Fake generate or vision with a schema:** returns JSON built from the schema. For each value it uses the schema's `examples` (or `default`, `const`, the first `enum` value), otherwise a placeholder of the right type. Put realistic `examples` in your schema and the fake answers look realistic. Models ignore the examples or find them helpful.
- **Fake generate or vision without a schema:** repeats the start of the prompt.

The real backends are tested against stubs (`Req.Test`) that check the exact requests. No model runs in the tests.

## Deployment on the AI machine (Ubuntu)

Everything runs on one Ubuntu machine. Ollama and whisper-server listen only on `127.0.0.1`; the hub listens on the network (port 4010) for the other apps.

### 1. Packages

```sh
sudo apt install -y git build-essential cmake ffmpeg curl postgresql
```

- `ffmpeg` lets whisper-server read phone recordings (see step 3).
- For an NVIDIA GPU: install the NVIDIA driver and the CUDA toolkit (`nvidia-smi` must show the card). Both Ollama and whisper.cpp then use the GPU. Without a GPU everything works on the CPU, only slower.
- Erlang and Elixir: install mise and use the versions from the suite's `mise.toml`, as on the laptop.

### 2. Ollama (text and vision models)

```sh
curl -fsSL https://ollama.com/install.sh | sh   # installs Ollama and its systemd service
ollama pull gemma3:12b                          # the default model in the hub's config
curl http://127.0.0.1:11434/api/version         # check
```

**Choosing the model** is still to do, on this machine. The hub needs one model that:
- follows a JSON schema;
- reads Polish handwriting and printed recipes from photos (vision);
- writes good Polish.

`gemma3:12b` is the starting point: one multimodal model for both text and photos, about 8–9 GB of memory. Compare it with other vision models that fit the machine's GPU memory, on a few real recipes (a photo of a handwritten card, a dictated memo, pasted text). Set the winner in `OLLAMA_TEXT_MODEL` and `OLLAMA_VISION_MODEL`. They can be different models, but two models need memory for both, or Ollama swaps them.

### 3. whisper.cpp (speech to text)

```sh
git clone https://github.com/ggml-org/whisper.cpp ~/whisper.cpp
cd ~/whisper.cpp
cmake -B build -DGGML_CUDA=1        # leave out -DGGML_CUDA=1 without an NVIDIA GPU
cmake --build build -j --config Release
sh ./models/download-ggml-model.sh large-v3-turbo   # → models/ggml-large-v3-turbo.bin
```

- `large-v3-turbo` is accurate for Polish and fast. On a weak CPU-only machine, try `medium` or `small`.
- If the script does not accept the name, see `models/README.md` in the repository for the current model names.

Run the server as a normal user (not root): it accepts uploads and runs ffmpeg on them.

- `-l pl` fixes the language. The language is set when the server starts, not per request.
- `--convert` makes the server convert m4a, mp3, webm and ogg with ffmpeg. Without it, it reads only WAV.

```sh
~/whisper.cpp/build/bin/whisper-server --host 127.0.0.1 --port 8080 \
  -m ~/whisper.cpp/models/ggml-large-v3-turbo.bin -l pl --convert -t 8
```

**Check the answer format once**, because the whisper.cpp docs do not show it:

```sh
curl 127.0.0.1:8080/inference -F file=@some-recording.m4a -F response_format=json
```

The hub expects `{"text": "…"}` and also accepts plain text. If the answer looks different, adjust `text/1` in `lib/ai_hub/backends/whisper_cpp.ex`.

systemd unit `/etc/systemd/system/whisper-server.service` (replace `USER`):

```ini
[Unit]
Description=whisper.cpp server
After=network.target

[Service]
User=USER
ExecStart=/home/USER/whisper.cpp/build/bin/whisper-server --host 127.0.0.1 --port 8080 -m /home/USER/whisper.cpp/models/ggml-large-v3-turbo.bin -l pl --convert -t 8
Restart=on-failure

[Install]
WantedBy=multi-user.target
```

### 4. The hub

```sh
cd ai_hub
mise exec -- mix deps.get --only prod
MIX_ENV=prod mise exec -- mix release
sudo -u postgres createuser -P ai_hub && sudo -u postgres createdb -O ai_hub ai_hub
```

Environment file `/etc/ai_hub.env`:

```sh
PHX_SERVER=true
PORT=4010
PHX_HOST=localhost
DATABASE_URL=ecto://ai_hub:PASSWORD@localhost/ai_hub
SECRET_KEY_BASE=...            # mise exec -- mix phx.gen.secret
AI_HUB_BACKEND=real
OLLAMA_TEXT_MODEL=gemma3:12b
OLLAMA_VISION_MODEL=gemma3:12b
AI_HUB_DATA_DIR=/var/lib/ai_hub
# AI_HUB_TOKEN=...             # optional; then every app must send it
```

Then:

```sh
sudo mkdir -p /var/lib/ai_hub && sudo chown USER /var/lib/ai_hub
set -a; . /etc/ai_hub.env; set +a
_build/prod/rel/ai_hub/bin/ai_hub eval "AiHub.Release.migrate()"
```

systemd unit `/etc/systemd/system/ai_hub.service`:

```ini
[Unit]
Description=AI Hub
After=network.target postgresql.service ollama.service whisper-server.service

[Service]
User=USER
EnvironmentFile=/etc/ai_hub.env
ExecStart=/home/USER/ai_hub/_build/prod/rel/ai_hub/bin/ai_hub start
Restart=on-failure

[Install]
WantedBy=multi-user.target
```

```sh
sudo systemctl daemon-reload
sudo systemctl enable --now whisper-server ai_hub
curl localhost:4010/api/health   # both backends "ok", no missing models
```

Finally, point the apps to the hub, e.g. `AI_HUB_URL=http://<ai-machine>:4010` in MasterChef.

### All settings

| Variable | Default | Meaning |
|---|---|---|
| `AI_HUB_BACKEND` | (fakes) | `real` uses Ollama and whisper.cpp |
| `PORT` | 4010 | the hub's port |
| `OLLAMA_URL` | `http://127.0.0.1:11434` | |
| `OLLAMA_TEXT_MODEL` | `gemma3:12b` | model for generate jobs |
| `OLLAMA_VISION_MODEL` | `gemma3:12b` | model for jobs with images |
| `OLLAMA_KEEP_ALIVE` | `30m` | how long Ollama keeps the model in memory after a job |
| `OLLAMA_NUM_CTX` | 8192 | context length in tokens; long recipes with several photos may need more |
| `WHISPER_URL` | `http://127.0.0.1:8080` | |
| `WHISPER_MODEL_NAME` | `whisper large-v3-turbo` | only shown in results |
| `AI_HUB_JOB_TIMEOUT_MINUTES` | 15 | a job that runs longer is stopped and fails |
| `AI_HUB_DATA_DIR` | `tmp/uploads` | where uploads wait until their job finishes |
| `AI_HUB_TOKEN` | (none) | when set, job requests need `Authorization: Bearer <token>` |
