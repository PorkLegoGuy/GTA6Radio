#!/usr/bin/env python3
"""
Fetch all 12 GTA games' radio metadata, tracklists, HD game logos, station logos,
and loading screens from https://gtamusic.fun/, build the shared multi-game catalog
(GTA6Radio/Resources/gta_games_catalog.json + android/app/src/main/assets/gta_games_catalog.json),
and losslessly mirror station .m4a audio (zero re-encoding) across 1 or 2 Cloudflare R2 accounts.

Usage:
  1) Build catalog & download visual assets (no R2 credentials required):
     python3 scripts/sync_gtamusic_to_r2.py --build-catalog

  2) Losslessly mirror modern group (GTA V, ~3.87 GB -> CF Account 1 alongside GTA VI):
     python3 scripts/sync_gtamusic_to_r2.py --sync-r2 --group modern \
       --account-id <CF_ACC_1> --bucket <BUCKET_1> --access-key <KEY_1> \
       --secret-key <SECRET_1> --public-base-url https://your-r2.example.com

  3) Losslessly mirror classic group (GTA 1..IV + Stories + CTW, ~4.45 GB -> CF Account 2):
     python3 scripts/sync_gtamusic_to_r2.py --sync-r2 --group classic \
       --account-id <CF_ACC_2> --bucket <BUCKET_2> --access-key <KEY_2> \
       --secret-key <SECRET_2> --public-base-url https://your-classic-r2.example.com

  4) Update catalog streamURLs once both R2 domains are live:
     python3 scripts/sync_gtamusic_to_r2.py --update-catalog-urls \
       --modern-base-url https://your-r2.example.com \
       --classic-base-url https://your-classic-r2.example.com
"""

import argparse
import concurrent.futures
import json
import os
import re
import shutil
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parent
sys.path.insert(0, str(SCRIPT_DIR))
import upload_to_r2  # noqa: E402

SITE_BASE = "https://gtamusic.fun"
AUDIO_CDN_BASE = "https://audio.gtamusic.fun/stations"
DEFAULT_MODERN_R2_BASE = "https://audio.gtamusic.fun/stations"
DEFAULT_CLASSIC_R2_BASE = "https://audio.gtamusic.fun/stations"

HEADERS = {
    "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36",
    "Accept": "*/*",
    "Referer": "https://gtamusic.fun/",
}

IOS_RESOURCES_DIR = REPO_ROOT / "GTA6Radio" / "Resources"
IOS_GAME_ASSETS_DIR = IOS_RESOURCES_DIR / "GameAssets"
IOS_CATALOG_PATH = IOS_RESOURCES_DIR / "gta_games_catalog.json"
IOS_GTAVI_DATA_PATH = IOS_RESOURCES_DIR / "gtavi_data.json"

ANDROID_ASSETS_DIR = REPO_ROOT / "android" / "app" / "src" / "main" / "assets"
ANDROID_GAME_ASSETS_DIR = ANDROID_ASSETS_DIR / "GameAssets"
ANDROID_CATALOG_PATH = ANDROID_ASSETS_DIR / "gta_games_catalog.json"

GAME_META: Dict[str, Dict[str, Any]] = {
    "gta1": {
        "chineseTitle": "侠盗猎车手 (1997)",
        "accentHex": "#FF9F1C",
        "secondaryHex": "#E71D36",
        "r2BucketGroup": "classic",
    },
    "london": {
        "chineseTitle": "侠盗猎车手：伦敦 1969 & 1961",
        "accentHex": "#E63946",
        "secondaryHex": "#1D3557",
        "r2BucketGroup": "classic",
    },
    "gta2": {
        "chineseTitle": "侠盗猎车手 2",
        "accentHex": "#00BBF9",
        "secondaryHex": "#7209B7",
        "r2BucketGroup": "classic",
    },
    "gta3": {
        "chineseTitle": "侠盗猎车手 III",
        "accentHex": "#F4A261",
        "secondaryHex": "#264653",
        "r2BucketGroup": "classic",
    },
    "vc": {
        "chineseTitle": "侠盗猎车手：罪恶都市",
        "accentHex": "#FF4F7A",
        "secondaryHex": "#00F5D4",
        "r2BucketGroup": "classic",
    },
    "sa": {
        "chineseTitle": "侠盗猎车手：圣安地列斯",
        "accentHex": "#F77F00",
        "secondaryHex": "#2B9348",
        "r2BucketGroup": "classic",
    },
    "lcs": {
        "chineseTitle": "侠盗猎车手：自由城故事",
        "accentHex": "#E09F3E",
        "secondaryHex": "#335C67",
        "r2BucketGroup": "classic",
    },
    "vcs": {
        "chineseTitle": "侠盗猎车手：罪恶都市故事",
        "accentHex": "#C77DFF",
        "secondaryHex": "#FF6B6B",
        "r2BucketGroup": "classic",
    },
    "iv": {
        "chineseTitle": "侠盗猎车手 IV",
        "accentHex": "#FFD166",
        "secondaryHex": "#2B2D42",
        "r2BucketGroup": "classic",
    },
    "ctw": {
        "chineseTitle": "侠盗猎车手：血战唐人街",
        "accentHex": "#EF233C",
        "secondaryHex": "#FFB703",
        "r2BucketGroup": "classic",
    },
    "v": {
        "chineseTitle": "侠盗猎车手 V",
        "accentHex": "#52B788",
        "secondaryHex": "#00B4D8",
        "r2BucketGroup": "modern",
    },
    "vi": {
        "chineseTitle": "侠盗猎车手 VI",
        "accentHex": "#FF4F7A",
        "secondaryHex": "#8B3DFF",
        "r2BucketGroup": "modern",
    },
}

PALETTE_CYCLE = [
    ("#FF4F7A", "#8B3DFF"),
    ("#00F5D4", "#0F6B8A"),
    ("#FFB703", "#FB8500"),
    ("#52B788", "#118AB2"),
    ("#C77DFF", "#FF4F7A"),
    ("#E63946", "#590D22"),
    ("#3A86FF", "#8338EC"),
    ("#F4A261", "#2A9D8F"),
]

# Known GTA VI podcast-only IDs (belong to On Demand, not Live Radio 23 stations)
VI_PODCAST_IDS = {
    "drunk-kings",
    "final-act",
    "fuck-marry-murder",
    "the-safe-trap",
    "vice-city-true-stories",
    "the-sniper-of-la-perle",
    "thrillbilly-mud-club-radio",
}


def http_get_bytes(url: str, timeout: int = 30) -> Optional[bytes]:
    req = urllib.request.Request(url, headers=HEADERS)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            if 200 <= resp.status < 300:
                return resp.read()
            return None
    except urllib.error.HTTPError as e:
        if e.code == 404:
            return None
        raise
    except Exception:
        return None


def http_get_text(url: str, timeout: int = 30) -> str:
    data = http_get_bytes(url, timeout=timeout)
    if data is None:
        raise RuntimeError(f"Failed to fetch {url}")
    return data.decode("utf-8")


def js_literal_to_json_str(js_src: str) -> str:
    """Convert a JS object/array literal (with unquoted keys and !0/!1 booleans) into strict JSON."""
    out: List[str] = []
    n = len(js_src)
    i = 0
    in_str = False
    quote_char = ""
    esc = False

    while i < n:
        ch = js_src[i]
        if in_str:
            if esc:
                if quote_char in ("'", "`") and ch == quote_char:
                    out.append(ch)
                else:
                    out.append(ch)
                esc = False
            elif ch == "\\":
                if quote_char in ("'", "`") and i + 1 < n and js_src[i + 1] == quote_char:
                    pass
                else:
                    out.append(ch)
                esc = True
            elif ch == quote_char:
                out.append('"')
                in_str = False
            elif quote_char in ("'", "`") and ch == '"':
                out.append('\\"')
            elif ch == "\n":
                out.append("\\n")
            elif ch == "\r":
                out.append("\\r")
            else:
                out.append(ch)
            i += 1
            continue

        if ch in ('"', "'", "`"):
            in_str = True
            quote_char = ch
            out.append('"')
            i += 1
            continue

        if js_src.startswith("!0", i) and (i + 2 >= n or not js_src[i + 2].isalnum()):
            out.append("true")
            i += 2
            continue
        if js_src.startswith("!1", i) and (i + 2 >= n or not js_src[i + 2].isalnum()):
            out.append("false")
            i += 2
            continue

        # Check for unquoted key right after '{' or ','
        if ch in ("{", ","):
            out.append(ch)
            i += 1
            while i < n and js_src[i].isspace():
                out.append(js_src[i])
                i += 1
            if i < n and (js_src[i].isalpha() or js_src[i] in ("_", "$")):
                j = i
                while j < n and (js_src[j].isalnum() or js_src[j] in ("_", "$")):
                    j += 1
                k = j
                while k < n and js_src[k].isspace():
                    k += 1
                if k < n and js_src[k] == ":":
                    ident = js_src[i:j]
                    out.append(f'"{ident}"')
                    i = j
            continue

        # Handle floating point numbers starting with '.' like .5
        if ch == "." and i > 0 and js_src[i - 1] in (":", ",", "[", " ") and i + 1 < n and js_src[i + 1].isdigit():
            out.append("0.")
            i += 1
            continue

        out.append(ch)
        i += 1

    return "".join(out)


def extract_balanced_block(src: str, open_idx: int, open_ch: str, close_ch: str) -> str:
    depth = 0
    in_str = False
    quote_ch = ""
    esc = False
    for i in range(open_idx, len(src)):
        ch = src[i]
        if in_str:
            if esc:
                esc = False
            elif ch == "\\":
                esc = True
            elif ch == quote_ch:
                in_str = False
        else:
            if ch in ('"', "'", "`"):
                in_str = True
                quote_ch = ch
            elif ch == open_ch:
                depth += 1
            elif ch == close_ch:
                depth -= 1
                if depth == 0:
                    return src[open_idx : i + 1]
    raise RuntimeError(f"Unbalanced {open_ch}{close_ch} block starting at {open_idx}")


def parse_tracklists_js(tl_js: str) -> Dict[str, List[Dict[str, Any]]]:
    """Parse Vite-bundled tracklists-*.js into {yt_id: [{t, title}, ...]}."""
    exp_m = re.search(r"export\s*\{([^}]+)\}\s*;?\s*$", tl_js)
    body = tl_js[: exp_m.start()] if exp_m else tl_js

    # Find the default export mapping object (usually `ne={LTnXhpncxuA:t,...}`)
    default_var = None
    if exp_m:
        def_m = re.search(r"([A-Za-z_$][A-Za-z0-9_$]*)\s+as\s+default\b", exp_m.group(1))
        if def_m:
            default_var = def_m.group(1)

    var_objects: Dict[str, List[Dict[str, Any]]] = {}
    idx = 0
    while idx < len(body):
        m = re.search(r"(?:^|[,;\s])([A-Za-z_$][A-Za-z0-9_$]*)=\{(?:source|tracks):", body[idx:])
        if not m:
            break
        var_name = m.group(1)
        eq_pos = body.find("={", idx + m.start())
        obj_raw = extract_balanced_block(body, eq_pos + 1, "{", "}")
        parsed = json.loads(js_literal_to_json_str(obj_raw))
        var_objects[var_name] = parsed.get("tracks", [])
        idx = eq_pos + 1 + len(obj_raw)

    result: Dict[str, List[Dict[str, Any]]] = {}
    if default_var:
        dm = re.search(rf"(?:^|[,;\s]){re.escape(default_var)}=\{{", body)
        if dm:
            eq_pos = body.find("={", dm.start())
            map_raw = extract_balanced_block(body, eq_pos + 1, "{", "}")
            inner = map_raw[1:-1]
            for pair in inner.split(","):
                if ":" not in pair:
                    continue
                k_raw, v_raw = pair.split(":", 1)
                yt_id = k_raw.strip().strip('"').strip("'")
                var_ref = v_raw.strip()
                if var_ref in var_objects:
                    result[yt_id] = var_objects[var_ref]
    return result


def fetch_gtamusic_bundle() -> Tuple[List[Dict[str, Any]], Dict[str, List[Dict[str, Any]]]]:
    print("Fetching https://gtamusic.fun/ ...", flush=True)
    html = http_get_text(SITE_BASE + "/")
    idx_m = re.search(r'src="(/assets/index-[^"]+\.js)"', html)
    if not idx_m:
        raise RuntimeError("Could not locate index-*.js in gtamusic.fun HTML")
    idx_url = SITE_BASE + idx_m.group(1)
    print(f"Fetching bundle {idx_url} ...", flush=True)
    idx_js = http_get_text(idx_url)

    tl_m = re.search(r"\./(tracklists-[^\"']+\.js)", idx_js)
    if not tl_m:
        raise RuntimeError("Could not locate tracklists-*.js in bundle")
    tl_url = f"{SITE_BASE}/assets/{tl_m.group(1)}"
    print(f"Fetching tracklists {tl_url} ...", flush=True)
    tl_js = http_get_text(tl_url)

    start_anchor = idx_js.find('id:"gta1"')
    if start_anchor == -1:
        raise RuntimeError("Could not locate games array in bundle")
    arr_start = idx_js.rfind("[{id:", 0, start_anchor + 20)
    arr_raw = extract_balanced_block(idx_js, arr_start, "[", "]")
    games = json.loads(js_literal_to_json_str(arr_raw))
    tracklists = parse_tracklists_js(tl_js)
    print(f"Parsed {len(games)} games and {len(tracklists)} station tracklists.", flush=True)
    return games, tracklists


def infer_station_metadata(game_id: str, st: Dict[str, Any], index: int) -> Dict[str, Any]:
    name_lower = st["name"].lower()
    sid_lower = st["id"].lower()
    is_talk = bool(
        st.get("talk")
        or any(
            k in name_lower or k in sid_lower
            for k in ["talk", "wctr", "wktt", "chatterbox", "vcpr", "k-chat", "integrity", "plr", "bctr", "fergus", "the-wipe"]
        )
    )
    if is_talk:
        synth = "talkAmbient"
        genre = "Talk Radio"
        freq = f"AM {720 + (index * 40) % 900}"
    elif any(k in name_lower for k in ["rock", "v-rock", "metal", "chamber", "k-dst", "radio-x", "vinewood", "channel-x", "lchc"]):
        synth = "rockMetal"
        genre = "Rock & Alternative"
        freq = f"{89 + (index * 1.7) % 18:.1f} FM"
    elif any(k in name_lower for k in ["santos", "hip", "rap", "playback", "vcrr", "beat", "classics", "west-coast", "blonded"]):
        synth = "hipHop"
        genre = "Hip-Hop & Rap"
        freq = f"{89 + (index * 1.7) % 18:.1f} FM"
    elif any(k in name_lower for k in ["latin", "espantoso", "caliente", "san-juan", "east-los", "cocoteo", "ola", "mundo"]):
        synth = "latin"
        genre = "Latin & World"
        freq = f"{89 + (index * 1.7) % 18:.1f} FM"
    elif any(k in name_lower for k in ["k-rose", "country", "rebel", "stockyard"]):
        synth = "country"
        genre = "Country & Roots"
        freq = f"{89 + (index * 1.7) % 18:.1f} FM"
    elif any(k in name_lower for k in ["house", "electro", "rise", "sf-ur", "soulwax", "flylo", "circoloco", "journey", "msx", "move"]):
        synth = "houseTechno"
        genre = "Electronic & Dance"
        freq = f"{89 + (index * 1.7) % 18:.1f} FM"
    elif any(k in name_lower for k in ["jazz", "blues", "fusion", "jnr"]):
        synth = "jazzBlues"
        genre = "Jazz & Blues"
        freq = f"{89 + (index * 1.7) % 18:.1f} FM"
    elif any(k in name_lower for k in ["clef", "symphony"]):
        synth = "classical"
        genre = "Classical"
        freq = f"{89 + (index * 1.7) % 18:.1f} FM"
    else:
        synth = "synthPop"
        genre = "Pop & Classics"
        freq = f"{88 + (index * 1.9) % 19:.1f} FM"

    accent, secondary = PALETTE_CYCLE[index % len(PALETTE_CYCLE)]
    return {
        "frequency": freq,
        "genre": genre,
        "accentHex": accent,
        "secondaryHex": secondary,
        "isTalk": is_talk,
        "synthGenre": synth,
    }


def download_file_if_missing(url: str, dest: Path) -> bool:
    if dest.exists() and dest.stat().st_size > 0:
        return True
    dest.parent.mkdir(parents=True, exist_ok=True)
    data = http_get_bytes(url, timeout=30)
    if data and len(data) > 64:
        dest.write_bytes(data)
        return True
    return False


def download_visual_assets(games: List[Dict[str, Any]]) -> Dict[str, Dict[str, Any]]:
    """Download GameLogos, non-VI StationLogos, and Backdrops into GTA6Radio/Resources/GameAssets."""
    tasks: List[Tuple[str, Path]] = []
    game_logo_rel: Dict[str, str] = {}
    game_backdrops_rel: Dict[str, List[str]] = {}
    station_logo_rel: Dict[Tuple[str, str], str] = {}

    for g in games:
        gid = g["id"]
        logo_dest = IOS_GAME_ASSETS_DIR / "GameLogos" / f"{gid}.webp"
        game_logo_rel[gid] = f"GameAssets/GameLogos/{gid}.webp"
        tasks.append((f"{SITE_BASE}/logos-hd/{gid}.webp", logo_dest))

        bd_list: List[str] = []
        for idx in ("01", "02", "03"):
            bd_dest = IOS_GAME_ASSETS_DIR / "Backdrops" / gid / f"{idx}.webp"
            tasks.append((f"{SITE_BASE}/loadscreens/{gid}/{idx}.webp", bd_dest))
            bd_list.append(f"GameAssets/Backdrops/{gid}/{idx}.webp")
        game_backdrops_rel[gid] = bd_list

        if gid != "vi":
            for st in g["stations"]:
                sid = st["id"]
                st_dest = IOS_GAME_ASSETS_DIR / "StationLogos" / gid / f"{sid}.webp"
                tasks.append((f"{SITE_BASE}/logos/{gid}/{sid}.webp", st_dest))
                station_logo_rel[(gid, sid)] = f"GameAssets/StationLogos/{gid}/{sid}.webp"

    print(f"Syncing {len(tasks)} visual assets from gtamusic.fun ...", flush=True)
    ok_cnt = 0
    miss_cnt = 0

    def _job(item: Tuple[str, Path]) -> Tuple[str, Path, bool]:
        url, dst = item
        ok = download_file_if_missing(url, dst)
        if not ok and "/logos-hd/" in url:
            fallback_url = url.replace("/logos-hd/", "/games/")
            ok = download_file_if_missing(fallback_url, dst)
        return url, dst, ok

    with concurrent.futures.ThreadPoolExecutor(max_workers=10) as pool:
        for url, dst, ok in pool.map(_job, tasks):
            if ok:
                ok_cnt += 1
            else:
                miss_cnt += 1
                print(f"  [MISS] {url}", flush=True)

    # Filter game_backdrops_rel to files that actually exist on disk
    for gid in list(game_backdrops_rel.keys()):
        game_backdrops_rel[gid] = [
            rel for rel in game_backdrops_rel[gid] if (IOS_RESOURCES_DIR / rel).exists()
        ]

    # Mirror GameAssets to Android assets
    if ANDROID_GAME_ASSETS_DIR.exists():
        shutil.rmtree(ANDROID_GAME_ASSETS_DIR)
    shutil.copytree(IOS_GAME_ASSETS_DIR, ANDROID_GAME_ASSETS_DIR)

    print(f"Visual assets ready: {ok_cnt} ok, {miss_cnt} missing. Mirrored to Android assets.", flush=True)
    return {
        "gameLogos": game_logo_rel,
        "gameBackdrops": game_backdrops_rel,
        "stationLogos": station_logo_rel,
    }


def build_catalog(modern_base_url: str, classic_base_url: str) -> None:
    games, tracklists = fetch_gtamusic_bundle()
    assets = download_visual_assets(games)

    gtavi_bundled = {}
    if IOS_GTAVI_DATA_PATH.exists():
        gtavi_json = json.loads(IOS_GTAVI_DATA_PATH.read_text(encoding="utf-8"))
        for st in gtavi_json.get("stations", []):
            gtavi_bundled[st["id"]] = st

    modern_base = modern_base_url.rstrip("/")
    classic_base = classic_base_url.rstrip("/")

    catalog_games: List[Dict[str, Any]] = []
    for g in games:
        gid = g["id"]
        meta = GAME_META.get(gid, {})
        bucket_group = meta.get("r2BucketGroup", "classic")
        r2_base = modern_base if bucket_group == "modern" else classic_base

        stations_out: List[Dict[str, Any]] = []
        if gid == "vi" and gtavi_bundled:
            # Preserve exact 23 official GTA VI stations order and metadata from gtavi_data.json
            for st in gtavi_json["stations"]:
                stations_out.append(
                    {
                        "id": st["id"],
                        "slug": st["id"],
                        "name": st["name"],
                        "duration": st["duration"],
                        "hosts": st.get("hosts", ""),
                        "isTalk": st.get("isTalk", False),
                        "isUnlockable": st.get("isUnlockable", False),
                        "logoFilename": st.get("logoFilename", f"{st['id']}.png"),
                        "logoAsset": None,
                        "streamURL": st.get("fallbackStreamURL") or f"{AUDIO_CDN_BASE}/{st['id']}.m4a",
                        "fallbackStreamURL": st.get("fallbackStreamURL"),
                        "tracks": st.get("tracks", []),
                        "songs": st.get("songs", []),
                    }
                )
        else:
            for idx, st in enumerate(g["stations"]):
                sid = st["id"]
                if gid == "vi" and sid in VI_PODCAST_IDS:
                    continue
                yt = st["yt"]
                meta_st = infer_station_metadata(gid, st, idx)
                tl = tracklists.get(yt, [])
                logo_rel = assets["stationLogos"].get((gid, sid))
                logo_exists = bool(logo_rel and (IOS_RESOURCES_DIR / logo_rel).exists())
                stations_out.append(
                    {
                        "id": f"{gid}:{sid}",
                        "slug": sid,
                        "name": st["name"],
                        "frequency": meta_st["frequency"],
                        "genre": meta_st["genre"],
                        "accentHex": meta_st["accentHex"],
                        "secondaryHex": meta_st["secondaryHex"],
                        "synthGenre": meta_st["synthGenre"],
                        "duration": st.get("duration", 3600),
                        "hosts": "",
                        "isTalk": meta_st["isTalk"],
                        "isUnlockable": False,
                        "yt": yt,
                        "logoAsset": logo_rel if logo_exists else None,
                        "streamURL": f"{AUDIO_CDN_BASE}/{yt}.m4a",
                        "fallbackStreamURL": f"{AUDIO_CDN_BASE}/{yt}.m4a",
                        "tracks": tl,
                        "songs": [],
                    }
                )

        catalog_games.append(
            {
                "id": gid,
                "title": g["title"],
                "shortTitle": g["short"],
                "chineseTitle": meta.get("chineseTitle", g["short"]),
                "year": g["year"],
                "accentHex": meta.get("accentHex", "#FF4F7A"),
                "secondaryHex": meta.get("secondaryHex", "#8B3DFF"),
                "r2BucketGroup": bucket_group,
                "logoAsset": assets["gameLogos"][gid],
                "backdropAssets": assets["gameBackdrops"][gid],
                "hasOnDemand": (gid == "vi"),
                "stations": stations_out,
            }
        )

    catalog = {
        "version": 1,
        "defaultGameId": "vi",
        "defaultTrialBaseURL": AUDIO_CDN_BASE,
        "games": catalog_games,
    }

    encoded = json.dumps(catalog, ensure_ascii=False, indent=2)
    IOS_CATALOG_PATH.write_text(encoded, encoding="utf-8")
    ANDROID_CATALOG_PATH.parent.mkdir(parents=True, exist_ok=True)
    ANDROID_CATALOG_PATH.write_text(encoded, encoding="utf-8")

    total_st = sum(len(g["stations"]) for g in catalog_games)
    print(
        f"Catalog written to {IOS_CATALOG_PATH} & {ANDROID_CATALOG_PATH} "
        f"({len(catalog_games)} games, {total_st} playable stations).",
        flush=True,
    )


def update_catalog_urls(modern_base_url: Optional[str], classic_base_url: Optional[str]) -> None:
    if not IOS_CATALOG_PATH.exists():
        raise FileNotFoundError(f"Missing {IOS_CATALOG_PATH}; run --build-catalog first")
    catalog = json.loads(IOS_CATALOG_PATH.read_text(encoding="utf-8"))
    m_base = (modern_base_url or catalog.get("modernR2BaseURL", DEFAULT_MODERN_R2_BASE)).rstrip("/")
    c_base = (classic_base_url or catalog.get("classicR2BaseURL", DEFAULT_CLASSIC_R2_BASE)).rstrip("/")
    catalog["modernR2BaseURL"] = m_base
    catalog["classicR2BaseURL"] = c_base

    for g in catalog.get("games", []):
        gid = g["id"]
        if gid == "vi":
            continue
        group = g.get("r2BucketGroup", "classic")
        base = m_base if group == "modern" else c_base
        for st in g.get("stations", []):
            slug = st.get("slug") or st["id"].split(":")[-1]
            st["streamURL"] = f"{base}/games/{gid}/{slug}.m4a"

    encoded = json.dumps(catalog, ensure_ascii=False, indent=2)
    IOS_CATALOG_PATH.write_text(encoded, encoding="utf-8")
    ANDROID_CATALOG_PATH.write_text(encoded, encoding="utf-8")
    print(f"Updated catalog R2 base URLs -> modern={m_base}, classic={c_base}", flush=True)


def download_lossless_m4a(yt_id: str, dest: Path) -> Tuple[bool, int, str]:
    """Byte-for-byte lossless download of AAC .m4a from audio.gtamusic.fun with Content-Length check."""
    url = f"{AUDIO_CDN_BASE}/{yt_id}.m4a"
    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp = dest.with_suffix(".m4a.part")

    for attempt in range(4):
        try:
            req = urllib.request.Request(url, headers=HEADERS)
            with urllib.request.urlopen(req, timeout=180) as resp:
                expected = int(resp.headers.get("Content-Length") or 0)
                if dest.exists() and expected > 0 and dest.stat().st_size == expected:
                    return True, expected, "cached"

                written = 0
                with tmp.open("wb") as f:
                    while True:
                        chunk = resp.read(256 * 1024)
                        if not chunk:
                            break
                        f.write(chunk)
                        written += len(chunk)

                if expected > 0 and written != expected:
                    raise IOError(f"Short read {written}/{expected}")
                os.replace(tmp, dest)
                return True, written, "downloaded"
        except Exception as exc:
            if tmp.exists():
                tmp.unlink(missing_ok=True)
            if attempt == 3:
                return False, 0, str(exc)
            time.sleep(2.0 * (attempt + 1))
    return False, 0, "unknown"


def sync_to_r2(args: argparse.Namespace) -> None:
    if not IOS_CATALOG_PATH.exists():
        build_catalog(DEFAULT_MODERN_R2_BASE, DEFAULT_CLASSIC_R2_BASE)

    catalog = json.loads(IOS_CATALOG_PATH.read_text(encoding="utf-8"))
    target_games = set()
    if args.games:
        target_games = {x.strip() for x in args.games.split(",") if x.strip()}
    elif args.group == "modern":
        target_games = {"v"}  # GTA VI already lives in /stations/<id>.m4a on Account 1
    elif args.group == "classic":
        target_games = {g["id"] for g in catalog["games"] if g["id"] not in ("v", "vi")}
    else:
        target_games = {g["id"] for g in catalog["games"] if g["id"] != "vi"}

    stage_dir = Path(args.stage_dir).resolve()
    stage_dir.mkdir(parents=True, exist_ok=True)
    host = f"{args.account_id}.r2.cloudflarestorage.com"
    public_base = args.public_base_url.rstrip("/")

    print(f"Pre-scanning R2 bucket '{args.bucket}'...", flush=True)
    existing = upload_to_r2.list_existing_objects(host, args.bucket, args.access_key, args.secret_key)
    print(f"Existing R2 objects: {len(existing)} ({sum(existing.values()) / 1048576:.1f} MB)", flush=True)

    stations_to_sync: List[Tuple[str, Dict[str, Any]]] = []
    for g in catalog["games"]:
        if g["id"] not in target_games:
            continue
        for st in g["stations"]:
            if st.get("yt"):
                stations_to_sync.append((g["id"], st))

    print(f"Syncing {len(stations_to_sync)} lossless .m4a stations across {sorted(target_games)} ...", flush=True)

    manifest_entries: List[Dict[str, Any]] = []
    for idx, (gid, st) in enumerate(stations_to_sync, 1):
        slug = st.get("slug") or st["id"].split(":")[-1]
        yt = st["yt"]
        key = f"games/{gid}/{slug}.m4a"
        local_file = stage_dir / key

        ok, sz, dl_status = download_lossless_m4a(yt, local_file)
        if not ok:
            print(f"[{idx}/{len(stations_to_sync)}] FAIL download {key}: {dl_status}", file=sys.stderr, flush=True)
            continue

        manifest_entries.append(
            {"id": st["id"], "gameId": gid, "slug": slug, "key": key, "byteSize": sz, "duration": st["duration"]}
        )

        if existing.get(key) == sz:
            print(f"[{idx}/{len(stations_to_sync)}] SKIP {key} ({sz / 1048576:.1f} MB already in R2)", flush=True)
        else:
            _, up_ok, up_msg, _ = upload_to_r2.upload_file(
                host, args.bucket, args.access_key, args.secret_key, local_file, key
            )
            tag = "OK" if up_ok else "FAIL"
            print(
                f"[{idx}/{len(stations_to_sync)}] {tag} {key} ({dl_status}, {sz / 1048576:.1f} MB) -> {up_msg}",
                flush=True,
            )

        if not args.keep_cache and local_file.exists():
            local_file.unlink(missing_ok=True)

    manifest_path = stage_dir / f"games_manifest_{args.group or 'custom'}.json"
    manifest_path.write_text(
        json.dumps({"version": 1, "baseURL": public_base, "stations": manifest_entries}, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )
    upload_to_r2.upload_file(
        host, args.bucket, args.access_key, args.secret_key, manifest_path, f"games/manifest_{args.group or 'custom'}.json"
    )
    print(f"Done! Group '{args.group or 'custom'}' synced to {public_base}/games/...", flush=True)


def main() -> None:
    parser = argparse.ArgumentParser(description="Build GTA multi-game catalog and losslessly sync audio to R2.")
    parser.add_argument("--build-catalog", action="store_true", help="Fetch gtamusic.fun metadata & images into app resources")
    parser.add_argument("--sync-r2", action="store_true", help="Losslessly download and upload .m4a stations to Cloudflare R2")
    parser.add_argument("--update-catalog-urls", action="store_true", help="Update catalog streamURLs for modern/classic R2 domains")
    parser.add_argument("--group", choices=["modern", "classic", "all"], default="modern")
    parser.add_argument("--games", help="Comma-separated game IDs override (e.g. v,vc,sa)")
    parser.add_argument("--account-id", help="Cloudflare R2 Account ID")
    parser.add_argument("--bucket", help="Cloudflare R2 Bucket name")
    parser.add_argument("--access-key", help="Cloudflare R2 S3 Access Key ID")
    parser.add_argument("--secret-key", help="Cloudflare R2 S3 Secret Access Key")
    parser.add_argument("--public-base-url", help="Public R2 domain (e.g. https://your-r2.example.com)")
    parser.add_argument("--modern-base-url", default=DEFAULT_MODERN_R2_BASE)
    parser.add_argument("--classic-base-url", default=DEFAULT_CLASSIC_R2_BASE)
    parser.add_argument("--stage-dir", default="/tmp/gta_all_r2_stage")
    parser.add_argument("--keep-cache", action="store_true", help="Keep downloaded .m4a files in stage-dir after upload")
    args = parser.parse_args()

    if args.build_catalog:
        build_catalog(args.modern_base_url, args.classic_base_url)

    if args.update_catalog_urls:
        update_catalog_urls(args.modern_base_url, args.classic_base_url)

    if args.sync_r2:
        missing = [k for k in ("account_id", "bucket", "access_key", "secret_key", "public_base_url") if not getattr(args, k)]
        if missing:
            parser.error(f"--sync-r2 requires: {', '.join('--' + m.replace('_', '-') for m in missing)}")
        sync_to_r2(args)

    if not (args.build_catalog or args.update_catalog_urls or args.sync_r2):
        parser.print_help()


if __name__ == "__main__":
    main()
