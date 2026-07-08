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

# True if WineHQ publishes a repo for this family/suite pair
winehq_has_suite() {
    curl -fsIo /dev/null \
        "https://dl.winehq.org/wine-builds/$1/dists/$2/winehq-$2.sources"
}

setup_wine_apt() {
    local family=$1 suite="" candidate
    shift

    # apt distros may lack these on a minimal install
    local deps=()
    command -v curl >/dev/null || deps+=(curl)
    command -v gpg  >/dev/null || deps+=(gnupg)
    if (( ${#deps[@]} )); then
        sudo apt update
        sudo apt install -y "${deps[@]}"
    fi

    # First candidate codename WineHQ actually hosts wins; derivatives
    # (Mint, Pop!_OS, ...) resolve via their Ubuntu/Debian base codename
    for candidate in "$@"; do
        [[ -n $candidate ]] || continue
        if winehq_has_suite "$family" "$candidate"; then
            suite=$candidate
            break
        fi
    done
    [[ -n $suite ]] || die "no WineHQ repo found for this $family release. Install Wine yourself, then rerun with --skip-wine"
    info "Using WineHQ $family/$suite repository"

    sudo dpkg --add-architecture i386
    sudo mkdir -pm755 /etc/apt/keyrings
    curl -fsSL https://dl.winehq.org/wine-builds/winehq.key \
        | sudo gpg --dearmor --yes -o /etc/apt/keyrings/winehq-archive.key
    # Drop repos from a previous release so they don't fight the new one
    sudo rm -f /etc/apt/sources.list.d/winehq-*.sources
    sudo curl -fsSL -o "/etc/apt/sources.list.d/winehq-$suite.sources" \
        "https://dl.winehq.org/wine-builds/$family/dists/$suite/winehq-$suite.sources"
    sudo apt update
    sudo apt install --install-recommends -y "winehq-$WINE_BRANCH" icoutils
}

setup_wine_dnf() {
    local v repo url
    v=${VERSION_ID:-43}; v=${v%%.*}
    if   (( v >= 43 )); then repo=43
    elif (( v >= 42 )); then repo=42
    else                     repo=41
    fi
    url="https://dl.winehq.org/wine-builds/fedora/$repo/winehq.repo"
    if ! sudo dnf -y config-manager addrepo --overwrite --from-repofile="$url" 2>/dev/null; then
        sudo dnf -y config-manager --add-repo "$url"   # dnf4 syntax
    fi
    sudo dnf install -y "winehq-$WINE_BRANCH" wine-mono icoutils
}

setup_wine() {
    . "${MT5LINUX_OS_RELEASE:-/etc/os-release}"
    info "Detected: ${NAME:-unknown} ${VERSION_ID:-}"

    # Match on ID or ID_LIKE so derivatives take their base distro's path;
    # ubuntu must precede debian (Ubuntu and Mint carry ID_LIKE=debian too)
    case "${ID:-} ${ID_LIKE:-}" in
        *arch*)
            sudo pacman -S --needed --noconfirm wine wine-mono wine-gecko icoutils
            ;;
        *fedora*)
            setup_wine_dnf
            ;;
        *suse*)
            sudo zypper --non-interactive install wine icoutils
            ;;
        *ubuntu*)
            setup_wine_apt ubuntu "${UBUNTU_CODENAME:-}" "${VERSION_CODENAME:-}" noble
            ;;
        *debian*)
            setup_wine_apt debian "${VERSION_CODENAME:-}" trixie bookworm
            ;;
        *)
            die "unsupported distro: ${NAME:-unknown}. Install Wine yourself, then rerun with --skip-wine"
            ;;
    esac
}

# Best-effort: icon extraction for the menu entry needs wrestool/icotool.
# Runs even when Wine setup is skipped; failure only costs the icon.
ensure_icoutils() {
    command -v wrestool >/dev/null && return 0
    info "Installing icoutils (menu entry icon)"
    if command -v pacman >/dev/null; then
        sudo pacman -S --needed --noconfirm icoutils
    elif command -v apt >/dev/null; then
        sudo apt install -y icoutils
    elif command -v dnf >/dev/null; then
        sudo dnf install -y icoutils
    elif command -v zypper >/dev/null; then
        sudo zypper --non-interactive install icoutils
    else
        return 1
    fi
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

if (( SKIP_WINE )); then
    command -v wine >/dev/null || die "wine not found and --skip-wine given"
elif command -v wine >/dev/null; then
    info "Found $(wine --version) — skipping Wine setup"
else
    setup_wine
fi

command -v curl >/dev/null || die "curl is required"
ensure_icoutils || warn "icoutils unavailable — menu entry will use a generic icon"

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
