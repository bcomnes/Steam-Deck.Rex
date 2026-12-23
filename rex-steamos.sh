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
    # Verify and extract the same private copy, including for offline packages.
    if [[ -n $archive ]]; then
        cp -- "$archive" "$tmp/$package"
    else
        curl --proto '=https' --proto-redir '=https' -fsSL "$url" -o "$tmp/$package"
    fi
    archive=$tmp/$package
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
# Serialize managed operations without creating a lock file in the install tree.
exec 9</opt
flock -n 9 || die "Another installation is in progress."
check_path() {
    local path=$1
    [[ ! -L $path ]] || die "Unexpected symlink at $path."
    if [[ -e $path ]]; then
        [[ $(stat -c %u "$path") == 0 && $((8#$(stat -c %a "$path") & 022)) == 0 ]] || die "Unsafe ownership or permissions on $path."
    fi
}
for path in /opt /opt/rex /opt/rex/bin /opt/rex/terminfo /opt/rex/terminfo/{r,x} /etc/rex /etc/systemd/system /etc/pam.d /etc/atomic-update.conf.d; do
    check_path "$path"
    [[ ! -e $path || -d $path ]] || die "Expected a directory at $path."
done
for path in "$marker" "$service" "$pam" "$keep" "$accounts"; do
    check_path "$path"
    [[ ! -e $path || -f $path ]] || die "Expected a regular file at $path."
done
if [[ -f $marker ]]; then
    grep -Eq '^rex-[[:alnum:].+_-]+-x86_64[.]pkg[.]tar[.]zst$' "$marker" || die "Invalid installation marker."
fi

if [[ $action == uninstall ]]; then
    [[ -f $marker ]] || die "No managed installation."
    if [[ -f $service ]]; then
        systemctl disable --now "$unit"
    fi
    rm -f "$service" "$pam" "$keep" /opt/rex/bin/{rex,rex-open,rex-net-pair,rex-net-tailscale} \
        /opt/rex/bin/{rex,rex-net-pair,rex-net-tailscale}.new /opt/rex/terminfo/{r/rex,x/xterm-rex}
    systemctl daemon-reload
    # Keep the marker until cleanup succeeds so interrupted removal is retryable.
    rmdir /opt/rex/bin /opt/rex/terminfo/{r,x} /opt/rex/terminfo 2>/dev/null || true
    rm -f "$marker"
    rmdir /opt/rex 2>/dev/null || true
    echo "Left $accounts and user sessions intact."
    exit
fi

[[ $# -ge 2 ]] || die "Supply your Tailscale login email."
id deck >/dev/null
systemctl is-active --quiet tailscaled.service || die "Start your existing Tailscale service first."
[[ -f /etc/pam.d/system-remote-login && -d /etc/atomic-update.conf.d ]] || die "Missing SteamOS PAM or atomic update support."
if [[ ! -f $marker ]]; then
    for path in /opt/rex "$service" "$pam" "$keep" /usr/lib/systemd/system/"$unit"; do
        [[ ! -e $path && ! -L $path ]] || die "Existing installation at $path. Review before proceeding."
    done
fi
tmp=$(mktemp -d /tmp/rex-steamos.XXXXXXXX)
pending=''
scratch=''
cleanup() {
    rm -rf -- "$tmp"
    if [[ -n $pending ]]; then rm -rf -- "$pending"; fi
    if [[ -n $scratch ]]; then rm -f -- "$scratch"; fi
}
trap cleanup EXIT
# Write on the destination filesystem so replacement is atomic across mounts.
publish() {
    local mode=$1 src=$2 dest=$3
    scratch=$(mktemp "${dest}.XXXXXXXX")
    install -m "$mode" "$src" "$scratch"
    mv -fT "$scratch" "$dest"
    scratch=''
}
root=$tmp/root
stage "$root" "$2" "${3:-}"
if [[ -e $accounts || -L $accounts ]]; then
    cmp -s "$root$accounts" "$accounts" || die "Existing $accounts differs. Review it manually before changing access."
fi
# Publish the directory and ownership marker together before writing other files.
if [[ ! -f $marker ]]; then
    pending=$(mktemp -d /opt/.rex-install.XXXXXXXX)
    install -m 644 "$root$marker" "$pending/.steam-deck-rex"
    chmod 755 "$pending"
    mv -T "$pending" /opt/rex
    pending=''
fi
install -d -m 755 /opt/rex/{bin,terminfo/{r,x}} /etc/rex
for binary in rex rex-net-pair rex-net-tailscale; do
    publish 755 "$root/opt/rex/bin/$binary" "/opt/rex/bin/$binary"
done
ln -sfn rex /opt/rex/bin/rex-open
for entry in r/rex x/xterm-rex; do
    publish 644 "$root/opt/rex/terminfo/$entry" "/opt/rex/terminfo/$entry"
done
if [[ ! -f $accounts ]]; then
    publish 600 "$root$accounts" "$accounts"
fi
for path in "$pam" "$keep" "$service" "$marker"; do
    publish 644 "$root$path" "$path"
done
systemctl daemon-reload
systemctl enable "$unit"
systemctl restart "$unit"
systemctl is-active "$unit"
