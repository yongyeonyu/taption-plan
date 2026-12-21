#!/usr/bin/env python3
"""아카이브와 실제 업로드할 IPA의 제품 번들 버전을 읽기 전용으로 확인한다."""
import argparse
import json
import plistlib
from collections import Counter
from pathlib import Path, PurePosixPath
from zipfile import BadZipFile, ZipFile


def is_product_plist(path):
    return path.name == "Info.plist" and path.parent.suffix in (".app", ".appex")


def archive_products(archive):
    root = archive / "Products" / "Applications"
    for path in sorted(root.rglob("Info.plist")):
        if is_product_plist(path):
            yield plistlib.loads(path.read_bytes())


def ipa_products(ipa):
    with ZipFile(ipa) as archive:
        for entry in archive.infolist():
            path = PurePosixPath(entry.filename)
            if path.parts[0] == "Payload" and is_product_plist(path):
                yield plistlib.loads(archive.read(entry))


def check_products(config, target, plists, label):
    expected = {product["bundleId"]: product["name"] for product in config["app"]["products"]}
    counts = Counter()
    success = True
    print(f"  {label}")
    for plist in plists:
        bundle_id = plist.get("CFBundleIdentifier", "")
        if not bundle_id.startswith(config["app"]["bundleId"]):
            continue
        counts[bundle_id] += 1
        version = plist.get("CFBundleVersion")
        matches = version == target
        success = success and matches
        print(f"    [{'OK  ' if matches else 'FAIL'}] {bundle_id:<42} {version}")
    for bundle_id, name in expected.items():
        if counts[bundle_id] != 1:
            print(f"    [FAIL] {name}({bundle_id}): {counts[bundle_id]}개 발견, 1개 필요")
            success = False
    if success:
        print(f"    {len(expected)}개 제품 번들 모두 {target}")
    return success


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("config", type=Path)
    parser.add_argument("build")
    parser.add_argument("archive", type=Path)
    parser.add_argument("ipa", type=Path)
    args = parser.parse_args()
    config = json.loads(args.config.read_text(encoding="utf-8"))
    try:
        archive_ok = check_products(config, args.build, archive_products(args.archive), "아카이브")
        ipa_ok = check_products(config, args.build, ipa_products(args.ipa), "IPA")
    except (OSError, BadZipFile, plistlib.InvalidFileException, ValueError) as error:
        print(f"  산출물 읽기 실패: {error}")
        return 1
    return 0 if archive_ok and ipa_ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
