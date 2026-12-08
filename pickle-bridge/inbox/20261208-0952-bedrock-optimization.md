---
id: 20261208-0952-bedrock-optimization
created_at: 2026-12-08T09:52:00+09:00
status: blocked
title: Bedrock 안에서 품질·속도 올리기 — 0원 개선(프롬프트·toolConfig) 먼저, 모델 교체는 대표 결정 뒤
from: 비야
request_id: BRK1208A01
basis: 대표 직접 지시(2026-12-08 출근길 통화 "브릿지에 올려 놔, 나중에 클로드 코드랑 확인해 볼게"), 조사는 비야(2026-12-08 09:50)
---

## 배경 — 왜 Bedrock을 떠나지 않는가

대표 지시: "배드락을 더 고도화할 수 있는 방법을 찾는 게 나을 것 같은데." 조사 결과 지금 크레딧이면 Bedrock을 떠날 이유가 없다. Solar Pro 4 프로모($0.15/$0.60)는 요청당 약 0.79원으로, Bedrock 안의 Claude Haiku 5.5(0.59원)보다 **비싸다**. 게다가 우리 Bedrock 1,000$ 크레딧은 지금 사실상 0원이다. 그래서 이 지시서는 **① 모델을 바꾸지 않고 얻는 개선**과 **② 등급 교체 후보의 검증(A/B)** 두 가지를 다룬다. 기본 모델을 실제로 바꾸는 일은 대표 결정 뒤에 한다.

### 단가·성능 표 (2026-12-08 실측, us-east-1 표준, 100만 토큰당 USD / 요청당은 입력 2,000·출력 500 가정)

| 모델 | Bedrock 모델 ID | 입력 | 출력 | 요청당 | 1,000$로 | 한국어 LMArena | 크레딧 | 비고 |
|---|---|---|---|---|---|---|---|---|
| **Nova Lite (현행)** | `us.amazon.nova-lite-v1:0` | 0.06 | 0.24 | **0.32원** | 약 417만 | 1153 | O(직접 과금) | 서울 인리전 있음(+18%) |
| **Nova 2 Lite** | `us.amazon.nova-2-lite-v1:0` (서울은 `global.`만) | 0.30 | 2.50 | **2.43원** | 약 54만 | **1279** | O | 추론 토큰이 출력으로 과금돼 8배 |
| Nova Pro 1.0 | `us.amazon.nova-pro-v1:0` | 0.80 | 3.20 | 4.20원 | 약 31만 | 1203 | O | 구세대. Nova 2 Lite보다 비싸고 한국어도 낮음 — 후보 제외 |
| **Claude Haiku 5.5** | `global.anthropic.claude-haiku-5-5` | 0.10 | 0.50 | **0.59원** | 약 222만 | **1368** | **조건부(3P)** | 100k 초과 프롬프트는 5배 |
| Claude Sonnet 5.5 | `global.anthropic.claude-sonnet-5-5` | 2.00 | 10.00 | 11.81원 | 약 11만 | `미확인` | 조건부 | 장문 계획 전용 |
| (참고) Nova Micro | `amazon.nova-micro-v1:0` | 0.035 | 0.14 | 0.18원 | 약 714만 | 1150 | O | 의도 분류기 전용 |

- **Claude는 크레딧 경로가 다르다**: Nova는 AWS 직접 과금, Claude는 AWS Marketplace 3P(`Bedrock 3P Model Spend`, Haiku 5.5 제품 ID `prod-6cyn7tgqazjhu`)로 청구된다. 일반 프로모 크레딧은 Marketplace 제외지만 **AWS Activate 약관 §1.2가 3P 모델만 예외 허용**한다. 우리 1,000$가 Activate Founders인지는 콘솔 `Billing → Credits → Applicable products`에서만 확인된다.
- 1,000$ 소진 후 월 비용(4명×30회/일=3,600회 가정): Nova Lite 약 1,130원, Haiku 5.5 약 2,130원, Nova 2 Lite 약 8,740원.
- 단가는 AWS Price List API 원본(publication 2026-12-03/04)에서 읽었다. 만료일·Applicable products·Nova 2 Lite의 서울 인리전 실제 호출·Claude 공식 한국어 벤치는 `미확인`으로 남긴다.

## 할 일

### 1단계 — 결정이 필요 없는 0원 개선 (지금 바로)
1. **프롬프트 재배열**: `/ai/command` 조립부에서 변하지 않는 부분(역할·출력 형식·규칙)을 앞에, 사용자 가변부(오늘 기록·발화)를 뒤에 둔다. Nova는 암묵 프롬프트 캐싱이 무료이고 캐시 읽기에도 과금하지 않으므로, 고정부가 앞이면 그대로 이득이다. 실제 프롬프트 문자열에는 개인정보가 들어가므로 로그에 남기지 않는다(기존 원칙 유지).
2. **JSON 출력 강제**: 지금 문자열 파싱에 기대는 경로를 `Converse` API `toolConfig`(또는 structured output 지원 시 그쪽)로 바꾸고, 파싱 실패는 **1회만** 재시도 후 실패 사유를 그대로 앱에 돌려준다. 빈 응답·조용한 대체 금지.
3. **계산은 코드가**: "기록 없음", "오늘 합계", "몇 건"처럼 DB로 답이 정해지는 값은 모델에 맡기지 않고 서버가 계산해 문장으로 주입한다. 할루시네이션과 토큰을 같이 줄인다.
4. 세 항목 모두 기존 서버 시험에 단위 시험을 붙인다(프롬프트 순서 고정, toolConfig 스키마 검증, 계산 주입 값).

### 2-step — A/B 하네스 (반나절, 비용 $0.15 미만)
5. **합성 컨텍스트 20문항** 세트를 만든다. 문항 유형: ① 단순 지출 입력 ② 일정 추가·수정 ③ 오분류 교정 ④ "오늘 합계" 같은 계산 ⑤ 기록 검색 ⑥ 여행 코스 3일 ⑦ 모호한 가게명 되묻기 ⑧ 기록 없음 처리. 컨텍스트는 **가짜 사용자·가짜 동네 이름·가짜 좌표**만 쓴다(공개 저장소·개인정보 규칙).
6. 같은 프롬프트로 4모델(Nova Lite 현행 / Nova 2 Lite / Claude Haiku 5.5 / Nova Lite 서울)을 돌려 결과를 `docs/` 또는 `test.md`에 남긴다. 채점 항목: 정확성·한국어 자연스러움·형식 준수(JSON 파싱 성공)·지연(ms)·토큰. **점수는 사람이 매기고, 모델이 자기 답을 채점하게 하지 않는다.**
7. 결과 표와 함께 "교체 시 어떤 상수가 바뀌는지"(모델 ID env·프롬프트)를 한 문서에 정리한다.

## 확인 기준
- 1단계 변경으로 기존 서버 시험 전부 통과 + 새 단위 시험 통과. 실제 응답 3개(지출·일정·합계)를 전후 비교한 캡처 또는 로그(개인정보 제거판)를 `done/` 회신에 첨부.
- A/B 표가 20문항×4모델로 다 채워지고, 어떤 모델이 어떤 유형에서 이겼는지 한 줄로 읽혀야 한다.
- 지연은 3회 중 중앙값으로 적는다(1회 측정 금지).

## 하지 말 것
- **기본 모델을 바꾸지 않는다.** env 상수 교체도 대표 결정 뒤에 한다. 이 지시서는 개선과 측정까지만.
- Claude를 기본으로 올리기 전에 크레딧 Applicable products 확인을 건너뛰지 않는다. 확인 없이 "0원"이라 쓰지 않는다.
- Solar Pro 4 contributor(70% 할인·학습 수집) 같은 데이터 수집 모델 금지. Gemini 연결 금지(대표 결정: 제외).
- 서울 인리전 전환을 임의로 하지 않는다 — Nova Lite만 가능하고 단가가 18% 오르며, 데이터 보관 위치 결정이 먼저다.
- 프롬프트·응답·사용자 기록을 저장하거나 학습하는 부가 서비스 금지. 프로덕션 배포 금지.
- 크레딧 만료일·Applicable products를 짐작으로 채우지 않는다. 못 읽으면 `미확인`으로 남긴다.

## 참고
- 현행 호출 경로: `server/trip-relay/src/ai-models.js`, `ai-gateway.js`, `ai-providers/bedrock.js`, `ai-pricing.js`, `api-limits.js`.
- 앱 쪽 라우팅: `Packages/TaptionAssistant/Sources/TaptionAssistantKit/AssistantRequestRoute.swift`.
- 같은 저장소 `inbox/20261208-0935-cloudflare-agents-runtime.md`(실행층 지시서)와 파일이 겹치지 않게 한다. 그 지시서는 Worker 구조을, 이 지시서는 프롬프트·모델 계층을 다룬다.
- 12-08 조사 원본: `bedrock-optimization-2026-12-08.md`(단가·출처·A/B 절차 전체), `ab-prompts-2026-12-08.md`, `ab-score-sheet-2026-12-08.csv`, `pricing-evidence-2026-12-08.csv` — 비야가 갖고 있으니 필요하면 달라고 하면 전달한다.

## 클로드 코드 회신

- 처리: 일부 (0원 개선과 A/B 도구 끝, 실제 호출 비교가 남음)
- 요청 ID: BRK1208A01
- 시작·끝: 2026-12-08 10:10 ~ 10:55 KST
- 커밋: `1cef348`
- 세션: 클라우드 세션(메인 개발 세션 아님). 브랜치 `claude/project-thread-3aihcl`, main 병합은 메인 세션 몫. 대표 지시 2026-12-08 「처리해」.
- 바꾼 파일: `server/trip-relay/src/ai-gateway.js`, `scripts/ab-bedrock.mjs`(새 파일), `docs/BEDROCK_AB.md`(새 파일), `test/bedrock-optimize.test.mjs`, `test.md`
- 한 일: ① 서버가 계산한 값(`computedFacts`)을 프롬프트 마지막 줄 「Server facts」로 넣어 모델이 셈을 다시 하지 않게 함 ② 도구를 부르지 않은 응답은 1회만 다시 시도하고, 그래도 없으면 `ai_no_reply`에 `reason`(`no_tool_call`·`truncated`)과 `retried`를 붙임 ③ A/B 하네스(질문 20개 × 모델 4개 × 3회, 지연은 중앙값, 채점은 사람이). 기본 모델·env 상수는 바꾸지 않았다.
- 검증: 클라우드 node 22에서 `npm test` 통과(지금 576건·실패 0, 새 시험 6건). 하네스는 `--dry-run`만(호출 0회).
- 확인 안 함: 실제 Bedrock 호출(전후 응답 3개 비교, A/B 표 20×4), 서울 인리전 모델 ID(하네스의 `MODELS.seoul`은 미확인 값), 크레딧 적용 상품·만료일.
- 하지 않은 것: `/ai/converse`의 도구 강제(실측 뒤에 정함), 모델 교체, 배포.
- 남은 것(대표 몫): AWS 자격 증명이 있는 곳에서 `node scripts/ab-bedrock.mjs` 실행(호출 약 240회, 크레딧 사용) → 표를 보고 모델 교체 여부 결정.
- 물음: A/B 실제 실행을 누가 할지 정해 주세요. (추천) 맥 메인 세션이 대표 지시로 1회 실행하고 표를 `docs/BEDROCK_AB.md`에 붙인다.
- 추가(2026-12-08 13:26 KST): 대표가 실행을 승인했으나 맥에 AWS 자격 증명이 없어 실제 호출 0회. `--dry-run`으로 240회(20×4×3)만 확인. 키가 있는 곳에서 환경 변수로 넣어 실행해야 한다(대표 몫).
