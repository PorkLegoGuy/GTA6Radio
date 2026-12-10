#!/usr/bin/env python3
"""
Export an open-source fine-grained car make/model classifier from Hugging Face
into an FP16 CoreML `.mlmodel` + `labels.json` + `car_model_manifest.json` ready to
host on Cloudflare R2 for Vice Radio's offline WAiNK vehicle scanner.

Presets:
  stanford-cars (default): anonauthors/stanford_cars-resnet50 (196 Make/Model/Year classes)
  modern-323:              dima806/car_models_image_detection (323 modern Make/Model classes)

Example (using uv without polluting system Python):
  uv run --python 3.11 \\
    --with "torch<2.6" --with timm --with coremltools --with huggingface_hub --with "numpy<2" \\
    scripts/export_car_classifier_r2.py --out-dir ./build/r2_car_model --base-url https://pub-xxx.r2.dev/models
"""

import argparse
import json
from pathlib import Path


def build_stanford_cars():
    import timm
    import torch
    import torch.nn as nn
    from huggingface_hub import hf_hub_download

    repo_id = "anonauthors/stanford_cars-resnet50"
    cfg_path = hf_hub_download(repo_id=repo_id, filename="config.json")
    cfg = json.loads(Path(cfg_path).read_text(encoding="utf-8"))
    label_map = cfg["label_names"]
    labels = [name for name, _ in sorted(label_map.items(), key=lambda kv: int(kv[1]))]

    backbone = timm.create_model(f"hf-hub:{repo_id}", pretrained=True)
    backbone.eval()

    class NormalizedClassifier(nn.Module):
        def __init__(self, net: nn.Module):
            super().__init__()
            self.net = net
            mean = torch.tensor([0.485, 0.456, 0.406]).view(1, 3, 1, 1)
            std = torch.tensor([0.229, 0.224, 0.225]).view(1, 3, 1, 1)
            self.register_buffer("mean", mean)
            self.register_buffer("std", std)

        def forward(self, x: torch.Tensor) -> torch.Tensor:
            normed = (x - self.mean) / self.std
            logits = self.net(normed)
            return torch.softmax(logits, dim=1)

    return NormalizedClassifier(backbone).eval(), labels, "Stanford Cars 196 ResNet50 (FP16)"


def build_modern_323():
    import torch
    import torch.nn as nn
    from transformers import AutoImageProcessor, AutoModelForImageClassification

    repo_id = "dima806/car_models_image_detection"
    model = AutoModelForImageClassification.from_pretrained(repo_id)
    processor = AutoImageProcessor.from_pretrained(repo_id)
    id2label = model.config.id2label
    labels = [id2label[i] if i in id2label else id2label[str(i)] for i in range(len(id2label))]

    img_mean = getattr(processor, "image_mean", [0.5, 0.5, 0.5])
    img_std = getattr(processor, "image_std", [0.5, 0.5, 0.5])

    class NormalizedViT(nn.Module):
        def __init__(self, vit: nn.Module):
            super().__init__()
            self.vit = vit
            self.register_buffer("mean", torch.tensor(img_mean).view(1, 3, 1, 1))
            self.register_buffer("std", torch.tensor(img_std).view(1, 3, 1, 1))

        def forward(self, x: torch.Tensor) -> torch.Tensor:
            normed = (x - self.mean) / self.std
            logits = self.vit(pixel_values=normed).logits
            return torch.softmax(logits, dim=1)

    return NormalizedViT(model).eval(), labels, "Car Models 323 ViT (FP16)"


def main() -> None:
    parser = argparse.ArgumentParser(description="Export HuggingFace car classifier to FP16 CoreML + R2 manifest")
    parser.add_argument(
        "--preset",
        choices=["stanford-cars", "modern-323"],
        default="stanford-cars",
        help="Open-source HuggingFace car classification preset",
    )
    parser.add_argument("--out-dir", default="./build/r2_car_model", help="Output folder")
    parser.add_argument("--base-url", default="https://your-r2-domain.example.com/models", help="Public R2 base URL")
    args = parser.parse_args()

    try:
        import coremltools as ct
        import torch
    except ImportError as exc:
        raise SystemExit(
            f"Missing dependency ({exc}). Run with uv:\n"
            '  uv run --python 3.11 --with "torch<2.6" --with timm --with coremltools --with huggingface_hub --with "numpy<2" '
            "scripts/export_car_classifier_r2.py"
        )

    if args.preset == "modern-323":
        wrapper, labels, display_name = build_modern_323()
    else:
        wrapper, labels, display_name = build_stanford_cars()

    dummy_input = torch.rand(1, 3, 224, 224)
    traced = torch.jit.trace(wrapper, dummy_input)

    mlmodel = ct.convert(
        traced,
        inputs=[
            ct.ImageType(
                name="image",
                shape=(1, 3, 224, 224),
                scale=1.0 / 255.0,
                color_layout=ct.colorlayout.RGB,
            )
        ],
        classifier_config=ct.ClassifierConfig(labels),
        convert_to="neuralnetwork",
        minimum_deployment_target=ct.target.iOS14,
    )
    mlmodel = ct.models.neural_network.quantization_utils.quantize_weights(mlmodel, nbits=16)
    mlmodel.short_description = display_name

    out_dir = Path(args.out_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    model_out = out_dir / "CarClassifier.mlmodel"
    labels_out = out_dir / "labels.json"
    manifest_out = out_dir / "car_model_manifest.json"

    mlmodel.save(str(model_out))
    labels_out.write_text(json.dumps(labels, ensure_ascii=False, indent=2), encoding="utf-8")

    base = args.base_url.rstrip("/")
    manifest = {
        "version": 1,
        "name": display_name,
        "classes": len(labels),
        "modelURL": f"{base}/CarClassifier.mlmodel",
        "labelsURL": f"{base}/labels.json",
    }
    manifest_out.write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")

    size_mb = model_out.stat().st_size / (1024 * 1024)
    print(f"Exported {model_out} ({size_mb:.1f} MB, {len(labels)} classes)")
    print(f"Manifest written to {manifest_out}")


if __name__ == "__main__":
    main()
