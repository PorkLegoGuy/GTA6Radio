"""Build optional Vice Radio vehicle packs on macOS, outside the app resource trees."""
import argparse
import csv
import hashlib
import json
import shutil
import struct
import subprocess
from collections import defaultdict
from pathlib import Path

import coremltools as ct
import numpy as np
import torch
from torch import nn

SOURCES = {
    'Jordo23': ('Jordo23/vehicle-classifier', '7a0a0ee5584202b5eba858cf7464f5ca6b7341b3'),
    'google': ('google/siglip-base-patch16-224', '7fd15f0689c79d79e38b1c2e2e2370a7bf2761ed'),
}
CARS = '79018e2dbcc03899bf3434d959b445644fb49b76'
BASE = Path(__file__).resolve().parent


def fetch(url, dest):
    dest = Path(dest)
    if not dest.is_file():
        dest.parent.mkdir(exist_ok=True, parents=True)
        part = dest.with_suffix(dest.suffix + '.partial')
        subprocess.run(['curl', '-fsSL', '--retry', '3', url, '-o', str(part)], check=True)
        part.replace(dest)
    return dest


def hub(author, files):
    repo, revision = SOURCES[author]
    for name in files:
        fetch(f'https://huggingface.co/{repo}/resolve/{revision}/{name}', Path(author) / name)
    return f'https://huggingface.co/{repo}/tree/{revision}'


def export(net, side, name, description, quantize=False):
    net.eval()
    example = torch.rand(1, 3, side, side)
    with torch.no_grad():
        program = torch.jit.trace(net, example, check_trace=False)
        model = ct.convert(program, convert_to='mlprogram', minimum_deployment_target=ct.target.iOS17,
            inputs=[ct.ImageType(name='image', shape=example.shape, scale=1/255.0)],
            outputs=[ct.TensorType(name='scores', dtype=np.float32)],
            compute_precision=ct.precision.FLOAT16, skip_model_load=True)
    if quantize:
        import coremltools.optimize.coreml as opt
        config = opt.OptimizationConfig(global_config=opt.OpLinearQuantizerConfig(mode='linear_symmetric', dtype='int8'))
        model = opt.linear_quantize_weights(model, config)
    model.short_description = description.splitlines()[0]
    model.save(name + '.mlpackage')


def pack(kind, labels, notice, output, vectors=None, scale=1):
    package = Path(kind + '.mlpackage')
    parts = [package / 'Manifest.json', package / 'Data/com.apple.CoreML/model.mlmodel',
             package / 'Data/com.apple.CoreML/weights/weight.bin']
    if vectors:
        parts.extend([vectors, Path("subjects.f16")])
    header = dict(kind=kind, labels=labels, scale=scale, notice=notice,
                  sizes=[p.stat().st_size for p in parts],
                  hashes=[hashlib.sha256(p.read_bytes()).hexdigest() for p in parts])
    meta = json.dumps(header, separators=(',', ':'), ensure_ascii=False).encode()
    output.mkdir(parents=True, exist_ok=True)
    path = output / ('ViceRadio-' + kind + '-v1.vrcar')
    with path.open('wb') as f:
        f.write(b'VRCAR1\n' + struct.pack('>I', len(meta)) + meta)
        for part in parts:
            with part.open('rb') as src:
                shutil.copyfileobj(src, f)
    print(path, len(labels), path.stat().st_size, flush=True)


class Classifier(nn.Module):
    def __init__(self, model):
        super().__init__()
        self.model = model
        self.register_buffer('mean', torch.tensor([.485, .456, .406]).view(1, 3, 1, 1))
        self.register_buffer('std', torch.tensor([.229, .224, .225]).view(1, 3, 1, 1))

    def forward(self, pixels):
        return self.model((pixels - self.mean) / self.std)


def classify_label(name):
    words = name.split()
    alias = {'alfa romeo': 'Alfa Romeo', 'aston martin': 'Aston Martin', 'am general': 'AM General',
             'land rover': 'Land Rover', 'mercedes benz': 'Mercedes-Benz', 'can am': 'Can-Am'}
    make = alias.get(' '.join(words[:2]).lower())
    model = ' '.join(words[2 if make else 1:-1])
    make = make or {'Mercedes': 'Mercedes-Benz', 'Landrover': 'Land Rover',
                    'Rollsroyce': 'Rolls-Royce'}.get(words[0], words[0])
    return [make, model or words[1], words[-1]]


def build_classifier(output):
    import timm
    url = hub('Jordo23', ['vehicle_classifier.pth'])
    checkpoint = torch.load('Jordo23/vehicle_classifier.pth', map_location='cpu', weights_only=True)
    labels = [classify_label(checkpoint['class_mapping'][i]) for i in range(8949)]
    net = timm.create_model('efficientnet_b4', pretrained=False, num_classes=len(labels))
    net.load_state_dict(checkpoint['model_state'])
    notice = ('EfficientNet-B4 by Jordo23, trained on VMMRdb.\n' + url +
              '\nVice Radio adaptation: RGB normalization, normalized label fields, FP16 Core ML conversion.\n' +
              (BASE / 'license-mit.txt').read_text())
    export(Classifier(net), 380, 'VehicleClassifier', notice)
    pack('VehicleClassifier', labels, notice, output)


def make_labels():
    years = defaultdict(list)
    for year in range(1992, 2027):
        path = fetch(f'https://raw.githubusercontent.com/abhionlyone/us-car-models-data/{CARS}/{year}.csv', f'years/{year}.csv')
        with path.open(encoding='utf-8-sig') as table:
            for row in csv.DictReader(table):
                make, model = row['make'].strip(), row['model'].strip()
                if make and model:
                    years[make, model].append(year)
    labels = []
    for (make, model), dates in sorted(years.items()):
        for y in range(min(dates), max(dates) + 1, 7):
            span = [v for v in dates if y <= v < y + 7]
            if span:
                year = str(min(span)) if len(set(span)) == 1 else f'{min(span)}–{max(span)}'
                labels.append([make, model, year])
    for line in (BASE / 'extra-models.txt').read_text().splitlines():
        make, variants = line.split(':')
        labels.extend([make, variant, '—'] for variant in variants.split(','))
    return labels


class Encoder(nn.Module):
    def __init__(self, vision):
        super().__init__()
        self.vision = vision

    def forward(self, pixels):
        x = self.vision(pixels * 2 - 1, return_dict=False)[1]
        return torch.nn.functional.normalize(x, dim=1)


def build_encoder(output):
    from transformers import SiglipModel, SiglipTokenizer
    url = hub('google', ['config.json','model.safetensors','tokenizer_config.json','special_tokens_map.json','spiece.model'])
    net = SiglipModel.from_pretrained('google', local_files_only=True, attn_implementation='eager').eval()
    tokenizer = SiglipTokenizer.from_pretrained('google', local_files_only=True)
    labels = make_labels()
    notice = ('Google SigLIP Base patch16 224, Apache 2.0.\n' + url +
              '\nVice Radio adaptation: image encoder converted to Core ML with INT8 weights, vehicle candidates and vehicle-vs-background prompts encoded separately.\n' +
              fetch('https://www.apache.org/licenses/LICENSE-2.0.txt', 'apache.txt').read_text() +
              '\nUS car models data by abhionlyone (CC BY 4.0), grouped by year and augmented with additional model names.\n' +
              f'https://github.com/abhionlyone/us-car-models-data/tree/{CARS}\nhttps://creativecommons.org/licenses/by/4.0/\n' +
              fetch(f'https://raw.githubusercontent.com/abhionlyone/us-car-models-data/{CARS}/LICENSE', 'years/LICENSE').read_text())
    torch.backends.mha.set_fastpath_enabled(False)
    export(Encoder(net.vision_model), 224, 'SigLIP', notice, quantize=True)
    vectors = Path('vehicles.f16')
    scale = net.logit_scale.exp().item()
    device = 'mps' if torch.backends.mps.is_available() else 'cpu'
    net.text_model.to(device)
    with torch.no_grad(), vectors.open('wb') as dest:
        for start in range(0, len(labels), 64):
            batch = labels[start:start + 64]
            prompts = [f'a photo of a {year.split("–")[0] if year != "—" else ""} {make} {car}.' for make,car,year in batch]
            ids = tokenizer(prompts, return_tensors='pt', padding='max_length', max_length=64, truncation=True).input_ids.to(device)
            feat = net.get_text_features(input_ids=ids)
            embeddings = torch.nn.functional.normalize(feat, dim=1).cpu().numpy()
            assert np.isfinite(embeddings).all() and embeddings.shape == (len(batch), 768)
            embeddings.astype('<f2').tofile(dest)
            if start % 512 == 0:
                print('indexed', start, len(labels), flush=True)
    # Use the same image embedding to gate weak Vision detections before ranking cars.
    subjects = (BASE / 'subjects.txt').read_text().splitlines()
    assert len(subjects) == 49
    net.text_model.to('cpu')
    with torch.no_grad():
        ids = tokenizer([f'a photo of {label}.' for label in subjects], return_tensors='pt',
                        padding='max_length', max_length=64, truncation=True).input_ids
        gate = torch.nn.functional.normalize(net.get_text_features(input_ids=ids), dim=1).cpu().numpy()
        assert np.isfinite(gate).all()
        gate.astype('<f2').tofile('subjects.f16')
    pack('SigLIP', labels, notice, output, vectors, scale)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('part', choices=['classifier', 'encoder', 'both'])
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    torch.set_num_threads(4)
    if args.part != 'encoder':
        build_classifier(args.output)
    if args.part != 'classifier':
        build_encoder(args.output)
