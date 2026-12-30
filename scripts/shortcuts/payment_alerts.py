#!/usr/bin/env python3
"""국내 결제 알림 자동화의 시험본을 만들고 기기에서 내보낸 공유본을 대조한다.

입력은 단축어의 서명 전 plist다. 원본·공유 링크를 덮어쓰거나 자동화를 켜지 않는다.
App Store의 숫자형 개발자 번호는 서명 팀 ID가 아니다. 모르는 팀 ID는 만들지 않는다.
"""
import argparse
import copy
import json
from pathlib import Path
import plistlib
import re


CATALOG = Path(__file__).with_name("financial_apps_kr.json")
TRIGGER = "WFNotificationTrigger"
INTENT = "AddPaymentNotificationIntent"


def require(ok, message):
    if not ok:
        raise ValueError(message)


def catalog():
    apps = json.loads(CATALOG.read_text(encoding="utf-8"))
    for key in ("bundle", "id"):
        require(len({str(a[key]).casefold() for a in apps}) == len(apps), "금융 앱 중복")
    for app in apps:
        require(re.fullmatch(r"[A-Za-z0-9.-]+", app["bundle"]), "잘못된 번들 ID")
        require(app["id"] > 0 and app["developer"] > 0 and app["name"].strip(), "앱 정보 누락")
    return apps


def selected(flow):
    actions, triggers = flow["WFWorkflowActions"], flow["WFWorkflowTriggers"]
    require(len(actions) == len(triggers) == 1, "단일 결제 알림 자동화만 지원")
    require(triggers[0]["WFTriggerIdentifier"] == TRIGGER, "알림 트리거 불일치")
    require(actions[0]["WFWorkflowActionIdentifier"] == "com.taption.plan." + INTENT, "결제 동작 불일치")
    params = actions[0]["WFWorkflowActionParameters"]
    descriptor = params["AppIntentDescriptor"]
    require(descriptor["BundleIdentifier"] == "com.taption.plan"
            and descriptor["AppIntentIdentifier"] == INTENT, "수신 앱 불일치")
    text = params["text"]["Value"]
    require(text["string"] == "[앱: \ufffc] \ufffc \ufffc", "결제 본문 형식 변경")
    fields = text["attachmentsByRange"]
    require(len(fields) == 3, "알림 필드 개수 변경")
    for index, name in [(4, "App"), (7, "Title"), (9, "Body")]:
        field = fields[f"{{{index}, 1}}"]
        require(field["Type"] == "TriggerOutput" and field["TriggerIdentifier"] == TRIGGER
                and [a["PropertyName"] for a in field["Aggrandizements"]] == [name],
                "알림 앱·제목·본문 연결 변경")
    apps = triggers[0]["WFTriggerSerializedParameters"]["SelectedApps"]
    keys = {a["BundleIdentifier"].casefold() for a in apps}
    require(apps and len(keys) == len(apps) and "" not in keys, "선택 앱 누락 또는 중복")
    return apps


def extend(flow, targets, selections=()):
    result = copy.deepcopy(flow)
    apps = selected(result)
    existing = {a["BundleIdentifier"].casefold() for a in apps}
    wanted = {t["bundle"].casefold() for t in targets}
    verified = {}
    for selection in selections:
        for item in selected(selection):
            key = item["BundleIdentifier"].casefold()
            if key not in wanted or key in existing:
                continue
            team = item.get("TeamIdentifier", "")
            require(re.fullmatch("[A-Z0-9]{10}", team) and item["Name"].strip(), "앱 선택 정보 누락")
            require(key not in verified or verified[key]["TeamIdentifier"] == team, "개발팀 불일치")
            verified[key] = {k: item[k] for k in ("Name", "BundleIdentifier", "TeamIdentifier")}
    for target in targets:
        key = target["bundle"].casefold()
        if key not in existing:
            # 미설치 상태의 짧은 이름을 Mac 단축어가 시스템 앱으로 오인할 수 있다.
            display = target.get("shortcutName", target["name"])
            apps.append(verified.get(key, {"Name": display, "BundleIdentifier": target["bundle"]}))
            existing.add(key)
    return result


def inspect(original, candidate, targets):
    before, after = selected(original), selected(candidate)
    by_bundle = {a["BundleIdentifier"].casefold(): a for a in after}
    require(all(by_bundle.get(a["BundleIdentifier"].casefold()) == a for a in before),
            "기존 앱 선택 또는 식별 정보 변경")
    expected = {a["BundleIdentifier"].casefold() for a in before} | {a["bundle"].casefold() for a in targets}
    require(set(by_bundle) == expected, "대상 앱 누락 또는 미승인 앱 포함")
    require(candidate["WFWorkflowActions"] == original["WFWorkflowActions"], "기존 결제 동작 변경")

    unmodified = copy.deepcopy(candidate)
    selected(unmodified)[:] = before
    require(unmodified["WFWorkflowTriggers"] == original["WFWorkflowTriggers"], "기존 알림 조건 변경")
    return sum(not re.fullmatch("[A-Z0-9]{10}", a.get("TeamIdentifier", "")) for a in after)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("original", type=Path, help="기존 공유본의 plist")
    parser.add_argument("--selection", action="append", type=Path, default=[],
                        help="실기기에서 선택한 결제 알림 plist를 합산한다. 여러 번 지정 가능")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--draft", type=Path, help="별도 시험용 단축어 생성")
    mode.add_argument("--check", type=Path, help="기기에서 다시 공유한 plist 대조")
    args = parser.parse_args()
    targets = catalog()
    original = plistlib.loads(args.original.read_bytes())
    reference = extend(original, targets, (plistlib.loads(p.read_bytes()) for p in args.selection))
    candidate = plistlib.loads(args.check.read_bytes()) if args.check else reference
    missing = inspect(original, candidate, targets)
    if args.check:
        teams = {a["BundleIdentifier"].casefold(): a.get("TeamIdentifier") for a in selected(candidate)}
        for item in selected(reference):
            if item.get("TeamIdentifier"):
                require(teams[item["BundleIdentifier"].casefold()] == item["TeamIdentifier"], "공유본 개발팀 불일치")
    if args.draft:
        with args.draft.open("xb") as file:
            plistlib.dump(candidate, file, fmt=plistlib.FMT_BINARY, sort_keys=False)
    print(f"기존 {len(selected(original))}개, 합계 {len(selected(candidate))}개, 팀 ID 미확인 {missing}개")
    if args.check and missing:
        raise SystemExit("실기기에서 앱 선택과 개발팀을 확인해야 합니다.")


if __name__ == "__main__":
    main()
