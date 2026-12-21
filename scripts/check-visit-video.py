"""시뮬레이터의 합성 3일 방문 중 가운데 하루를 내보낸 MP4를 검증한다."""
import argparse
from fractions import Fraction
import json
import subprocess
import sys


def verify(stream, frames):
    if (stream["width"], stream["height"]) != (1080, 1920):
        raise ValueError("세로 1080×1920 영상이 아님")
    if stream["codec_name"] != "h264" or Fraction(stream["avg_frame_rate"]) != 60:
        raise ValueError("H.264 60fps 형식 불일치")
    tick = Fraction(stream["time_base"])
    if len(frames) != 1344 or int(stream["nb_frames"]) != len(frames):
        raise ValueError(f"합성 영상 1344프레임 중 {len(frames)}개 디코딩")
    if abs(Fraction(stream["duration"]) - Fraction(112, 5)) > tick:
        raise ValueError("합성 영상 길이 22.4초 불일치")
    for i, frame in enumerate(frames):
        actual = int(frame["best_effort_timestamp"]) * tick
        if abs(actual - Fraction(i, 60)) > tick / 2:
            raise ValueError(f"{i}번 프레임 표시 시각 불일치 ({float(actual):.6f}초)")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("movie")
    args = parser.parse_args()
    result = subprocess.run([
        "ffprobe", "-v", "error", "-select_streams", "v:0", "-show_frames",
        "-show_entries", "stream=width,height,codec_name,avg_frame_rate,time_base,nb_frames,duration:frame=best_effort_timestamp",
        "-of", "json", args.movie,
    ], capture_output=True, check=True)
    if result.stderr:
        raise ValueError("디코더가 오류를 보고함")
    data = json.loads(result.stdout)
    verify(data["streams"][0], data["frames"])
    print("합성 방문 영상 통과 · H.264 1080×1920 · 60fps · 22.4초 · 1344프레임 표시 시각 확인")


if __name__ == "__main__":
    try:
        main()
    except (OSError, subprocess.CalledProcessError, KeyError, IndexError, ValueError, ZeroDivisionError) as error:
        sys.exit(f"검증 실패 · {error}")
