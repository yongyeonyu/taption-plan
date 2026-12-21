#!/usr/bin/env bash
# 종합 성능 측정(PRF1116A01): 기기에 설치된 Release+BENCH 판을 `-autoBenchPerf`로 띄워 앱이 찍는 `PRFBENCH` 줄(숫자만)을 받는다.
# 사용: scripts/perf-bench.sh <UDID> <결과 파일> [추가 실행 인자]   (기기 잠금은 부르는 쪽이 쥔다)
exec python3 - "$@" <<'PYTHON'
from pathlib import Path
import signal
import subprocess
import sys

if len(sys.argv) < 3:
    sys.exit("사용법: perf-bench.sh <UDID> <새 결과 파일> [실행 인자]")
device, path, *args = sys.argv[1:]
output = Path(path)
output.parent.mkdir(parents=True, exist_ok=True)
command = ["xcrun", "devicectl", "device", "process", "launch", "--device", device,
           "--console", "--terminate-existing", "com.taption.plan", "--",
           "-autoBenchPerf", "-autoBenchMapPan", *args]


def timeout(*_):
    raise TimeoutError


signal.signal(signal.SIGALRM, timeout)
signal.signal(signal.SIGTERM, timeout)
count = 0
awaiting_playback = False
with output.open("x", buffering=1) as log:
    process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                               text=True, errors="replace", start_new_session=True)
    signal.alarm(720)
    try:
        for line in process.stdout:
            if not line.startswith(("PRFBENCH ", "PRFSAMPLE ")):
                continue
            log.write(line)
            if line.startswith("PRFBENCH "):
                count += 1
            if line.startswith("PRFBENCH playback_source "):
                if awaiting_playback:
                    sys.exit("이전 하루 재생의 프레임 결과가 없습니다.")
                awaiting_playback = True
            elif line.startswith("PRFBENCH playback "):
                awaiting_playback = False
            if line.startswith(("PRFBENCH failed", "PRFBENCH range failed")):
                sys.exit("측정 실패. 결과 파일의 failed 항목을 확인하세요.")
            if line.strip() == "PRFBENCH done":
                if awaiting_playback:
                    sys.exit("하루 재생의 프레임 결과가 없습니다.")
                print(count)
                break
        else:
            sys.exit("완료 표시 전에 기기 콘솔이 종료됐습니다.")
    except TimeoutError:
        sys.exit("측정이 중단됐거나 12분을 초과했습니다.")
    finally:
        signal.alarm(0)
        if process.poll() is None:
            process.terminate()
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()
PYTHON
