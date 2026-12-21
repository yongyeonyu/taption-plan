#!/usr/bin/env python3
"""scripts/perf-bench.sh 결과 여러 개의 가운데 값과 범위를 낸다(PRF1116A01).
사용: scripts/perf-bench-summary.py run1.txt run2.txt run3.txt
날짜 전환 검증(PRF1219A06)은 기본 세 날짜의 최초·재조회가 필요하다.
다른 날짜 목록을 지정한 실행은 --date-days=10,20,40 으로 대조한다.
"""
import argparse
import math
import statistics
from collections import defaultdict


DATE_KINDS = ("date_cold", "date_warm")
DATE_METRICS = ("loaded_ms", "rail_update_ms", "rail_refresh_ms")
FIRST_REFRESH_LIMIT_MS = 100


def numbers(tokens):
    result = {}
    for pair in tokens:
        key, _, value = pair.partition("=")
        try:
            number = float(value)
        except ValueError:
            continue
        if math.isfinite(number):
            result[key] = number
    return result


def valid_measurement(value):
    return value is not None and value >= 0


def valid_count(value):
    return valid_measurement(value) and value.is_integer()


def print_stats(name, key, items):
    print("%-28s %-18s n=%-2d median %9.1f  min %9.1f  max %9.1f" % (
        name, key, len(items), statistics.median(items), min(items), max(items)))


class DateRun:
    def __init__(self):
        self.attempts = []
        self.pending = None
        self.issues = []
        self.sampled = False
        self.done = 0
        self.failed = False

    def read(self, parts, fields):
        source, name = parts[:2]
        if source == "PRFSAMPLE":
            # 표본기를 돌리면 지연값이 달라진다. 표본 수가 0이어도 별도 실행이다.
            if name == "date" or name.startswith("date_"):
                self.sampled = True
            return
        if name == "done":
            self.done += 1
        elif name == "failed":
            self.failed = True
        elif name == "stage" and "date_selected" in fields:
            if self.pending is not None:
                self.issues.append("이전 날짜 완료 누락")
            self.pending = {}
        elif name in ("rail_update", "rail_refresh"):
            if self.pending is None:
                self.issues.append(f"{name} 날짜 선택 누락")
                return
            key = name + "_ms"
            if key in self.pending:
                self.issues.append(f"{name} 중복")
            self.pending[key] = fields.get("ms")
            if name == "rail_update":
                self.pending["segments"] = fields.get("segments")
            elif self.pending.get("rail_update_ms") is None:
                self.issues.append("시간표 적용 전 주사")
        elif name in DATE_KINDS:
            if self.pending is None:
                self.issues.append("날짜 선택 시작 누락")
            self.attempts.append((name, {**(self.pending or {}), **fields}))
            self.pending = None

    def has_date_data(self):
        return bool(self.attempts or self.pending is not None or self.issues or self.sampled)

    def validate(self, expected_days):
        issues = list(self.issues)
        if self.pending is not None:
            issues.append("마지막 날짜 완료 누락")
        if self.done != 1 or self.failed:
            issues.append("정상 종료 확인 실패")
        by_kind = defaultdict(list)
        for kind, attempt in self.attempts:
            by_kind[kind].append(attempt)
            if not all(valid_measurement(attempt.get(key)) for key in DATE_METRICS):
                issues.append("로드·시간표 적용·첫 주사 계측 누락 또는 잘못된 값")
            elif attempt["rail_refresh_ms"] < attempt["rail_update_ms"]:
                issues.append("시간표 적용과 첫 주사 순서 오류")
            for key in ("days_ago", "rows", "segments"):
                if not valid_count(attempt.get(key)):
                    issues.append(f"{key} 누락 또는 잘못된 값")
            if attempt.get("rows") == 0:
                issues.append("원본 행 없는 날짜")
        cold, warm = (by_kind[kind] for kind in DATE_KINDS)
        days = [[attempt.get("days_ago") for attempt in group] for group in (cold, warm)]
        expected_count = len(expected_days) if expected_days is not None else 3
        if (len(cold) != expected_count or len(warm) != expected_count
                or len(set(days[0])) != expected_count or days[0] != days[1]
                or (expected_days is not None and days[0] != expected_days)
                or [kind for kind, _ in self.attempts] != ["date_cold"] * expected_count + ["date_warm"] * expected_count):
            issues.append("최초·재조회 날짜 목록/순서 불일치")
        if any(first.get("rows") != again.get("rows") for first, again in zip(cold, warm)):
            issues.append("같은 날짜의 원본 행 수 불일치")
        return list(dict.fromkeys(issues))


def fmt(value):
    return f"{value:g}" if value is not None else "누락"


def print_date_results(runs, expected_days):
    if expected_days is None and not any(run.has_date_data() for _, run in runs):
        return
    print("\nPRF1219A06 날짜 전환 (ms) — 날짜 선택 시작부터 완전 기록 시간표 적용 후 첫 주사까지 상한 100ms")
    for path, run in runs:
        label = "표본 채집" if run.sampled else "일반 측정"
        print(f"\n{path} ({label})")
        if not run.has_date_data():
            print("날짜 전환 기록 없음, 판정 보류")
            continue
        for kind, attempt in run.attempts:
            print(f"  {kind} days_ago={fmt(attempt.get('days_ago'))} "
                  f"rows={fmt(attempt.get('rows'))} segments={fmt(attempt.get('segments'))} "
                  + " ".join(f"{key}={fmt(attempt.get(key))}" for key in DATE_METRICS))
        issues = run.validate(expected_days)
        for kind in DATE_KINDS:
            records = [attempt for name, attempt in run.attempts if name == kind]
            for key in DATE_METRICS:
                values = [attempt[key] for attempt in records if valid_measurement(attempt.get(key))]
                if values:
                    print_stats(kind, key, values)
            refresh = [attempt["rail_refresh_ms"] for attempt in records
                       if valid_measurement(attempt.get("rail_refresh_ms"))]
            exceeded = sum(value > FIRST_REFRESH_LIMIT_MS for value in refresh)
            if run.sampled:
                status = "판정 보류"
            elif exceeded:
                status = "미달"
            elif issues:
                status = "판정 보류"
            else:
                status = "통과"
            print(f"  {kind}: 첫 주사 {status} (100ms 초과 {exceeded}/{len(refresh)}, 완료 기록 {len(records)})")
        if issues:
            print("  검증 불완전: " + ", ".join(issues))
        if run.sampled:
            print("  표본 채집 실행은 일반 속도 검증에서 제외")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--date-days", help="실행에서 지정한 최초·재조회 날짜 간격 목록")
    parser.add_argument("paths", nargs="*")
    args = parser.parse_args()
    expected_days = None
    if args.date_days is not None:
        try:
            expected_days = [int(day) for day in args.date_days.split(",")]
            if any(day < 0 for day in expected_days) or len(set(expected_days)) != len(expected_days):
                raise ValueError
        except ValueError:
            parser.error("--date-days는 중복 없는 0 이상의 정수 목록이어야 합니다")

    values = defaultdict(list)
    runs = []
    for path in args.paths:
        run = DateRun()
        runs.append((path, run))
        with open(path, encoding="utf-8", errors="replace") as log:
            for line in log:
                parts = line.split()
                if len(parts) < 2 or parts[0] not in ("PRFBENCH", "PRFSAMPLE"):
                    continue
                fields = numbers(parts[2:])
                run.read(parts, fields)
                if len(parts) >= 3 and parts[0] == "PRFBENCH":
                    for key, value in fields.items():
                        values[(parts[1], key)].append(value)
    for (name, key), items in sorted(values.items()):
        if key in ("round", "days_ago"):
            continue
        print_stats(name, key, items)
    print_date_results(runs, expected_days)


if __name__ == "__main__":
    main()
