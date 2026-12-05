"""MiMusica API: extrae el audio de un link (YouTube u otros sitios soportados por yt-dlp).

Flujo:
  POST /api/jobs {url}           -> crea un trabajo (202)
  GET  /api/jobs/{id}            -> estado: queued | running | done | error
  GET  /api/jobs/{id}/audio      -> archivo de audio (m4a/AAC, sin recodificar si es posible)
  GET  /api/jobs/{id}/thumbnail  -> caratula jpg (si existe)
  DELETE /api/jobs/{id}          -> borra los archivos del servidor

Los archivos viven en disco local temporal y se borran solos tras JOB_TTL_SECONDS.
Con Azure Container Apps en scale-to-zero esto es suficiente: la app descarga el
archivo apenas el trabajo termina.
"""

from __future__ import annotations

import asyncio
import os
import re
import secrets
import shutil
import time
import uuid
from contextlib import asynccontextmanager
from dataclasses import dataclass, field
from pathlib import Path
from typing import Literal

import yt_dlp
from fastapi import Depends, FastAPI, Header, HTTPException, status
from fastapi.responses import FileResponse
from pydantic import BaseModel, Field

API_KEY = os.environ.get("API_KEY", "")
WORK_DIR = Path(os.environ.get("WORK_DIR", "/tmp/mimusica-jobs"))
MAX_DURATION = int(os.environ.get("MAX_DURATION_SECONDS", "1200"))  # 20 min
JOB_TTL = int(os.environ.get("JOB_TTL_SECONDS", "3600"))
MAX_CONCURRENT = int(os.environ.get("MAX_CONCURRENT_JOBS", "2"))
COOKIES_FILE = os.environ.get("YTDLP_COOKIES_FILE")  # opcional, ver docs
MAX_PLAYLIST_ITEMS = int(os.environ.get("MAX_PLAYLIST_ITEMS", "200"))

AUDIO_EXTS = {".m4a", ".mp3", ".opus", ".ogg", ".webm", ".aac", ".flac", ".wav"}
IMAGE_EXTS = {".jpg", ".jpeg", ".png", ".webp"}

JobStatus = Literal["queued", "running", "done", "error"]


@dataclass
class Job:
    id: str
    url: str
    status: JobStatus = "queued"
    error: str | None = None
    title: str | None = None
    artist: str | None = None
    album: str | None = None
    duration: float | None = None
    audio_path: Path | None = None
    thumbnail_path: Path | None = None
    created_at: float = field(default_factory=time.time)

    def public(self) -> dict:
        return {
            "id": self.id,
            "url": self.url,
            "status": self.status,
            "error": self.error,
            "title": self.title,
            "artist": self.artist,
            "album": self.album,
            "duration": self.duration,
            "audio_ext": self.audio_path.suffix.lstrip(".") if self.audio_path else None,
            "has_thumbnail": self.thumbnail_path is not None,
        }


JOBS: dict[str, Job] = {}
_semaphore = asyncio.Semaphore(MAX_CONCURRENT)


# --------------------------------------------------------------------------- utilidades

_NOISE = re.compile(
    r"\s*[\(\[]\s*(official\s*(music\s*)?(video|audio|lyric\s*video|visualizer)|"
    r"video\s*oficial|audio\s*oficial|lyric\s*video|lyrics?|letra|hd|hq|4k)\s*[\)\]]",
    re.IGNORECASE,
)


def clean_metadata(info: dict) -> tuple[str, str | None, str | None]:
    """Devuelve (titulo, artista, album) a partir de la info de yt-dlp."""
    title = info.get("track") or info.get("title") or "Sin título"
    artist = info.get("artist") or info.get("creator")
    album = info.get("album")
    if not info.get("track") and not artist and " - " in title:
        # Videos musicales: "Artista - Cancion (Official Video)"
        maybe_artist, maybe_title = title.split(" - ", 1)
        artist, title = maybe_artist.strip(), maybe_title.strip()
    if not artist:
        artist = info.get("uploader") or info.get("channel")
        if artist and artist.endswith(" - Topic"):
            artist = artist[: -len(" - Topic")]
    title = _NOISE.sub("", title).strip() or title
    return title, artist, album


def ydl_options(outdir: Path) -> dict:
    opts: dict = {
        # Preferimos AAC/m4a (formato 140 en YouTube): compatible con Android e iPhone.
        "format": "bestaudio[ext=m4a]/bestaudio/best",
        "outtmpl": str(outdir / "audio.%(ext)s"),
        "noplaylist": True,
        "quiet": True,
        "no_warnings": True,
        "noprogress": True,
        "writethumbnail": True,
        "postprocessors": [
            {"key": "FFmpegThumbnailsConvertor", "format": "jpg", "when": "before_dl"},
            # Si la fuente ya es AAC, yt-dlp copia el stream sin recodificar (sin perdida).
            {"key": "FFmpegExtractAudio", "preferredcodec": "m4a"},
            {"key": "FFmpegMetadata"},
        ],
    }
    if COOKIES_FILE and Path(COOKIES_FILE).is_file():
        opts["cookiefile"] = COOKIES_FILE
    return opts


def run_extraction(job: Job) -> None:
    """Corre en un hilo: descarga y extrae el audio."""
    outdir = WORK_DIR / job.id
    outdir.mkdir(parents=True, exist_ok=True)
    with yt_dlp.YoutubeDL(ydl_options(outdir)) as ydl:
        info = ydl.extract_info(job.url, download=False)
        if info is None:
            raise ValueError("No se pudo leer el link")
        if info.get("_type") == "playlist":
            raise ValueError("Los links de playlist no están soportados; usa el link de un video")
        if info.get("is_live"):
            raise ValueError("No se pueden descargar transmisiones en vivo")
        duration = info.get("duration")
        if duration and duration > MAX_DURATION:
            raise ValueError(f"El audio dura más de {MAX_DURATION // 60} minutos")
        job.title, job.artist, job.album = clean_metadata(info)
        job.duration = duration
        ydl.process_ie_result(info, download=True)

    files = [f for f in outdir.iterdir() if f.is_file()]
    audio = [f for f in files if f.suffix.lower() in AUDIO_EXTS]
    if not audio:
        raise ValueError("No se generó el archivo de audio")
    audio.sort(key=lambda f: (f.suffix.lower() != ".m4a", -f.stat().st_size))
    job.audio_path = audio[0]
    thumbs = [f for f in files if f.suffix.lower() in IMAGE_EXTS]
    thumbs.sort(key=lambda f: f.suffix.lower() != ".jpg")
    job.thumbnail_path = thumbs[0] if thumbs else None


_UNAVAILABLE_TITLES = {"[private video]", "[deleted video]", "[video privado]", "[video eliminado]"}


def _entry_url(entry: dict) -> str | None:
    url = entry.get("url") or entry.get("webpage_url")
    if url and re.match(r"^https?://", url):
        return url
    vid = entry.get("id")
    if vid and (entry.get("ie_key") or "").lower().startswith("youtube"):
        return f"https://www.youtube.com/watch?v={vid}"
    return None


def expand_playlist(url: str) -> dict:
    """Lee el indice de una playlist sin descargar nada (extract_flat).

    Un link de video dentro de una playlist (watch?v=...&list=...) se trata como video
    individual (noplaylist=True); para la playlist completa hay que compartir la playlist.
    """
    opts = {
        "extract_flat": "in_playlist",
        "noplaylist": True,
        "quiet": True,
        "no_warnings": True,
        "playlistend": MAX_PLAYLIST_ITEMS + 1,  # +1 para saber si se trunca
    }
    if COOKIES_FILE and Path(COOKIES_FILE).is_file():
        opts["cookiefile"] = COOKIES_FILE
    with yt_dlp.YoutubeDL(opts) as ydl:
        info = ydl.extract_info(url, download=False)
    if not info or info.get("_type") not in ("playlist", "multi_video"):
        return {"is_playlist": False}

    entries, unavailable = [], 0
    for e in info.get("entries") or []:
        if not e:
            unavailable += 1
            continue
        title = (e.get("title") or "").strip()
        entry_url = _entry_url(e)
        if not entry_url or title.lower() in _UNAVAILABLE_TITLES:
            unavailable += 1
            continue
        entries.append({"url": entry_url, "title": title or None, "duration": e.get("duration")})

    truncated = len(entries) > MAX_PLAYLIST_ITEMS
    return {
        "is_playlist": True,
        "title": info.get("title") or "Playlist",
        "uploader": info.get("uploader") or info.get("channel"),
        "entries": entries[:MAX_PLAYLIST_ITEMS],
        "unavailable": unavailable,
        "truncated": truncated,
        "max_items": MAX_PLAYLIST_ITEMS,
    }


async def process_job(job: Job) -> None:
    async with _semaphore:
        job.status = "running"
        try:
            await asyncio.to_thread(run_extraction, job)
            job.status = "done"
        except Exception as exc:  # noqa: BLE001 - se reporta al cliente
            job.status = "error"
            job.error = _friendly_error(exc)
            shutil.rmtree(WORK_DIR / job.id, ignore_errors=True)


def _friendly_error(exc: Exception) -> str:
    msg = str(exc)
    if "Sign in to confirm" in msg or "not a bot" in msg:
        return "El sitio bloqueó al servidor (detección de bots). Revisa docs/02-backend-y-azure.md"
    if "Unsupported URL" in msg:
        return "Link no soportado"
    msg = re.sub(r"\x1b\[[0-9;]*m", "", msg)  # quita colores ANSI
    return msg[:300]


def remove_job(job_id: str) -> None:
    JOBS.pop(job_id, None)
    shutil.rmtree(WORK_DIR / job_id, ignore_errors=True)


async def cleanup_loop() -> None:
    while True:
        now = time.time()
        for job in list(JOBS.values()):
            if now - job.created_at > JOB_TTL and job.status in ("done", "error"):
                remove_job(job.id)
        await asyncio.sleep(300)


# --------------------------------------------------------------------------- API


@asynccontextmanager
async def lifespan(_: FastAPI):
    WORK_DIR.mkdir(parents=True, exist_ok=True)
    task = asyncio.create_task(cleanup_loop())
    yield
    task.cancel()


app = FastAPI(title="MiMusica API", version="0.1.0", lifespan=lifespan)


def require_api_key(x_api_key: str = Header(default="")) -> None:
    if not API_KEY:
        raise HTTPException(status.HTTP_500_INTERNAL_SERVER_ERROR, "API_KEY no configurada en el servidor")
    if not secrets.compare_digest(x_api_key.encode(), API_KEY.encode()):
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "API key inválida")


def get_job(job_id: str) -> Job:
    job = JOBS.get(job_id)
    if job is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Trabajo no encontrado (puede haber expirado)")
    return job


class JobRequest(BaseModel):
    url: str = Field(min_length=8, max_length=2000)


@app.get("/health")
def health() -> dict:
    return {"status": "ok", "yt_dlp": yt_dlp.version.__version__}


@app.get("/api/ping", dependencies=[Depends(require_api_key)])
def ping() -> dict:
    return {"status": "ok", "yt_dlp": yt_dlp.version.__version__, "jobs": len(JOBS)}


@app.post("/api/jobs", status_code=status.HTTP_202_ACCEPTED, dependencies=[Depends(require_api_key)])
async def create_job(req: JobRequest) -> dict:
    url = req.url.strip()
    if not re.match(r"^https?://", url, re.IGNORECASE):
        raise HTTPException(422, "El link debe empezar con http:// o https://")
    job = Job(id=uuid.uuid4().hex, url=url)
    JOBS[job.id] = job
    asyncio.create_task(process_job(job))
    return job.public()


@app.post("/api/playlists/expand", dependencies=[Depends(require_api_key)])
async def playlist_expand(req: JobRequest) -> dict:
    """Devuelve las canciones de una playlist (sin descargarlas). Si el link no es
    una playlist responde {"is_playlist": false} y la app lo trata como video normal."""
    url = req.url.strip()
    if not re.match(r"^https?://", url, re.IGNORECASE):
        raise HTTPException(422, "El link debe empezar con http:// o https://")
    try:
        return await asyncio.to_thread(expand_playlist, url)
    except Exception as exc:  # noqa: BLE001
        raise HTTPException(status.HTTP_502_BAD_GATEWAY, _friendly_error(exc)) from exc


@app.get("/api/jobs/{job_id}", dependencies=[Depends(require_api_key)])
def job_status(job_id: str) -> dict:
    return get_job(job_id).public()


@app.get("/api/jobs/{job_id}/audio", dependencies=[Depends(require_api_key)])
def job_audio(job_id: str) -> FileResponse:
    job = get_job(job_id)
    if job.status != "done" or not job.audio_path or not job.audio_path.exists():
        raise HTTPException(status.HTTP_409_CONFLICT, "El audio aún no está listo")
    return FileResponse(job.audio_path, filename=f"{job.id}{job.audio_path.suffix}")


@app.get("/api/jobs/{job_id}/thumbnail", dependencies=[Depends(require_api_key)])
def job_thumbnail(job_id: str) -> FileResponse:
    job = get_job(job_id)
    if not job.thumbnail_path or not job.thumbnail_path.exists():
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Sin carátula")
    return FileResponse(job.thumbnail_path, media_type="image/jpeg")


@app.delete("/api/jobs/{job_id}", status_code=status.HTTP_204_NO_CONTENT, dependencies=[Depends(require_api_key)])
def delete_job(job_id: str) -> None:
    get_job(job_id)
    remove_job(job_id)
