#!/usr/bin/env python3
"""아카이브와 실제 업로드할 IPA의 제품 버전과 실행 파일을 확인한다."""
import argparse
import json
import plistlib
import shutil
import subprocess
import tempfile
from collections import Counter
from pathlib import Path, PurePosixPath
from zipfile import BadZipFile, ZipFile


def is_binary_plist(path):
    return path.name == "Info.plist" and path.parent.suffix in (".app", ".appex", ".framework")


def executable(path, info):
    name = info.get("CFBundleExecutable")
    if not isinstance(name, str) or not name or name != PurePosixPath(name).name or name == "..":
        raise ValueError(f"{path.parent.name} 실행 파일 이름 오류")
    return path.parent / name


def validate_binary(binary, label):
    # 서명이 유효해도 Watch의 한 아키텍처만 손상될 수 있다.
    result = subprocess.run(["xcrun", "dyld_info", "-validate_only", str(binary)],
                            capture_output=True, text=True)
    if result.returncode:
        reason = (result.stderr or result.stdout).strip().splitlines()
        raise ValueError(f"{label} 실행 파일 오류: {reason[-1] if reason else result.returncode}")


def archive_products(archive):
    root = archive / "Products" / "Applications"
    for path in sorted(root.rglob("Info.plist")):
        if is_binary_plist(path):
            info = plistlib.loads(path.read_bytes())
            validate_binary(executable(path, info), f"아카이브 {path.parent.name}")
            if path.parent.suffix != ".framework":
                yield info


def ipa_products(ipa):
    with ZipFile(ipa) as archive:
        for entry in archive.infolist():
            path = PurePosixPath(entry.filename)
            if path.parts[0] == "Payload" and is_binary_plist(path):
                info = plistlib.loads(archive.read(entry))
                name = str(executable(path, info))
                with archive.open(name) as source, tempfile.NamedTemporaryFile() as binary:
                    shutil.copyfileobj(source, binary)
                    binary.flush()
                    validate_binary(binary.name, f"IPA {path.parent.name}")
                if path.parent.suffix != ".framework":
                    yield info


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
    except (OSError, KeyError, BadZipFile, plistlib.InvalidFileException, ValueError) as error:
        print(f"  산출물 읽기 실패: {error}")
        return 1
    return 0 if archive_ok and ipa_ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
