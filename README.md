# Steam Deck Rex

Run [Rex Login Server](https://www.superlogical.com/rex/docs/linux/remote-access) in Gaming Mode on a Steam Deck or Steam Machine. Reuse the machine's existing Tailscale identity and start at boot. No second Tailscale node, pacman changes, or writable root image required.

**Status** — Staging tested against the upstream Arch package. Boot, remote login, and SteamOS update persistence still need hardware testing.

## Set up Tailscale first

This project builds on [tailscale-dev/deck-tailscale](https://github.com/tailscale-dev/deck-tailscale). On a new Steam Deck or Steam Machine, follow its [installation instructions](https://github.com/tailscale-dev/deck-tailscale#installing-tailscale) and sign the device into your tailnet before installing Rex. If you already have a persistent system Tailscale installation, skip the setup and verify it below.

```sh
systemctl is-enabled tailscaled.service
systemctl is-active tailscaled.service
tailscale status
```

Check for `enabled`, `active`, and the device's own tailnet address. If your current shell can't find `tailscale`, try `/opt/tailscale/tailscale status` with the deck-tailscale installation.

The Rex installer checks that `tailscaled.service` is running. At boot, systemd starts Rex after that service and requires it to be available. Rex uses the device's existing tailnet address on TCP 7297. Tailscale SSH is optional. Rex does not enable its built-in Tailscale client or register another device.

## Install Rex

Requires x86-64 SteamOS with a persistent, running `tailscaled.service`, a local `deck` account, sudo, Arch's `system-remote-login` PAM policy, and a persistent root-owned `/opt`. Check the mount and the SteamOS migration rules on each device first.

```sh
findmnt -T /opt
cat /etc/atomic-update.conf.d/example-additional-keep-list.conf
git clone https://github.com/bcomnes/Steam-Deck.Rex.git
cd Steam-Deck.Rex
less rex-steamos.sh
sudo ./rex-steamos.sh install alice@example.org
```

Replace the example email with your **Tailscale login name**. It grants that identity a shell as `deck`. Keep the real value out of Git. The root login broker checks the Tailscale principal and PAM account policy. Only the mapped account is configured. Use tailnet access rules to limit TCP 7297 to trusted clients.

From a Rex client signed into the same tailnet, use the device's MagicDNS name. The direct listener uses HTTP inside the encrypted Tailscale connection. It does not use Tailscale Serve.

```sh
rex -S http://steamdeck:7297 ls
```

## Verify on each device

```sh
systemctl is-enabled rex-login-server.service
systemctl is-active rex-login-server.service
journalctl -u rex-login-server.service -b --no-pager -n 30
cat /etc/atomic-update.conf.d/steam-deck-rex.conf
```

Open a terminal remotely and check `whoami` returns `deck`. Repeat after a reboot into Gaming Mode and after the next SteamOS update. Sleep interrupts network access. A reboot ends running terminals.

## How it persists

The installer verifies a pinned upstream SHA-256 digest and extracts Rex 1.1.0 snapshot 3718 from the official Arch package. It skips package hooks. Binaries and terminfo live in `/opt/rex`. The upstream systemd service is adapted for that path, the existing Tailscale daemon and `tailnet://:7297`.

Like [Steam-Deck.Mount-NVMe-Drive](https://github.com/bcomnes/Steam-Deck.Mount-NVMe-Drive), this uses [SteamOS's additional keep list](https://store.steampowered.com/news/posts/?enddate=1715301479&feed=steam_community_announcements). It lists the service, boot symlink, PAM policy, account mapping and keep list itself. This covers normal image updates, not factory resets.

## Update or remove

Manage Tailscale separately using the [deck-tailscale update guide](https://github.com/tailscale-dev/deck-tailscale#updating-tailscale). Each project maintains its own SteamOS persistence rules. If Rex becomes unreachable after an OS update, check Tailscale first, then verify the Rex service above.

Run `git pull --ff-only`, review the changes and repeat the install command. A rerun restarts the broker. A differing accounts file blocks installation to avoid overwriting existing access rules. Other managed files are replaced. Update the package filename and SHA-256 together from the [upstream Arch index](https://pkgs.superlogical.com/rex/arch/snapshot/x86_64/rex.db) when upgrading the pin. Keep a verified package locally if you need to reinstall after upstream retires a snapshot. Pass its path after the email to install offline.

```sh
sudo ./rex-steamos.sh uninstall
```

This stops and disables the managed broker and removes its binaries, service, PAM policy and migration rules. It leaves `/etc/rex/accounts.jsonc`, user sessions and Tailscale alone. Review the retained mapping before reinstalling.

## Test without installing

```sh
shellcheck rex-steamos.sh test/stage.sh
bash test/stage.sh
```

The tests require Bash, jq, curl and tar with zstd support. They stage files in a temporary directory without sudo and check the service, account mapping, migration rules and rejection of invalid input. On Linux they also run the pinned CLI's version and help commands.
