# 한국어 받아쓰기

- [TinyASR 원본](https://github.com/dkaraush/tinyasr/tree/c2e03f26442ab2e4b9e14c3919a85eede2f86d84)의 C API를 사용한다. 대상은 arm64 iOS와 Apple Silicon 시뮬레이터다. Apache 2.0 및 Silero VAD MIT 고지는 앱의 TinyASR-Notices.txt에 포함한다.
- 원본의 해당 리비전에서 Cargo.toml, src, include를 새 외장 빌드 폴더에 준비한다. rust-src가 있는 Homebrew Rust 1.100.1과 Xcode로 빌드했다. 공용·앱 빌드 잠금 안에서 원본 폴더를 작업 디렉터리로 두고 이 폴더의 build.sh를 bash로 실행한다. 생성된 TinyASR.xcframework를 사용한다.
- 모델은 앱에 포함하지 않는다. 사용자가 직접 다운로드하면 고정 리비전의 ko.tzf.gz와 silero_vad.onnx.gz를 받아 크기 및 압축 해제 후 SHA-256을 검사한다. 모델 버전이나 해시를 바꾸면 함께 검증한다.
- 시뮬레이터 선택 검사에는 build/validation/ASR1231A01/fixture 아래 합성 질문 ‘어제 몇 시간 잤어? 오늘 이동 거리는 얼마야?’를 16kHz 모노 voice.wav로 준비한다. models 폴더에 두 압축 파일을 두면 오프라인 검사한다. download.enabled 파일이 있으면 download 폴더에 모델이 없을 때만 앱 다운로드 경로를 검사한다. 개인 녹음은 사용하지 않는다.
