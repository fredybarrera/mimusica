FROM python:3.12-slim

# ffmpeg: post-procesado de audio y caratulas.
RUN apt-get update \
    && apt-get install -y --no-install-recommends ffmpeg ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# Deno: runtime de JavaScript que yt-dlp necesita para YouTube.
COPY --from=denoland/deno:bin /deno /usr/local/bin/deno

# Usuario sin privilegios con su propio venv (permite actualizar yt-dlp al arrancar).
RUN useradd --create-home --uid 10001 appuser \
    && python -m venv /opt/venv \
    && chown -R appuser:appuser /opt/venv
ENV PATH="/opt/venv/bin:$PATH" \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    WORK_DIR=/tmp/mimusica-jobs

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY app ./app
COPY entrypoint.sh .
RUN chmod +x entrypoint.sh && chown -R appuser:appuser /app /opt/venv

USER appuser
EXPOSE 8000
CMD ["./entrypoint.sh"]
