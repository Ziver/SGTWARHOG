#!/usr/bin/env bash
# Packs a clean build into output/ as a release zip. The Linux and macOS
# counterpart of package.ps1. Run tools/build.sh first.
set -euo pipefail
[ $# -eq 0 ] || { echo 'Usage: tools/package.sh   (no options; run tools/build.sh first)' >&2; exit 1; }
cd "$(dirname "${BASH_SOURCE[0]}")/.."
exec python3 - <<'PY'
import hashlib, json, pathlib, shutil, subprocess, sys, tempfile, zipfile

def die(message):
    sys.exit("package.sh: " + message)

def git(*args):
    result = subprocess.run(("git",) + args, stdout=subprocess.PIPE, universal_newlines=True)
    if result.returncode:
        die("git %s failed." % args[0])
    return result.stdout.strip()

def load(path):
    try:
        return json.loads(path.read_text(encoding="utf-8-sig"))
    except FileNotFoundError:
        die("%s is missing. Run tools/build.sh first." % path)

if git("status", "--porcelain"):
    die("Commit the verified source before packaging.")
revision = git("rev-parse", "HEAD")
build = pathlib.Path("build")
receipt = load(build / "build-receipt.json")
if not receipt["clean_source"] or receipt["revision"] != revision or receipt["idf"] != "v5.5.5":
    die("Rebuild this clean revision with ESP-IDF v5.5.5 before packaging.")
flash = load(build / "flasher_args.json")["flash_files"]
is35 = load(build / "config/sdkconfig.json").get("WARHOG_BOARD_WS_C5_35") is True
board = "Waveshare ESP32-C5-Touch-LCD-" + ("3.5" if is35 else "2.8")
name = ("sgtwarhog-ws35-" if is35 else "sgtwarhog-") + revision[:8]
output = pathlib.Path("output")
release, archive = output / name, output / (name + ".zip")
for path in (release, archive):
    if path.exists():
        die("Package already exists: %s" % path)
output.mkdir(exist_ok=True)

with tempfile.TemporaryDirectory(prefix=".package-", dir=str(output)) as stage:
    target = pathlib.Path(stage) / name
    target.mkdir()
    files = []

    def add_binary(source, offset=None):
        if build.resolve() not in source.resolve().parents:
            die("Invalid build artifact path: %s" % source)
        shutil.copy(str(source), str(target / source.name))
        data = (target / source.name).read_bytes()
        entry = {"offset": offset} if offset else {}
        entry.update(file=source.name, bytes=len(data), sha256=hashlib.sha256(data).hexdigest())
        files.append(entry)

    for offset, path in flash.items():
        add_binary(build / path, offset)
    for path in ("sgtwarhog.elf", "merged-binary.bin"):
        add_binary(build / path)

    ui = "components/warhog_ui/"
    copies = {path: path for path in (
        "README.md", "MANUAL.md", "THIRD_PARTY.md", "LICENSE", "config/warhog.example.json",
        "fpv/LICENSE", "fpv/NOTICE.md", ui + "PROVENANCE.md", ui + "KEYBOARD_PROVENANCE.md",
        ui + "QR_PROVENANCE.md", ui + "donor/provenance.json")}
    copies.update({
        "components/warhog_board/LICENSE": "licenses/Apache-2.0.txt",
        "components/warhog_board/LICENSE-WS-C5-35": "licenses/WS-C5-35-MIT.txt",
        ui + "donor/LICENSE-M5PORKCHOP": "licenses/M5PORKCHOP-MIT.txt",
        ui + "donor/glcdfont.h": "licenses/Adafruit-font.h",
        "tests/vendor/cjson/LICENSE": "licenses/cJSON-MIT.txt",
        ui + "donor/qr/LICENSE": "licenses/Nayuki-QR-MIT.txt"})
    for source, destination in copies.items():
        (target / destination).parent.mkdir(parents=True, exist_ok=True)
        shutil.copy(source, str(target / destination))
    shutil.copytree("docs/media", str(target / "docs/media"))
    git("-c", "core.autocrlf=false", "-c", "core.eol=lf", "archive", "--format=zip",
        "--output=%s" % (target / "source.zip").resolve(), revision)

    images = " ".join("%s %s" % (f["offset"], f["file"]) for f in files if "offset" in f)
    (target / "FLASH.txt").write_text("""SGT WARHOG / %s ONLY

Install esptool with ESP32-C5 support (the build used esptool 4.12.0).
Replace PORT with the confirmed device port; close serial monitors first.
Run from this extracted directory:

python -m esptool --chip esp32c5 --port PORT --no-stub write_flash --flash_mode dio --flash_freq 80m --flash_size 32MB %s

This installs Recon, the spectrum analyser and the FPV viewer. Recon starts
at the next boot. Copy config/warhog.example.json to SD:/warhog.json and configure
your GPS transport and optional WiGLE credentials. Insert FAT32 SD before boot.
The manifest records SHA-256 checksums of all binary artifacts.
MANUAL.md is the field manual. Read it before the pig asks you to.
""" % (board, images), encoding="utf-8")
    manifest = {
        "project": "SGT WARHOG", "version": "0.1.0", "revision": revision,
        "board": board, "chip": "esp32c5", "idf": receipt["idf"],
        "flash_size": "32MB", "psram": "8MB", "files": files,
        "hardware_verified": False, "wigle_upload_verified": False}
    (target / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

    staged = pathlib.Path(stage) / archive.name
    with zipfile.ZipFile(str(staged), "w", zipfile.ZIP_DEFLATED) as out:
        for path in sorted(target.rglob("*")):
            if path.is_file():
                out.write(str(path), str(path.relative_to(stage)))
    staged.rename(archive)
    try:
        target.rename(release)
    except OSError:
        archive.unlink()
        raise

print("%s  %s" % (hashlib.sha256(archive.read_bytes()).hexdigest(), archive))
PY
