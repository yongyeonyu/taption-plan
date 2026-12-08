# 행정구역 경계 자료 (RGN1206A01)

다녀온 곳을 지역 이름(시·구·동)으로 찾을 때 쓰는 국내 행정동 경계입니다. 좌표를 밖으로 보내지 않고 기기 안에서 찾으려고 앱에 넣습니다.

- 결과 파일: `Packages/TaptionRouteEngine/Sources/TaptionRouteEngine/Travel/Resources/korea-regions.bin` (약 1 MB, 행정동 3,559개, 경계는 약 35 m까지 단순화)
- 읽는 코드: `Packages/TaptionRouteEngine/Sources/TaptionRouteEngine/Travel/KoreaRegions.swift`
- 지금 판: `ver20261001`

## 다시 만들기

1. https://github.com/vuski/admdongkor 의 `ver<날짜>/HangJeongDong_ver<날짜>.geojson`을 내려받습니다(저장소에는 넣지 않습니다, 약 35 MB).
2. `python3 scripts/regions/build.py <내려받은 파일> <날짜>`
3. `KoreaRegionsTests`의 판 번호를 고치고 패키지 시험을 돌립니다.

## 출처

본 데이터는 통계청 통계지리정보서비스(SGIS, https://sgis.kostat.go.kr)에서 공공누리 제1유형으로 개방한 행정동 경계를 가공한 것이며(가공: vuski/admdongkor, https://github.com/vuski/admdongkor), CC BY 4.0으로 배포됩니다. 이 저장소는 그 자료를 단순화해 이진 형식으로 바꿨습니다.

앱에서는 지도 출처 화면의 「행정구역 경계」 줄에 같은 출처를 보입니다(`KoreaRegions.attribution`).
