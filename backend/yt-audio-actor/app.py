
from __future__ import annotations

import asyncio
import os
import re
import time
import uuid
from contextlib import asynccontextmanager
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Literal, Optional

import httpx
from fastapi import Depends, FastAPI, Header, HTTPException, Request
from fastapi.responses import FileResponse
from mutagen.id3 import APIC, ID3, TIT2, TPE1, TALB
from mutagen.mp4 import MP4, MP4Cover
from pydantic import BaseModel, Field, HttpUrl
import yt_dlp

STORAGE_DIR = Path(os.getenv("STORAGE_DIR", "./storage")).resolve()
STORAGE_DIR.mkdir(parents=True, exist_ok=True)

API_KEY = os.getenv("API_KEY", "").strip()
MAX_CONCURRENT_JOBS = max(1, int(os.getenv("MAX_CONCURRENT_JOBS", "3")))
FILE_TTL_SECONDS = max(60, int(os.getenv("FILE_TTL_SECONDS", "1800")))  # 30 min default
CLEANUP_INTERVAL_SECONDS = 300

SEMAPHORE = asyncio.Semaphore(MAX_CONCURRENT_JOBS)
SAFE_FILENAME_RE = re.compile(r"^[a-zA-Z0-9._-]+$")

class CreateRunRequest(BaseModel):
    url: HttpUrl
    format: Literal["m4a", "mp3"] = "m4a"
    bitrate: str = Field(default="192", pattern=r"^\d{2,3}$")
    proxy: Optional[str] = None

class RunResponse(BaseModel):
    run_id: str
    status: Literal["READY", "RUNNING", "SUCCEEDED", "FAILED"]
    title: Optional[str] = None
    artist: Optional[str] = None
    album: Optional[str] = None
    duration: Optional[float] = None
    format: str = "m4a"
    filename: Optional[str] = None
    download_url: Optional[str] = None
    error: Optional[str] = None
    created_at: float
    updated_at: float

@dataclass
class RunRecord:
    run_id: str
    url: str
    fmt: Literal["m4a", "mp3"]
    bitrate: str
    proxy: Optional[str]
    base_url: str
    status: Literal["READY", "RUNNING", "SUCCEEDED", "FAILED"] = "READY"
    title: Optional[str] = None
    artist: Optional[str] = None
    album: Optional[str] = None
    duration: Optional[float] = None
    filename: Optional[str] = None
    download_url: Optional[str] = None
    error: Optional[str] = None
    created_at: float = field(default_factory=time.time)
    updated_at: float = field(default_factory=time.time)

    def to_response(self) -> RunResponse:
        return RunResponse(
            run_id=self.run_id,
            status=self.status,
            title=self.title,
            artist=self.artist,
            album=self.album,
            duration=self.duration,
            format=self.fmt,
            filename=self.filename,
            download_url=self.download_url,
            error=self.error,
            created_at=self.created_at,
            updated_at=self.updated_at,
        )

RUNS: dict[str, RunRecord] = {}

def verify_api_key(x_api_key: Optional[str] = Header(default=None, alias="X-API-Key")) -> None:
    if API_KEY and x_api_key != API_KEY:
        raise HTTPException(status_code=401, detail="Invalid or missing X-API-Key")

def _embed_metadata(
    file_path: Path,
    fmt: str,
    title: Optional[str],
    artist: Optional[str],
    album: Optional[str],
    thumbnail_url: Optional[str],
) -> None:
    thumb_bytes: Optional[bytes] = None
    thumb_mime = "image/jpeg"
    if thumbnail_url:
        try:
            with httpx.Client(timeout=10.0, follow_redirects=True) as client:
                resp = client.get(thumbnail_url)
                if resp.status_code == 200 and resp.content:
                    thumb_bytes = resp.content
                    ctype = resp.headers.get("content-type", "").lower()
                    if "png" in ctype:
                        thumb_mime = "image/png"
        except Exception:
            thumb_bytes = None

    try:
        if fmt == "m4a":
            audio = MP4(str(file_path))
            if title:
                audio["\xa9nam"] = [title]
            if artist:
                audio["\xa9ART"] = [artist]
            if album:
                audio["\xa9alb"] = [album]
            if thumb_bytes:
                img_fmt = MP4Cover.FORMAT_PNG if "png" in thumb_mime else MP4Cover.FORMAT_JPEG
                audio["covr"] = [MP4Cover(thumb_bytes, imageformat=img_fmt)]
            audio.save()
        elif fmt == "mp3":
            try:
                tags = ID3(str(file_path))
            except Exception:
                tags = ID3()
            if title:
                tags.add(TIT2(encoding=3, text=title))
            if artist:
                tags.add(TPE1(encoding=3, text=artist))
            if album:
                tags.add(TALB(encoding=3, text=album))
            if thumb_bytes:
                tags.add(APIC(encoding=3, mime=thumb_mime, type=3, desc="Cover", data=thumb_bytes))
            tags.save(str(file_path))
    except Exception:
        pass

def _extract_audio_blocking(record: RunRecord) -> dict[str, Any]:
    if record.url.rstrip("/") in ("https://music.youtube.com", "https://www.youtube.com", "https://youtube.com"):
        raise RuntimeError("Missing song video URL (received home page URL instead of /watch?v=...).")

    out_template = str(STORAGE_DIR / f"{record.run_id}.%(ext)s")
    ydl_opts: dict[str, Any] = {
        "format": "bestaudio/best",
        "outtmpl": out_template,
        "noplaylist": True,
        "keepvideo": False,
        "prefer_ffmpeg": True,
        "retries": 3,
        "fragment_retries": 3,
        "quiet": True,
        "no_warnings": True,
        "postprocessors": [
            {
                "key": "FFmpegExtractAudio",
                "preferredcodec": record.fmt,
                "preferredquality": record.bitrate,
            }
        ],
    }
    if record.proxy:
        ydl_opts["proxy"] = record.proxy

    with yt_dlp.YoutubeDL(ydl_opts) as ydl:
        info = ydl.extract_info(record.url, download=True)

    filename = f"{record.run_id}.{record.fmt}"
    final_path = STORAGE_DIR / filename
    if not final_path.exists():
        matches = sorted(STORAGE_DIR.glob(f"{record.run_id}.*"))
        if not matches:
            raise RuntimeError("Audio extraction completed but output file was not found.")
        final_path = matches[0]
        filename = final_path.name

    title = info.get("track") or info.get("title")
    artist = info.get("artist") or info.get("uploader") or info.get("channel")
    album = info.get("album")
    duration = info.get("duration")
    thumbnail_url = info.get("thumbnail")

    _embed_metadata(final_path, record.fmt, title, artist, album, thumbnail_url)

    return {
        "filename": filename,
        "title": title,
        "artist": artist,
        "album": album,
        "duration": float(duration) if duration is not None else None,
    }

async def _run_job(record: RunRecord) -> None:
    async with SEMAPHORE:
        record.status = "RUNNING"
        record.updated_at = time.time()
        try:
            result = await asyncio.to_thread(_extract_audio_blocking, record)
            record.filename = result["filename"]
            record.title = result["title"]
            record.artist = result["artist"]
            record.album = result["album"]
            record.duration = result["duration"]
            record.download_url = f"{record.base_url}/v1/storage/{record.filename}"
            record.status = "SUCCEEDED"
        except Exception as exc:
            record.status = "FAILED"
            record.error = str(exc)
        finally:
            record.updated_at = time.time()

async def _cleanup_loop() -> None:
    while True:
        await asyncio.sleep(CLEANUP_INTERVAL_SECONDS)
        now = time.time()
        for path in STORAGE_DIR.iterdir():
            if not path.is_file():
                continue
            try:
                if now - path.stat().st_mtime > FILE_TTL_SECONDS:
                    path.unlink(missing_ok=True)
            except Exception:
                pass
        stale_ids = [rid for rid, rec in RUNS.items() if now - rec.updated_at > FILE_TTL_SECONDS * 2]
        for rid in stale_ids:
            RUNS.pop(rid, None)

@asynccontextmanager
async def lifespan(_: FastAPI):
    task = asyncio.create_task(_cleanup_loop())
    try:
        yield
    finally:
        task.cancel()

app = FastAPI(title="YT Audio Actor", version="1.0.0", lifespan=lifespan)

@app.get("/health")
async def health() -> dict[str, Any]:
    return {
        "status": "ok",
        "max_concurrent_jobs": MAX_CONCURRENT_JOBS,
        "active_runs": sum(1 for r in RUNS.values() if r.status == "RUNNING"),
    }

@app.post("/v1/runs", response_model=RunResponse, dependencies=[Depends(verify_api_key)])
async def create_run(payload: CreateRunRequest, request: Request) -> RunResponse:
    run_id = uuid.uuid4().hex
    base_url = str(request.base_url).rstrip("/")
    record = RunRecord(
        run_id=run_id,
        url=str(payload.url),
        fmt=payload.format,
        bitrate=payload.bitrate,
        proxy=payload.proxy,
        base_url=base_url,
    )
    RUNS[run_id] = record
    asyncio.create_task(_run_job(record))
    return record.to_response()

@app.get("/v1/runs/{run_id}", response_model=RunResponse, dependencies=[Depends(verify_api_key)])
async def get_run(run_id: str) -> RunResponse:
    record = RUNS.get(run_id)
    if not record:
        raise HTTPException(status_code=404, detail="Run not found")
    return record.to_response()

@app.get("/v1/storage/{filename}", dependencies=[Depends(verify_api_key)])
async def download_file(filename: str) -> FileResponse:
    if not SAFE_FILENAME_RE.match(filename):
        raise HTTPException(status_code=400, detail="Invalid filename")
    path = (STORAGE_DIR / filename).resolve()
    if path.parent != STORAGE_DIR or not path.exists():
        raise HTTPException(status_code=404, detail="File not found")
    media_type = "audio/mp4" if filename.endswith(".m4a") else "audio/mpeg"
    return FileResponse(path=path, media_type=media_type, filename=filename)

@app.delete("/v1/storage/{filename}", dependencies=[Depends(verify_api_key)])
async def delete_file(filename: str) -> dict[str, Any]:
    if not SAFE_FILENAME_RE.match(filename):
        raise HTTPException(status_code=400, detail="Invalid filename")
    path = (STORAGE_DIR / filename).resolve()
    if path.parent != STORAGE_DIR:
        raise HTTPException(status_code=400, detail="Invalid path")
    if path.exists():
        path.unlink(missing_ok=True)
        return {"deleted": True, "filename": filename}
    return {"deleted": False, "filename": filename}
