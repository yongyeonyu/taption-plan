---
id: 20261208-0935-cloudflare-agents-runtime
created_at: 2026-12-08T09:35:00+09:00
status: pending
title: 중계 Worker에 Cloudflare Agents SDK 실행층 추가(여행·자유대화만 세션으로)
from: 비야
request_id: AGT1208A01
basis: 대표 직접 지시(2026-12-08 출근길 통화 "보키 플랜 브릿지에 개발로 올려놔"), 후보 조사는 비야 조사(2026-12-08)
---

## 배경

- 지금 중계 Worker(`server/trip-relay`)는 `/ai/command`에서 단발 LLM 호출과 태스크 큐만 처리한다. 여러 단계를 스스로 끝내는 루프와, 그 진행 상태를 들고 있는 그릇이 없다.
- Cloudflare Agents SDK를 기존 Worker 안에 얹으면 Durable Object 하나로 ① 계획→도구 호출→재시도 루프 ② 대화·작업 상태 보관 ③ 재개를 얻는다. 새 고정비 0원(Workers·DO 무료 한도), 기존 키 재사용, 앱 수정 최소.
- 조사 근거: 2026-12-08 후보 17개 비교 문서(실행 플랫폼·MCP·워크플로·한국어·음성). 이 지시서는 그중 실행층 1개만 다룬다.

## 할 일

1. `server/trip-relay`에 `agents` 패키지를 추가하고, 공식 "Add to an existing project" 경로(`Lifecycle.install(this)`)로 기존 Worker에 붙인다.
2. Durable Object 클래스 1개(가칭 `AgentSession`). 저장소는 SQLite 백엔드로 한다 — 무료 플랜은 SQLite 백엔드만 허용된다. wrangler 마이그레이션에 새 클래스를 등록한다.
3. `/ai/command` 라우팅 규칙은 그대로 둔다. 요청 종류 분류에서 **server로 가는 것 중 여행 계획·자유 대화만** Agent 세션으로 넘기고, 정형 요청(지출·메모·일정·분류·짧은 요약·파싱)은 지금 경로 그대로 둔다. 실패를 이유로 다른 길로 승격하는 동작은 만들지 않는다.
4. 세션 안에서 쓸 도구 3개: ① D1 하루 기록 조회 ② 도시 팩 검색(기존 Algolia 경로 재사용) ③ 일정 초안 생성. 도구 실패는 재시도 1회, 그래도 실패하면 부분 결과와 실패 사유를 앱에 그대로 돌려준다(조용한 대체·빈 응답 금지).
5. 경계를 정한다 — 세션·대화 상태는 DO, 기록·영구 데이터는 D1. DO 저장소에 사용자 기록 원문을 복제해 두지 않는다.
6. 앱 쪽 계약은 깨지 않는다. 기존 응답 형식을 유지하고 세션 이어가기용 식별자만 추가한다(없으면 새 세션).

## 확인 기준

- 서버 시험 통과(기존 테스트 포함). 새 라우팅과 세션 재개에 단위 시험을 추가한다.
- 스테이징에서 "이번 주말 여행 정리해줘" 한 요청에 D1 조회 → 도시 팩 검색 → 일정 3개 초안이 한 번에 돌고, 같은 세션으로 다시 물으면 앞 대화를 이어받는다.
- 같은 요청을 두 번 보냈을 때 같은 세션이 중복 생성되지 않는다.
- 무료 한도 계산을 문서에 남긴다(요청 수·DO 요청·GB-s 기준 추정과 여유).

## 하지 말 것

- 모델 교체 금지. 지금 쓰는 제공자 그대로 둔다. Solar 등 다른 모델 검토는 별도 결정 대기 중이다.
- Gemini 연결 추가 금지(대표 결정: 제외).
- 프롬프트·응답을 저장·학습하는 부가 서비스나 텔레메트리를 붙이지 않는다.
- 유료 플랜 전환·새 과금 금지. DO는 무료 한도 안에서만 설계한다.
- 프로덕션 배포 금지 — 구현·시험·커밋까지. 배포는 대표 지시 뒤에 한다.
- 앱 UI 변경 금지.

## 참고

- Cloudflare 공식: Agents 개요, Add to an existing project, Model Context Protocol, Durable Objects 가격(Free는 SQLite).
- 기존 `/mcp` 엔드포인트와 역할이 겹치지 않게 "세션 상태=DO, 기록=D1"로 경계를 문서에 적는다.
- 앱 쪽 라우팅 근거: `Packages/TaptionAssistant/Sources/TaptionAssistantKit/AssistantRequestRoute.swift`.
