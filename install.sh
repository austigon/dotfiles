#!/usr/bin/env bash
# Rebuild austigon's Fedora setup on a fresh install.
#
#   ./install.sh    CLI tools, apps, dev tools, dotfiles
#
# Run as your normal user (not root); it calls sudo where needed.
# Safe to re-run: every step skips work that's already done.
# See README.md in this folder for what each piece is.

set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
DOT="$HERE/dotfiles"

if [[ $EUID -eq 0 ]]; then
  echo "Run this as your normal user, not root." >&2
  exit 1
fi

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
sudo -v   # ask for the password once, up front

# ---------------------------------------------------------------------------
step "Setting hostname"
# Without a static hostname, the network's DHCP server can set one (e.g. fa9d125cb961).
[ "$(hostnamectl --static)" = "letsnote" ] || sudo hostnamectl set-hostname letsnote

# ---------------------------------------------------------------------------
step "Updating the system"
sudo dnf -y upgrade --refresh

# ---------------------------------------------------------------------------
step "Adding repositories (RPM Fusion, keyd COPR, Flathub)"
FEDORA_VER="$(rpm -E %fedora)"
if ! rpm -q rpmfusion-free-release >/dev/null 2>&1; then
  sudo dnf -y install \
    "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-${FEDORA_VER}.noarch.rpm" \
    "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-${FEDORA_VER}.noarch.rpm"
fi
sudo dnf -y copr enable alternateved/keyd
flatpak remote-add --if-not-exists --system flathub https://dl.flathub.org/repo/flathub.flatpakrepo

# ---------------------------------------------------------------------------
step "Multimedia codecs and Intel video acceleration"
rpm -q ffmpeg >/dev/null 2>&1 || sudo dnf -y swap ffmpeg-free ffmpeg --allowerasing
sudo dnf -y group upgrade multimedia || true
sudo dnf -y install intel-media-driver libva-utils

# ---------------------------------------------------------------------------
step "Installing packages"
PKGS=(
  # shell
  zsh zsh-autosuggestions zsh-syntax-highlighting fzf zoxide bat tldr
  # editor / terminal
  vim-enhanced wl-clipboard xclip tmux alacritty
  # system tools
  btop htop powertop keyd unzip p7zip p7zip-plugins unrar
  android-tools   # adb, fastboot
  # dev
  git gh gcc gcc-c++ cmake sqlite python3 uv
  moby-engine docker-buildx
  # docs: markdown -> PDF (`pdf` function in zshrc)
  pandoc texlive-scheme-medium texlive-fvextra
  # desktop apps
  steam calibre gnome-tweaks gnome-extensions-app
)
sudo dnf -y install "${PKGS[@]}"

# ---------------------------------------------------------------------------
step "Installing Flatpak apps"
flatpak install -y --system flathub \
  app.zen_browser.zen \
  com.google.Chrome \
  com.vscodium.codium \
  com.github.PintaProject.Pinta \
  org.remmina.Remmina

# ---------------------------------------------------------------------------
step "Rust (rustup, stable toolchain)"
if [[ ! -x "$HOME/.cargo/bin/rustup" ]]; then
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
fi
"$HOME/.cargo/bin/rustup" component add clippy rustfmt

# ---------------------------------------------------------------------------
step "Claude Code"
if [[ ! -e "$HOME/.local/bin/claude" ]]; then
  curl -fsSL https://claude.ai/install.sh | bash
fi
# Plugins (user scope). Skipped when already installed.
for plugin in frontend-design@claude-plugins-official; do
  if ! "$HOME/.local/bin/claude" plugin list 2>/dev/null | grep -q "${plugin%%@*}"; then
    "$HOME/.local/bin/claude" plugin install "$plugin" || echo "  couldn't install $plugin; run: claude plugin install $plugin"
  fi
done

# ---------------------------------------------------------------------------
step "Restoring dotfiles (existing files are backed up as *.pre-setup)"
place() {  # place <source> <dest>
  local src="$1" dst="$2"
  mkdir -p "$(dirname "$dst")"
  if [[ -e "$dst" ]] && ! cmp -s "$src" "$dst"; then
    cp -p "$dst" "$dst.pre-setup"
    echo "  backed up $dst -> $dst.pre-setup"
  fi
  cp -p "$src" "$dst"
  echo "  $dst"
}
place "$DOT/zshrc"          "$HOME/.zshrc"
place "$DOT/vimrc"          "$HOME/.vimrc"
place "$DOT/tmux.conf"      "$HOME/.tmux.conf"
place "$DOT/gitconfig"      "$HOME/.gitconfig"
place "$DOT/cheat_sheet"    "$HOME/.cheat_sheet"
place "$DOT/alacritty.toml" "$HOME/.config/alacritty/alacritty.toml"
mkdir -p "$HOME/.vim/undo"   # vimrc's undodir

# ---------------------------------------------------------------------------
step "Caps Lock = Esc (tap) / Ctrl (hold) via keyd"
sudo mkdir -p /etc/keyd
sudo install -m 644 "$DOT/keyd-default.conf" /etc/keyd/default.conf
sudo systemctl enable --now keyd
sudo keyd reload || true

# ---------------------------------------------------------------------------
step "Disabling the built-in touchscreen (phantom touches with the lid closed)"
# Only matches the eGalax panel (0eef:c301), so it does nothing on other hardware.
sudo install -m 644 "$DOT/99-disable-touchscreen.rules" /etc/udev/rules.d/99-disable-touchscreen.rules
sudo udevadm control --reload
sudo udevadm trigger --action=add --subsystem-match=usb --attr-match=idVendor=0eef

step "Keeping two-finger scrolling on the CF-FV1 touchpad (libinput quirk override)"
# libinput 1.33+ switches this round touchpad to circular scrolling only.
# Only matches the CF-FV1 (06CB:CE53), so it does nothing on other hardware.
sudo mkdir -p /etc/libinput
sudo install -m 644 "$DOT/libinput-local-overrides.quirks" /etc/libinput/local-overrides.quirks

# ---------------------------------------------------------------------------
step "Docker: socket activation + docker group"
sudo systemctl enable --now docker.socket
if ! id -nG "$USER" | grep -qw docker; then
  sudo usermod -aG docker "$USER"
  echo "  added $USER to docker group (log out/in to take effect)"
fi

# ---------------------------------------------------------------------------
step "Default shell -> zsh"
if [[ "$(getent passwd "$USER" | cut -d: -f7)" != "$(command -v zsh)" ]]; then
  sudo usermod -s "$(command -v zsh)" "$USER"
  echo "  shell changed (takes effect next login)"
fi

# ---------------------------------------------------------------------------
step "Done"
cat <<'EOF'
Remaining manual steps (see README.md):
  * GNOME extensions: install via the Extensions app / extensions.gnome.org
  * Log out and back in (zsh shell + docker group)
EOF
