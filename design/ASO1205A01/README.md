# ASO1205A01 — App Store 1.0 출시 자료(헤더·문구·스크린샷·미리보기)

2026-12-05. 대표 지시 「헤더 이미지랑 앱 이미지, 영상도 추가하고 설명도 수정, 보완해서 출시할 수 있게 준비하자」.

| 자료 | 위치 | 규격 |
| --- | --- | --- |
| 헤더(제품 페이지 맨 위) | `header-3840x1646.png` | 3840×1646 (ASC 지원 크기) |
| 한국어 문구(부제·프로모션·키워드·설명) | `copy-ko.md` | ASC에 초안 저장함 |

- 헤더 배경은 APS1115A01 `bg-pano.jpg`(일레븐랩스 생성 그림), 글꼴 SUIT, 앱 아이콘.
- 스크린샷·미리보기 영상은 실제 개인정보가 없는 견본 자료로 시뮬레이터에서 다시 찍는다(ALL1204 화면은 시험용 「가짜」 이름이라 쓰지 않음).
- 심사 제출은 대표 확인 뒤에만.

## 스크린샷·미리보기 (2026-12-05 추가)

| 자료 | 위치 | 규격 |
| --- | --- | --- |
| iPhone 스크린샷 8장 | `iphone/`(6.9형 1290×2796), `iphone63/`(6.3형 1206×2622) | JPG |
| iPad 스크린샷 7장 | `ipad/` | 2064×2752 JPG (13형 칸, 실제 iPad 시뮬레이터 화면) |
| 앱 미리보기 영상 | `app-preview-iphone.mp4` | 886×1920, 30fps, H.264, 28.4초, AAC 음악(APS1115A01 cozy-motion) |

- 화면: iPhone 17 Pro·iPad Pro 13형 시뮬레이터, 부산 2박 3일 견본 여행(공공 명소 좌표, 직접 그린 풍경 그림 사진). 원본은 맥 `build/validation/ASO1205A01/captures/`.
- 합성: APS1115A01 배경 그림 + SUIT 글꼴, 앱 화면은 남색 기기 틀. iPad는 문구 뒤에 장밋빛 띠를 깔아 그림과 겹치지 않게 함.

## 스토어 설명 현지화 (2026-12-19)

- 한국어 문구는 `copy-ko.md`, 영어 및 앱의 나머지 12개 언어 설명은 `descriptions.json`. Apple의 [스토어 현지화 목록](https://developer.apple.com/help/app-store-connect/reference/app-information/app-store-localizations/)에 맞춘 로케일 키를 사용한다. 모든 설명은 4,000자 이내이며 서버 AI 주 100회·구매당 총 5,200회·자동 갱신 없음으로 맞췄다.
- 앱 기능과 권한 안내 기준으로 작성한 초안이며 원어민 검수와 App Store Connect 입력은 별도다.

## Apple 공식 베젤 합성 (2026-12-19)

대표의 라이선스 동의 후 Apple Design Resources 제품 PNG로 12월 6일 견본 여행 원본을 재합성했다. iPhone은 iPhone 17 Pro 세로 Deep Blue, iPad는 iPad Pro 13형(M5) 세로 Space Black을 사용한다. 캡처의 실제 픽셀 크기와 각 베젤의 투명 화면 크기가 일치한다. 제목·설명은 `bezel-shots.json`에서 확인한다.

```sh
python3 design/APS1115A01/compose.py <아이폰 캡처> <6.9형 출력> --kind iphone --bezels <공식 PNG 폴더> --shots design/ASO1205A01/bezel-shots.json
python3 design/APS1115A01/compose.py <아이폰 캡처> <6.3형 출력> --kind iphone --size 1206 2622 --bezels <공식 PNG 폴더> --shots design/ASO1205A01/bezel-shots.json
python3 design/APS1115A01/compose.py <아이패드 캡처> <13형 출력> --kind ipad --bezels <공식 PNG 폴더> --shots design/ASO1205A01/bezel-shots.json
```

실제 출력물과 공식 PNG는 외장 검증 폴더에 보관한다. 출시용 합성에는 기기 그림을 자르거나 그림자를 덧붙이지 않는다. 화면은 12월 6일 견본이므로 최신 빌드의 변경 UI는 다시 촬영해야 반영된다. App Store Connect의 기존 스크린샷은 별도 승인 후 교체한다.
