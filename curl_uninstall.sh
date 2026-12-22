#!/usr/bin/env bash
main() (
    set -euo pipefail
    local tmp
    tmp=$(mktemp -d /tmp/rex-wrapper.XXXXXXXX)
    trap 'rm -rf -- "$tmp"' EXIT
    cd "$tmp"
    curl -fsSL --proto '=https' --proto-redir '=https' \
        https://raw.githubusercontent.com/bcomnes/Steam-Deck.Rex/0a9add57cf7a34fa735099cc443e645eb94a2227/rex-steamos.sh -o rex-steamos.sh
    echo 'c25c8ea45712cc1d442c0954184efe0236d5b13ad532df7f0665db897cebfe0f  rex-steamos.sh' | sha256sum -c -
    sudo bash ./rex-steamos.sh uninstall
)
main "$@"
