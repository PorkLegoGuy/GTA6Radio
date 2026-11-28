#!/usr/bin/env python3
"""
Builds an iOS/CarPlay/R2-ready radio pack from /Users/m/Downloads/radio (26 stations):
- Converts .ogg (Opus/Vorbis) clips to AAC .m4a (96kbps) via macOS built-in /usr/bin/afconvert
- Hardlinks/copies existing .m4a tracks & mixes without re-encoding
- Cleans filenames, strips @hex suffixes & track numbers, pairs DJ/Idents/Ads/News/Tracks
- Probes exact durations via /usr/bin/afinfo
- Outputs strictly ASCII URL-safe R2 keys + manifest.json
"""

import argparse
import concurrent.futures
import json
import os
import re
import shutil
import subprocess
import unicodedata
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

FOLDER_TO_STATION_ID = {
    "AfroBank FM": "afrobank-fm",
    "Back Country Radio": "back-country-radio",
    "Circoloco Records Radio": "circoloco-records-radio",
    "Cocoteo FM": "cocoteo-fm",
    "Dirty South Classics": "dirty-south-classics",
    "Drunk Kings": "drunk-kings",
    "Emotion 98.3": "emotion-98-3",
    "Flash FM": "flash-fm",
    "Fuck, Marry, Murder": "fuck-marry-murder",
    "Gloriana Blues Radio": "gloriana-blues-radio",
    "Honey FM": "honey-fm",
    "Kaleidoscope FM": "kaleidoscope-fm",
    "Leonida Jazz Radio": "leonida-jazz-radio",
    "Radio La Ola": "radio-la-ola",
    "Radio On-U": "radio-on-u",
    "Stockyard FM": "stockyard-fm",
    "Symphony FM": "symphony-fm",
    "The Chamber 106.6": "the-chamber-106-6",
    "The Sniper of La Perle": "the-sniper-of-la-perle",
    "The Vault": "the-vault-radio",
    "The Wipe": "the-wipe",
    "V-Rock": "v-rock",
    "VCRR (Vice City Rap Radio)": "vcrr",
    "Vice City FM": "vice-city-fm",
    "WKTT": "wktt",
    "Worldwide FM": "worldwide-fm",
}

PODCAST_STATIONS = {"drunk-kings", "fuck-marry-murder", "the-wipe", "wktt"}


def ascii_slug(text: str) -> str:
    norm = unicodedata.normalize("NFKD", text).encode("ascii", "ignore").decode("ascii")
    s = re.sub(r"[^a-zA-Z0-9]+", "-", norm.lower()).strip("-")
    return s or "clip"


def clean_display_stem(filename: str) -> str:
    stem = Path(filename).stem
    # Remove trailing @hex or @hex (stem N)
    stem = re.sub(r"\s*@[0-9a-fA-F]+(?:\s*\([^)]+\))?$", "", stem).strip()
    # Fix common apostrophe underscores from game rips (Don_t -> Don't, Ain_t -> Ain't)
    stem = re.sub(r"(?<=[A-Za-z])_(?=[A-Za-z])", "'", stem)
    stem = stem.replace("_ ", ": ")
    return stem.strip()


def parse_track_metadata(raw_stem: str, station_name: str) -> Tuple[str, str]:
    # Strip leading track numbers like "7002 - " or "10001 - "
    cleaned = re.sub(r"^\d{3,5}\s*-\s*", "", raw_stem).strip()
    if " - " in cleaned:
        parts = cleaned.split(" - ", 1)
        artist = parts[0].strip()
        title = parts[1].strip()
        if artist.lower() == station_name.lower():
            return (title, station_name)
        return (title, artist)
    return (cleaned or station_name, station_name)


def classify_clip(rel_path: str, filename: str, duration: float) -> str:
    lower = rel_path.lower()
    fn_lower = filename.lower()
    if "dj & idents" in lower or "/dj/" in lower:
        if "ident" in fn_lower:
            return "idents"
        if "into ads" in fn_lower or "advert" in fn_lower:
            return "ads"
        if "into news" in fn_lower or "news" in fn_lower:
            return "news"
        return "dj"
    if duration >= 1800.0 or fn_lower.startswith("mix "):
        return "continuous"
    return "tracks"


def probe_afinfo(path: Path) -> float:
    try:
        out = subprocess.check_output(["/usr/bin/afinfo", str(path)], stderr=subprocess.STDOUT, text=True)
        m = re.search(r"estimated duration:\s*([0-9.]+)\s*sec", out)
        if m:
            return float(m.group(1))
    except Exception:
        pass
    return 180.0


def process_one_file(job: Tuple[str, str, Path, Path, str]) -> Tuple[str, str, Path, Path, float, int, bool, str]:
    station_id, rel_from_station, src, dst, kind_hint = job
    dst.parent.mkdir(parents=True, exist_ok=True)
    ext = src.suffix.lower()

    if dst.exists() and dst.stat().st_size > 0 and dst.stat().st_mtime >= src.stat().st_mtime:
        dur = probe_afinfo(dst)
        return (station_id, rel_from_station, src, dst, dur, dst.stat().st_size, True, "cached")

    if ext == ".m4a":
        if dst.exists():
            dst.unlink()
        try:
            os.link(src, dst)
        except OSError:
            shutil.copy2(src, dst)
        dur = probe_afinfo(dst)
        return (station_id, rel_from_station, src, dst, dur, dst.stat().st_size, True, "linked")

    if ext == ".ogg":
        res = subprocess.run(
            ["/usr/bin/afconvert", "-f", "m4af", "-d", "aac", "-b", "96000", str(src), str(dst)],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
            text=True,
        )
        if res.returncode != 0 or not dst.exists():
            return (station_id, rel_from_station, src, dst, 0.0, 0, False, res.stderr.strip())
        dur = probe_afinfo(dst)
        return (station_id, rel_from_station, src, dst, dur, dst.stat().st_size, True, "converted")

    return (station_id, rel_from_station, src, dst, 0.0, 0, False, f"unsupported ext {ext}")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", default="/Users/m/Downloads/radio")
    parser.add_argument("--output", default="/tmp/gta6_r2_pack")
    parser.add_argument("--base-url", default="")
    parser.add_argument("--workers", type=int, default=8)
    args = parser.parse_args()

    in_root = Path(args.input).resolve()
    out_root = Path(args.output).resolve()
    out_root.mkdir(parents=True, exist_ok=True)

    jobs: List[Tuple[str, str, Path, Path, str]] = []
    seen_keys: Dict[str, int] = {}

    for folder in sorted(in_root.iterdir()):
        if not folder.is_dir() or folder.name.startswith("."):
            continue
        station_name = folder.name
        station_id = FOLDER_TO_STATION_ID.get(station_name, ascii_slug(station_name))

        for dirpath, _, filenames in os.walk(folder):
            for fn in sorted(filenames):
                if fn.startswith("."):
                    continue
                src = Path(dirpath) / fn
                ext = src.suffix.lower()
                if ext not in {".m4a", ".ogg"}:
                    continue

                # For The Vault, skip stem 3 duplicate (stem 2 is primary mix)
                if station_id == "the-vault-radio" and "(stem 3)" in fn.lower():
                    continue

                rel_from_station = str(src.relative_to(folder))
                kind = classify_clip(rel_from_station, fn, 0.0)
                bucket_dir = "dj" if kind in {"dj", "ads", "idents", "news"} else "tracks"
                if kind == "ads":
                    bucket_dir = "ads"
                elif kind == "idents":
                    bucket_dir = "idents"
                elif kind == "news":
                    bucket_dir = "news"
                elif kind == "continuous":
                    bucket_dir = "tracks"

                slug = ascii_slug(clean_display_stem(fn))[:72]
                base_key = f"{station_id}/{bucket_dir}/{slug}"
                count = seen_keys.get(base_key, 0)
                seen_keys[base_key] = count + 1
                suffix = f"-{count}" if count > 0 else ""
                dst = out_root / f"{base_key}{suffix}.m4a"
                jobs.append((station_id, rel_from_station, src, dst, kind))

    print(f"Prepared {len(jobs)} jobs across 26 folders -> {out_root}")
    results = []
    failures = 0
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.workers) as pool:
        for i, res in enumerate(pool.map(process_one_file, jobs), 1):
            results.append(res)
            if not res[6]:
                failures += 1
                print(f"[FAIL] {res[0]}/{res[1]}: {res[7]}")
            if i % 250 == 0 or i == len(jobs):
                print(f"Processed {i}/{len(jobs)} (failures={failures})")

    stations_map: Dict[str, Dict[str, Any]] = {}
    podcasts: List[Dict[str, Any]] = []

    folder_display_by_id = {v: k for k, v in FOLDER_TO_STATION_ID.items()}

    for station_id, rel_from_station, src, dst, dur, size, ok, _ in results:
        if not ok:
            continue
        station_name = folder_display_by_id.get(station_id, station_id)
        cleaned = clean_display_stem(src.name)
        title, artist = parse_track_metadata(cleaned, station_name)
        kind = classify_clip(rel_from_station, src.name, dur)
        rel_out = str(dst.relative_to(out_root)).replace(os.sep, "/")

        entry = stations_map.setdefault(station_id, {
            "id": station_id,
            "name": station_name,
            "continuous": None,
            "tracks": [],
            "dj": [],
            "ads": [],
            "idents": [],
            "news": [],
        })

        clip_obj = {
            "id": ascii_slug(rel_out),
            "title": title,
            "artist": artist,
            "path": rel_out,
            "duration": round(dur, 2),
            "byteSize": size,
        }

        if station_id == "the-vault-radio" and kind == "continuous" and entry["continuous"] is None:
            entry["continuous"] = clip_obj
        elif kind in {"tracks", "dj", "ads", "idents", "news"}:
            entry[kind].append(clip_obj)
        else:
            entry["tracks"].append(clip_obj)

        # Also add talk/podcast episodes to On Demand list
        if station_id in PODCAST_STATIONS and kind == "tracks":
            podcasts.append({
                "id": f"pod-{ascii_slug(rel_out)}",
                "showName": station_name,
                "title": title,
                "host": artist if artist != station_name else station_name,
                "path": rel_out,
                "duration": round(dur, 2),
                "description": f"{station_name} • {src.name}",
            })

    manifest = {
        "version": 1,
        "baseURL": args.base_url or None,
        "stations": sorted(stations_map.values(), key=lambda x: x["id"]),
        "podcasts": podcasts,
    }
    manifest_path = out_root / "manifest.json"
    manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")

    total_bytes = sum(dst.stat().st_size for _, _, _, dst, _, _, ok, _ in results if ok)
    print(f"Done! {len(stations_map)} stations, {len(podcasts)} podcasts, total={total_bytes/1024/1024:.1f} MB -> {manifest_path}")


if __name__ == "__main__":
    main()
