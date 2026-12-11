# systemd-enabled Ubuntu 24.04, built for the host architecture (arm64/amd64).
# jrei/systemd-ubuntu has no arm64 manifest, so we roll our own.
FROM ubuntu:24.04
RUN apt-get update \
 && apt-get install -y --no-install-recommends systemd systemd-sysv ca-certificates curl \
 && rm -rf /var/lib/apt/lists/*
STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]
