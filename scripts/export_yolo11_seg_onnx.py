#!/usr/bin/env python3
"""
Export Ultralytics YOLO11n-seg (384 bundled Android + optional 640 for R2) to compact ONNX
verified on ONNX Runtime CPUExecutionProvider.

Usage:
  uv run --native-tls --python 3.11 \
    --with ultralytics --with "torch<2.6" --with onnx --with onnxruntime --with "numpy<2" \
    scripts/export_yolo11_seg_onnx.py
"""

import argparse
import os
from pathlib import Path


def export_onnx(weights: str, imgsz: int, out_path: Path, quantize_int8: bool = True) -> float:
    import numpy as np
    import onnx
    import onnxruntime as ort
    import torch
    import torch.nn as nn
    from ultralytics import YOLO

    out_path.parent.mkdir(parents=True, exist_ok=True)
    raw_path = out_path.with_suffix(".fp32.onnx")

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
    dummy = torch.zeros(1, 3, imgsz, imgsz, dtype=torch.float32)
    with torch.no_grad():
        det, proto = wrapper(dummy)
        print(f"[{out_path.name}] traced shapes -> detections: {tuple(det.shape)}, protos: {tuple(proto.shape)}", flush=True)

    torch.onnx.export(
        wrapper,
        dummy,
        str(raw_path),
        opset_version=17,
        input_names=["image"],
        output_names=["detections", "protos"],
        do_constant_folding=True,
    )

    model = onnx.load(str(raw_path))
    onnx.checker.check_model(model)

    if quantize_int8:
        try:
            from onnxruntime.quantization import QuantType, quantize_dynamic

            quantize_dynamic(
                model_input=str(raw_path),
                model_output=str(out_path),
                weight_type=QuantType.QUInt8,
            )
            raw_path.unlink(missing_ok=True)
        except Exception as exc:
            print(f"[WARN] Dynamic quantization skipped ({exc}); using FP32 model", flush=True)
            os.replace(raw_path, out_path)
    else:
        os.replace(raw_path, out_path)

    # Verify inference with ORT CPUExecutionProvider
    sess = ort.InferenceSession(str(out_path), providers=["CPUExecutionProvider"])
    in_name = sess.get_inputs()[0].name
    test_inp = np.zeros((1, 3, imgsz, imgsz), dtype=np.float32)
    outputs = sess.run(None, {in_name: test_inp})
    assert len(outputs) == 2, f"Expected 2 outputs, got {len(outputs)}"
    print(
        f"[{out_path.name}] ORT verified -> detections={outputs[0].shape} ({outputs[0].dtype}), "
        f"protos={outputs[1].shape} ({outputs[1].dtype})",
        flush=True,
    )

    size_mb = out_path.stat().st_size / (1024 * 1024)
    print(f"Saved {out_path} ({size_mb:.2f} MB)", flush=True)
    return size_mb


def main() -> None:
    parser = argparse.ArgumentParser(description="Export YOLO11n-seg ONNX for Android")
    parser.add_argument("--weights", default="yolo11n-seg.pt")
    parser.add_argument("--imgsz", type=int, default=384)
    parser.add_argument(
        "--out",
        default="android/app/src/main/assets/models/yolo11n_seg_384.onnx",
    )
    parser.add_argument("--export-640", action="store_true", help="Also export YOLO11nSeg640.onnx to build/r2_scanner_models_android/")
    parser.add_argument("--no-quant", action="store_true", help="Keep FP32 instead of dynamic uint8 weights")
    args = parser.parse_args()

    export_onnx(args.weights, args.imgsz, Path(args.out), quantize_int8=not args.no_quant)
    if args.export_640:
        export_onnx(
            args.weights,
            640,
            Path("build/r2_scanner_models_android/YOLO11nSeg640.onnx"),
            quantize_int8=not args.no_quant,
        )


if __name__ == "__main__":
    main()
