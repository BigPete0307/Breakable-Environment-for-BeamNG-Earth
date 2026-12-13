#!/usr/bin/env python3
"""Package mod_src/ into a ready-to-drop BeamNG mod ZIP."""
import hashlib
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent
MOD_SRC = ROOT / "mod_src"
OUT_ZIP = ROOT / "Breakable-Environment-for-BeamNG-Earth-1.0.0.zip"


def main():
    files = sorted(p for p in MOD_SRC.rglob("*") if p.is_file())
    with zipfile.ZipFile(OUT_ZIP, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        for f in files:
            zf.write(f, f.relative_to(MOD_SRC).as_posix())
    sha = hashlib.sha256(OUT_ZIP.read_bytes()).hexdigest().upper()
    print(f"Packed {OUT_ZIP.name}: {len(files)} files, {OUT_ZIP.stat().st_size} bytes, SHA256={sha}")


if __name__ == "__main__":
    main()
