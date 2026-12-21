"""시뮬레이터 AVC 시험 전용 복사본에서만 스레드 성능 진단을 분리한다."""
import argparse
import plistlib
from pathlib import Path


def prepare(source):
    targets = [target for config in source["TestConfigurations"]
               for target in config["TestTargets"] if target["BlueprintName"] == "TaptionPlanTests"]
    if len(targets) != 1:
        raise ValueError("앱 시험 대상 확인 실패")
    target = targets[0]
    for name in ("EnvironmentVariables", "TestingEnvironmentVariables"):
        env = target.get(name, {})
        key = "DYLD_INSERT_LIBRARIES"
        if key not in env:
            continue
        kept = [item for item in env[key].split(":") if Path(item).name != "libRPAC.dylib"]
        if kept:
            env[key] = ":".join(kept)
        else:
            env.pop(key)
    return source


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if "iphonesimulator" not in args.source.name or args.output.parent != args.source.parent:
        parser.error("같은 빌드 폴더의 시뮬레이터 시험만 지원합니다.")
    result = prepare(plistlib.loads(args.source.read_bytes()))
    with args.output.open("xb") as file:
        plistlib.dump(result, file)
