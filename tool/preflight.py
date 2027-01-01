#!/usr/bin/env python3
"""Fast local gate for tinyasr_kit: secret patterns + required files. Seconds, no SDK."""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

SECRET_PATTERNS = [
    re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----"),
    re.compile(r"ghp_[A-Za-z0-9]{20,}"),
    re.compile(r"github_pat_[A-Za-z0-9_]{20,}"),
    re.compile(r"gho_[A-Za-z0-9]{20,}"),
    re.compile(r"sk-[A-Za-z0-9]{20,}"),
    re.compile(r"AIza[0-9A-Za-z_\-]{20,}"),
]

def tracked_files():
    import subprocess
    out = subprocess.run(["git", "ls-files"], cwd=ROOT, capture_output=True, text=True)
    return [ROOT / line for line in out.stdout.splitlines() if line]

def main():
    failures = []
    for path in tracked_files():
        if not path.is_file() or path.suffix in {".so", ".gz", ".tzf", ".onnx", ".tpar"}:
            continue
        try:
            text = path.read_text(encoding="utf-8", errors="ignore")
        except OSError:
            continue
        for pattern in SECRET_PATTERNS:
            if pattern.search(text):
                failures.append(f"secret-like pattern in {path.relative_to(ROOT)}: {pattern.pattern}")

    for required in ("pubspec.yaml", "README.md", "LICENSE"):
        if not (ROOT / required).is_file():
            failures.append(f"missing required file: {required}")

    if failures:
        print("preflight FAILED:")
        for failure in failures:
            print(f"  - {failure}")
        return 1
    print("preflight OK")
    return 0

if __name__ == "__main__":
    sys.exit(main())
