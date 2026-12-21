"""방문 영상 검사기의 프레임 수와 표시 시간 회귀 시험."""
from pathlib import Path
import runpy
import unittest

verify_device = runpy.run_path(str(Path(__file__).with_name("check-visit-video.py")))["verify_device"]


def fixture(count, fps, codec):
    step = 600 // fps
    stream = dict(width=1080, height=1920, codec_name=codec, avg_frame_rate=str(fps),
                  nb_frames=count, time_base="1/600", duration_ts=count * step)
    frames = [dict(pts=i * step, duration=step) for i in range(count)]
    return stream, frames


class DeviceVideoTests(unittest.TestCase):
    def test_short_and_long(self):
        for count, fps, codec in [(1, 60, "h264"), (7200, 30, "hevc")]:
            with self.subTest(count=count):
                verify_device(*fixture(count, fps, codec), count, fps)

    def test_missing_frame(self):
        stream, frames = fixture(60, 60, "h264")
        del frames[30]
        with self.assertRaisesRegex(ValueError, "디코딩"):
            verify_device(stream, frames, 60, 60)

    def test_wrong_pts(self):
        stream, frames = fixture(60, 60, "hevc")
        frames[2]["pts"] = frames[1]["pts"]
        with self.assertRaisesRegex(ValueError, "표시 시각"):
            verify_device(stream, frames, 60, 60)

    def test_wrong_end(self):
        for target in ("stream", "frame"):
            with self.subTest(target=target):
                stream, frames = fixture(60, 60, "h264")
                if target == "stream":
                    stream["duration_ts"] -= 10
                else:
                    frames[-1]["duration"] += 10
                with self.assertRaisesRegex(ValueError, "종료 시각"):
                    verify_device(stream, frames, 60, 60)


if __name__ == "__main__":
    unittest.main()
