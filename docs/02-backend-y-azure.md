# 2. Backend de extracción: en casa (recomendado) o en Azure

> **Resultado real (2026-12-05):** desplegado en Azure Container Apps, **YouTube bloquea la IP del centro de datos** ("Sign in to confirm you're not a bot"), incluso con el sidecar de PO Token (`infra/add-pot-sidecar.ps1`). Desde la IP residencial de casa funciona perfectamente. **La configuración vigente es el backend en casa.**

## Backend en casa (configuración vigente)

```powershell
cd backend
# .env (no se sube a git) con:  API_KEY=<clave>
docker compose up -d --build
```

- El contenedor se reinicia solo (`restart: unless-stopped`). En **Docker Desktop → Settings → General**, activa **Start Docker Desktop when you sign in**.
- **Firewall:** en una PowerShell como administrador, ejecuta `infra\home-firewall.ps1 -WifiName "<tu red>"`. El script marca la red como Privada y abre el puerto 8000 solo para la red local y para Tailscale.
- **En la app:** URL `http://<IP-del-PC>:8000` y la API key de `backend\.env`.
- **Fuera de casa:** instala Tailscale en el PC y en el teléfono, y usa `http://<IP 100.x de tailscale ip -4>:8000`.
- **Actualizar yt-dlp:** `docker compose restart`. El contenedor actualiza yt-dlp en cada arranque.
- Para agregar canciones, el PC debe estar encendido. Para reproducir no hace falta.

---

# Despliegue en Azure (alternativa, hoy bloqueada por YouTube)

El backend recibe un link, extrae el audio con **yt-dlp + ffmpeg** y lo deja listo para que la app lo descargue. Cuando nadie lo usa se apaga (*scale-to-zero*).

## Arquitectura y costo

```
App (Android) ──HTTPS + X-API-Key──► Azure Container Apps (consumo, 0..1 réplicas)
                                       └─ FastAPI + yt-dlp + ffmpeg + Deno
                                          archivos temporales en disco local (se borran en 1 h)
Imagen del contenedor: GitHub Container Registry (gratis)
```

| Recurso | Costo mensual esperado |
|---|---|
| Container Apps (consumo) | **US$0**. El cupo gratis (180.000 vCPU·s, 360.000 GiB·s, 2 M de solicitudes) alcanza para cientos de canciones al mes |
| Container Apps Environment | US$0 (no se crea Log Analytics) |
| Salida de datos | US$0 hasta 100 GB/mes |
| GitHub Container Registry | US$0 |
| **Total** | **~US$0** |

Lo que **no** usamos para no pagar: Azure Container Registry (~US$5/mes), Log Analytics y Blob Storage. Hoy no hace falta guardar archivos fuera del contenedor.

---

## A. Probar localmente (recomendado primero)

```powershell
cd backend
docker build -t mimusica-api:local .
docker run --rm -p 8000:8000 -e API_KEY=clave-local mimusica-api:local
```

En otra terminal:

```powershell
$H = @{ 'X-API-Key' = 'clave-local' }
$job = Invoke-RestMethod -Method Post http://localhost:8000/api/jobs -Headers $H `
  -ContentType 'application/json' -Body '{"url":"https://www.youtube.com/watch?v=jNQXAC9IVRw"}'
Invoke-RestMethod "http://localhost:8000/api/jobs/$($job.id)" -Headers $H   # repetir hasta status = done
```

Pruebas automáticas:

```powershell
cd backend
python -m venv .venv; .\.venv\Scripts\pip install -r requirements-dev.txt
.\.venv\Scripts\python -m pytest -q
```

> **Plan B sin Azure:** si dejas el contenedor corriendo en un PC de tu casa (`docker run -d --restart unless-stopped ...`), la app puede apuntar a `http://IP-del-PC:8000` dentro de tu red Wi-Fi. Para usarlo fuera de casa, instala **Tailscale** en el PC y en el teléfono.

## B. Publicar la imagen en GitHub Container Registry

1. Crea un *Personal Access Token (classic)* en GitHub con el permiso `write:packages`: https://github.com/settings/tokens
2. Construye y sube la imagen:
   ```powershell
   $GH_USER = "tu-usuario-github"
   docker login ghcr.io -u $GH_USER            # pega el token como contraseña
   docker build -t ghcr.io/$GH_USER/mimusica-api:latest backend
   docker push ghcr.io/$GH_USER/mimusica-api:latest
   ```
3. Elige la visibilidad del paquete (GitHub → tu perfil → *Packages* → `mimusica-api` → *Package settings*):
   - **Público:** es lo más simple. La imagen no contiene secretos, porque la API key se inyecta en Azure.
   - **Privado:** pasa `-RegistryUser` y `-RegistryToken` al script de despliegue. El token solo necesita `read:packages`.

## C. Desplegar en Azure (eastus)

```powershell
az login
az account set --subscription "<nombre o id de tu suscripción>"

./infra/deploy.ps1 -Image ghcr.io/$GH_USER/mimusica-api:latest
# paquete privado:
# ./infra/deploy.ps1 -Image ghcr.io/$GH_USER/mimusica-api:latest -RegistryUser $GH_USER -RegistryToken <token read:packages>
```

Al terminar, el script muestra:
- **URL del backend**: `https://mimusica-api.<algo>.eastus.azurecontainerapps.io`
- **API key** generada. Guárdala en tu gestor de contraseñas; la vas a pegar en *Ajustes* de la app.

Verifica que responde con `https://<url>/health` en el navegador. La primera vez tarda ~20–40 s, porque el contenedor arranca desde cero.

### Alerta de presupuesto (hazlo sí o sí)

```powershell
./infra/budget.ps1 -Email tu-correo@ejemplo.com -Amount 5
```
Te avisa al 80 % del gasto real y al 100 % del pronosticado. **Solo avisa: no apaga nada.**

## D. Operación

| Tarea | Comando |
|---|---|
| Ver logs en vivo | `az containerapp logs show -n mimusica-api -g rg-mimusica --follow` |
| Actualizar yt-dlp (forzar reinicio) | `./infra/deploy.ps1 -Image ghcr.io/$GH_USER/mimusica-api:latest` |
| Desplegar una nueva versión del código | `docker build` + `docker push`, y luego el mismo `deploy.ps1` |
| Rotar la API key | `./infra/deploy.ps1 -Image ... -ApiKey "<nueva>"` |
| Ver la API key actual | `az containerapp secret show -n mimusica-api -g rg-mimusica --secret-name api-key --query value -o tsv` |
| Borrar todo | `./infra/destroy.ps1` |

yt-dlp **se actualiza solo en cada arranque en frío** (`YTDLP_AUTO_UPDATE=true`). Como el contenedor se apaga cuando no se usa, casi siempre corre la última versión.

## E. Si YouTube bloquea al servidor ("Sign in to confirm you're not a bot")

YouTube bloquea con frecuencia las IPs de centros de datos, Azure incluido. Si la app muestra *"El sitio bloqueó al servidor"*, prueba en este orden:

1. **Reintentar más tarde.** El bloqueo a veces es temporal.
2. **Plugin de PO Token.** Agrega el contenedor `brainicism/bgutil-ytdlp-pot-provider` como *sidecar* y el paquete `bgutil-ytdlp-pot-provider` en `requirements.txt`. Instrucciones: https://github.com/Brainicism/bgutil-ytdlp-pot-provider
3. **Cookies** de una cuenta de Google **secundaria** (nunca la principal, porque puede ser suspendida). Exporta `cookies.txt`, móntalo como secreto en la Container App y define `YTDLP_COOKIES_FILE=/ruta/cookies.txt`.
4. **Plan B: backend en casa** (ver la sección A). Las IPs residenciales casi nunca son bloqueadas. La app solo cambia la URL en *Ajustes*.

## API

| Método | Ruta | Descripción |
|---|---|---|
| GET | `/health` | Pública. Estado y versión de yt-dlp |
| GET | `/api/ping` | Valida la API key |
| POST | `/api/jobs` `{url}` | Crea un trabajo de extracción (202) |
| GET | `/api/jobs/{id}` | Estado: `queued`, `running`, `done` o `error`, más los metadatos |
| GET | `/api/jobs/{id}/audio` | Descarga el audio (m4a/AAC) |
| GET | `/api/jobs/{id}/thumbnail` | Descarga la carátula (jpg) |
| DELETE | `/api/jobs/{id}` | Borra los archivos del servidor |

Todas las rutas `/api/*` exigen el header `X-API-Key`.

Límites configurables por variable de entorno: `MAX_DURATION_SECONDS` (1200 por defecto), `JOB_TTL_SECONDS` (3600), `MAX_CONCURRENT_JOBS` (2).

## Uso responsable

Los términos de YouTube no permiten descargar contenido salvo que el sitio lo habilite. Usa esta herramienta con contenido que tengas derecho a guardar: tus propios videos, material con licencia Creative Commons o con permiso del autor. La app es de uso personal y no está pensada para publicarse en tiendas.
