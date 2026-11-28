#!/usr/bin/env python3
"""
GTA6Radio Mac Audio Prep & HTTP Range Streaming Server
------------------------------------------------------
1. Batch-transcodes large .ogg radio dumps (DJ clips, ads, idents, songs, or full mixes)
   into compact iOS-native .m4a (AAC-LC, default 96k) using parallel ffmpeg workers.
2. Auto-maps folders/files to official GTA VI station IDs and classifies clips into:
   continuous (>20m or matching station slug), tracks, dj, ads, idents, news, podcasts.
3. Generates manifest.json compatible with the GTA6Radio iOS & CarPlay app.
4. Optional `--serve` HTTP server with full `Accept-Ranges: bytes` / `206 Partial Content`
   support so iPhone & Simulator AVPlayer can stream directly over Wi-Fi/LAN.
"""

import argparse
import concurrent.futures
import http.server
import json
import mimetypes
import os
import re
import shutil
import socketserver
import subprocess
import sys
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

SUPPORTED_INPUT_EXTS = {".ogg", ".oga", ".opus", ".mp3", ".wav", ".flac", ".m4a", ".aac"}

STATION_ALIASES = {
    "flash": "flash-fm",
    "cocoteo": "cocoteo-fm",
    "dirty-south": "dirty-south-classics",
    "back-country": "back-country-radio",
    "afrobank": "afrobank-fm",
    "chamber": "the-chamber-106-6",
    "vice-city-fm": "vice-city-fm",
    "v-rock": "v-rock",
    "vrock": "v-rock",
    "emotion": "emotion-98-3",
    "vcrr": "vcrr",
    "rap-radio": "vcrr",
    "honey": "honey-fm",
    "stockyard": "stockyard-fm",
    "worldwide": "worldwide-fm",
    "circoloco": "circoloco-records-radio",
    "kaleidoscope": "kaleidoscope-fm",
    "la-ola": "radio-la-ola",
    "on-u": "radio-on-u",
    "gloriana": "gloriana-blues-radio",
    "leonida-jazz": "leonida-jazz-radio",
    "symphony": "symphony-fm",
    "vault": "the-vault-radio",
    "wktt": "wktt",
    "wipe": "the-wipe",
}


def slugify(text: str) -> str:
    s = text.lower().strip().replace("_", "-").replace(" ", "-")
    return re.sub(r"-+", "-", s)


def resolve_station_id(raw: str) -> str:
    slug = slugify(raw)
    for k, v in STATION_ALIASES.items():
        if k in slug:
            return v
    return slug


def classify_clip(rel_path: str, duration: float) -> str:
    lower = rel_path.lower()
    parts = set(re.split(r"[/\\._-]+", lower))
    if "podcasts" in parts or "ondemand" in parts:
        return "podcasts"
    if "dj" in parts or "banter" in parts or "host" in parts:
        return "dj"
    if "ads" in parts or "ad" in parts or "commercial" in lower or "advert" in lower:
        return "ads"
    if "idents" in parts or "ident" in parts or "jingle" in lower or "bumper" in lower:
        return "idents"
    if "news" in parts or "weather" in lower or "traffic" in lower or "weazel" in lower:
        return "news"
    if duration >= 1200.0:
        return "continuous"
    return "tracks"


def probe_media(path: Path) -> Tuple[float, str, str]:
    """Returns (duration_seconds, title, artist) via ffprobe if available."""
    default_title = path.stem.replace("_", " ").replace("-", " ").strip()
    ffprobe = shutil.which("ffprobe")
    if not ffprobe:
        return (180.0, default_title, "")

    cmd = [
        ffprobe,
        "-v", "quiet",
        "-print_format", "json",
        "-show_format",
        str(path),
    ]
    try:
        out = subprocess.check_output(cmd, stderr=subprocess.DEVNULL)
        info = json.loads(out.decode("utf-8", errors="ignore")).get("format", {})
        dur = float(info.get("duration") or 180.0)
        tags = {k.lower(): v for k, v in (info.get("tags") or {}).items()}
        title = tags.get("title") or default_title
        artist = tags.get("artist") or tags.get("album_artist") or ""
        return (dur, title, artist)
    except Exception:
        return (180.0, default_title, "")


def transcode_one(
    src: Path,
    dst: Path,
    bitrate: str,
    codec: str,
    dry_run: bool,
) -> Tuple[Path, Path, bool, str]:
    dst.parent.mkdir(parents=True, exist_ok=True)
    if dst.exists() and dst.stat().st_mtime >= src.stat().st_mtime and dst.stat().st_size > 0:
        return (src, dst, True, "cached")

    if dry_run:
        return (src, dst, True, "dry-run")

    if src.suffix.lower() == ".m4a":
        shutil.copy2(src, dst)
        return (src, dst, True, "copied")

    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        return (src, dst, False, "ffmpeg not found in PATH")

    cmd = [
        ffmpeg,
        "-y",
        "-v", "error",
        "-i", str(src),
        "-vn",
        "-c:a", codec,
        "-b:a", bitrate,
        "-movflags", "+faststart",
        str(dst),
    ]
    res = subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    if res.returncode != 0:
        return (src, dst, False, res.stderr.decode("utf-8", errors="ignore").strip())
    return (src, dst, True, "converted")


def build_pack(args: argparse.Namespace) -> Path:
    in_dir = Path(args.input).expanduser().resolve()
    out_dir = Path(args.output).expanduser().resolve()
    if not in_dir.exists():
        print(f"Error: input directory does not exist: {in_dir}", file=sys.stderr)
        sys.exit(1)
    out_dir.mkdir(parents=True, exist_ok=True)

    jobs: List[Tuple[str, str, Path, Path]] = []

    for root, _, files in os.walk(in_dir):
        for fn in sorted(files):
            src = Path(root) / fn
            if src.suffix.lower() not in SUPPORTED_INPUT_EXTS:
                continue
            rel = src.relative_to(in_dir)
            parts = rel.parts
            if len(parts) == 1:
                # Flat file at root (e.g. flash-fm.ogg)
                station_id = resolve_station_id(src.stem)
                sub_rel = Path(f"{src.stem}.m4a")
            elif parts[0].lower() in {"gta-vi", "gtavi", "vi"} and len(parts) >= 2:
                station_id = resolve_station_id(Path(parts[1]).stem)
                sub_rel = Path(*parts[1:]).with_suffix(".m4a")
            else:
                station_id = resolve_station_id(parts[0])
                sub_rel = Path(*parts[1:]).with_suffix(".m4a")

            dst = out_dir / station_id / sub_rel
            jobs.append((station_id, str(rel), src, dst))

    print(f"Found {len(jobs)} audio file(s) in {in_dir}")
    workers = max(1, args.workers)
    failures = 0

    with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as pool:
        futures = {
            pool.submit(transcode_one, src, dst, args.bitrate, args.codec, args.dry_run): (station_id, rel, src, dst)
            for station_id, rel, src, dst in jobs
        }
        for fut in concurrent.futures.as_completed(futures):
            station_id, rel, src, dst = futures[fut]
            _, _, ok, status = fut.result()
            if not ok:
                failures += 1
                print(f"[FAIL] {rel}: {status}", file=sys.stderr)
            elif args.verbose:
                print(f"[{status.upper()}] {station_id} -> {dst.name}")

    # Build manifest.json from converted output directory (or dry-run virtual paths)
    stations_map: Dict[str, Dict[str, Any]] = {}
    podcasts: List[Dict[str, Any]] = []

    for station_id, rel, src, dst in jobs:
        target_for_probe = dst if (dst.exists() and not args.dry_run) else src
        dur, title, artist = probe_media(target_for_probe)
        byte_size = dst.stat().st_size if dst.exists() else src.stat().st_size
        rel_out = str(dst.relative_to(out_dir)).replace(os.sep, "/")
        kind = classify_clip(rel, dur)

        if station_id == "podcasts" or kind == "podcasts":
            podcasts.append({
                "id": slugify(dst.stem),
                "showName": "Imported On Demand",
                "title": title,
                "host": artist or "Leonida Network",
                "path": rel_out,
                "duration": round(dur, 2),
                "description": rel,
            })
            continue

        entry = stations_map.setdefault(station_id, {
            "id": station_id,
            "continuous": None,
            "tracks": [],
            "dj": [],
            "ads": [],
            "idents": [],
            "news": [],
        })
        clip_obj = {
            "id": slugify(rel_out),
            "title": title,
            "artist": artist,
            "path": rel_out,
            "duration": round(dur, 2),
            "byteSize": byte_size,
        }
        if kind == "continuous" and entry["continuous"] is None:
            entry["continuous"] = clip_obj
        elif kind in {"tracks", "dj", "ads", "idents", "news"}:
            entry[kind].append(clip_obj)
        else:
            entry["tracks"].append(clip_obj)

    manifest = {
        "version": 1,
        "baseURL": args.base_url or None,
        "stations": list(stations_map.values()),
        "podcasts": podcasts,
    }
    manifest_path = out_dir / "manifest.json"
    with open(manifest_path, "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=2)

    print(f"Manifest written: {manifest_path} ({len(stations_map)} stations, {len(podcasts)} podcasts, {failures} failures)")
    return out_dir


class RangeHTTPRequestHandler(http.server.SimpleHTTPRequestHandler):
    """HTTP handler supporting Byte-Range requests required by iOS AVPlayer."""

    def send_head(self):
        path = self.translate_path(self.path)
        if os.path.isdir(path):
            return super().send_head()
        if not os.path.exists(path):
            self.send_error(404, "File not found")
            return None

        ctype = self.guess_type(path)
        if path.lower().endswith(".m4a"):
            ctype = "audio/mp4"

        file_size = os.path.getsize(path)
        range_header = self.headers.get("Range")
        if not range_header:
            f = open(path, "rb")
            self.send_response(200)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(file_size))
            self.send_header("Accept-Ranges", "bytes")
            self.end_headers()
            self._range = (0, file_size - 1)
            return f

        m = re.match(r"bytes=(\d+)-(\d*)", range_header.strip())
        if not m:
            self.send_error(416, "Invalid Range")
            return None

        start = int(m.group(1))
        end = int(m.group(2)) if m.group(2) else file_size - 1
        end = min(end, file_size - 1)
        if start > end or start >= file_size:
            self.send_error(416, "Requested Range Not Satisfiable")
            return None

        length = end - start + 1
        f = open(path, "rb")
        f.seek(start)
        self.send_response(206)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Range", f"bytes {start}-{end}/{file_size}")
        self.send_header("Content-Length", str(length))
        self.send_header("Accept-Ranges", "bytes")
        self.end_headers()
        self._range = (start, end)
        return f

    def copyfile(self, source, outputfile):
        start, end = getattr(self, "_range", (0, None))
        if end is None:
            shutil.copyfileobj(source, outputfile)
            return
        remaining = end - start + 1
        buf_size = 64 * 1024
        while remaining > 0:
            chunk = source.read(min(buf_size, remaining))
            if not chunk:
                break
            outputfile.write(chunk)
            remaining -= len(chunk)


class ThreadingRangeServer(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True


def serve_directory(directory: Path, port: int) -> None:
    os.chdir(directory)
    mimetypes.add_type("audio/mp4", ".m4a")
    server = ThreadingRangeServer(("0.0.0.0", port), RangeHTTPRequestHandler)
    print(f"Serving {directory} on http://0.0.0.0:{port} (HTTP Range enabled)")
    print(f"In GTA6Radio iOS app -> Settings -> Remote URL: http://<YOUR-MAC-IP>:{port}/manifest.json")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nServer stopped.")
        server.server_close()


def main() -> None:
    parser = argparse.ArgumentParser(description="Prepare GTA 6 .ogg radio packs for iOS/CarPlay and optionally serve over LAN.")
    parser.add_argument("--input", "-i", help="Input directory containing .ogg station folders or files")
    parser.add_argument("--output", "-o", default="./out_radio_pack", help="Output directory for .m4a + manifest.json")
    parser.add_argument("--bitrate", default="96k", help="AAC bitrate (e.g. 64k, 96k, 128k). Default: 96k")
    parser.add_argument("--codec", default="aac", help="ffmpeg audio encoder (aac, aac_at on macOS). Default: aac")
    parser.add_argument("--workers", type=int, default=4, help="Parallel ffmpeg workers. Default: 4")
    parser.add_argument("--base-url", default="", help="Optional public CDN/R2 base URL stored in manifest.json")
    parser.add_argument("--dry-run", action="store_true", help="Scan & generate manifest without invoking ffmpeg")
    parser.add_argument("--verbose", action="store_true", help="Print each converted file")
    parser.add_argument("--serve", action="store_true", help="Start an HTTP Range server for the output directory")
    parser.add_argument("--port", type=int, default=8080, help="HTTP server port. Default: 8080")
    args = parser.parse_args()

    out_dir = Path(args.output).expanduser().resolve()
    if args.input:
        out_dir = build_pack(args)
    elif not args.serve:
        parser.print_help()
        sys.exit(1)

    if args.serve:
        if not out_dir.exists():
            print(f"Error: directory to serve does not exist: {out_dir}", file=sys.stderr)
            sys.exit(1)
        serve_directory(out_dir, args.port)


if __name__ == "__main__":
    main()
