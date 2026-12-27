"""Exercise patch 0004 with Chromium 159.0.8154.112 and no real profiles.

Run python tests/profile-cleanup-0049.py PATH_TO_nuke_profile_directory_utils.cc
Use --strict to fail on known safety violations too. This characterizes the
original startup block. Update its extraction if a later patch replaces it.
The independent protocol model never overrides the production result.
"""
import argparse
import hashlib
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
# https://raw.githubusercontent.com/chromium/chromium/159.0.8154.112/chrome/browser/profiles/nuke_profile_directory_utils.cc
DIGEST = "a30ef5c23dc653b430eae66e35e3ced6528a4158dea331809285513088cd115c"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("--strict", action="store_true")
    parser.add_argument("--browser-main", type=Path, help="Replayed chrome_browser_main.cc")
    args = parser.parse_args()
    native = args.source.read_text(encoding="utf-8")
    if hashlib.sha256(native.encode()).hexdigest() != DIGEST:
        parser.error("Expected unmodified Chromium 159.0.8154.112 source")
    retry = native[native.index("namespace {"):native.index("void MarkProfileDirectoryForDeletion")]
    patch = next((ROOT / "patches").glob("0004-*.patch")).read_text(encoding="utf-8")
    block = patch.split("+  // Clean up any profile directories", 1)[1].splitlines()[1:]
    end = block.index(" #endif")
    if not end or any(not line.startswith("+") for line in block[:end]):
        parser.error("Unexpected Android startup hunk")
    startup = "\n".join(line[1:] for line in block[:end]) + "\n"
    if args.browser_main:
        main_source = args.browser_main.read_text(encoding="utf-8")
        marker = "  // Clean up any profile directories"
        if main_source.count(marker) != 1:
            parser.error("Review the updated startup cleanup path before running this test")
        body = main_source.split(marker, 1)[1].split("\n", 1)[1]
        startup = body[:body.index("\n#endif")] + "\n"
        if "NukeProfileFromDisk" not in startup:
            parser.error("Expected the Android profile cleanup block")

    with tempfile.TemporaryDirectory() as tmp:
        subprocess.run(["git", "apply", ROOT / "patches/0049-profile-cleanup-tests.patch"],
                       cwd=tmp, check=True)
        folder = Path(tmp) / "chrome/test/titanium"
        (folder / "retry.inc").write_text(retry, encoding="utf-8")
        (folder / "startup.inc").write_text(startup, encoding="utf-8")
        binary = folder / "test.exe"
        subprocess.run([os.environ.get("CXX", "g++"), "-std=c++20", "-Wall", "-Wextra",
                        "profile_cleanup_test.cc", "-o", binary], cwd=folder, check=True)
        model = folder / "model.exe"
        subprocess.run([os.environ.get("CXX", "g++"), "-std=c++20", "-Wall", "-Wextra",
                        "profile_generation_test.cc", "-o", model], cwd=folder, check=True)
        subprocess.run([model], cwd=folder, check=True)
        print("PASS isolated generation model (no Android storage adapter)")
        print("Production fragments from", args.browser_main or "0004", "and Chromium")
        failed = False
        for case in ("success", "callback_after_failure", "cancel", "profile_failure",
                     "cache_failure", "restart", "reused_or_live", "retry_after_reuse"):
            known = case not in ("success", "callback_after_failure", "cancel")
            code = subprocess.run([binary, case], cwd=folder).returncode
            if known and code == 1 and not args.strict:
                print("XFAIL", case)
            elif code or (known and not args.strict):
                print("FAIL" if code else "XPASS", case, code)
                failed = True
            else:
                print("PASS", case)
        return int(failed)


if __name__ == "__main__":
    raise SystemExit(main())
