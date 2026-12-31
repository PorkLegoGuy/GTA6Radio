"""Export the public vehicle models as standalone labeled ONNX files for Android."""
import argparse
import gc
import hashlib
import json
import struct
from pathlib import Path

import numpy as np
import onnx
import onnxruntime as ort
import torch
from onnx import helper, numpy_helper
from torch import nn

from convert import Classifier, Encoder, classify_label, hub


class Retrieval(nn.Module):
    def __init__(self, vision, table, scale):
        super().__init__()
        self.encoder = Encoder(vision)
        self.register_buffer('table', torch.from_numpy(table.astype('float32')) * scale)

    def forward(self, pixels):
        return self.encoder(pixels) @ self.table.t()


def siglip(pack):
    from transformers import SiglipModel
    # Share the candidate order, vehicle prompts and background prompts with the iOS model.
    with pack.open('rb') as src:
        if src.read(7) != b'VRCAR1' + bytes([10]):
            raise ValueError('Invalid SigLIP pack')
        meta = json.loads(src.read(struct.unpack('>I', src.read(4))[0]))
        assert meta['kind'] == 'SigLIP' and len(meta['labels']) == 2542
        src.seek(sum(meta['sizes'][:3]), 1)
        parts = []
        for i, rows in [(3, 2542), (4, 49)]:
            blob = src.read(meta['sizes'][i])
            assert hashlib.sha256(blob).hexdigest() == meta['hashes'][i]
            parts.append(np.frombuffer(blob, dtype='<f2').reshape(rows, 768))
    hub('google', ['config.json', 'model.safetensors'])
    model = SiglipModel.from_pretrained('google', local_files_only=True, attn_implementation='eager').eval()
    torch.backends.mha.set_fastpath_enabled(False)
    net = Retrieval(model.vision_model, np.concatenate(parts), float(meta['scale']))
    return net, 224, meta['labels'], meta['notice'].replace('Core ML', 'ONNX')


def classifier():
    import timm
    url = hub('Jordo23', ['vehicle_classifier.pth'])
    checkpoint = torch.load('Jordo23/vehicle_classifier.pth', map_location='cpu', weights_only=True)
    labels = [classify_label(checkpoint['class_mapping'][i]) for i in range(8949)]
    model = timm.create_model('efficientnet_b4', pretrained=False, num_classes=len(labels))
    model.load_state_dict(checkpoint['model_state'])
    notice = chr(10).join(['EfficientNet-B4 by Jordo23, trained on VMMRdb.', url,
                           'Vice Radio adaptation: normalized RGB, labels and ONNX INT8 weights.',
                           Path(__file__).with_name('license-mit.txt').read_text()])
    return Classifier(model), 380, labels, notice


def compress(model):
    # Quantize constant weights per output channel. Activations stay FP32.
    graph = model.graph
    axes = {n.input[1]: (1 if n.op_type == 'MatMul' else 0) for n in graph.node
            if n.op_type in ('MatMul', 'Gemm', 'Conv')}
    for item in list(graph.initializer):
        name = item.name
        if name not in axes or item.data_type != onnx.TensorProto.FLOAT:
            continue
        data = numpy_helper.to_array(item)
        if data.size < 4096:
            continue
        axis = axes[name]
        peak = np.max(np.abs(data), axis=tuple(i for i in range(data.ndim) if i != axis), keepdims=True)
        scale = np.maximum(peak / 127, 1e-12)
        quant = np.rint(data / scale).clip(-127, 127).astype('int8')
        graph.initializer.remove(item)
        graph.initializer.extend([numpy_helper.from_array(quant, name + '_q'),
                                  numpy_helper.from_array(scale.flatten(), name + '_scale'),
                                  numpy_helper.from_array(np.zeros(scale.size, dtype='int8'), name + '_zero')])
        graph.node.insert(0, helper.make_node('DequantizeLinear',
            [name + '_q', name + '_scale', name + '_zero'], [name], axis=axis))


def build(kind, output, pack):
    torch.set_num_threads(4)
    torch.manual_seed(0)
    net, side, labels, notice = siglip(pack) if kind == 'SigLIP' else classifier()
    net.eval()
    x = torch.rand(1, 3, side, side)
    raw = Path(kind + '.float.onnx')
    with torch.no_grad():
        expected = net(x).numpy().flatten()
        torch.onnx.export(net, x, raw, input_names=['image'], output_names=['scores'], opset_version=17)
    del net
    gc.collect()
    model = onnx.load(raw)
    compress(model)
    helper.set_model_props(model, {'model': kind, 'labels': json.dumps(labels, ensure_ascii=False, separators=(',', ':')), 'notice': notice})
    onnx.checker.check_model(model)
    output.mkdir(parents=True, exist_ok=True)
    path = output / ('ViceRadio-Android-' + kind + '-v1.onnx')
    onnx.save(model, path)
    del model
    session = ort.InferenceSession(str(path), providers=['CPUExecutionProvider'])
    scores = session.run(None, {'image': x.numpy()})[0].flatten()
    similarity = np.corrcoef(scores, expected)[0, 1]
    assert scores.shape == expected.shape and np.isfinite(scores).all() and similarity > .96, similarity
    print(path.name, scores.size, round(similarity, 5), path.stat().st_size, hashlib.sha256(path.read_bytes()).hexdigest(), flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('output', type=Path)
    parser.add_argument('--siglip-pack', type=Path, required=True)
    args = parser.parse_args()
    for kind in ('VehicleClassifier', 'SigLIP'):
        build(kind, args.output, args.siglip_pack)
