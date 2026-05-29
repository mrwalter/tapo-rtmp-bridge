# tapo-rtmp-bridge

Pulls an RTSP feed from a Tapo camera on a remote LAN and pushes it to an RTMP
endpoint over the internet, using `ffmpeg -c copy` (no re-encode, minimal CPU).

Intended deployment: small Linux box on the camera's LAN (work, remote site,
etc.) running Docker. Stream lands on a MediaMTX server at home, which you can
open in any RTSP/RTMP/HLS client (VLC, ffplay, mpv, a browser, etc.).

```
[Tapo C111] --RTSP--> [this container @ work] --RTMP--> [MediaMTX @ home] --> [VLC / ffplay / mpv]
```

## Setup at the camera site

1. **Create a Camera Account on the Tapo** (one-time, via the Tapo app):
   Settings → Advanced Settings → Camera Account. The RTSP URL will then be
   `rtsp://<account-user>:<account-pass>@<camera-ip>:554/stream1` (HD) or
   `/stream2` (SD).

2. **Clone and configure:**
   ```sh
   git clone <your-repo-url> tapo-rtmp-bridge
   cd tapo-rtmp-bridge
   cp .env.example .env
   $EDITOR .env   # fill in RTSP_URL and RTMP_URL
   ```

3. **Build and run:**
   ```sh
   docker compose up -d --build
   docker compose logs -f
   ```

   The container has no exposed ports — it only makes outbound connections.

## Setup at home (MediaMTX receiver)

MediaMTX is a single-binary RTMP/RTSP/HLS/WebRTC server. Easiest way to run it
is the official Docker image (`bluenviron/mediamtx`).

Minimal `mediamtx.yml` to accept the published stream:

```yaml
paths:
  live/your_stream_key_here:
    source: publisher
```

Expose port **1935** (RTMP, inbound from the camera-site host) on your home
router/firewall to MediaMTX. Ideally limit it to the work site's public IP via
a firewall rule rather than opening it to the whole internet. Also expose 8554
(RTSP) or 8888 (HLS) if you want to watch from outside your home LAN; for LAN
viewing those don't need to be forwarded.

### Watching the stream

The same `live/<key>` path is available over multiple protocols once MediaMTX
has it. From any machine on your home LAN:

```sh
# VLC / ffplay / mpv — RTSP is the lowest-latency option
ffplay -fflags nobuffer rtsp://<home-mediamtx-host>:8554/live/your_stream_key_here
vlc          rtsp://<home-mediamtx-host>:8554/live/your_stream_key_here
mpv          rtsp://<home-mediamtx-host>:8554/live/your_stream_key_here
```

Or open MediaMTX's built-in HLS player in a browser:
`http://<home-mediamtx-host>:8888/live/your_stream_key_here`

## Security notes

- The RTMP stream key is the only thing protecting your camera feed in transit.
  Treat it like a password — long, random, and rotate it if leaked.
- RTMP itself is unencrypted. If that matters, use RTMPS (port 443, TLS) by
  putting MediaMTX behind a reverse proxy that terminates TLS, or switch to
  SRT with a passphrase.
- Check your workplace's policy before plugging anything into the work network
  that bridges traffic to the outside.

## Hardware notes

The Dockerfile has no platform pin, so `docker compose build` produces a
native image for whatever arch you're on — `linux/amd64` on an x86 host,
`linux/arm64` on a Pi 4/5 running 64-bit Raspberry Pi OS. Since `-c copy`
does no encoding or decoding, CPU usage is negligible (single-digit percent
on a modern x86 core, well under 10% on a Pi 4) and there's no benefit to
hardware acceleration.

If you ever switch to re-encoding (e.g., to drop bitrate before the WAN hop):

- **x86 with Intel iGPU**: VAAPI via Quick Sync — mount `/dev/dri` and use
  `-c:v h264_vaapi`.
- **Pi 4/5**: the Pi 4's hardware H.264 encoder is gone on the Pi 5; on a Pi 4
  you can use `-c:v h264_v4l2m2m` if you add `--device /dev/video11` (and
  install the right ffmpeg build — Alpine's default may not include it).

To build a single image that works on both archs (e.g., to push to a registry):

```sh
docker buildx build --platform linux/amd64,linux/arm64 -t you/tapo-rtmp-bridge --push .
```

## Troubleshooting

- **`401 Unauthorized` from RTSP**: Camera Account not set up, or wrong creds.
  This is *not* your TP-Link cloud account — it's a separate local account
  created in the Tapo app's Advanced Settings.
- **Stream connects then drops repeatedly**: try `RTSP_TRANSPORT=tcp` (default)
  vs `udp`. TCP is usually more reliable across the public internet hop.
- **High latency**: `-c copy` keeps the camera's GOP size, which on Tapo is
  typically ~2s. For lower latency you'd need to switch to SRT and accept
  some re-encoding overhead.
- **Rotated camera**: set `ROTATE=cw` (or `ccw` / `180`) in `.env`. This
  switches video off `-c copy` to an H.264 re-encode since RTMP can't carry
  rotation metadata — small CPU cost, audio still copies through. To preview
  rotation locally before deploying:
  `ffplay -vf transpose=1 "rtsp://...stream1"` (transpose=1 is CW, =2 is CCW).
- **Container keeps restarting**: `docker compose logs tapo-bridge` will show
  the ffmpeg error. Most common cause is an unreachable RTMP endpoint.
