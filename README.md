# Setup info: Fedora 44 laptop (GNOME on Wayland)

Snapshot taken 2026-11-02. This folder contains everything needed to rebuild this machine's setup.

```
setup_info/
├── README.md            this file
├── install.sh           one-shot installer (safe to re-run)
├── server/
│   └── install-music-dl.sh  portable installer for the `music` command (run on a server)
└── dotfiles/            copies of config files (restored by install.sh)
    ├── zshrc            -> ~/.zshrc
    ├── vimrc            -> ~/.vimrc
    ├── tmux.conf        -> ~/.tmux.conf
    ├── gitconfig        -> ~/.gitconfig
    ├── cheat_sheet      -> ~/.cheat_sheet   (shown by the `cheat` alias)
    ├── alacritty.toml   -> ~/.config/alacritty/alacritty.toml
    ├── keyd-default.conf  -> /etc/keyd/default.conf
    ├── 99-disable-touchscreen.rules  -> /etc/udev/rules.d/99-disable-touchscreen.rules
    └── libinput-local-overrides.quirks  -> /etc/libinput/local-overrides.quirks
```

## Usage

```sh
cd ~/Documents/setup_info
./install.sh
```

Run the script as your normal user. It asks for your sudo password once.
When the script replaces an existing config file that's different, it keeps the old one as `<file>.pre-setup`.

> These files are **copies**. They don't update themselves. After you change a config, refresh the copy:
> `command cp -pf ~/.zshrc ~/Documents/setup_info/dotfiles/zshrc` (do the same for the others).

### Syncing to GitHub

This folder is a git repo that pushes to `git@github.com:austigon/dotfiles.git` (branch `main`).
The `dotsync` function in `zshrc` does the whole sync in one step:

```sh
dotsync                       # commit message defaults to "dotsync YYYY-MM-DD"
dotsync "add tmux mouse mode" # or give your own
```

It copies each live config into `dotfiles/`, stages everything in the folder, and shows a `git diff --stat`. Then it asks `Commit and push? [y/N]`. If you answer no, it unstages the files and commits nothing. If nothing changed, it says so and shows whether an earlier commit still needs pushing. Check the diff before you say yes, because anything pushed (a stray token in `.zshrc`, for example) stays in the git history.

Its file list is separate from the `place` lines in `install.sh`. When you start tracking a new dotfile, add it to both.

Doing it by hand:

```sh
cd ~/Documents/setup_info
git add -A && git commit -m "Update dotfiles" && git push
```

On a new machine, clone it first, then run the installer:

```sh
git clone git@github.com:austigon/dotfiles.git ~/Documents/setup_info
cd ~/Documents/setup_info && ./install.sh
```

---

## What gets installed

### Repositories
| Repo | Why |
|---|---|
| RPM Fusion free + nonfree | ffmpeg, codecs, Intel media driver, unrar, Steam |
| COPR `alternateved/keyd` | keyd (not in the Fedora repos) |
| Flathub | browsers, VSCodium, Pinta, Remmina |

### Shell (zsh)
| Package | Used for |
|---|---|
| `zsh` | login shell (the script sets it as the default) |
| `zsh-autosuggestions` | grey history suggestions; Ctrl-Space accepts |
| `zsh-syntax-highlighting` | colors the command line as you type |
| `fzf` | Ctrl-R history search, Ctrl-T file picker, Alt-C cd picker |
| `zoxide` | `z foo` jumps to frequently used directories |
| `bat` | colored `man` pages (the `MANPAGER` setting) |
| `tldr` | short example-based man pages |
| `unzip`, `p7zip`, `p7zip-plugins`, `unrar` | backends for the `extract` function (7z/rar support was missing before this) |

The full set of keybindings, aliases, and functions is in `dotfiles/cheat_sheet`. Type `cheat` to view it.

### Editor and terminal
| Package | Notes |
|---|---|
| `vim-enhanced` | `vimrc` sends the clipboard through `wl-copy`/`wl-paste`, because Fedora's vim is built without +clipboard |
| `wl-clipboard`, `xclip` | clipboard tools for Wayland and X11 |
| `tmux` | prefix changed to **Ctrl-A** |
| `alacritty` | Catppuccin Mocha theme, borderless, IoskeleyMono Nerd Font, 92% opacity |

### System tools
| Package | Notes |
|---|---|
| `btop`, `htop` | system monitors |
| `powertop` | battery/power tuning |
| `keyd` | **Caps Lock: tap = Esc, hold = Ctrl** (`/etc/keyd/default.conf`) |
| `intel-media-driver`, `libva-utils` | hardware video decoding |
| ffmpeg (swapped from `ffmpeg-free`) + `multimedia` group | full codec support |
| `android-tools` | `adb` and `fastboot` for poking at Android-based devices (phones, Light Phone 2) |

### Touchscreen disabled (udev rule)
The built-in eGalax touchscreen (USB `0eef:c301`) registers phantom touches when the lid is closed, which showed up as random input while docked. `/etc/udev/rules.d/99-disable-touchscreen.rules` sets `authorized=0` on it, so the kernel ignores it entirely. The touchpad and other USB devices aren't affected.

To turn it back on:

```sh
sudo rm /etc/udev/rules.d/99-disable-touchscreen.rules
sudo udevadm control --reload
# then reboot
```

Also remove its step from `install.sh`, or the next run puts it back. To see which device an input comes from, run `sudo libinput debug-events`. keyd hides which keyboard a key came from, so stop it first when checking keyboards.

### Two-finger scrolling on the touchpad (libinput quirk)
libinput 1.33 (Dec 2026 update) added a quirk for the Let's Note CF-FV1's round touchpad (`06CB:CE53`) that switches it to *circular* scrolling (trace around the edge) and removes two-finger scrolling, so GNOME's two-finger setting stops doing anything. `/etc/libinput/local-overrides.quirks` sets `ModelCircularTouchpad=0` for the same device to undo it. Log out and back in after changing it.

Check it with `sudo libinput list-devices | grep -A25 SYNA0103`: `Scroll methods:` should list `*two-finger`. To get circular scrolling back, delete the file (and its step in `install.sh`).

### Development
| Tool | Installed via | Notes |
|---|---|---|
| Rust (stable) + clippy, rustfmt | rustup (`~/.cargo`) | `.bashrc`/`.profile` source `~/.cargo/env` |
| `gcc`, `gcc-c++`, `cmake` | dnf | |
| `python3`, `uv` | dnf | |
| `sqlite` | dnf | |
| Docker (`moby-engine`, `docker-buildx`) | dnf | `docker.socket` is enabled, so the daemon starts when first used. Your user is in the `docker` group |
| Claude Code | official installer → `~/.local/bin/claude` | Plugins: `frontend-design` (from the built-in `claude-plugins-official` marketplace; design guidance for web UI), installed with `claude plugin install frontend-design@claude-plugins-official`. Settings (set by hand in `~/.claude/settings.json`): `permissions.defaultMode` is `auto`, and the 15 unused `anthropic-skills:*` skills synced from the Claude account are `off` under `skillOverrides` (manage with `/skills`) |
| `git` | dnf | `gitconfig`: name `austigon`, email `austigon@pdx.edu` |
| `gh` (GitHub CLI) | dnf | Run `gh auth login` once (GitHub.com, SSH, log in with a web browser). Used to create repos and check Actions runs |

### Documents (Markdown → PDF)
| Package | Notes |
|---|---|
| `pandoc` | converts Markdown to LaTeX (on Fedora this is the `pandoc-cli` package) |
| `texlive-scheme-medium` | LaTeX engine (`pdflatex`) plus common packages, which pandoc uses to typeset the PDF |
| `texlive-fvextra` | wraps long lines in code blocks instead of letting them run off the page |

The `pdf` function in `zshrc` does the conversion: `pdf notes.md` writes `notes.pdf` next to the source. You can give it several files (`pdf *.md`). Images are found relative to the `.md` file and placed inline, with no floating "Figure N" captions. Margins are 1in, and this overrides any `geometry:` setting in a file's YAML header.

### Music downloads (`music` function)
The `music` function in `zshrc` runs a downloader on homeserver over SSH, trying the LAN (`192.168.0.95`) and then Tailscale (`100.100.239.24`). It needs SSH key access to the server and nothing else installed on the laptop.

- `music album Faith George Michael` or `music song Careless Whisper` searches YouTube Music, lists matches, and downloads the one you pick to `/srv/share/music/Artist/Album/`, which Navidrome picks up on its own. Run the same command again to retry only the failed tracks.
- Options: `-y` takes the top result, `-n N` shows N results, `--min-abr KBPS` sets the minimum audio bitrate (default 120).
- `music update` rebuilds the image with the newest yt-dlp. Do this if downloads start failing.
- Files stay in YouTube's original format (usually Opus at about 130 kbps, not lossless).

The tool lives on the server, not on this laptop: `~/docker/music-dl/` (`Dockerfile`, `docker-compose.yml`, `music`, `music.py`). It uses yt-dlp, ytmusicapi, mutagen, deno and ffmpeg inside the image, and only runs when called.

To install it on a server, copy `server/install-music-dl.sh` there and run it as the user who owns the music (`--check` first to preview). It needs Docker with the Compose plugin, finds the music folder from the Navidrome container (or takes `--music-dir`), and adds a `music` command on the server. The `music` function in `zshrc` has this server's addresses hardcoded, so change them if the tool moves to another one.

### iPod sync (`ipodsync` function)
The iPod (4th gen, flash-modded, FAT32) runs Rockbox, which plays files straight from folders, so no iTunes-style database tool (libgpod, gtkpod, Rhythmbox) is needed. `ipodsync` finds the mounted iPod under `/run/media/$USER` by its `.rockbox` folder, reaches homeserver over SSH (LAN, then Tailscale, same addresses as `music`), mirrors `/srv/share/music/` into `~/.cache/ipodsync/music` with rsync, then copies it to `/Music` on the iPod:
- Opus, M4A, OGG and WebM are converted to MP3 with ffmpeg (LAME `-V2`, about 190 kbps, tags kept). The 4G's CPU can't decode Opus smoothly (playback lags, seeking stalls). MP3, FLAC and cover images are copied as they are.
- Only new or changed files are processed. FAT keeps timestamps to 2 seconds, so differences of up to 2 seconds are ignored.
- `ipodsync -n` lists what would change. `ipodsync --delete` also removes files in the iPod's `/Music` that are no longer on the server (compared case-insensitively, since FAT merges folders like `KLANGSTEIN` and `Klangstein`). The original iTunes-loaded music in `iPod_Control/Music` is never touched.
- It needs `ffmpeg` with libmp3lame (the RPM Fusion build that install.sh installs).

Afterwards, eject and run **Settings → General Settings → Database → Update Now** on the iPod (or turn on Auto Update there). Playlists are `.m3u8` files in `/Playlists` on the iPod (Main Menu → Playlists), with one absolute path per line, such as `/Music/Artist/Album/01 - Title.mp3`. If Rockbox's own USB mode hangs when plugged in, reset (Menu + Select) and hold Select + Play at the Apple logo to use disk mode instead.

### Desktop apps
| App | Source |
|---|---|
| Steam | dnf (RPM Fusion) |
| Calibre | dnf |
| GNOME Tweaks, Extensions app | dnf |
| Zen Browser | Flatpak `app.zen_browser.zen` |
| Google Chrome | Flatpak `com.google.Chrome` |
| VSCodium | Flatpak `com.vscodium.codium` |
| Pinta (image editor) | Flatpak `com.github.PintaProject.Pinta` |
| Remmina (remote desktop) | Flatpak `org.remmina.Remmina` |
| Epic Games Launcher (Fortnite) | AppImage, manual (see Manual steps) |
| T3 Code | AppImage, manual (see Manual steps) |

---

## Manual steps (not automated)

1. **GNOME extensions.** Install these from https://extensions.gnome.org or the Extensions app:
   - Blur my Shell (`blur-my-shell@aunetx`)
   - ddterm (drop-down terminal) (`ddterm@amezin.github.com`)
   - Tiling Assistant (`tiling-assistant@leleat-on-github`)
   - Just Perfection (`just-perfection-desktop@just-perfection`)
   - User Themes (`user-theme@gnome-shell-extensions.gcampax.github.com`)

   Shell theme zips are in `~/.themes`: `Solarized-Dark-Cyan-GS-3.36_2.1.7.zip` and `Transparent-shell-theme-4.8.zip`. The system uses the dark color scheme (`prefer-dark`).
2. **GitHub CLI login.** Run `gh auth login` in a real terminal: GitHub.com, SSH protocol, "Login with a web browser".
3. **Tailscale.** Installed from Tailscale's own dnf repo (`tailscale-stable`), not by `install.sh`: `sudo dnf config-manager addrepo --from-repofile=https://pkgs.tailscale.com/stable/fedora/tailscale.repo && sudo dnf install -y tailscale && sudo systemctl enable --now tailscaled && sudo tailscale up`. Then run `sudo tailscale set --operator=$USER` once, so `tailscale serve` (private HTTPS on the tailnet, used to test sites on the phone) works without sudo.
4. **Log out and back in** so the zsh shell and docker group take effect.
5. **Epic Games Launcher + Fortnite (EAC Linux v2).** Epic's anti-cheat needs Secure Boot with distro-signed keys, TPM 2.0, IOMMU, kernel lockdown and the BPF LSM. Check Epic's current guide first: https://www.easy.ac/support/articles#linux-setup
   - **Secure Boot (Panasonic CF-FV1 firmware).** The factory db lacked the Microsoft UEFI CA 2023 that signs Fedora's shim, so the BIOS showed "Invalid signature detected". Fix, with Secure Boot **off**: download Microsoft's signed `DBUpdate3P2023.bin` (https://github.com/microsoft/secureboot_objects, `PostSignedObjects/Optional/DB/`, sha256 `7a8fdc1e88638f4299221ca559e4e11c9d960a5b3ae47c92ca4fb11df96fd3ae`), then append it with efitools: `chattr -i` the `db-*` efivar, `efi-updatevar -a -f DBUpdate3P2023.bin db`, `chattr +i` again. **`-a` is required** (without it the db is replaced). Reboot, check that `mokutil --db --short` shows 3 entries, then enable Secure Boot in the BIOS. Never clear the keys or enrol a MOK.
   - **Kernel arguments** (all kernels): `sudo grubby --update-kernel=ALL --args="lockdown=integrity iommu.passthrough=0 intel_iommu=on sysctl.kernel.kexec_load_disabled=1"`. Note: lockdown blocks hibernation and unsigned kernel modules (avoid akmod/DKMS drivers).
   - **Launcher.** Download the AppImage from https://launcher.epicgames.com/ (Fedora uses the AppImage, not the .deb). Put it in `~/Applications/`, extract `usr/share/applications/epic-games-launcher.desktop` and the `usr/share/icons/hicolor/*` PNGs with `./EpicGamesLauncher-x86_64.AppImage --appimage-extract '<path>'`. Copy the icons to `~/.local/share/icons/hicolor/`, and copy the .desktop file to `~/.local/share/applications/` with `Exec=` changed to the AppImage's full path plus ` %u`. Then run `update-desktop-database ~/.local/share/applications` (this registers the `com.epicgames.launcher://` link handler).

6. **T3 Code (AppImage).** Download `T3-Code-x86_64.AppImage` into `~/Applications/` and run `chmod +x` on it. To add it to the app launcher, run `--appimage-extract t3code.desktop` and `--appimage-extract 'usr/share/icons/*'` in a temp folder. Copy `usr/share/icons/hicolor/512x512/apps/t3code.png` to `~/.local/share/icons/hicolor/512x512/apps/`. Copy `t3code.desktop` to `~/.local/share/applications/` with `Exec=` set to the AppImage's full path plus ` %U`. Then run `update-desktop-database ~/.local/share/applications`, which also registers the `t3code://` link handler.

## Notes
- **Hostname** is set to `letsnote` (`sudo hostnamectl set-hostname letsnote`). With no static hostname, the name defaults to `fedora`, and NetworkManager can replace it with one sent by the network over DHCP (e.g. `fa9d125cb961`), which then shows up in the prompt (`%n@%m`).
- `~/.zshrc.local` is loaded if it exists. Put settings that only apply to one machine there.
- On a new machine, the script doesn't touch `~/.vim/undo` history, `~/.histfile`, or anything in `~/Documents`.
