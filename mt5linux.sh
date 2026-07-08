#!/usr/bin/env bash
#
# mt5linux — install MetaTrader 5 on Linux under Wine.
#
# A cleaned-up, distro-aware take on MetaQuotes' official installer script
# (kept verbatim in upstream/mt5linux.sh). Adds Arch support, reuses an
# existing Wine install instead of reinstalling it, never force-upgrades
# the whole system, verifies downloads, and creates an app menu entry.

set -euo pipefail

URL_MT5="https://download.mql5.com/cdn/web/metaquotes.software.corp/mt5/mt5setup.exe"
URL_WEBVIEW="https://msedge.sf.dl.delivery.mp.microsoft.com/filestreamingservice/files/f2910a1e-e5a6-4f17-b52d-7faf525d17f8/MicrosoftEdgeWebview2Setup.exe"

# WineHQ branch installed on apt/dnf distros (Arch uses the distro's wine)
WINE_BRANCH="staging"

PREFIX="$HOME/.mt5"
SKIP_WINE=0
WEBVIEW=1
UNINSTALL=0

info() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mwarning:\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

usage() {
    cat <<'EOF'
Usage: mt5linux.sh [options]

Install MetaTrader 5 into a dedicated Wine prefix.

Options:
  --prefix DIR    Wine prefix to install into (default: ~/.mt5)
  --skip-wine     Don't install Wine, fail if it is missing
  --no-webview2   Skip the WebView2 runtime (embedded web panels)
  --uninstall     Remove the Wine prefix and menu entry, then exit
  -h, --help      Show this help
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --prefix)      PREFIX="${2:?--prefix needs a directory}"; shift 2 ;;
        --skip-wine)   SKIP_WINE=1; shift ;;
        --no-webview2) WEBVIEW=0; shift ;;
        --uninstall)   UNINSTALL=1; shift ;;
        -h|--help)     usage; exit 0 ;;
        *)             usage >&2; die "unknown option: $1" ;;
    esac
done

DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
DESKTOP_FILE="$DATA_HOME/applications/mt5linux.desktop"
ICON_FILE="$DATA_HOME/icons/hicolor/256x256/apps/mt5linux.png"
TERMINAL_EXE="$PREFIX/drive_c/Program Files/MetaTrader 5/terminal64.exe"

uninstall() {
    printf 'This deletes %s (accounts, charts, EAs, history) and the menu entry. Continue? [y/N] ' "$PREFIX"
    read -r reply
    [[ $reply == [yY]* ]] || die "aborted"
    rm -rf "$PREFIX"
    rm -f "$DESKTOP_FILE" "$ICON_FILE"
    update-desktop-database "$DATA_HOME/applications" 2>/dev/null || true
    info "MetaTrader 5 removed"
    exit 0
}

setup_wine_apt() {
    local family=$1 suite=$2
    sudo dpkg --add-architecture i386
    sudo mkdir -pm755 /etc/apt/keyrings
    wget -qO- https://dl.winehq.org/wine-builds/winehq.key \
        | sudo gpg --dearmor --yes -o /etc/apt/keyrings/winehq-archive.key
    sudo wget -NP /etc/apt/sources.list.d/ \
        "https://dl.winehq.org/wine-builds/$family/dists/$suite/winehq-$suite.sources"
    sudo apt update
    sudo apt install --install-recommends -y "winehq-$WINE_BRANCH"
}

setup_wine_dnf() {
    local v=${VERSION_ID%%.*} repo
    if   (( v >= 43 )); then repo=43
    elif (( v >= 42 )); then repo=42
    else                     repo=41
    fi
    sudo dnf -y config-manager addrepo --overwrite \
        --from-repofile="https://dl.winehq.org/wine-builds/fedora/$repo/winehq.repo"
    sudo dnf install -y "winehq-$WINE_BRANCH" wine-mono
}

setup_wine() {
    . /etc/os-release
    info "Detected: ${NAME:-unknown} ${VERSION_ID:-}"

    case "${ID:-} ${ID_LIKE:-}" in
        *arch*)
            sudo pacman -S --needed --noconfirm wine wine-mono wine-gecko
            ;;
        *fedora*)
            setup_wine_dnf
            ;;
        *)
            local v suite
            case "${ID:-}" in
                ubuntu)
                    v=${VERSION_ID/./}   # 25.04 -> 2504
                    if   (( v >= 2510 )); then suite=questing
                    elif (( v >= 2504 )); then suite=plucky
                    elif (( v >= 2400 )); then suite=noble
                    elif (( v >= 2200 )); then suite=jammy
                    elif (( v >= 2000 )); then suite=focal
                    else                       suite=bionic
                    fi
                    setup_wine_apt ubuntu "$suite"
                    ;;
                linuxmint)
                    v=${VERSION_ID%%.*}
                    if   (( v >= 22 )); then suite=noble
                    elif (( v >= 21 )); then suite=jammy
                    else                     suite=focal
                    fi
                    setup_wine_apt ubuntu "$suite"
                    ;;
                debian)
                    v=${VERSION_ID%%.*}
                    if (( v >= 13 )); then suite=trixie; else suite=bookworm; fi
                    setup_wine_apt debian "$suite"
                    ;;
                *)
                    die "unsupported distro: ${NAME:-unknown}. Install Wine yourself, then rerun with --skip-wine"
                    ;;
            esac
            ;;
    esac
}

fetch() {
    local url=$1 dest=$2
    curl -fL --retry 3 -o "$dest" "$url"
    # Every valid Windows executable starts with the "MZ" DOS header
    [[ $(head -c2 "$dest") == MZ ]] \
        || die "$(basename "$dest") is not a Windows executable — download corrupted?"
}

extract_icon() {
    command -v wrestool >/dev/null && command -v icotool >/dev/null || return 0
    [[ -f $TERMINAL_EXE ]] || return 0
    local tmp="$WORKDIR/icons" ico png
    mkdir -p "$tmp"
    wrestool -x -t14 -o "$tmp" "$TERMINAL_EXE" 2>/dev/null || return 0
    ico=$(ls -S "$tmp"/*.ico 2>/dev/null | head -n1) || return 0
    icotool -x -o "$tmp" "$ico" 2>/dev/null || return 0
    png=$(ls -S "$tmp"/*.png 2>/dev/null | head -n1) || return 0
    mkdir -p "$(dirname "$ICON_FILE")"
    cp "$png" "$ICON_FILE"
}

make_desktop_entry() {
    local icon="application-x-executable"
    extract_icon
    [[ -f $ICON_FILE ]] && icon=$ICON_FILE
    mkdir -p "$(dirname "$DESKTOP_FILE")"
    cat > "$DESKTOP_FILE" <<EOF
[Desktop Entry]
Type=Application
Name=MetaTrader 5
Comment=Trading platform (Wine)
Exec=env WINEPREFIX=$PREFIX wine "$TERMINAL_EXE"
Icon=$icon
Categories=Office;Finance;Network;
StartupWMClass=terminal64.exe
EOF
    update-desktop-database "$DATA_HOME/applications" 2>/dev/null || true
}

(( UNINSTALL )) && uninstall

command -v curl >/dev/null || die "curl is required"

if (( SKIP_WINE )); then
    command -v wine >/dev/null || die "wine not found and --skip-wine given"
elif command -v wine >/dev/null; then
    info "Found $(wine --version) — skipping Wine setup"
else
    setup_wine
fi

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

info "Downloading MetaTrader 5 installer"
fetch "$URL_MT5" "$WORKDIR/mt5setup.exe"
if (( WEBVIEW )); then
    info "Downloading WebView2 runtime"
    fetch "$URL_WEBVIEW" "$WORKDIR/webview2.exe"
fi

export WINEPREFIX="$PREFIX"

info "Preparing Wine prefix at $PREFIX (Windows 11 mode)"
winecfg -v=win11

if (( WEBVIEW )); then
    info "Installing WebView2 runtime"
    wine "$WORKDIR/webview2.exe" /silent /install \
        || warn "WebView2 installer failed; embedded web panels may not work"
fi

info "Running the MetaTrader 5 installer — follow the setup window"
wine "$WORKDIR/mt5setup.exe" || true

info "Creating application menu entry"
make_desktop_entry

if [[ -f $TERMINAL_EXE ]]; then
    info "Done. Launch MetaTrader 5 from your app menu, or run:"
    printf '    WINEPREFIX=%q wine %q\n' "$PREFIX" "$TERMINAL_EXE"
else
    warn "terminal64.exe not found under $PREFIX — installation may have been cancelled or placed elsewhere"
fi
