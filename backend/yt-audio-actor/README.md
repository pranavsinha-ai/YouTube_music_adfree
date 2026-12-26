# YT Audio Actor (Self-Hosted Apify-Style Backend)

Asynchronous FastAPI + `yt-dlp` + FFmpeg service that extracts `.m4a` (hardware-accelerated on Apple platforms) or `.mp3` audio with embedded title, artist, album, and cover art metadata.

> **Compliance Notice:** Intended strictly for user-permitted, royalty-free, or personal content workflows.

## Quick Start

```bash
cd backend/yt-audio-actor
docker compose up --build -d
```

Optional API key protection:

```bash
API_KEY="your-secret-key" docker compose up --build -d
```

Check health:

```bash
curl http://localhost:8000/health
```

## API Endpoints

- `GET /health` — Server status & active job count.
- `POST /v1/runs` — Body: `{ "url": "...", "format": "m4a", "bitrate": "192" }` (optional `proxy`, optional `X-API-Key` header).
- `GET /v1/runs/{run_id}` — Poll status (`READY`, `RUNNING`, `SUCCEEDED`, `FAILED`) and receive `download_url` + metadata.
- `GET /v1/storage/{filename}` — Stream the extracted audio file.
- `DELETE /v1/storage/{filename}` — Immediately purge the file after verified client download.

## Keeping `yt-dlp` Up to Date

Add a weekly cron job on the Docker host:

```cron
0 3 * * 0 cd /path/to/backend/yt-audio-actor && docker compose exec -T yt-audio-actor pip install --upgrade --no-cache-dir "yt-dlp[default]" && docker compose restart yt-audio-actor
```

Files older than `FILE_TTL_SECONDS` (default 30 minutes) are automatically purged by the background cleanup task.
