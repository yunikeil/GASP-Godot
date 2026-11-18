"""Verify or restore locally built runtime data without changing tracked files."""
import argparse
from pathlib import Path
import shutil
import sys

ROOT = Path(__file__).resolve().parents[2]
MANIFEST = Path(__file__).with_name("local-data.txt")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from-dir", type=Path, help="another local GASP Godot build")
    args = parser.parse_args()
    paths = MANIFEST.read_text(encoding="utf-8").splitlines()
    missing = []
    for path in paths:
        dst = ROOT / path
        if not dst.resolve().is_relative_to(ROOT):
            raise SystemExit(f"Unexpected destination: {path}")
        if dst.is_file() and dst.stat().st_size:
            continue
        if args.from_dir:
            src = args.from_dir.resolve() / path
            if src.is_file() and src.stat().st_size and not dst.exists():
                dst.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(src, dst)
                continue
        missing.append(path)
    if missing:
        print("Missing or empty local data. See docs/gasp-port.md.")
        print("\n".join(missing))
        return 1
    print(f"Found all {len(paths)} local data files. Run dev/tools/verify.ps1 for gameplay tests.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
