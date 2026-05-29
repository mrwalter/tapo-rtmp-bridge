# Minimal ffmpeg container for restreaming Tapo RTSP -> RTMP.
# Alpine keeps the image small (~50MB) and ffmpeg is in the main repo.
# No platform pin: builds natively for whatever arch you're on
# (linux/amd64 on x86, linux/arm64 on a Pi 4/5).
FROM alpine:3.20
 
RUN apk add --no-cache ffmpeg tini
 
COPY restream.sh /usr/local/bin/restream.sh
RUN chmod +x /usr/local/bin/restream.sh
 
# tini handles signals cleanly so `docker stop` actually stops ffmpeg
ENTRYPOINT ["/sbin/tini", "--"]
CMD ["/usr/local/bin/restream.sh"]