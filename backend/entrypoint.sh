#!/bin/sh
set -e

# Los sitios cambian seguido: actualizar yt-dlp en cada arranque evita roturas.
# Agrega unos segundos al arranque en frio. Desactivar con YTDLP_AUTO_UPDATE=false.
if [ "${YTDLP_AUTO_UPDATE:-true}" = "true" ]; then
  timeout 90 pip install --no-cache-dir --quiet --upgrade "yt-dlp[default]" \
    || echo "Aviso: no se pudo actualizar yt-dlp, se usa la version de la imagen"
fi

exec uvicorn app.main:app --host 0.0.0.0 --port "${PORT:-8000}" --proxy-headers --forwarded-allow-ips="*"
