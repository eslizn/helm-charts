#!/bin/sh
# shadowsocks-libev (shadowsocks-c) container entrypoint.
#
# Keeps the environment contract of the old shadowsocks/shadowsocks-libev image
# (SERVER_ADDR, SERVER_PORT, PASSWORD, METHOD, TIMEOUT, DNS_ADDRS, ARGS), which
# is what the chart's shadowsocks.* values translate to. The upstream
# shadowsocks-c image expects a config.json instead, which is why this chart
# builds its own binary from the pinned upstream release.
set -eu

if [ "${1:-}" = "ss-server" ]; then
    : "${SERVER_ADDR:=0.0.0.0}"
    : "${SERVER_PORT:=8388}"
    : "${METHOD:=aes-256-gcm}"
    : "${TIMEOUT:=300}"
    : "${DNS_ADDRS:=8.8.8.8,8.8.4.4}"
    : "${ARGS:=}"

    set -- -s "$SERVER_ADDR" -p "$SERVER_PORT" \
        -k "${PASSWORD:-$(hostname)}" -m "$METHOD" -t "$TIMEOUT" -u
    if [ -n "$DNS_ADDRS" ]; then
        set -- "$@" -d "$DNS_ADDRS"
    fi
    if [ -n "$ARGS" ]; then
        # Word-splitting $ARGS is intentional: it carries extra ss-server flags.
        # shellcheck disable=SC2086
        set -- "$@" $ARGS
    fi
    exec ss-server "$@"
fi

exec "$@"
