#!/usr/bin/env bash
# Read input from the terminal because bash is reading this script from a pipe.
main() (
    set -euo pipefail
    local email=${1:-} suggested='' ts tmp
    if [[ -z $email ]]; then
        ts=$(command -v tailscale || echo /opt/tailscale/tailscale)
        if [[ -x $ts ]] && command -v jq >/dev/null; then
            suggested=$("$ts" status --json 2>/dev/null |
                jq -er '.User[.Self.UserID | tostring].LoginName // empty' 2>/dev/null) || suggested=''
        fi
        [[ $suggested =~ ^[a-zA-Z0-9._+%-]+@[a-zA-Z0-9.-]+$ ]] || suggested=''
        printf 'Grant a shell as deck to Tailscale login%s: ' "${suggested:+ [$suggested]}" >&2
        IFS= read -r email </dev/tty || { echo 'Pass a login email with bash -s -- EMAIL.' >&2; exit 1; }
        email=${email:-$suggested}
    fi
    [[ $email =~ ^[a-zA-Z0-9._+%-]+@[a-zA-Z0-9.-]+$ ]] || { echo 'Invalid login email.' >&2; exit 1; }

    tmp=$(mktemp -d /tmp/rex-wrapper.XXXXXXXX)
    trap 'rm -rf -- "$tmp"' EXIT
    cd "$tmp"
    curl -fsSL --proto '=https' --proto-redir '=https' \
        https://raw.githubusercontent.com/bcomnes/Steam-Deck.Rex/16401b9ea47917d1a76704becd21ba490ae14900/rex-steamos.sh -o rex-steamos.sh
    echo 'f2404e20ffb29922e22d6b1f7a5e18da297ab505888ccd54c11a936641023850  rex-steamos.sh' | sha256sum -c -
    sudo bash ./rex-steamos.sh install "$email"
)
main "$@"
