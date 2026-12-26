"""익스포트한 Plan .app의 운영 기기 연결 설정과 서명을 읽기 전용으로 확인한다."""
import argparse
import plistlib
import re
import subprocess
import sys
from pathlib import Path

ATTEST = "com.apple.developer.devicecheck.appattest-environment"


def check(info, signed, profile):
    host = info.get("PlanBYOADeviceHost")
    valid_host = (isinstance(host, str) and 0 < len(host) <= 253 and
                  all(re.fullmatch(r"[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?", part)
                      for part in host.split(".")))
    app_id = signed.get("application-identifier")
    # 프로파일은 허용 환경 목록일 수 있다. 앱 서명 자체는 반드시 단일 production 값이다.
    environments = profile.get(ATTEST)
    allows_production = environments == "production" or (
        isinstance(environments, list) and "production" in environments
    )
    return {
        "Plan 번들": info.get("CFBundleIdentifier") == "com.taption.plan",
        "기기 연결 활성화": info.get("PlanBYOADeviceEnabled") is True,
        "호스트 형식": valid_host,
        "앱과 프로파일 식별자 일치": isinstance(app_id, str) and app_id.endswith(".com.taption.plan")
            and app_id == profile.get("application-identifier"),
        "앱 운영 App Attest": signed.get(ATTEST) == "production",
        "프로파일 운영 App Attest": allows_production,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    app = parser.parse_args().app
    try:
        info = plistlib.loads((app / "Info.plist").read_bytes())
        subprocess.run(["codesign", "--verify", "--strict", app], check=True, capture_output=True)
        signed = plistlib.loads(subprocess.check_output(
            ["codesign", "-d", "--entitlements", "-", "--xml", app], stderr=subprocess.DEVNULL))
        profile = plistlib.loads(subprocess.check_output(
            ["security", "cms", "-D", "-i", app / "embedded.mobileprovision"],
            stderr=subprocess.DEVNULL))["Entitlements"]
    except (OSError, subprocess.CalledProcessError, ValueError, KeyError, plistlib.InvalidFileException):
        sys.exit("앱 서명 또는 내장 프로파일을 확인할 수 없습니다.")
    results = check(info, signed, profile)
    for name, passed in results.items():
        print(name, "확인" if passed else "미충족")
    print("호스트 신뢰 여부·운영 인증·사용자 승인은 별도로 확인하세요.")
    return 0 if all(results.values()) else 1


if __name__ == "__main__":
    sys.exit(main())
