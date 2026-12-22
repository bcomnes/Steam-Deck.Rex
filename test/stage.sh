#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
root=$tmp/tree
if ./rex-steamos.sh stage "$root" 'bad"@example.com' /dev/null; then exit 1; fi
if ./rex-steamos.sh stage "$root" alice@example.org /dev/null; then exit 1; fi
[[ ! -e $root ]]
./rex-steamos.sh stage "$root" alice@example.org "${1:-}"
unit=$root/etc/systemd/system/rex-login-server.service
grep -Fx 'Requires=tailscaled.service' "$unit"
grep '^ExecStart=/opt/rex/bin/rex login-server .* --extra-listen tailnet://:7297$' "$unit"
[[ $(grep -c '^ExecStart=' "$unit") == 1 ]]
grep -q system-remote-login "$root/etc/pam.d/rex-login-server"
jq -e '. == {"version":1,"accounts":{"deck":{"principals":["tailscale:alice@example.org"]}}}' "$root/etc/rex/accounts.jsonc"
for file in /etc/{rex/accounts.jsonc,pam.d/rex-login-server,systemd/system/{,multi-user.target.wants/}rex-login-server.service,atomic-update.conf.d/steam-deck-rex.conf}; do
    grep -Fx "$file" "$root/etc/atomic-update.conf.d/steam-deck-rex.conf"
done
for binary in rex rex-open rex-net-pair rex-net-tailscale; do
    [[ -x $root/opt/rex/bin/$binary ]]
done
[[ -s $root/opt/rex/terminfo/x/xterm-rex ]]
if [[ $(uname -s) == Linux ]]; then
    "$root/opt/rex/bin/rex" version
    "$root/opt/rex/bin/rex" login-server --help 2>&1 | grep -- '--extra-listen'
fi
