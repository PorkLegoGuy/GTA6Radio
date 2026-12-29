"""Stage client resources without modifying the shared PNG/JPEG originals.

Release builds use cwebp (brew install webp). Debug builds and machines
without the encoder use the original images. Run from Xcode or Gradle.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import shutil
import subprocess
import tempfile


def stage(source, output, platform, encoder):
    # Own only the two artwork folders in Apple bundles. Gradle provides a
    # dedicated generated assets folder, including models and catalog files.
    if source == output or source in output.parents or output in source.parents:
        raise ValueError("Source and output must be separate trees")
    if platform == "android":
        if output.name != "compactAssets" or output.parent.name != "generated":
            raise ValueError("Expected Gradle generated/compactAssets directory")
        folders = [Path()]
    else:
        if not any(p.suffix == ".app" for p in (output, *output.parents)):
            raise ValueError("Expected an app bundle")
        folders = [Path("StationLogos"), Path("GameAssets" if platform == "macos" else "Backdrops")]
    script_time = Path(__file__).stat().st_mtime_ns

    def prepare(path):
        relative = path.relative_to(source)
        target = output / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        options = None
        if relative.parts[0] == "StationLogos" and path.suffix == ".png":
            options = ["-lossless", "-exact"]
        elif relative.parts[0] == "Backdrops" and path.suffix == ".jpg":
            options = ["-q", "80"]
        if encoder and options:
            target = target.with_suffix(".webp")
            if not target.exists() or target.stat().st_mtime_ns < max(script_time, path.stat().st_mtime_ns):
                with tempfile.TemporaryDirectory(dir=target.parent) as temp:
                    encoded = Path(temp) / target.name
                    subprocess.run([encoder, "-quiet", "-m", "5", "-metadata", "icc", *options,
                                    str(path), "-o", encoded], check=True)
                    encoded.replace(target)
        elif not target.exists() or target.stat().st_mtime_ns != path.stat().st_mtime_ns:
            shutil.copy2(path, target)
        return target

    with ThreadPoolExecutor(max_workers=4) as workers:
        for folder in folders:
            root = source / folder
            if not root.is_dir():
                raise FileNotFoundError(root)
            files = (p for p in root.rglob("*") if p.is_file() and not p.name.startswith(".")
                     and not (platform == "macos" and source / "GameAssets/Backdrops" in p.parents))
            expected = set(workers.map(prepare, files))
            # Clean up previous formats and retired art on incremental builds.
            for path in (output / folder).rglob("*"):
                if path.is_file() and path not in expected:
                    path.unlink()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("platform", choices=("ios", "macos", "android"))
    parser.add_argument("configuration")
    parser.add_argument("--encoder")
    args = parser.parse_args()
    encoder = None
    if args.configuration == "Release":
        encoder = args.encoder or shutil.which("cwebp") or shutil.which("cwebp", path="/opt/homebrew/bin:/usr/local/bin")
        if not encoder:
            print("warning: cwebp unavailable, using original artwork")
    stage(args.source.resolve(), args.output.resolve(), args.platform, encoder)
