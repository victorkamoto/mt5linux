# mt5linux

Install [MetaTrader 5](https://www.metatrader5.com) on Linux under Wine — a cleaned-up,
distro-aware rewrite of MetaQuotes' [official installer script](https://www.metatrader5.com/en/terminal/help/start_advanced/install_linux).

## Quick start

```sh
git clone https://github.com/victorkamoto/mt5linux
cd mt5linux
./mt5linux.sh
```

Run as a regular user (no `sudo` — the script elevates only where package
installation requires it). Follow the MetaTrader setup window when it appears,
then find **MetaTrader 5** in your application menu.

## Options

| Flag | Effect |
|---|---|
| `--prefix DIR` | Wine prefix to install into (default `~/.mt5`) |
| `--skip-wine` | Never touch system packages; fail if Wine is missing |
| `--no-webview2` | Skip the WebView2 runtime (used by embedded web panels) |
| `--uninstall` | Delete the Wine prefix and menu entry |

## Supported distros

- **Arch Linux** (and derivatives: CachyOS, EndeavourOS, Manjaro, …) — `wine`,
  `wine-mono`, `wine-gecko` via pacman; enable the `[multilib]` repo first
- **Ubuntu / Linux Mint / Debian** and their derivatives (Pop!\_OS, Zorin,
  Kali, …) — WineHQ staging via apt; the repo suite is resolved from the
  base-distro codename and probed against WineHQ before use
- **Fedora** (and derivatives like Nobara) — WineHQ staging via dnf
- **openSUSE** — distro `wine` via zypper

Anything else: install Wine your own way, then run `./mt5linux.sh --skip-wine`.

If Wine is already installed, the script uses it as-is and skips package setup
entirely — regardless of distro.

## What it does

1. Installs Wine if missing (see above).
2. Downloads `mt5setup.exe` from MetaQuotes and the Microsoft WebView2 runtime
   into a temp dir, verifying both are real PE executables.
3. Creates a dedicated Wine prefix (default `~/.mt5`) set to Windows 11.
4. Installs WebView2 silently, then runs the MetaTrader 5 GUI installer.
5. Writes an application menu entry (`mt5linux.desktop`), extracting the real
   MT5 icon when `icoutils` is installed.

Platform data lives inside the prefix:
`~/.mt5/drive_c/Program Files/MetaTrader 5`.

## Differences from the upstream script

The pristine MetaQuotes script is kept in [`upstream/mt5linux.sh`](upstream/mt5linux.sh)
for reference. This rewrite:

- adds Arch Linux support (upstream exits with "not supported")
- skips Wine installation when Wine is already present
- drops the unconditional `apt upgrade` / `dnf upgrade` of the entire system
- fails fast (`set -euo pipefail`) and verifies downloads instead of silently
  running a zero-byte "installer" after a failed download
- downloads into a temp dir instead of littering your cwd with `.exe` files
- replaces upstream's fragile version ladder (Ubuntu 24.10 fell through to the
  bionic repo) with codename detection probed against WineHQ, which also covers
  derivatives that upstream rejects
- always generates an app menu entry with the real MT5 icon (installs
  `icoutils` for the extraction), and offers `--uninstall`

## Troubleshooting

- **Mono/Gecko dialogs during prefix creation** — accept them; MT5 needs both.
  On Arch they're preinstalled via `wine-mono`/`wine-gecko`, so no dialogs appear.
- **Blurry/tiny UI on HiDPI** — `WINEPREFIX=~/.mt5 winecfg`, Graphics tab,
  raise the DPI.
- **No icon in the menu entry** — the script installs `icoutils` automatically;
  if that failed (no supported package manager), install it manually and rerun
  the script to regenerate the entry with the extracted icon.

## License

MIT for everything here except `upstream/mt5linux.sh`, which is
© MetaQuotes Ltd and included unmodified for reference.
