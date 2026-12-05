import os
import time

os.environ["API_KEY"] = "test-key"
os.environ["WORK_DIR"] = os.path.join(os.path.dirname(__file__), ".jobs")

from fastapi.testclient import TestClient  # noqa: E402

from app import main  # noqa: E402

H = {"X-API-Key": "test-key"}


def fake_extraction(job):
    outdir = main.WORK_DIR / job.id
    outdir.mkdir(parents=True, exist_ok=True)
    (outdir / "audio.m4a").write_bytes(b"fake-audio")
    (outdir / "audio.jpg").write_bytes(b"fake-jpg")
    job.title, job.artist, job.album = "Cancion", "Artista", None
    job.duration = 180
    job.audio_path = outdir / "audio.m4a"
    job.thumbnail_path = outdir / "audio.jpg"


def wait_done(client, job_id):
    for _ in range(50):
        data = client.get(f"/api/jobs/{job_id}", headers=H).json()
        if data["status"] in ("done", "error"):
            return data
        time.sleep(0.05)
    raise AssertionError("timeout")


def test_health_is_public():
    with TestClient(main.app) as c:
        assert c.get("/health").json()["status"] == "ok"


def test_requires_api_key():
    with TestClient(main.app) as c:
        assert c.get("/api/ping").status_code == 401
        assert c.get("/api/ping", headers={"X-API-Key": "nope"}).status_code == 401
        assert c.get("/api/ping", headers=H).status_code == 200


def test_rejects_non_http_url():
    with TestClient(main.app) as c:
        r = c.post("/api/jobs", json={"url": "file:///etc/passwd"}, headers=H)
        assert r.status_code == 422


def test_full_job_flow(monkeypatch):
    monkeypatch.setattr(main, "run_extraction", fake_extraction)
    with TestClient(main.app) as c:
        r = c.post("/api/jobs", json={"url": "https://example.com/watch?v=1"}, headers=H)
        assert r.status_code == 202
        job_id = r.json()["id"]
        data = wait_done(c, job_id)
        assert data["status"] == "done"
        assert data["audio_ext"] == "m4a"
        assert data["has_thumbnail"] is True
        assert c.get(f"/api/jobs/{job_id}/audio", headers=H).content == b"fake-audio"
        assert c.get(f"/api/jobs/{job_id}/thumbnail", headers=H).status_code == 200
        assert c.delete(f"/api/jobs/{job_id}", headers=H).status_code == 204
        assert c.get(f"/api/jobs/{job_id}", headers=H).status_code == 404


def test_error_is_reported(monkeypatch):
    def boom(job):
        raise ValueError("ERROR: Sign in to confirm you're not a bot")

    monkeypatch.setattr(main, "run_extraction", boom)
    with TestClient(main.app) as c:
        job_id = c.post("/api/jobs", json={"url": "https://example.com/x"}, headers=H).json()["id"]
        data = wait_done(c, job_id)
        assert data["status"] == "error"
        assert "bots" in data["error"]


class FakeYDL:
    def __init__(self, info):
        self.info = info

    def __call__(self, opts):
        self.opts = opts
        return self

    def __enter__(self):
        return self

    def __exit__(self, *a):
        return False

    def extract_info(self, url, download=False):
        return self.info


def test_expand_playlist(monkeypatch):
    info = {
        "_type": "playlist",
        "title": "Rock Nacional",
        "entries": [
            {"url": "https://www.youtube.com/watch?v=a", "title": "Uno", "duration": 200},
            {"id": "b", "ie_key": "Youtube", "title": "Dos"},
            {"id": "c", "ie_key": "Youtube", "title": "[Private video]"},
            None,
        ],
    }
    fake = FakeYDL(info)
    monkeypatch.setattr(main.yt_dlp, "YoutubeDL", fake)
    with TestClient(main.app) as c:
        r = c.post("/api/playlists/expand", json={"url": "https://youtube.com/playlist?list=X"}, headers=H)
        data = r.json()
    assert data["is_playlist"] is True
    assert data["title"] == "Rock Nacional"
    assert [e["url"] for e in data["entries"]] == [
        "https://www.youtube.com/watch?v=a",
        "https://www.youtube.com/watch?v=b",
    ]
    assert data["unavailable"] == 2
    assert data["truncated"] is False
    assert fake.opts["noplaylist"] is True


def test_expand_single_video(monkeypatch):
    monkeypatch.setattr(main.yt_dlp, "YoutubeDL", FakeYDL({"_type": "video", "title": "x"}))
    with TestClient(main.app) as c:
        r = c.post("/api/playlists/expand", json={"url": "https://youtube.com/watch?v=a&list=X"}, headers=H)
    assert r.json() == {"is_playlist": False}


def test_expand_truncates(monkeypatch):
    monkeypatch.setattr(main, "MAX_PLAYLIST_ITEMS", 2)
    entries = [{"url": f"https://x.com/{i}", "title": str(i)} for i in range(3)]
    monkeypatch.setattr(main.yt_dlp, "YoutubeDL", FakeYDL({"_type": "playlist", "title": "P", "entries": entries}))
    with TestClient(main.app) as c:
        data = c.post("/api/playlists/expand", json={"url": "https://x.com/p"}, headers=H).json()
    assert len(data["entries"]) == 2 and data["truncated"] is True


def test_clean_metadata():
    t, a, _ = main.clean_metadata({"title": "Soda Stereo - De Musica Ligera (Official Video)", "uploader": "X"})
    assert (t, a) == ("De Musica Ligera", "Soda Stereo")
    t, a, _ = main.clean_metadata({"title": "Cancion", "uploader": "Banda - Topic"})
    assert (t, a) == ("Cancion", "Banda")
    t, a, _ = main.clean_metadata({"track": "Real", "artist": "Art", "title": "ignored - x"})
    assert (t, a) == ("Real", "Art")
