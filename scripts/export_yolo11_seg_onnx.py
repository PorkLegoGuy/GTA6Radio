#!/usr/bin/env python3
"""
Export Ultralytics YOLO11n-seg (optional Android 384 and 640) to compact ONNX
verified on ONNX Runtime CPUExecutionProvider.

Usage:
  uv run --native-tls --python 3.11 \
    --with ultralytics==8.3.161 --with torch==2.5.1 --with torchvision==0.20.1 \
    --with onnx==1.17.0 --with onnxruntime==1.21.1 --with numpy==1.26.4 --with opencv-python==4.11.0.86 \
    scripts/export_yolo11_seg_onnx.py --export-640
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
            protos = second["proto"] if isinstance(second, dict) else second[-1]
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
    anchors = sum((imgsz // stride) ** 2 for stride in (8, 16, 32))
    if outputs[0].shape != (1, 116, anchors) or outputs[1].shape != (1, 32, imgsz // 4, imgsz // 4):
        raise ValueError(f"Invalid Android detection/mask shapes: {[x.shape for x in outputs]}")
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
        default=None,
    )
    parser.add_argument("--export-640", action="store_true", help="Also export yolo11n_seg_640.onnx in the same directory")
    parser.add_argument("--no-quant", action="store_true", help="Keep FP32 instead of dynamic uint8 weights")
    args = parser.parse_args()

    output = Path(args.out) if args.out else Path(f"build/scanner_models/yolo11n_seg_{args.imgsz}.onnx")
    export_onnx(args.weights, args.imgsz, output, quantize_int8=not args.no_quant)
    if args.export_640:
        export_onnx(
            args.weights,
            640,
            output.with_name("yolo11n_seg_640.onnx"),
            quantize_int8=not args.no_quant,
        )


if __name__ == "__main__":
    main()
