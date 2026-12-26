"""Build a self-contained Python zipapp; no family or server data is included."""

import hashlib
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo


def main():
    root = Path(__file__).resolve().parent
    dest = root.parent / ".local/release-0311/tft.pyz"
    dest.parent.mkdir(parents=True, exist_ok=True)
    with ZipFile(dest, "w") as z:
        z.writestr(ZipInfo("__main__.py"), "import tft\ntft.entry()\n")
        for source, target in (
            ("tft.py", "tft.py"),
            ("tft_upgrade.py", "tft_upgrade.py"),
            ("tft_maintenance.py", "tft_maintenance.py"),
            ("tft_remote.py", "tft_remote.py"),
            ("tft_recipes.py", "tft_recipes.py"),
        ):
            z.writestr(
                ZipInfo(target),
                (root / source).read_text(encoding="utf8").encode(),
                compress_type=ZIP_DEFLATED,
            )
    checksum = hashlib.sha256(dest.read_bytes()).hexdigest()
    dest.with_suffix(".pyz.sha256").write_text(
        f"{checksum}  {dest.name}\n", encoding="ascii", newline="\n"
    )
    units = dest.parent / "systemd"
    units.mkdir(exist_ok=True)
    for unit in sorted((root / "systemd").glob("tft*")):
        (units / unit.name).write_bytes(unit.read_text(encoding="utf8").encode())
    files = [dest, *sorted(units.glob("tft*"))]
    (dest.parent / "SHA256SUMS").write_text(
        "".join(
            f"{hashlib.sha256(path.read_bytes()).hexdigest()}  {path.relative_to(dest.parent).as_posix()}\n"
            for path in files
        ),
        encoding="ascii",
        newline="\n",
    )
    print(checksum, dest.name)


if __name__ == "__main__":
    main()
