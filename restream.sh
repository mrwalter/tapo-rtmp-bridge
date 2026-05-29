#!/bin/sh
# Pull RTSP from a Tapo camera and republish as RTMP.
# Runs as the foreground process under tini; ffmpeg crashes are handled by
# Docker's restart policy (see docker-compose.yml), not a loop here.
set -eu

: "${RTSP_URL:?RTSP_URL must be set (e.g. rtsp://camuser:campass@192.168.1.10:554/stream1)}"
: "${RTMP_URL:?RTMP_URL must be set (e.g. rtmp://home.example.com:1935/live/yourkey)}"
: "${RTSP_TRANSPORT:=tcp}"
: "${ROTATE:=}"

# Pick codec/filter args. Empty ROTATE = -c copy (zero CPU, no rotation).
# Any rotation forces an H.264 re-encode since RTMP/FLV has no reliable
# rotation metadata.
case "$ROTATE" in
    "")      set -- -c copy ;;
    cw|90)   set -- -vf transpose=1 -c:v libx264 -preset veryfast -tune zerolatency -c:a copy ;;
    ccw|270) set -- -vf transpose=2 -c:v libx264 -preset veryfast -tune zerolatency -c:a copy ;;
    180)     set -- -vf transpose=1,transpose=1 -c:v libx264 -preset veryfast -tune zerolatency -c:a copy ;;
    *)       echo "ROTATE='$ROTATE' invalid (expected: empty, cw, ccw, or 180)" >&2; exit 1 ;;
esac

echo "[restream] $RTSP_URL -> $RTMP_URL (transport=$RTSP_TRANSPORT, rotate=${ROTATE:-none})"

# exec so ffmpeg replaces the shell and receives signals directly from tini.
exec ffmpeg -hide_banner -loglevel warning \
    -rtsp_transport "$RTSP_TRANSPORT" \
    -i "$RTSP_URL" \
    "$@" \
    -f flv "$RTMP_URL"
