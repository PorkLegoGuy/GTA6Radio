"""Check both release files, generate notices and digests, and compare the app's allowlist."""
import argparse
import hashlib
import json
from pathlib import Path


def check(path, kind):
    sha = hashlib.sha256()
    with path.open('rb') as source:
        def read(length):
            block = source.read(length)
            if len(block) != length:
                raise ValueError(f'{kind}: truncated pack')
            sha.update(block)
            return block

        if read(7) != b'VRCAR1\n':
            raise ValueError('Invalid pack magic')
        length = int.from_bytes(read(4), 'big')
        if not 0 < length <= 1_048_576:
            raise ValueError('Invalid header length')
        header = json.loads(read(length))
        extras = [len(header['labels']) * 768 * 2, 49 * 768 * 2] if kind == 'SigLIP' else []
        sizes = header['sizes']
        if (header['kind'] != kind or len(sizes) != 3 + len(extras) or sizes[3:] != extras
                or len(header['hashes']) != len(sizes) or not 1 <= len(header['labels']) <= 12000
                or any(len(row) != 3 for row in header['labels'])):
            raise ValueError(f'{kind}: incompatible header')
        for size, expected in zip(sizes, header['hashes']):
            if not 1 <= size <= 110_000_000 or hashlib.sha256(read(size)).hexdigest() != expected:
                raise ValueError(f'{kind}: corrupt data')
        if source.read(1):
            raise ValueError(f'{kind}: unexpected trailing data')
    return sha.hexdigest(), header['notice']


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path)
    root = parser.parse_args().directory
    app = (Path(__file__).resolve().parents[2] / 'GTA6Radio/Scanner/OfflineVehicleModels.swift').read_text()
    notices, sums = [], []
    mismatch = False
    for kind, key in [('SigLIP', 'siglip'), ('VehicleClassifier', 'classifier')]:
        file = root / f'ViceRadio-{kind}-v1.vrcar'
        digest, notice = check(file, kind)
        mismatch |= f'case .{key}: return "{digest}"' not in app
        sums.append(f'{digest}  {file.name}\n')
        notices.append(f'{file.name}\n\n{notice}\n\n')
    (root / 'SHA256SUMS').write_text(''.join(sums))
    (root / 'MODEL-NOTICES.txt').write_text(''.join(notices))
    print(''.join(sums), end='')
    if mismatch:
        raise SystemExit('The app does not accept these files yet. Review the new digests in OfflineVehicleModels.Kind before releasing.')
