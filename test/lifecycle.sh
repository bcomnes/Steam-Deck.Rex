#!/usr/bin/env bash
# Run only in a fresh Ubuntu container. Never change the host's /etc or services.
set -euo pipefail
[[ -f /.dockerenv && ! -e /opt/rex && ! -e /etc/rex && -f /fixture/rex.pkg ]]
grep -q '^ID=ubuntu$' /etc/os-release
mkdir -p /etc/{atomic-update.conf.d,pam.d,systemd/system}
touch /etc/pam.d/system-remote-login
useradd deck
rm /etc/os-release
echo ID=steamos > /etc/os-release
cat > /usr/local/bin/systemctl <<'SH'
#!/bin/bash
echo "$*" >> /tmp/services
[[ ${FAIL_SERVICE:-} != "$1" ]]
SH
cat > /usr/local/bin/install <<'SH'
#!/bin/bash
if [[ ${FAIL_COPY:-} == yes && $* == *"/opt/rex/bin/rex."* ]]; then exit 41; fi
exec /usr/bin/install "$@"
SH
chmod +x /usr/local/bin/{systemctl,install}
installer=/fixture/rex-steamos.sh
marker=/opt/rex/.steam-deck-rex
install_rex() { "$installer" install alice@example.org /fixture/rex.pkg; }
reject() { if "$@"; then echo "Unexpected success: $*" >&2; exit 1; fi; }

# Fail after the first directory is published, before the service exists.
FAIL_COPY=yes reject install_rex
[[ -f $marker && ! -e /etc/systemd/system/rex-login-server.service ]]
"$installer" uninstall
[[ ! -e /opt/rex ]]
FAIL_COPY=yes reject install_rex
install_rex
grep -Fx 'restart rex-login-server.service' /tmp/services
[[ -x /opt/rex/bin/rex ]]
cp /etc/rex/accounts.jsonc /tmp/original
install_rex
reject "$installer" install other@example.org /fixture/rex.pkg
cmp /tmp/original /etc/rex/accounts.jsonc

mv "$marker" /tmp/marker
ln -s /tmp/marker "$marker"
reject "$installer" uninstall
rm "$marker"
mv /tmp/marker "$marker"
chown deck "$marker"
reject "$installer" uninstall
chown root "$marker"
mv /opt/rex/bin /tmp/bin
ln -s /tmp/bin /opt/rex/bin
reject "$installer" uninstall
[[ -x /tmp/bin/rex ]]
rm /opt/rex/bin
mv /tmp/bin /opt/rex/bin
FAIL_SERVICE=daemon-reload reject "$installer" uninstall
[[ -f $marker ]]
"$installer" uninstall
[[ ! -e /opt/rex ]]
cmp /tmp/original /etc/rex/accounts.jsonc
install_rex
"$installer" uninstall
