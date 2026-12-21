"""합성 방문 영상 또는 지정한 예상 프레임 수의 기기 영상을 검증한다."""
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


def verify_device(stream, frames, expected_frames, expected_fps):
    if expected_frames <= 0:
        raise ValueError("예상 프레임 수는 양수여야 함")
    if (stream["width"], stream["height"]) != (1080, 1920):
        raise ValueError("세로 1080×1920 영상이 아님")
    if stream["codec_name"] not in ("h264", "hevc"):
        raise ValueError("H.264 또는 HEVC 영상이 아님")
    if Fraction(stream["avg_frame_rate"]) != expected_fps:
        raise ValueError("예상 프레임 속도 불일치")
    if len(frames) != expected_frames or int(stream["nb_frames"]) != expected_frames:
        raise ValueError(f"예상 {expected_frames}프레임 중 {len(frames)}개 디코딩")
    tick = Fraction(stream["time_base"])
    if not 0 < tick <= Fraction(1, expected_fps):
        raise ValueError("표시 시각을 구분할 수 없는 시간 단위")
    previous_pts = -1
    for i, frame in enumerate(frames):
        pts = int(frame["pts"])
        if pts <= previous_pts or abs(pts * tick - Fraction(i, expected_fps)) > tick / 2:
            raise ValueError(f"{i}번 프레임 표시 시각 불일치")
        previous_pts = pts
    end = Fraction(expected_frames, expected_fps)
    last_duration = frames[-1].get("duration", frames[-1].get("pkt_duration"))
    if last_duration is None or int(last_duration) <= 0:
        raise ValueError("마지막 프레임 길이 미확인")
    frame_end = (previous_pts + int(last_duration)) * tick
    stream_duration = int(stream["duration_ts"]) * tick
    if abs(frame_end - end) > tick / 2 or abs(stream_duration - end) > tick / 2:
        raise ValueError("예상 종료 시각 불일치")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("movie")
    parser.add_argument("--expected-frames", type=int, help="기기 영상의 내보내기 계획상 총 프레임 수")
    parser.add_argument("--fps", type=int, choices=(30, 60), help="기기 영상의 예상 FPS (기본 60)")
    args = parser.parse_args()
    if args.fps is not None and args.expected_frames is None:
        parser.error("--fps는 --expected-frames와 함께 사용합니다")
    result = subprocess.run([
        "ffprobe", "-v", "error", "-select_streams", "v:0", "-show_frames",
        "-show_entries", "stream=width,height,codec_name,avg_frame_rate,time_base,nb_frames,duration,duration_ts:frame=pts,best_effort_timestamp,duration,pkt_duration",
        "-of", "json", args.movie,
    ], capture_output=True, check=True)
    if result.stderr:
        raise ValueError("디코더가 오류를 보고함")
    data = json.loads(result.stdout)
    if args.expected_frames is not None:
        fps = args.fps or 60
        stream = data["streams"][0]
        verify_device(stream, data["frames"], args.expected_frames, fps)
        print(f"기기 영상 통과 · {stream['codec_name']} 1080×1920 · {fps}fps · "
              f"{args.expected_frames}프레임 표시 시각 및 종료 시각 확인")
        return
    verify(data["streams"][0], data["frames"])
    print("합성 방문 영상 통과 · H.264 1080×1920 · 60fps · 22.4초 · 1344프레임 표시 시각 확인")


if __name__ == "__main__":
    try:
        main()
    except (OSError, subprocess.CalledProcessError, KeyError, IndexError, ValueError, ZeroDivisionError) as error:
        sys.exit(f"검증 실패 · {error}")
