# syntax=docker/dockerfile:1

# shadowsocks-libev (renamed shadowsocks-c). The last Docker Hub image,
# shadowsocks/shadowsocks-libev:v3.3.5, is from 2020; upstream's v3.3.6 release
# (2026-02-09) was never published there, and the current
# ghcr.io/shadowsocks/shadowsocks-c image is not anonymously pullable and runs
# from a config.json instead of the env vars the chart sets. So the image is
# built here from the pinned upstream source tarball.
#
# Bumping shadowsocks means bumping SS_VERSION, Chart.yaml appVersion and
# Chart.yaml version together, in one commit. Any change here still has to bump
# version in Chart.yaml in the same commit - chart-releaser truncates image/...
# back to the chart directory when deciding what changed. See the repository
# README.
#
# Build and push with `make images.shadowsocks` from the repository root (the
# tag is Chart.yaml appVersion); the Build Images workflow runs the same target
# on every push that touches this directory.

ARG SS_VERSION=v3.3.6

FROM alpine:3.22 AS build

ARG SS_VERSION

RUN apk add --no-cache \
      build-base \
      c-ares-dev \
      cmake \
      git \
      libev-dev \
      libsodium-dev \
      linux-headers \
      mbedtls-dev \
      pcre2-dev

# libcork, libipset and libbloom are git submodules, so the source comes from a
# clone (the GitHub source tarball leaves the submodule directories empty).
RUN git clone --depth 1 --branch "${SS_VERSION}" \
      --recurse-submodules --shallow-submodules \
      https://github.com/shadowsocks/shadowsocks-c.git /src \
 && cd /src \
 && cmake -S . -B build \
      -DCMAKE_INSTALL_PREFIX=/usr/local \
      -DBUILD_TESTING=OFF \
      -DWITH_STATIC=OFF \
      -DCMAKE_BUILD_TYPE=Release \
 && cmake --build build --parallel "$(getconf _NPROCESSORS_ONLN)" \
 && cmake --install build \
 && strip /usr/local/bin/ss-server /usr/local/bin/ss-local \
      /usr/local/bin/ss-tunnel /usr/local/bin/ss-redir /usr/local/bin/ss-manager \
 && rm -rf /src

FROM alpine:3.22

ARG SS_VERSION

LABEL org.opencontainers.image.title="shadowsocks" \
      org.opencontainers.image.description="shadowsocks-libev (shadowsocks-c) server" \
      org.opencontainers.image.version="${SS_VERSION}" \
      org.opencontainers.image.source="https://github.com/eslizn/helm-charts"

RUN apk add --no-cache \
      c-ares \
      ca-certificates \
      libev \
      libsodium \
      mbedtls \
      pcre2 \
      tzdata

COPY --from=build /usr/local/bin/ss-server /usr/local/bin/ss-local \
      /usr/local/bin/ss-tunnel /usr/local/bin/ss-redir /usr/local/bin/ss-manager \
      /usr/local/bin/
COPY --from=build /usr/local/lib/libshadowsocks-libev.so* /usr/lib/
COPY --chmod=0755 entrypoint.sh /usr/local/bin/docker-entrypoint.sh

# Matches the old shadowsocks/shadowsocks-libev image (USER nobody). Ports
# above 1024 (the default 8388) need no capability; a privileged port needs
# workload.securityContext.capabilities or a different port.
ENV SERVER_ADDR=0.0.0.0 \
    SERVER_PORT=8388 \
    METHOD=aes-256-gcm \
    TIMEOUT=300 \
    DNS_ADDRS=8.8.8.8,8.8.4.4 \
    TZ=UTC \
    ARGS=
USER nobody

EXPOSE 8388

ENTRYPOINT ["/usr/local/bin/docker-entrypoint.sh"]
CMD ["ss-server"]
