# llm-api

A FastAPI service that serves an open-source LLM (llama3.2:1b via Ollama) and measures its performance on every request: latency, tokens generated, and tokens/sec. Containerized with Docker, built and pushed by GitHub Actions, **running on Kubernetes (k3s)** on an Azure VM (CPU only), served over HTTPS behind Nginx with API keys, monitored with Prometheus + Grafana (including an alert when the model is unreachable), and administered privately through Tailscale.

**Live:** https://kesoiso.duckdns.org (chat page; asks for an API key)

![Grafana dashboard: average latency](screenshots/grafana-average-latency.png)

## Architecture

### Request flow

```
Browser
 → NSG (Azure firewall: only 80/443 open to the internet)
 → Nginx (HTTPS on 443, Certbot certificate, serves the chat page)
 → reverse proxy to localhost:30080 (Kubernetes NodePort)
 → Service llm-api-svc (finds the pod by its label app: llm-api)
 → Pod (Deployment llm-api, container port 8000)
 → Uvicorn (server, runs the app)
 → FastAPI (checks X-API-Key → 401 if missing/wrong; Pydantic checks the request body)
 → predict() → requests.post()
 → Ollama (on the VM, 10.42.0.1:11434, llama3.2:1b)
 → answer + metrics back to the browser
```

If the pod crashes or is deleted, the Deployment creates a new one. The new pod gets a new IP, but the Service keeps the same address, so Nginx never needs to change.

### Monitoring flow

```
llm-api /metrics (localhost:30080)  →  Prometheus (scrapes every 15 s, keeps history)  →  Grafana (dashboard + alert)
```

### Admin access

SSH, Grafana and Prometheus are **not** open to the internet. I reach them through **Tailscale** (a private VPN between my laptop and the VM), so my changing home IP doesn't matter and no inbound ports are needed for admin work.

## Tech stack

- **Model:** llama3.2:1b, served by Ollama
- **API:** Python, FastAPI, Uvicorn, Pydantic
- **Container:** Docker, Docker Hub (`kesoiso/llm-api`)
- **Orchestration:** Kubernetes (k3s, single node): Deployment, NodePort Service, Secret
- **CI/CD:** GitHub Actions
- **Cloud:** Azure VM (Ubuntu 24.04, 2 vCPU, 4 GB RAM + 2 GB swap, CPU only)
- **Web server / security:** Nginx (reverse proxy), HTTPS with Certbot, DuckDNS domain, API keys, Tailscale
- **Monitoring:** prometheus_client (Python), Prometheus, Grafana

## Endpoints

| Endpoint | Method | What it does |
|---|---|---|
| `/` | GET | Health message |
| `/predict` | POST | Sends a prompt to the model, returns the answer + latency, tokens, tokens/sec. Needs `X-API-Key` header |
| `/metrics` | GET | Metrics in Prometheus text format |
| `/docs` | GET | Swagger UI to test the API in the browser |

## How to run it

You need Ollama running with the model: `ollama pull llama3.2:1b`

`/predict` reads the allowed keys from the `API_KEYS` environment variable (comma-separated, no spaces, e.g. `API_KEYS=key1,key2`). If it's not set, every request gets 401 (fail closed). To revoke someone, remove their key and restart the app (keys are read once at startup).

### 1. Laptop (Python)

```bash
python -m venv venv
source venv/Scripts/activate    # Windows Git Bash
pip install -r requirements.txt
export API_KEYS=test123         # fake key for local testing
uvicorn main:app --reload
```

Open http://127.0.0.1:8000/docs

### 2. Laptop (Docker Compose)

```bash
export API_KEYS=test123
docker compose up --build
```

Open http://127.0.0.1:5000/docs

### 3. Kubernetes (k3s on a Linux VM): current setup

1. Install k3s without its built-in Traefik/servicelb (they clash with Nginx on 80/443). `/etc/rancher/k3s/config.yaml`:
   ```yaml
   disable:
     - traefik
     - servicelb
   ```
2. Let pods reach Ollama: make Ollama listen on all addresses (`sudo systemctl edit ollama`):
   ```
   [Service]
   Environment="OLLAMA_HOST=0.0.0.0"
   ```
   Pods reach it at `10.42.0.1:11434` (the VM's side of the k3s pod network).
3. Create the Secret from a key file (keys never go in the YAML):
   ```bash
   # ~/llm-api.env contains one line: API_KEYS=<key1>,<key2>
   chmod 600 ~/llm-api.env
   sudo kubectl create secret generic llm-api-secret --from-env-file=$HOME/llm-api.env
   ```
4. Apply the Deployment and the Service:
   ```bash
   sudo kubectl apply -f k8s/llm-api.yaml
   sudo kubectl apply -f k8s/llm-api-svc.yaml
   sudo kubectl get pods,svc
   ```
5. Point Nginx at the NodePort: `proxy_pass http://localhost:30080;` → `sudo nginx -t` → `sudo systemctl reload nginx`

### 4. Docker only on a VM (previous setup, kept as a rollback)

```bash
chmod 600 ~/llm-api.env
docker run -d --name llm-api --network host --restart unless-stopped \
  -e OLLAMA_URL=http://localhost:11434/api/generate \
  --env-file ~/llm-api.env \
  kesoiso/llm-api
```

With this setup, Nginx uses `proxy_pass http://localhost:8000;`.

## Example request

Missing or wrong key → 401 Unauthorized.

```bash
curl -X POST https://kesoiso.duckdns.org/predict \
  -H "Content-Type: application/json" \
  -H "X-API-Key: YOUR_API_KEY" \
  -d '{"prompt": "What is Docker?"}'
```

### Example response

```json
{
  "ai_response": "...",
  "latency_seconds": 20.66,
  "tokens_generated": 67,
  "tokens_per_second": 8.93
}
```

## Monitoring

### Metrics exposed at `/metrics`

| Metric | Type | Meaning |
|---|---|---|
| `predict_requests_total` | Counter | Requests to /predict that passed the key check (success + failed) |
| `predict_errors_total` | Counter | Failed requests (503: model unreachable) |
| `predict_latency_seconds` | Histogram | Latency of successful requests, buckets: 5, 10, 20, 30, 60, 120 s |

### Run Prometheus and Grafana (on the same VM, as Docker containers)

Prometheus config: `monitoring/prometheus.yml` (scrapes `localhost:30080/metrics`, the Kubernetes NodePort, every 15 s).

```bash
docker run -d --name prometheus --network host --restart unless-stopped \
  -v ~/monitoring/prometheus.yml:/etc/prometheus/prometheus.yml \
  prom/prometheus

docker run -d --name grafana --network host --restart unless-stopped \
  grafana/grafana
```

After editing `prometheus.yml`, run `docker restart prometheus` (it reads the config only at startup).

- Prometheus: `http://<TAILSCALE_IP>:9090`
- Grafana: `http://<TAILSCALE_IP>:3000` (add Prometheus as a data source: `http://localhost:9090`)

### Grafana dashboard: llm-api monitoring

| Panel | PromQL |
|---|---|
| Total requests | `predict_requests_total` |
| Errors | `predict_errors_total` |
| Average latency | `predict_latency_seconds_sum / predict_latency_seconds_count` |
| Latency buckets | `predict_latency_seconds_bucket` |
| Requests per second | `rate(predict_requests_total[5m])` |
| Total requests (stat) | `predict_requests_total` |

### Alert: "Model unreachable"

- Rule: `increase(predict_errors_total[5m]) > 0`, checked every 1 minute, pending period 1 minute
- Tested by stopping Ollama on purpose: 503s → Pending → Firing → restarted Ollama → back to Normal after ~5 minutes

![Alert firing](screenshots/alert-firing.png)

## Results (CPU only, no GPU)

| Where | Latency | Tokens | Tokens/sec | Note |
|---|---|---|---|---|
| Laptop (cold start) | 51 s | — | — | model loading |
| Laptop (warm start) | 7 s | — | ~8–10 | model already loaded |
| Laptop (Docker Hub image) | 13.17 s | 31 | 8.38 | |
| Azure VM (cold) | 110.37 s | 731 | 8.16 | ~17.5 s model load |
| Azure VM (after reboot) | 20.66 s | 67 | 8.93 | 13.16 s overhead |
| Azure VM (long answer) | 51.67 s | 322 | 8.10 | |
| Azure VM (short answer) | 14.04 s | 18 | 9.03 | |
| Azure VM (Prometheus average, 4 requests) | 48.29 s | — | — | all between 30 and 60 s |
| Azure VM on Kubernetes (cold) | 37.6 s | 18 | 8.3 | via NodePort 30080 |

### Key findings

- Cold start is the biggest delay (up to 51 s on the laptop).
- A 2 vCPU cloud VM is about as fast as my laptop: ~8–9 tokens/sec on CPU.
- Speed stays the same, so longer answers take longer: 18 tokens = 14 s, 322 tokens = 52 s.
- Moving to Kubernetes didn't change tokens/sec: the model is the bottleneck, not the container platform.
- The average latency went up when I expected it to go down (cold start after idle + long answers). Measure, don't assume.

## What I learned

- **Debugging a 503:** the VM got traffic, but the container couldn't reach Ollama because of a typo in an env variable. Lesson: check, don't assume.
- **Debugging a site outage after installing k3s:** k3s's built-in Traefik claimed ports 80/443 and its firewall rules silently dropped traffic before Nginx saw it. Found it step by step (timeout = dropped, refused = nothing listening), disabled Traefik/servicelb, and removed a leftover service stuck on a finalizer.
- **Docker:** build once, run anywhere (laptop, CI runner, cloud VM, Kubernetes).
- **Kubernetes:** Deployments keep pods running, Services give a stable address in front of pods whose IPs change, labels and selectors connect them, Secrets keep keys out of YAML, and `localhost` inside a pod means the pod itself.
- **Environment variables:** the same image works in different environments.
- **CI/CD with GitHub Actions:** every push is tested, built and pushed to Docker Hub automatically.
- **Cloud VMs in practice:** SSH, firewalls (NSG), ports, swap, auto-restart, cost control.
- **Monitoring:** Counter vs Histogram, scraping, PromQL (`rate()`, `increase()`), dashboards and alerts.
- **HTTP:** GET vs POST, status codes (200, 401, 405, 422, 503), JSON and YAML.
- **Security (defense in depth):** HTTPS with Nginx + Certbot, only 80/443 open to the internet, admin access (SSH, Grafana, Prometheus) only through Tailscale, API keys on /predict (fail closed, keys kept out of code, YAML and bash history, key file chmod 600).
- Small models (1B) hallucinate facts, so measure and verify.

## Next steps

- Terraform: create the VM, network and NSG as code
- Grafana alert notifications (email/Slack)
- Run Ollama inside the cluster too, then try more than one replica
- vLLM on a GPU (Colab/Kaggle) and compare tokens/sec
