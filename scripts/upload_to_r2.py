#!/usr/bin/env python3
"""
Fast zero-dependency multi-threaded Cloudflare R2 uploader (AWS SigV4 S3 API).
- Pre-scans existing R2 objects via ListObjectsV2 (zero per-file HEAD calls)
- Uses thread-local persistent HTTPS Keep-Alive connections with automatic retries
- Uploads manifest.json first, then <25MB clips before larger mixes
- Supports single PUT (<= 64 MB) and S3 Multipart Upload (> 64 MB)
"""

import argparse
import concurrent.futures
import datetime
import hashlib
import hmac
import http.client
import json
import os
import ssl
import sys
import threading
import time
import urllib.parse
import xml.etree.ElementTree as ET
from pathlib import Path
from typing import Dict, List, Optional, Tuple


_thread_local = threading.local()


def sign(key: bytes, msg: str) -> bytes:
    return hmac.new(key, msg.encode("utf-8"), hashlib.sha256).digest()


def get_signature_key(secret: str, date_stamp: str, region: str = "auto", service: str = "s3") -> bytes:
    k_date = sign(("AWS4" + secret).encode("utf-8"), date_stamp)
    k_region = sign(k_date, region)
    k_service = sign(k_region, service)
    return sign(k_service, "aws4_request")


def _get_conn(host: str) -> http.client.HTTPSConnection:
    conn = getattr(_thread_local, "conn", None)
    conn_host = getattr(_thread_local, "conn_host", None)
    if conn is None or conn_host != host:
        if conn is not None:
            try:
                conn.close()
            except Exception:
                pass
        conn = http.client.HTTPSConnection(host, timeout=180)
        _thread_local.conn = conn
        _thread_local.conn_host = host
    return conn


def _reset_conn() -> None:
    conn = getattr(_thread_local, "conn", None)
    if conn is not None:
        try:
            conn.close()
        except Exception:
            pass
    _thread_local.conn = None
    _thread_local.conn_host = None


def s3_request(
    host: str,
    access_key: str,
    secret_key: str,
    method: str,
    canonical_uri: str,
    query_params: Optional[Dict[str, str]] = None,
    body: bytes = b"",
    extra_headers: Optional[Dict[str, str]] = None,
    retries: int = 6,
) -> Tuple[int, Dict[str, str], bytes]:
    qp = query_params or {}
    canonical_querystring = "&".join(
        f"{urllib.parse.quote(k, safe='~')}={urllib.parse.quote(v, safe='~')}"
        for k, v in sorted(qp.items())
    )
    payload_hash = hashlib.sha256(body).hexdigest()
    path_with_query = canonical_uri + (f"?{canonical_querystring}" if canonical_querystring else "")

    last_err: Optional[Exception] = None
    for attempt in range(retries):
        now = datetime.datetime.now(datetime.timezone.utc)
        amz_date = now.strftime("%Y%m%dT%H%M%SZ")
        date_stamp = now.strftime("%Y%m%d")

        headers: Dict[str, str] = {
            "host": host,
            "connection": "keep-alive",
            "x-amz-date": amz_date,
            "x-amz-content-sha256": payload_hash,
        }
        if extra_headers:
            for k, v in extra_headers.items():
                headers[k.lower()] = v

        signed_header_names = sorted(k for k in headers.keys() if k != "connection")
        canonical_headers = "".join(f"{k}:{headers[k].strip()}\n" for k in signed_header_names)
        signed_headers = ";".join(signed_header_names)

        canonical_request = "\n".join([
            method,
            canonical_uri,
            canonical_querystring,
            canonical_headers,
            signed_headers,
            payload_hash,
        ])
        scope = f"{date_stamp}/auto/s3/aws4_request"
        string_to_sign = "\n".join([
            "AWS4-HMAC-SHA256",
            amz_date,
            scope,
            hashlib.sha256(canonical_request.encode("utf-8")).hexdigest(),
        ])
        signing_key = get_signature_key(secret_key, date_stamp)
        signature = hmac.new(signing_key, string_to_sign.encode("utf-8"), hashlib.sha256).hexdigest()

        headers["authorization"] = (
            f"AWS4-HMAC-SHA256 Credential={access_key}/{scope}, "
            f"SignedHeaders={signed_headers}, Signature={signature}"
        )

        try:
            conn = _get_conn(host)
            conn.request(method, path_with_query, body=body, headers=headers)
            resp = conn.getresponse()
            resp_body = resp.read()
            resp_headers = {k.lower(): v for k, v in resp.getheaders()}
            if resp_headers.get("connection", "").lower() == "close":
                _reset_conn()
            if resp.status >= 500 and attempt + 1 < retries:
                _reset_conn()
                time.sleep(1.0 * (attempt + 1))
                continue
            return resp.status, resp_headers, resp_body
        except (OSError, http.client.HTTPException, ssl.SSLError, TimeoutError) as exc:
            last_err = exc
            _reset_conn()
            if attempt + 1 < retries:
                time.sleep(min(5.0, 1.0 * (attempt + 1)))
                continue
            raise

    if last_err is not None:
        raise last_err
    raise RuntimeError("Unexpected s3_request failure")


def list_existing_objects(host: str, bucket: str, access_key: str, secret_key: str) -> Dict[str, int]:
    existing: Dict[str, int] = {}
    token: Optional[str] = None
    ns = "{http://s3.amazonaws.com/doc/2006-03-01/}"
    while True:
        qp: Dict[str, str] = {"list-type": "2", "max-keys": "1000"}
        if token:
            qp["continuation-token"] = token
        st, _, body = s3_request(host, access_key, secret_key, "GET", f"/{bucket}", query_params=qp)
        if st != 200:
            print(f"[WARN] ListObjectsV2 HTTP {st}; continuing without pre-scan cache", flush=True)
            return {}
        root = ET.fromstring(body)
        for obj in root.findall(f"{ns}Contents"):
            k = obj.findtext(f"{ns}Key")
            sz_text = obj.findtext(f"{ns}Size") or "-1"
            if k:
                existing[k] = int(sz_text)
        if root.findtext(f"{ns}IsTruncated") != "true":
            break
        token = root.findtext(f"{ns}NextContinuationToken")
        if not token:
            break
    return existing


def upload_file(
    host: str,
    bucket: str,
    access_key: str,
    secret_key: str,
    local_path: Path,
    key: str,
) -> Tuple[str, bool, str, int]:
    uri = "/" + bucket + "/" + urllib.parse.quote(key, safe="/-_.~")
    size = local_path.stat().st_size
    ctype = "application/json" if key.endswith(".json") else ("audio/mp4" if key.endswith(".m4a") else "application/octet-stream")

    try:
        if size <= 6 * 1024 * 1024:
            data = local_path.read_bytes()
            st, _, resp_body = s3_request(
                host, access_key, secret_key, "PUT", uri, body=data, extra_headers={"Content-Type": ctype}
            )
            if 200 <= st < 300:
                return (key, True, "uploaded", size)
            return (key, False, f"HTTP {st}: {resp_body.decode('utf-8', errors='ignore')[:200]}", size)

        # Multipart upload for > 6 MB files (5 MiB S3 minimum part size prevents slow-uplink timeouts)
        st, _, resp_body = s3_request(
            host, access_key, secret_key, "POST", uri, query_params={"uploads": ""}, extra_headers={"Content-Type": ctype}
        )
        if not (200 <= st < 300):
            return (key, False, f"MPU init HTTP {st}: {resp_body.decode('utf-8', errors='ignore')[:200]}", size)
        root = ET.fromstring(resp_body)
        ns = root.tag.split("}")[0] + "}" if "}" in root.tag else ""
        upload_id = root.findtext(f"{ns}UploadId")
        if not upload_id:
            return (key, False, "MPU missing UploadId", size)

        part_size = 5 * 1024 * 1024
        parts: List[Tuple[int, str]] = []
        with local_path.open("rb") as f:
            part_num = 1
            while True:
                chunk = f.read(part_size)
                if not chunk:
                    break
                st, hdrs, resp_body = s3_request(
                    host,
                    access_key,
                    secret_key,
                    "PUT",
                    uri,
                    query_params={"partNumber": str(part_num), "uploadId": upload_id},
                    body=chunk,
                )
                if not (200 <= st < 300):
                    return (key, False, f"MPU part {part_num} HTTP {st}", size)
                etag = hdrs.get("etag", "")
                parts.append((part_num, etag))
                part_num += 1

        xml_parts = "".join(f"<Part><PartNumber>{n}</PartNumber><ETag>{e}</ETag></Part>" for n, e in parts)
        complete_body = f"<CompleteMultipartUpload>{xml_parts}</CompleteMultipartUpload>".encode("utf-8")
        st, _, resp_body = s3_request(
            host, access_key, secret_key, "POST", uri, query_params={"uploadId": upload_id}, body=complete_body
        )
        if not (200 <= st < 300):
            return (key, False, f"MPU complete HTTP {st}: {resp_body.decode('utf-8', errors='ignore')[:200]}", size)
        return (key, True, f"uploaded-mpu({len(parts)})", size)
    except Exception as exc:
        return (key, False, f"{type(exc).__name__}: {exc}", size)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--pack-dir", default="/tmp/gta6_r2_pack")
    parser.add_argument("--account-id", required=True)
    parser.add_argument("--bucket", default="gta6-radio")
    parser.add_argument("--access-key", required=True)
    parser.add_argument("--secret-key", required=True)
    parser.add_argument("--public-base-url", required=True)
    parser.add_argument("--workers", type=int, default=3)
    args = parser.parse_args()

    pack_dir = Path(args.pack_dir).resolve()
    host = f"{args.account_id}.r2.cloudflarestorage.com"
    base_url = args.public_base_url.rstrip("/")

    manifest_path = pack_dir / "manifest.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    manifest["baseURL"] = base_url
    manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")

    print(f"Pre-scanning bucket '{args.bucket}' via ListObjectsV2...", flush=True)
    existing = list_existing_objects(host, args.bucket, args.access_key, args.secret_key)
    print(f"Found {len(existing)} existing object(s) in R2 ({sum(existing.values()) / 1048576:.1f} MB).", flush=True)

    # 1. Always upload manifest.json first so public endpoint resolves immediately
    k_manifest, ok_manifest, st_manifest, _ = upload_file(
        host, args.bucket, args.access_key, args.secret_key, manifest_path, "manifest.json"
    )
    if not ok_manifest:
        print(f"[FAIL] {k_manifest}: {st_manifest}", file=sys.stderr, flush=True)
        sys.exit(1)
    print(f"[OK] manifest.json live at {base_url}/manifest.json", flush=True)

    # 2. Collect and filter remaining files
    pending: List[Tuple[Path, str, int]] = []
    skipped = 0
    skipped_bytes = 0
    for root, _, filenames in os.walk(pack_dir):
        for fn in sorted(filenames):
            if fn.startswith("."):
                continue
            p = Path(root) / fn
            key = str(p.relative_to(pack_dir)).replace(os.sep, "/")
            if key == "manifest.json":
                continue
            sz = p.stat().st_size
            if existing.get(key) == sz:
                skipped += 1
                skipped_bytes += sz
            else:
                pending.append((p, key, sz))

    # Upload <25MB clips first ascending, then >=25MB mixes ascending
    pending.sort(key=lambda item: (item[2] >= 25 * 1024 * 1024, item[2], item[1]))
    total_pending_mb = sum(item[2] for item in pending) / 1048576
    print(
        f"Skipped {skipped} matching file(s) ({skipped_bytes / 1048576:.1f} MB); "
        f"uploading {len(pending)} remaining file(s) ({total_pending_mb:.1f} MB) with {args.workers} workers...",
        flush=True,
    )

    if not pending:
        print(f"Upload complete! Public manifest: {base_url}/manifest.json", flush=True)
        return

    t_start = time.time()
    ok_count = 0
    uploaded_bytes = 0
    remaining_items = list(pending)
    max_passes = 5

    for pass_num in range(1, max_passes + 1):
        pass_workers = args.workers if pass_num == 1 else min(args.workers, 2)
        if pass_num > 1:
            print(
                f"Retry pass {pass_num}/{max_passes}: {len(remaining_items)} failed file(s) with {pass_workers} workers...",
                flush=True,
            )
            time.sleep(3)

        failed_items: List[Tuple[Path, str, int]] = []
        with concurrent.futures.ThreadPoolExecutor(max_workers=pass_workers) as pool:
            future_map = {
                pool.submit(upload_file, host, args.bucket, args.access_key, args.secret_key, p, k): (p, k, sz)
                for p, k, sz in remaining_items
            }
            for idx, fut in enumerate(concurrent.futures.as_completed(future_map), 1):
                orig_item = future_map[fut]
                key, ok, status, sz = fut.result()
                if ok:
                    ok_count += 1
                    uploaded_bytes += sz
                else:
                    failed_items.append(orig_item)
                    print(f"[FAIL pass {pass_num}] {key}: {status}", file=sys.stderr, flush=True)
                if idx % 10 == 0 or sz >= 5 * 1024 * 1024 or idx == len(remaining_items):
                    elapsed = max(time.time() - t_start, 0.1)
                    mb = uploaded_bytes / 1048576
                    rate = mb / elapsed
                    print(
                        f"Pass {pass_num} Progress: {idx}/{len(remaining_items)} "
                        f"(total_ok={ok_count}/{len(pending)}, fail={len(failed_items)}, "
                        f"{mb:.1f}/{total_pending_mb:.1f} MB, {rate:.2f} MB/s, {elapsed:.0f}s)",
                        flush=True,
                    )

        if not failed_items:
            print(f"Upload complete! Public manifest: {base_url}/manifest.json", flush=True)
            return
        remaining_items = failed_items

    print(f"Upload finished with {len(remaining_items)} permanent failure(s).", file=sys.stderr, flush=True)
    sys.exit(1)


if __name__ == "__main__":
    main()
