#!/usr/bin/env bash
# install-music-dl.sh: self-contained installer for the `music` command.
#
# `music album|song <search words>` searches YouTube Music, lists matches, and
# downloads the one you pick into a Navidrome music folder as Artist/Album/NN - Title,
# with tags and cover art. It runs in Docker only when called; nothing stays running.
#
# FOR AN AGENT INSTALLING THIS: copy this one file to the server and run, as the normal
# user who owns the music (not root):
#     ./install-music-dl.sh --check     # preflight, changes nothing
#     ./install-music-dl.sh             # add --music-dir DIR if --check can't find it
# Docker and the Compose plugin must already be installed. If a check fails, report it to
# the user rather than installing system packages. Safe to re-run: changed files are kept
# as <file>.bak and the settings in .env are preserved unless a flag overrides them.
# After installing, it tests a real search. It never downloads music into the library.
#
# Options:
#   --check             only report what would be used, then exit
#   --music-dir DIR     music folder (default: detected from the Navidrome container)
#   --install-dir DIR   where the files go (default: ~/docker/music-dl)
#   --bin-dir DIR       where the `music` link goes (default: ~/.local/bin)
set -euo pipefail

MUSIC_DIR="" CHECK=0
INSTALL_DIR="$HOME/docker/music-dl"
BIN_DIR="$HOME/.local/bin"
while (($#)); do
  case "$1" in
    --check) CHECK=1; shift ;;
    --music-dir) MUSIC_DIR="${2:?--music-dir needs a path}"; shift 2 ;;
    --install-dir) INSTALL_DIR="${2:?--install-dir needs a path}"; shift 2 ;;
    --bin-dir) BIN_DIR="${2:?--bin-dir needs a path}"; shift 2 ;;
    -h|--help) sed -n '2,/^set -euo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option: $1 (see --help)" >&2; exit 2 ;;
  esac
done

die() { echo "ERROR: $*" >&2; exit 1; }

[ "$(id -u)" -ne 0 ] || die "run this as the normal user who owns the music, not root."
command -v docker >/dev/null || die "Docker is not installed."
docker info >/dev/null 2>&1 || die "can't use Docker as $(id -un). Is the daemon running, and is this user in the docker group?"
docker compose version >/dev/null 2>&1 || die "the Docker Compose plugin is missing ('docker compose')."

env_value() { [ -f "$INSTALL_DIR/.env" ] || return 0; sed -n "s/^$1=//p" "$INSTALL_DIR/.env" | head -1; }

detect_music_dir() {
  local names n src
  names=$( { docker ps -a --format '{{.Names}}' --filter name=navidrome
             docker ps -a --format '{{.Names}}' --filter ancestor=navidrome/navidrome; } | sort -u)
  for n in $names; do
    src=$(docker inspect "$n" --format '{{range .Mounts}}{{if eq .Destination "/music"}}{{.Source}}{{end}}{{end}}')
    if [ -n "$src" ]; then echo "$src"; return; fi
  done
}

SOURCE="--music-dir"
if [ -z "$MUSIC_DIR" ]; then MUSIC_DIR=$(env_value MUSIC_DIR); SOURCE="existing .env"; fi
if [ -z "$MUSIC_DIR" ]; then MUSIC_DIR=$(detect_music_dir); SOURCE="Navidrome container"; fi
[ -n "$MUSIC_DIR" ] || die "couldn't find a Navidrome container with a /music mount. Re-run with --music-dir DIR."
[ -d "$MUSIC_DIR" ] || die "music folder doesn't exist: $MUSIC_DIR"
MUSIC_DIR=$(readlink -f "$MUSIC_DIR")
[ -w "$MUSIC_DIR" ] || die "$(id -un) can't write to $MUSIC_DIR"

TZ_VALUE=$(env_value TZ)
[ -n "$TZ_VALUE" ] || TZ_VALUE=$(timedatectl show -p Timezone --value 2>/dev/null || true)
[ -n "$TZ_VALUE" ] || TZ_VALUE=$(cat /etc/timezone 2>/dev/null || true)
[ -n "$TZ_VALUE" ] || TZ_VALUE=UTC
PUID=$(stat -c %u "$MUSIC_DIR")
PGID=$(stat -c %g "$MUSIC_DIR")

cat <<EOF
Music folder: $MUSIC_DIR (from $SOURCE)
Runs as:      $PUID:$PGID (the folder's owner)
Timezone:     $TZ_VALUE
Install to:   $INSTALL_DIR
Command:      $BIN_DIR/music
EOF
if [ "$CHECK" = 1 ]; then echo "Checks passed. Nothing was changed."; exit 0; fi

mkdir -p "$INSTALL_DIR" "$BIN_DIR"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# Install a file from $WORK, keeping any different version already there as .bak.
put() {
  if [ -e "$INSTALL_DIR/$1" ] && ! cmp -s "$WORK/$1" "$INSTALL_DIR/$1"; then
    cp -pf "$INSTALL_DIR/$1" "$INSTALL_DIR/$1.bak"
    echo "Kept previous $1 as $1.bak"
  fi
  cp -f "$WORK/$1" "$INSTALL_DIR/$1"
}

cat > "$WORK/Dockerfile" <<'__DOCKERFILE__'
FROM python:3.13-slim
RUN apt-get update && apt-get install -y --no-install-recommends ffmpeg ca-certificates \
    && rm -rf /var/lib/apt/lists/*
# yt-dlp needs a JavaScript runtime to solve YouTube's challenges
COPY --from=denoland/deno:bin /deno /usr/local/bin/deno
RUN pip install --no-cache-dir --root-user-action=ignore "yt-dlp[default]" ytmusicapi mutagen
COPY music.py /usr/local/bin/music.py
ENTRYPOINT ["python3", "/usr/local/bin/music.py"]
__DOCKERFILE__

cat > "$WORK/docker-compose.yml" <<'__COMPOSE__'
# music-dl: search YouTube Music and download songs/albums into Navidrome's folder.
# On-demand only, nothing stays running. Use it through ./music. Settings are in .env.
services:
  music:
    build: .
    image: music-dl:local
    user: ${PUID}:${PGID}
    environment:
      - TZ=${TZ}
      - HOME=/tmp
      - DENO_DIR=/tmp/deno
    volumes:
      - ${MUSIC_DIR}:/music   # read-write: this is what Navidrome reads
__COMPOSE__

cat > "$WORK/music" <<'__WRAPPER__'
#!/bin/sh
# Wrapper for the music-dl container. `music update` rebuilds with the newest yt-dlp.
cd "$(dirname "$(readlink -f "$0")")" || exit 1
if [ "$1" = update ]; then
    exec docker compose build --pull --no-cache
fi
exec docker compose run --rm music "$@"
__WRAPPER__

cat > "$WORK/music.py" <<'__MUSIC_PY__'
#!/usr/bin/env python3
"""Search YouTube Music, confirm a result, and download it into the music library."""
import argparse, os, re, shutil, subprocess, sys, tempfile, time, urllib.request
from pathlib import Path

import mutagen
from ytmusicapi import YTMusic

AUDIO_EXTS = {".opus", ".m4a", ".ogg", ".mp3", ".flac", ".webm", ".aac"}
RETRIES = 4


def safe(name):
    """Make a string usable as one path component (also over SMB)."""
    name = re.sub(r'[<>:"/\\|?*\x00-\x1f]', "_", name or "").strip().rstrip(". ")
    return name.lstrip(".") or "Unknown"


def names(artists):
    return ", ".join(a["name"] for a in artists or [] if a.get("name")) or "Unknown Artist"


def choose(lines, assume_yes):
    for i, line in enumerate(lines, 1):
        print(f"  {i}. {line}")
    if assume_yes:
        return 0
    while True:
        try:
            ans = input(f"Download which? [1-{len(lines)}, Enter = 1, q = cancel] ").strip().lower()
        except EOFError:
            return None
        if ans == "":
            return 0
        if ans in ("q", "n"):
            return None
        if ans.isdigit() and 1 <= int(ans) <= len(lines):
            return int(ans) - 1


def existing(folder, stem):
    """A finished file with this name in any audio format, if there is one."""
    if folder.is_dir():
        for f in folder.iterdir():
            if f.stem == stem and f.suffix.lower() in AUDIO_EXTS:
                return f
    return None


def fetch(video_id, stage, min_abr):
    """Download one track unconverted. Returns (path, None) or (None, error)."""
    cmd = ["yt-dlp", "-f", f"bestaudio[abr>={min_abr}]", "-x", "--no-playlist", "--no-progress",
           "--quiet", "--no-warnings", "-o", str(stage / "track.%(ext)s"), "--",
           f"https://music.youtube.com/watch?v={video_id}"]
    err = "download failed"
    # YouTube sometimes answers 403 for one link; a new attempt gets a new link.
    for attempt in range(1, RETRIES + 1):
        for f in stage.iterdir():
            f.unlink()
        run = subprocess.run(cmd, capture_output=True, text=True)
        found = [f for f in stage.iterdir() if f.suffix.lower() in AUDIO_EXTS]
        if run.returncode == 0 and found:
            return found[0], None
        lines = (run.stderr or "no audio file produced").strip().splitlines()
        err = lines[-1] if lines else err
        # A format below the minimum won't improve by asking again.
        if "Requested format is not available" in err:
            break
        if attempt < RETRIES:
            time.sleep(5 * attempt)
    return None, err


def tag(path, title, artist, album, albumartist, track, year):
    audio = mutagen.File(path, easy=True)
    audio["title"], audio["artist"] = title, artist
    audio["album"], audio["albumartist"] = album, albumartist
    if track:
        audio["tracknumber"] = str(track)
    if year:
        audio["date"] = str(year)
    audio.save()


def kbps(path):
    audio = mutagen.File(path)
    return round(path.stat().st_size * 8 / audio.info.length / 1000) if audio.info.length else 0


def cover(folder, thumbnails):
    target = folder / "cover.jpg"
    if target.exists() or not thumbnails:
        return
    try:
        with urllib.request.urlopen(thumbnails[-1]["url"], timeout=30) as r:
            data = r.read()
        target.write_bytes(data)
    except OSError as e:
        print(f"  (no cover art: {e})")


def download(tracks, folder, dest, min_abr, thumbnails=None):
    """tracks: dicts of id, stem, title, artist, album, albumartist, track, year."""
    staging = dest / ".incoming"
    staging.mkdir(parents=True, exist_ok=True)
    done, skipped, failed = 0, 0, []
    try:
        with tempfile.TemporaryDirectory(dir=staging) as tmp:
            for t in tracks:
                label = t["stem"]
                if not t["id"]:
                    failed.append((label, "not available on YouTube Music"))
                    print(f"  FAILED {label}: not available on YouTube Music")
                    continue
                have = existing(folder, t["stem"])
                if have:
                    skipped += 1
                    print(f"  have   {label}")
                    continue
                stage = Path(tmp) / str(tracks.index(t))
                stage.mkdir()
                path, err = fetch(t["id"], stage, min_abr)
                if err:
                    failed.append((label, err))
                    print(f"  FAILED {label}: {err}")
                    continue
                tag(path, t["title"], t["artist"], t["album"], t["albumartist"], t["track"], t["year"])
                rate = kbps(path)
                folder.mkdir(parents=True, exist_ok=True)
                # Same filesystem, so the finished file appears in the library all at once.
                os.replace(path, folder / f"{t['stem']}{path.suffix}")
                done += 1
                print(f"  ok     {label}  ({path.suffix[1:]}, ~{rate} kbps)")
                time.sleep(1)
    finally:
        try:
            staging.rmdir()
        except OSError:
            pass
    if done or skipped:
        cover(folder, thumbnails)
    print(f"\n{done} downloaded, {skipped} already there, {len(failed)} failed  ->  {folder}")
    for label, err in failed:
        print(f"  missing: {label} ({err})")
    return 1 if failed else 0


def album_cmd(yt, query, args):
    results = yt.search(query, filter="albums", limit=args.results)[:args.results]
    if not results:
        print("Nothing found.")
        return 1
    albums = [yt.get_album(r["browseId"]) for r in results]
    pick = choose([f"{a['title']} - {names(a.get('artists'))} - {a.get('year') or '?'} - "
                   f"{a.get('trackCount') or len(a['tracks'])} tracks ({a.get('type') or 'Album'})"
                   for a in albums], args.yes)
    if pick is None:
        print("Cancelled.")
        return 0
    a = albums[pick]
    artist = names(a.get("artists"))
    folder = args.dest / safe(artist) / safe(a["title"])
    tracks = []
    for i, t in enumerate(a["tracks"], 1):
        num = t.get("trackNumber") or i
        tracks.append(dict(id=t.get("videoId") if t.get("isAvailable", True) else None,
                           stem=f"{num:02d} - {safe(t['title'])}", title=t["title"],
                           artist=names(t.get("artists")) if t.get("artists") else artist,
                           album=a["title"], albumartist=artist, track=num, year=a.get("year")))
    return download(tracks, folder, args.dest, args.min_abr, a.get("thumbnails"))


def song_cmd(yt, query, args):
    results = yt.search(query, filter="songs", limit=args.results)[:args.results]
    results = [r for r in results if r.get("videoId")]
    if not results:
        print("Nothing found.")
        return 1
    pick = choose([f"{r['title']} - {names(r.get('artists'))} - "
                   f"{(r.get('album') or {}).get('name') or 'single'} ({r.get('duration') or '?'})"
                   for r in results], args.yes)
    if pick is None:
        print("Cancelled.")
        return 0
    r = results[pick]
    artist = names(r.get("artists"))
    album = (r.get("album") or {}).get("name") or "Singles"
    albumartist, track, year, thumbs = artist, None, r.get("year"), None
    # Use the real album's artist, track number and cover when the song belongs to one.
    album_id = (r.get("album") or {}).get("id")
    if album_id:
        try:
            a = yt.get_album(album_id)
            albumartist, year, thumbs = names(a.get("artists")), a.get("year"), a.get("thumbnails")
            for i, t in enumerate(a["tracks"], 1):
                if t.get("videoId") == r["videoId"] or t["title"].casefold() == r["title"].casefold():
                    track = t.get("trackNumber") or i
                    break
        except Exception as e:
            print(f"  (no album details: {e})")
    folder = args.dest / safe(albumartist) / safe(album)
    stem = f"{track:02d} - {safe(r['title'])}" if track else safe(r["title"])
    return download([dict(id=r["videoId"], stem=stem, title=r["title"], artist=artist, album=album,
                          albumartist=albumartist, track=track, year=year)],
                    folder, args.dest, args.min_abr, thumbs)


def main():
    p = argparse.ArgumentParser(prog="music", description=__doc__,
                                epilog="`music update` rebuilds with the newest yt-dlp.")
    p.add_argument("kind", choices=["album", "song"])
    p.add_argument("query", nargs="+", help="what to search for, e.g. Faith George Michael")
    p.add_argument("-y", "--yes", action="store_true", help="take the top result without asking")
    p.add_argument("-n", "--results", type=int, default=5, help="how many results to show (default 5)")
    p.add_argument("--min-abr", type=int, default=120, help="minimum audio kbps, else fail (default 120)")
    p.add_argument("--dest", type=Path, default=Path("/music"), help=argparse.SUPPRESS)
    args = p.parse_args()
    yt = YTMusic()
    query = " ".join(args.query)
    return album_cmd(yt, query, args) if args.kind == "album" else song_cmd(yt, query, args)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        print("\nCancelled.")
        sys.exit(130)
__MUSIC_PY__

for f in Dockerfile docker-compose.yml music music.py; do put "$f"; done
chmod +x "$INSTALL_DIR/music"
printf 'MUSIC_DIR=%s\nPUID=%s\nPGID=%s\nTZ=%s\n' "$MUSIC_DIR" "$PUID" "$PGID" "$TZ_VALUE" > "$INSTALL_DIR/.env"
ln -sfn "$INSTALL_DIR/music" "$BIN_DIR/music"

echo "Building the image (a few minutes the first time)..."
(cd "$INSTALL_DIR" && docker compose build --pull </dev/null)

echo "Testing..."
(cd "$INSTALL_DIR" && docker compose run --rm -T --entrypoint sh music -c \
  'yt-dlp --version >/dev/null && deno --version >/dev/null && ffmpeg -version >/dev/null \
   && t=/music/.music-dl-write-test && touch "$t" && rm "$t"' </dev/null) \
  || die "the image built, but its tools or the write test on $MUSIC_DIR failed."
RESULTS=$(cd "$INSTALL_DIR" && printf 'q\n' | docker compose run --rm -T music song -n 3 Yesterday The Beatles 2>/dev/null) \
  || die "search test failed. Check this server's internet access."
case "$RESULTS" in
  *"  1. "*) echo "$RESULTS" | grep -E '^  [0-9]+\. ' ;;
  *) die "search test returned no results." ;;
esac

echo
echo "Installed. Try: music album <artist or album words>"
case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) echo "Note: $BIN_DIR isn't on this shell's PATH. Log in again, or run $INSTALL_DIR/music directly." ;;
esac
