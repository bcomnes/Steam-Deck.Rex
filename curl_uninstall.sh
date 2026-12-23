#!/usr/bin/env bash
main() (
    set -euo pipefail
    local tmp
    tmp=$(mktemp -d /tmp/rex-wrapper.XXXXXXXX)
    trap 'rm -rf -- "$tmp"' EXIT
    cd "$tmp"
    curl -fsSL --proto '=https' --proto-redir '=https' \
        https://raw.githubusercontent.com/bcomnes/Steam-Deck.Rex/16401b9ea47917d1a76704becd21ba490ae14900/rex-steamos.sh -o rex-steamos.sh
    echo 'f2404e20ffb29922e22d6b1f7a5e18da297ab505888ccd54c11a936641023850  rex-steamos.sh' | sha256sum -c -
    sudo bash ./rex-steamos.sh uninstall
)
main "$@"
