#!/usr/bin/env python3
"""
Export Ultralytics YOLO11n-seg (384 & 640) + FastSAM-s (384) to FP16 CoreML `.mlmodel`
plus `car_model_manifest.json` ready to host on Cloudflare R2 for Vice Radio's 望尻相机.

Usage:
  uv run --native-tls --python 3.11 \
    --with ultralytics --with "torch<2.6" --with coremltools --with "numpy<2" \
    scripts/export_yolo11_seg_r2.py --all-three --out-dir ./build/r2_scanner_models
"""

import argparse
import json
from pathlib import Path


def export_one(weights: str, imgsz: int, out_path: Path, desc: str) -> float:
    import coremltools as ct
    import torch
    import torch.nn as nn
    from ultralytics import YOLO

    yolo = YOLO(weights)
    seg_net = yolo.model
    seg_net.eval()

    class SegWrapper(nn.Module):
        def __init__(self, inner: nn.Module):
            super().__init__()
            self.inner = inner

        def forward(self, x: torch.Tensor):
            out = self.inner(x)
            first = out[0] if isinstance(out, (tuple, list)) else out
            if isinstance(first, (tuple, list)) and len(first) >= 2:
                return first[0], first[1]
            second = out[1]
            protos = second["proto"] if isinstance(second, dict) else second[1]
            return first, protos

    wrapper = SegWrapper(seg_net).eval()
    dummy = torch.zeros(1, 3, imgsz, imgsz)
    with torch.no_grad():
        sample_preds, sample_protos = wrapper(dummy)
        print(f"[{out_path.name}] traced shapes -> detections: {tuple(sample_preds.shape)}, protos: {tuple(sample_protos.shape)}")

    traced = torch.jit.trace(wrapper, dummy, check_trace=False)
    mlmodel = ct.convert(
        traced,
        inputs=[
            ct.ImageType(
                name="image",
                shape=(1, 3, imgsz, imgsz),
                scale=1.0 / 255.0,
                color_layout=ct.colorlayout.RGB,
            )
        ],
        outputs=[
            ct.TensorType(name="detections"),
            ct.TensorType(name="protos"),
        ],
        convert_to="neuralnetwork",
        minimum_deployment_target=ct.target.iOS14,
    )
    mlmodel = ct.models.neural_network.quantization_utils.quantize_weights(mlmodel, nbits=16)
    mlmodel.short_description = desc
    mlmodel.save(str(out_path))
    size_mb = out_path.stat().st_size / (1024 * 1024)
    print(f"Saved {out_path} ({size_mb:.2f} MB)")
    return size_mb


def main() -> None:
    parser = argparse.ArgumentParser(description="Export segmentation CoreML models for R2")
    parser.add_argument("--all-three", action="store_true", help="Export YOLO11nSeg384, YOLO11nSeg640, and FastSAMS384")
    parser.add_argument("--weights", default="yolo11n-seg.pt")
    parser.add_argument("--imgsz", type=int, default=384)
    parser.add_argument("--out-dir", default="./build/r2_scanner_models")
    parser.add_argument("--base-url", default="https://your-r2-domain.example.com/models")
    args = parser.parse_args()

    out_dir = Path(args.out_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    base = args.base_url.rstrip("/")

    if args.all_three:
        export_one("yolo11n-seg.pt", 384, out_dir / "YOLO11nSeg384.mlmodel", "YOLO11n-seg 384x384 FP16 Vehicle Detector")
        export_one("yolo11n-seg.pt", 640, out_dir / "YOLO11nSeg640.mlmodel", "YOLO11n-seg 640x640 FP16 High-Res Vehicle Cutter")
        export_one("FastSAM-s.pt", 384, out_dir / "FastSAMS384.mlmodel", "FastSAM-s 384x384 FP16 Fine Silhouette Refiner")
        manifest = {
            "version": 3,
            "name": "Vice Radio 3-Model Vehicle Segmentation Pack (FP16)",
            "engine": "yolo11+fastsam",
            "inputSize": 384,
            "modelURL": f"{base}/YOLO11nSeg384.mlmodel",
            "yolo384URL": f"{base}/YOLO11nSeg384.mlmodel",
            "yolo640URL": f"{base}/YOLO11nSeg640.mlmodel",
            "fastSam384URL": f"{base}/FastSAMS384.mlmodel",
        }
    else:
        export_one(args.weights, args.imgsz, out_dir / "YOLO11nSeg.mlmodel", f"YOLO11n-seg {args.imgsz}x{args.imgsz} FP16")
        manifest = {
            "version": 2,
            "name": f"YOLO11n-seg {args.imgsz} Vehicle Segmentation (FP16)",
            "engine": "yolo11-seg",
            "inputSize": args.imgsz,
            "modelURL": f"{base}/YOLO11nSeg.mlmodel",
        }

    manifest_out = out_dir / "car_model_manifest.json"
    manifest_out.write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"Manifest saved to {manifest_out}")


if __name__ == "__main__":
    main()
