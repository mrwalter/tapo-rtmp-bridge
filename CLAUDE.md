# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A Docker-packaged ffmpeg pipeline that pulls RTSP from a Tapo C111 camera on a remote LAN and republishes it as RTMP to a MediaMTX server at home, where any RTSP/RTMP/HLS client (VLC, ffplay, mpv, browser) can pick it up. `ffmpeg -c copy` — no transcoding, single-digit CPU on either x86 or a Pi 4/5.

```
[Tapo C111] --RTSP--> [this container] --RTMP--> [MediaMTX @ home] --> [VLC / ffplay / mpv]
```

## Architecture / non-obvious bits

- **`restream.sh` uses `exec ffmpeg`** so ffmpeg becomes the foreground child of tini (PID 1). That's what makes `docker stop` deliver SIGTERM to ffmpeg cleanly. There is intentionally **no restart loop in the script** — `restart: unless-stopped` in `docker-compose.yml` handles retries at the Docker level. Don't add a `while` loop without also handling signal-forwarding traps, or `docker stop` will hang for 10s.
- **No platform pin in the Dockerfile**. Builds native for whatever arch you're on (amd64 on x86, arm64 on Pi 4/5). For a multi-arch image to push to a registry, use `docker buildx build --platform linux/amd64,linux/arm64 ...` — `docker compose build` is single-arch only.
- **`.env` is the only configuration surface.** Required: `RTSP_URL`, `RTMP_URL`. Optional: `RTSP_TRANSPORT` (default `tcp`), `ROTATE` (empty / `cw` / `ccw` / `180`). The script uses `${VAR:?...}` so the container exits immediately with a clear message if a required var is missing.
- **Rotation forces a re-encode.** Empty `ROTATE` uses `-c copy` (no decode/encode). Any rotation value switches video to `libx264 -preset veryfast -tune zerolatency` because RTMP/FLV has no rotation metadata downstream players reliably honor. Audio still copies through. CPU goes from ~0% to single-digit % on x86, ~10–20% on a Pi 4 at 1080p15.
- **Tapo "Camera Account" vs cloud account**: the RTSP creds are a *local* account created in the Tapo mobile app under Settings → Advanced Settings → Camera Account. Not the TP-Link cloud login. `401` from ffmpeg almost always means this account doesn't exist yet.
- **No ports published.** The container only makes outbound connections, so there's nothing to expose on the camera-site host. Port 1935 lives on the *home* MediaMTX side.

## Common commands

```sh
# Configure (first time only)
cp .env.example .env && $EDITOR .env

# Build + run + tail
docker compose up -d --build
docker compose logs -f tapo-bridge

# Stop
docker compose down
```

## When changing the ffmpeg invocation

If you switch off `-c copy` to re-encode (e.g., to reduce WAN bitrate), be aware:
- **Intel x86 host**: use VAAPI (`-c:v h264_vaapi`), mount `/dev/dri` in the compose file. Alpine's `ffmpeg` package includes VAAPI.
- **Pi 4 host**: `h264_v4l2m2m` works but needs `/dev/video11` mounted and an ffmpeg build that includes the v4l2m2m muxer — Alpine's default build may not, so you may need to switch the base image (e.g., Debian slim) or use a prebuilt ffmpeg.
- **Pi 5**: no hardware H.264 encoder. Software encode only; consider whether re-encoding still makes sense.
