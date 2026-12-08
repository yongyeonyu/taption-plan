---
id: 20261208-2139-cohere-transcribe-2-ondevice-stt
created_at: 2026-12-08T21:39:00+09:00
status: blocked
title: BOKKI Plan 온디바이스 STT 후보 — Cohere Transcribe 2.0 Nano CoreML 검토 (전제 정정: 앱에 전사 경로가 아직 없음)
from: 비야
request_id: CTR1208A02
basis: 대표 지시(2026-12-08) 「Taption down. Bokki plan. Finalier」 세 브릿지 등록 — 조사는 비야가 2026-12-08 21:30~21:50에 공식 문서·저장소 `main`(470fad2) 직접 확인
---

# CTR1208A02 — BOKKI Plan 온디바이스 STT: Cohere Transcribe 2.0 / Nano를 어떻게 붙일 수 있는가

> 대표 지시(2026-12-08): `"Taption down. Bokki plan. Finalier"` — Cohere Transcribe 2.0(2B) / 2.0 Nano(450M)를 세 프로젝트 브릿지에 모두 올려. 이 문서는 **BOKKI Plan(`yongyeonyu/taption-plan`) 몫**입니다.

> **먼저 정정할 것**: 지시서에는 "기존 `whisper.cpp` / Apple Speech 대체·보완 후보"로 적혀 있지만, **이 저장소에는 전사(STT) 경로가 지금 없습니다.** 2026-12-08 `main`(470fad2) 전체 트리를 확인한 결과, Whisper·SFSpeechRecognizer·SpeechAnalyzer·서버 전사 엔드포인트가 모두 없습니다(§1). 따라서 이 문서는 "교체 검토"가 아니라 **"전사 기능을 넣는다면 어떤 엔진인가"에 대한 후보 조사**입니다. 기능을 넣을지 자체가 대표 결정입니다(§6).

---

## 0. 한 줄 요약

- **Nano CoreML 경로가 실재합니다.** FluidAudio **v0.18.6**(2026-12-08 공개)이 `CoherePipeline` + `CohereAsrConfig.Model.transcribe2Nano`로 Cohere Transcribe 2.0/Nano를 지원합니다. iOS 18+에서 INT8 인코더 **345MB** + FP16 디코더 **160MB**, 실행 CLI 최대 RSS **80MB**, M5 Pro ANE에서 35초 창 **70~95ms**.
- **앱 배포 타깃이 iOS 18.0**이라 INT8 Nano(iOS 18+)가 조건에 맞습니다(`project.pbxproj` 실측).
- **단어 타임스탬프는 CoreML로 아직 export되지 않았습니다.** FluidAudio 문서가 명시("Word timestamps … are not exported yet"). 받아쓰기 용도에는 상관없지만 자막 용도면 치명적입니다.
- **한국어 정확도는 Whisper large-v3보다 좋다는 근거가 없습니다**(FLEURS ko CER: Nano 5.54% vs Whisper large-v3 2.69%, Cohere 자체 표).
- 정리: **받아쓰기(음성 메모 → 글)를 넣는다면 Nano CoreML이 현실적 1순위**, 대안은 Apple Speech(다운로드 0·무료, 세부 스펙 미확인)과 서버 전사(오디오가 기기를 떠남 → 현행 개인정보 원칙과 충돌).

---

## 1. 저장소 실측 — 전사 경로가 없다 (2026-12-08, `main` 470fad2)

| 확인 항목 | 실측 결과 | 근거 |
| --- | --- | --- |
| Whisper / WhisperKit / whisper.cpp | **없음** | 전체 트리(9,274개 경로)에 `whisper` 문자열 0건 |
| Apple Speech(`SFSpeechRecognizer`·`SpeechAnalyzer`) | **없음** | 트리에 `Speech` 파일 0건, `Info.plist`에 `NSSpeechRecognitionUsageDescription` 없음 |
| 마이크 권한 | **음성 메모 첨부용만** — `NSMicrophoneUsageDescription` = "액션 아이템에 음성 메모를 첨부하기 위해 마이크 접근이 필요합니다." | `TaptionPlan/Info.plist` |
| 녹음 구현 | `AVAudioRecorder`로 `.m4a`를 `Application Support/TaptionPlan/VoiceMemos`에 저장 | `TaptionPlan/Core/VoiceMemoServices.swift` |
| 서버 전사 | 없음. `server/trip-relay/src`에 오디오·전사 모듈 0건. AI는 텍스트 명령 경로 | `server/trip-relay/src/*`, `docs/AI_RELAY_PLAN.md` |
| 배포 타깃 | **iOS 18.0** | `TaptionPlan.xcodeproj/project.pbxproj` |

→ 지금 음성 메모는 **녹음·재생·첨부까지만** 되고 글로 바뀌지 않습니다. 사용자가 받아쓰기를 원하면 iOS 키보드 받아쓰기에 기대는 상태입니다.

---

## 2. 후보 비교 (iPhone, 온디바이스)

| 후보 | 방식 | 크기(앱 추가분) | 속도(잰 기기) | 단어 타임스탬프 | 한국어 | 라이선스 | 비고 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| **Cohere 2.0 Nano CoreML** (FluidAudio `CoherePipeline`) | CoreML/ANE, INT8 인코더 + FP16 디코더 | 다운로드 **약 505MB** (345+160), 앱 번들 미포함 | M5 Pro ANE: 35초 창 70~95ms, 23.7초 클립 0.37~0.48초(49~64×), 147초 영어 1.7~2.3초 | **미export** | FLEURS CER 5.54% | 모델 Apache 2.0 / FluidAudio Apache 2.0 | **Beta** 표기. 35초 창·5초 겹침 스티칭 |
| Cohere 2.0(2B) CoreML | CoreML/ANE, **FP16 전용** | 인코더 3.7GB + 디코더 289MB | M5 Pro: 35초 창 ~1.3초, 147초 영어 6.6초(22×) | 미export | CER 3.05% | 동일 | INT8에서 출력 붕괴 → FP16만. RSS 4.2GB, **아이폰엔 부적합** |
| CrispASR GGUF (Nano q8_0 504MB) | C++/ggml, Metal | 504MB | x86 CPU 4스레드 4.9~9.3×, iOS 실측 **미확인** | 10ms 지원 | 동일 모델 | 오픈소스 | C-ABI·바인딩은 있으나 **iOS 통합 사례·빌드 검증 없음** |
| Apple Speech (기기 내 인식) | 시스템 프레임워크 | **0MB** | 미확인 | 미확인 | 미확인 | OS | 다운로드·라이선스 부담 없음. **세부 스펙은 이번에 확인하지 않음** |
| 서버 전사(중계→클라우드) | 네트워크 | 0MB | — | 가능 | — | — | **오디오가 기기를 떠남.** AGENTS.md 개인정보 원칙과 충돌, 유료 |

- 출처: <https://github.com/FluidInference/FluidAudio/blob/main/Documentation/ASR/Cohere.md>, <https://huggingface.co/FluidInference/cohere-transcribe-2.0-nano-coreml>, <https://huggingface.co/FluidInference/cohere-transcribe-2.0-coreml>, <https://github.com/FluidInference/FluidAudio/releases> (v0.18.6, 2026-12-08), <https://huggingface.co/cstr/cohere-transcribe-2.0-nano-GGUF>

### 2-1. 정확도·크기 판단 근거

- **한국어**: Cohere 공개 FLEURS ko CER — Nano 5.54%, 2.0 3.05%, Whisper large-v3 2.69%. 즉 **Nano는 한국어에서 Whisper large-v3보다 나쁩니다.** 영어(WER 5.22%)·원거리·롱폼에서는 강합니다.
- **용량**: Nano INT8 505MB는 "온디맨드 다운로드"면 앱 번들 증가 0. 2.0(2B) FP16 4GB는 아이폰 저장공간·메모리(4.2GB RSS) 양쪽에서 무리입니다.
- **속도**: M5 Pro ANE 기준 60~85× 실시간. 구형 기기(iPhone 11 Pro)는 이 수치보다 느릴 것이고 **실측 없음**. 실시간 받아쓰기(마이크)가 목표라면 35초 창 지연을 따로 재야 합니다.

---

## 3. 붙인다면 이 순서 (구현 지시가 아니라 검토 순서)

1. **기능 정의부터**: (a) 음성 메모를 나중에 글로 변환(비실시간, 배터리·발열 여유) vs (b) 마이크 실시간 받아쓰기(지연 민감). 35초 창·겹침 스티칭 구조는 (a)에 맞고 (b)에는 별도 스트리밍 설계가 필요합니다.
2. **모델 반입 경로**: 앱 번들 금지, 첫 사용 시 온디맨드 다운로드 + 여유공간 프리플라이트 + 바이트/다이제스트 핀(기존 화자분리와 같은 방식). 저장 위치는 `Application Support` 하위, 백업 제외.
3. **SPM 추가는 대표 결정 사항**: FluidAudio는 현재 FINALiER 쪽에서 화자 분리용으로만 쓰는 패키지이고, 이 저장소에는 **없습니다**. `AGENTS.md`의 "요청 없는 패키지 추가 금지" 규칙이 그대로 적용됩니다.
4. **한국어 판정**: 우리 실제 음성 메모 20건(가계부·일정 발화 포함)으로 CER·고유명사(가게 이름·차종) recall을 재고, Apple Speech와 같은 오디오로 비교. **패스 기준은 대표가 정합니다.**
5. **개인정보**: 오디오는 기기를 떠나지 않는다(온디바이스 전제). 로그·분석(PostHog)에 전사문 원문 금지 — 현행 규칙과 동일.

---

## 4. 알려진 제약 (그대로 적어 둠)

- **단어 타임스탬프 미export** (FluidAudio, 2026-12-08 기준). 자막·구간 표시에 쓰려면 안 됩니다.
- **커스텀 어휘·키워드 프롬프트 없음** — 가게 이름·차종 보정 불가(공식 limitations).
- **화자 분리·번역 없음.**
- **35초 창**마다 디코드 토큰 상한(256슬롯, 프롬프트 6토큰 → 창당 최대 251토큰). 빠른 말·다중 화자에서 창이 잘릴 수 있고 `cappedWindows`로만 알 수 있음.
- **2.0(2B)은 INT8 불가**, FP16 3.7GB.
- FluidAudio의 Cohere 지원은 **Beta** — API·모델 파일명이 바뀔 수 있음.
- Nano는 anti-loop 필터가 **없습니다**(greedy 그대로). 긴 발화에서 반복 루프 위험은 실측으로 확인해야 합니다.

---

## 5. 비용

- 모델·런타임 모두 무료(Apache 2.0). **API 호출비 0원**, 사용자 과금 없음.
- 앱 용량: 온디맨드면 0MB, 번들에 넣으면 +505MB.
- 개발 비용: FluidAudio SPM 추가 + 다운로드 UI + 전사 화면. 서버 변경 없음.

---

## 6. 대표 결정 대기 (객관식)

1. **전사 기능을 넣을까?**
   - (A) 지금은 넣지 않는다 — 이 문서는 후보 기록으로만 남긴다
   - (B) 음성 메모 → 글 변환(비실시간)부터 넣는다
   - (C) 마이크 실시간 받아쓰기까지 간다(별도 설계 필요)
2. **(B)·(C)라면 엔진**: (A) Cohere 2.0 Nano CoreML (B) Apple Speech 먼저 재보고 결정 (C) 둘 다 넣고 설정에서 고르기
3. **패키지 추가 승인**: FluidAudio SPM을 이 저장소에 추가해도 되는가(대표 결정 사항). *(추가 없이는 (B)·(C) 구현 불가)*

기본 권고: **1-(B) + 2-(C)**. 다운로드 505MB·무료·온디바이스라는 조건이 BOKKI Plan의 "기기 안에서 다 한다" 원칙과 맞고, Apple Speech는 품질·언어 지원을 아직 확인하지 못했으므로 같은 오디오로 비교한 뒤 정하는 편이 안전합니다.

---

## 7. 참고 링크

- 모델: <https://huggingface.co/CohereLabs/cohere-transcribe-2.0> · <https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano>
- CoreML 변환본: <https://huggingface.co/FluidInference/cohere-transcribe-2.0-nano-coreml> · <https://huggingface.co/FluidInference/cohere-transcribe-2.0-coreml>
- FluidAudio 문서·릴리스: <https://github.com/FluidInference/FluidAudio/blob/main/Documentation/ASR/Cohere.md> · <https://github.com/FluidInference/FluidAudio/releases/tag/v0.18.6>
- 공식 문서: <https://docs.cohere.com/docs/transcribe>

## 클로드 코드 회신

- 처리: 막힘 (대표 결정 대기, 코드 변경 없음)
- 요청 ID: CTR1208A02
- 시작·끝: 2026-12-08 22:08 ~ 22:12 KST
- 커밋: 없음
- 세션: 클라우드 세션(메인 개발 세션 아님), 브랜치 `claude/project-thread-3aihcl`. 대표 지시 2026-12-08 「브릿지 확인」.
- 물음(6절 그대로 대표께 결정 카드로 올림): 전사 기능을 넣을까? (A) 지금은 넣지 않는다 (B) 음성 메모를 글로 바꾸는 것부터, 엔진은 Cohere Nano와 Apple Speech를 같은 소리로 비교해 정한다 (추천, 지시서 기본 권고) (C) 실시간 받아쓰기까지. (B)·(C)는 FluidAudio 패키지 추가 승인이 함께 필요하다.
- 확인 안 함: 지시서의 수치(모델 크기·속도·오류율)는 다시 재지 않았다.
- 추가(2026-12-08 22:10 KST): 대표 결정(결정 카드) — 1번은 **(C) 실시간 받아쓰기까지**. 2번(엔진)과 3번(FluidAudio 패키지 추가)은 카드에서 묻지 않아 아직 미정이다. 다음 일: 실시간 받아쓰기 설계(마이크 권한·입력 자리·엔진 비교 방법)를 먼저 문서로 내고 2·3번을 그때 함께 묻는다. 코드는 아직 바꾸지 않았다.
- 추가(2026-12-08 22:25 KST): 설계안을 `docs/LIVE_DICTATION_PLAN.md`에 올렸다. 2번(엔진)은 「실시간은 Apple Speech 먼저, Cohere Nano는 음성 메모 변환 단계에서 비교」를 추천으로 대표께 물었다. 3번(FluidAudio)은 그 비교 뒤로 미루는 안이다.
- 추가(2026-12-08 22:26 KST): 대표 결정(결정 카드) — 2번은 **(C) 둘 다 넣고 설정에서 고르기**, 3번 FluidAudio 패키지 추가도 그 선택에 포함해 승인. 구현 순서: 엔진 경계 + Apple Speech → Cohere Nano(FluidAudio) → 설정 항목.
- 정정(2026-12-08 22:35 KST): 지시서 1절 「전사 경로가 없다」는 사실과 다르다. `TaptionPlan/UI/MapHomeScreenRecording.swift`의 `MapHomeDictation`이 `SFSpeechRecognizer`(기기 안 인식 강제, 힌트 주입)로 실시간 받아쓰기를 이미 하고, AI 대화창·미니 채팅·메모 입력 세 곳에서 쓴다(`Info.plist`에 음성 인식 권한 문구도 있음, VOI1126A01). 1절의 검색은 `Speech`라는 **파일 이름**만 봐서 놓친 것으로 보인다. 그래서 대표 결정에서 남는 일은 Cohere Nano를 둘째 엔진으로 더하는 것뿐이고, 전제가 바뀌어 대표께 다시 물었다. FluidAudio는 아직 추가하지 않았다.
- 추가(2026-12-08 22:45 KST): 정정을 알린 뒤 대표 결정(결정 카드) — **「그래도 Cohere Nano 더하기」**. FluidAudio 0.18.6을 앱 target에 고정해 붙이고 둘째 엔진·설정·모델 내려받기를 구현했다(`test.md` CTR1208A02, `docs/LIVE_DICTATION_PLAN.md` 0-1절). 실기기 확인(모델 받기·한국어 품질·속도)이 남아 이 문서는 blocked로 둔다.
- 추가(2026-12-08 23:35 KST): 맥 확인(커밋 1909c64) — Debug 빌드 통과, 시험 190건 중 통과 185·실패 0·건너뜀 5(이번 변경과 무관), GitHub CI 통과. 앱 크기(시뮬레이터 Debug) 약 485MB → 약 529MB(+약 44MB, Release는 재지 않음). 확인 안 함: 실기기에서 모델 내려받기·한국어 품질·속도·발열. 그래서 blocked 유지.
