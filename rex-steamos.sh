#!/usr/bin/env bash
set -euo pipefail
umask 022

package=rex-1.1.0alpha3718-1-x86_64.pkg.tar.zst
digest=1d465307f28454893441f6f2907aa4b3788e490b7d955ccb7223275db87fe444
url=https://pkgs.superlogical.com/rex/arch/snapshot/x86_64/$package
unit=rex-login-server.service
service=/etc/systemd/system/$unit
pam=/etc/pam.d/rex-login-server
accounts=/etc/rex/accounts.jsonc
keep=/etc/atomic-update.conf.d/steam-deck-rex.conf
marker=/opt/rex/.steam-deck-rex

die() { echo "$*" >&2; exit 1; }

stage() {
    local dest=$1 principal=$2 archive=$3
    [[ $principal =~ ^[a-zA-Z0-9._+%-]+@[a-zA-Z0-9.-]+$ ]] || die "Supply your Tailscale login email."
    if [[ -z $archive ]]; then
        archive=$tmp/$package
        curl --proto '=https' --proto-redir '=https' -fsSL "$url" -o "$archive"
    fi
    local checksum
    if command -v sha256sum >/dev/null; then
        checksum=$(sha256sum < "$archive")
    else
        checksum=$(shasum -a 256 < "$archive")
    fi
    [[ ${checksum%% *} == "$digest" ]] || die "Rex package checksum mismatch."
    tar -xf "$archive" -C "$tmp" usr/bin usr/share/terminfo "usr/lib/systemd/system/$unit" etc/pam.d/rex-login-server
    mkdir -p "$dest"/{opt/rex,etc/{systemd/system,pam.d,rex,atomic-update.conf.d}}
    mkdir "$dest/opt/rex/bin"
    cp "$tmp/usr/bin/"{rex,rex-net-pair,rex-net-tailscale} "$dest/opt/rex/bin/"
    ln -s rex "$dest/opt/rex/bin/rex-open"
    cp -R "$tmp/usr/share/terminfo" "$dest/opt/rex/"
    cp "$tmp$pam" "$dest$pam"
    sed -e '/^\[Unit\]$/a\
After=tailscaled.service\
Requires=tailscaled.service\
RequiresMountsFor=/opt/rex
' -e '/^\[Service\]$/a\
Environment=TERMINFO_DIRS=/opt/rex/terminfo:
' -e 's|^ExecStart=/usr/bin/rex login-server \(.*\)$|ExecStart=/opt/rex/bin/rex login-server \1 --extra-listen tailnet://:7297|' \
        "$tmp/usr/lib/systemd/system/$unit" > "$dest$service"
    grep -q '^ExecStart=/opt/rex/bin/rex login-server .* --extra-listen tailnet://:7297$' "$dest$service" || die "Unexpected service format."
    printf '{"version":1,"accounts":{"deck":{"principals":["tailscale:%s"]}}}\n' "$principal" > "$dest$accounts"
    chmod 600 "$dest$accounts"
    printf '%s\n' "$service" "/etc/systemd/system/multi-user.target.wants/$unit" "$pam" "$accounts" "$keep" > "$dest$keep"
    echo "$package" > "$dest$marker"
}

action=${1:-}
if [[ $action == stage ]]; then
    [[ $# -ge 3 && ! -e $2 ]] || die "Usage: $0 stage NEW_DIRECTORY EMAIL [PACKAGE]"
    tmp=$(mktemp -d)
    trap 'rm -rf -- "$tmp"' EXIT
    stage "$2" "$3" "${4:-}"
    exit
fi

[[ $action == install || $action == uninstall ]] || die "Usage: sudo $0 install EMAIL [PACKAGE] | uninstall"
[[ $EUID == 0 && $(uname -m) == x86_64 ]] || die "Requires root on x86_64 SteamOS."
grep -Eq '^ID="?steamos"?$' /etc/os-release || die "Requires root on x86_64 SteamOS."
if [[ $action == uninstall ]]; then
    [[ -f $marker ]] || die "No managed installation."
    systemctl disable --now "$unit"
    rm -f "$service" "$pam" "$keep" "$marker" /opt/rex/bin/{rex,rex-open,rex-net-pair,rex-net-tailscale} /opt/rex/terminfo/{r/rex,x/xterm-rex}
    # Remove only empty managed directories so a later install can start cleanly.
    rmdir /opt/rex/bin /opt/rex/terminfo/{r,x} /opt/rex/terminfo /opt/rex 2>/dev/null || true
    systemctl daemon-reload
    echo "Left $accounts and user sessions intact."
    exit
fi

[[ $# -ge 2 ]] || die "Supply your Tailscale login email."
id deck >/dev/null
systemctl is-active --quiet tailscaled.service || die "Start your existing Tailscale service first."
[[ -f /etc/pam.d/system-remote-login && -d /etc/atomic-update.conf.d ]] || die "Missing SteamOS PAM or atomic update support."
for path in /opt /opt/rex /opt/rex/bin /opt/rex/terminfo /opt/rex/terminfo/{r,x} /etc/rex; do
    [[ ! -L $path ]] || die "Unexpected symlink at $path."
    if [[ -e $path ]]; then
        [[ $(stat -c %u "$path") == 0 && $((8#$(stat -c %a "$path") & 022)) == 0 ]] || die "Unsafe ownership or permissions on $path."
    fi
done
if [[ ! -f $marker ]]; then
    for path in /opt/rex "$service" "$pam" "$keep" /usr/lib/systemd/system/"$unit"; do
        [[ ! -e $path && ! -L $path ]] || die "Existing installation at $path. Review before proceeding."
    done
fi
tmp=$(mktemp -d /tmp/rex-steamos.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
root=$tmp/root
stage "$root" "$2" "${3:-}"
if [[ -e $accounts || -L $accounts ]]; then
    cmp -s "$root$accounts" "$accounts" || die "Existing $accounts differs. Review it manually before changing access."
fi
install -d -m 755 /opt/rex/{bin,terminfo/{r,x}} /etc/rex
for binary in rex rex-net-pair rex-net-tailscale; do
    install -m 755 "$root/opt/rex/bin/$binary" "/opt/rex/bin/$binary.new"
    mv -fT "/opt/rex/bin/$binary.new" "/opt/rex/bin/$binary"
done
ln -sfn rex /opt/rex/bin/rex-open
for entry in r/rex x/xterm-rex; do
    install -m 644 "$root/opt/rex/terminfo/$entry" "/opt/rex/terminfo/$entry"
done
install -m 600 "$root$accounts" "$accounts"
for path in "$service" "$pam" "$keep" "$marker"; do
    install -m 644 "$root$path" "$path"
done
systemctl daemon-reload
systemctl enable "$unit"
systemctl restart "$unit"
systemctl is-active "$unit"
