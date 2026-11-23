# 남은 작업·실기기 확인·검증 기록

요청의 상태와 근거는 이 파일 하나에 있습니다. 요청 ID로 `rg -n -C 3 '<ID>' test.md`처럼 필요한 줄만 읽습니다.

- `## 남은 작업`: 열린 요청의 색인(영역별 한 줄)과 `### 요청 상세`(원인·해결·검증 기준·상태·대표 결정).
- `## 실기기 확인 목록`: 기기별로 손으로 볼 것과 결과 칸.
- `## 검증 기록`: 실행한 검증의 근거(최신이 위). 2026-11-14 이전에 닫힌 요청의 기록은 [test_ARCHIVE.md](test_ARCHIVE.md).

새 요청은 구현 전에 `## 남은 작업`의 영역에 한 줄, `### 요청 상세`에 원인·해결·검증 기준을 적습니다. 검증 기준을 채우면 그 줄과 상세를 지우고 `## 검증 기록` 맨 위에 결과 절을 씁니다(자세한 것은 `AGENTS.md` 「요청 기록」). 2026-11-18(DOC1118A01)에 `temp.md`의 열린 요청을 이 파일로 합쳤습니다.

## 남은 작업

열린 요청의 색인입니다. 한 줄은 「ID · 남은 것 · 막힌 이유 · 근거」입니다. 근거를 따로 적지 않은 줄은 같은 ID의 `### 요청 상세`와 `## 검증 기록`을 보면 됩니다. 원인·해결·검증 기준·대표 결정의 원문은 `### 요청 상세`(2026-11-18에 `temp.md`에서 그대로 옮김)에 있습니다. 상태 줄과 상세가 어긋나면 상세와 지금 코드·Git이 맞습니다.

막힌 이유의 표기: **대표 결정**(객관식으로 물을 것) · **대표 몫**(키·비밀값·서버 배포·계정 설정처럼 대표만 할 수 있는 것) · **실기기**(`## 실기기 확인 목록`에 손 순서가 있음) · **승인**(Apple·외부 기관) · **코드**(지금 할 수 있음) · **자료**(실제 기록이 쌓여야 함).

### AI·PCC

- PRO1123A01 · Pro 원타임 구매 켜기(대표 결정 2026-11-23 「지금 등록」, A안): 앱은 잠그지 않고(`gatesAppAccess = false`, 예전 14일 체험 화면 숨김) Pro는 서버 AI 월 100회·외부 에이전트 여러 개를 연다. 구매·복원·앱을 켤 때 StoreKit 2 서명 거래를 `POST /ai/plan/app-store`로 보내면 서버가 Apple Root CA G3 사슬·Apple 표시 OID·ES256 서명·묶음 ID·상품 ID를 직접 확인해 `plan = pro, plan_source = app_store`(환불이면 App Store로 켠 Pro만 끔). 코드·시험 완료. 남은 것: App Store Connect에 비소모성 상품 `com.taption.plan.pro` 등록·가격·유료 앱 계약·심사 스크린샷, 앱 개인정보 라벨에 「구매 내역」 확인, TestFlight 샌드박스 구매로 실기기 확인 · 대표 몫, 실기기
- TOL1123A01 · 출근 통행료 누락(브리지 분석): 개방식 본선 요금이 0건이고 출발 이름이 없으면 아무것도 넣지 않던 것을 고침. 카카오는 영업소를 지난 이름 없는 이동도 묻고, 그래도 못 넣으면 「확인 필요」에 0원(같은 영업소로 확인한 금액이 있으면 그 금액)으로 올림. 이동마다 `ledger_toll_gate_checked` 진단(영업소 수·지난 수·가장 가까운 거리 10m 단위·결말, 좌표 없음). 코드·시험 완료. 남은 것: 다음 출근길에 「확인 필요」에 뜨는지 · 실기기
- AIG1122A01 · 복희 AI 2단계 구조(설계서 `pickle-bridge/inbox/20261122-0030-bokki-ai-two-tier-architecture.md`, 5단계): Step 1(D1 0004·쿼터·잠금)·Step 2(`POST /ai/command`)·Step 3(하단 바 AI 단추·미니 채팅·기기 안 받아쓰기 침묵 자동 전송·메모 단추 제거)·Step 4(상단 통합 검색 내 기록 칸·AI에게 물어보기·첫 사용 동의·오프라인 복귀 배치) ·Step 5(학습 기록 봉인 저장·오답 노트 `/ai/feedback`·가맹점 규칙 `/ai/rules`·적극도 레버·운영 페이지 [AI 현황 · 학습]·야간 학습 스크립트) 코드·시험 완료. `PRIVACY.md` 서버 AI 줄은 대표 확정(2026-11-22). 서버 배포는 Step 5까지 끝나고 한 번에(대표 결정 2026-11-22). 서버 배포 완료(2026-11-22, D1 0004 적용·`/ai/*` 401 확인·`AI_LEARNING_KEY` 서버와 이 맥 키 저장소에 같은 값). 리뷰 수정 1~10번 반영 후 재배포(2026-11-23, 서버 버전 `30465253`, TestFlight 365). 서버 AI 모델 키는 Bedrock(`AWS_ACCESS_KEY_ID`·`AWS_SECRET_ACCESS_KEY`, 기본 지역·모델)로 확인 완료, TourAPI는 `TAGO_SERVICE_KEY`로 대체 동작 확인(운영 점검 `GET /ai/admin/ping`, AIG1123A01, 서버 버전 `5ec06f25`, 2026-11-23). 남은 것: 앱 쪽 학습 연결 완료(미니 채팅 [수정] 뒤 분류가 바뀐 지출만 학습 동의한 때 `/ai/feedback`, 승인 규칙 `/ai/rules`를 하루 한 번 받아 가계부 1단 분류 맨 뒤에), 아이폰 11 Pro에서 미니 채팅·말하기·길게 누르기 확인 · 대표 몫(배포·키), 실기기 · 대표 지시 2026-11-22
- AI1121A01 · 앱 안 AI 대화(AWS Bedrock, `POST /ai/converse` + 앱 「AI와 대화로 계획하기」): 서버·앱 코드와 시험 완료(미커밋). 남은 것: 대표가 AWS 키 발급·관리 페이지에 비밀값 4개 등록 → 서버 배포(대표 승인) → 아이폰 11 Pro 확인. 막힌 이유: 배포·키는 대표 몫 · 근거 아래 상세
- RTA1120A02 · 앱 전면 실시간 소켓(중계 Durable Object `RealtimeRoom` + 앱 `AssistantRealtime`): 코드·시험 완료, **서버 배포는 대표 확인 대기**(migration `v3-realtime-room`은 되돌릴 수 없음). 남은 것: 배포, 실기기 반영 초·배터리·백그라운드 0건, 대시보드 요금 숫자 · 대표 몫, 실기기 · 대표 직접 지시 2026-11-20
- RTA1120A01 · 앱 전면 실시간 반영(끔/3초/1초, 기본 3초): 폴링 구현·시험 완료. 남은 것: 아이폰 11 Pro 실측(반영 초·배터리·데이터·백그라운드 0건), 푸시 1순위화·WebSocket은 서버 승인 대기(RTA1120A02) · 실기기, 대표 몫 · 대표 직접 지시 2026-11-20
- MUS1120A01 · AI 연결에 Muse(Meta, 연결 키 + MCP) 공식 제공자 추가. MUS1120A02(같은 날 정정): 한국 스토어 조회가 0이라 `appStoreID` nil(받기 단추 없음), Muse에는 「MCP 서버 추가」 화면이 없어 안내·단계를 「채팅에 붙여 넣고 맞춤 커넥터 요청 + 키는 보안 입력창」으로 · 실기기(Muse 웹/앱 채팅으로 커넥터 만들어지는지), 한국 스토어 조회가 1이 되면 ID 넣기 · 대표 지시 2026-11-20
- KEY1120A01 · AI 연결 화면에서 「권한과 기간」(기록 수정 허용·사용 기간)을 아래 따로 둔 칸에서 빼 「단계별 연결」의 키 만들기 단계 안으로 옮기고, 아래 메뉴의 「권한과 기간」 칸과 「새 키로 다시 만들기」를 지움(다시 하면 새 키 발급). 연결 키를 쓰는 모든 AI(피클·Cue·Muse·Gemini·기타·ChatGPT)에 같게 적용, 직접 등록 안내 글도 새 흐름으로 · 실기기(아이폰 11 Pro) · 대표 지시 2026-11-20
- MUS1120A03 · Muse 연결을 Muse 전용 흐름으로 고침: 「MCP 주소 복사」 단계를 없애고 키 없는 `museSetupText`(뽀끼 플랜 커스텀 커넥터 요청문)를 복사, 키·키 포함 주소는 채팅에 넣지 않고 Muse 보안 입력으로만, 단계마다 화면 사진 자리와 캡션(1단계 앱 화면은 아직 촬영 전) · 실기기(Muse 채팅·보안 입력·연결 완료 화면 촬영 포함) · 대표 지시 2026-11-20
- MUS1120A04 · Muse 보안 키 입력 5단계: `museSetupText` 뒤에 API 안내를 붙이되 키 자리는 `<connection key>`뿐, 문구에 「키를 채팅에 적지 말고 보안 입력 화면을 보여 줘」, 키 복사 단추 옆 안내 문구, 5단계(키 만들기·설정 안내 복사·채팅에 붙여 넣기·보안 입력에 키·연결 확인), 시즌 팩이 시험을 흔들던 2건 고침 · 실기기(5장 촬영) · 대표 지시 2026-11-20
- NTR1119A01 · 서버 `notification_review` 일 종류 추가(앱이 가계부로 읽지 않은 일반 알림을 AI가 일정·메모로 처리) · 대표 몫(서버 배포 `npx wrangler deploy`) · 앱 쪽 업로드는 별도 ID(메인 세션)
- PCC1118A01 · PCC는 entitlement 승인 전까지 꺼 둠(`AppleModelEnvironment.isPrivateCloudComputeEnabled = false`). 승인 뒤 entitlement 넣기·스위치 켜기·`PRIVACY.md` 한 줄(초안: 메모 다듬기 등 일부 글은 Apple Private Cloud Compute에서 처리될 수 있고, 좌표가 든 글은 보내지 않으며, Apple은 처리 뒤 보관하지 않음)을 **같은 커밋**에 넣고 지원 기기에서 확인. 지출·일정 초안·하루 요약은 라우터에 아직 잇지 않음 · 승인(PCC entitlement), 대표 몫(Apple Small Business Program 가입 신청함 — 접수되면 대표가 알려 줌), 코드(초안·요약 연결) · `docs/APPLE_FOUNDATION_MODELS.md`
- CRV1118A01 후속 ① · 메모 저장 상한(`TaptionPlanMemoRecord.maximumTextLength` 1,000자)이 다듬기 상한(기기 1,500 / PCC 12,000)보다 작아, 1,500자 넘는 메모를 연결된 AI로 넘기는 길은 저장되지 않음 · 대표 결정(상한을 어떻게 맞출지)
- CRV1118A01 후속 ② · 사용자가 직접 「연결된 AI에게 맡기기」를 고르면 좌표가 든 메모도 중계로 감(예전 동작) · 대표 결정(막을지)
- AIF1118A01 · 합친 main에서 다시 확인, 남은 낮음 항목(`setTripItemPhoto` tripId·하루 카드 시간 창·DateFormatter 시간대·말풍선 파일 크기·올리기 Task)은 다음 묶음. 서버 변경은 DEP1118A01(버전 `6b3ff5b8`)로 배포됨 · 코드
- AIX1114A01·RMN1114A25·PKG1114A10·PKG1114A19 · AI 코드 패키지 이동의 나머지(`docs/AI_RELAY_PLAN.md` 「P4의 남은 순서」), P13(옛 KV 일 코드·옛 별칭·옛 키 제거)은 옛 빌드가 쓰는 경로라 나중에. 대표가 할 것: P9 전 줄 수 기준선 승인, 6묶음 전 앱 잠금·전부 지우기 다시 결정 · 코드, 대표 결정 · `docs/AI_RELAY_PLAN.md`
- RMN1114A24 · 묵은 코드 일: LOC1104A01(GPS 끊김 표시 시험)·LAG1107A01(시작 직후 예상 경로 중복)·SHL1111A01(Siri 호출 문장 12개 언어)·REV1107A02(가로 화면 시뮬레이터 확인), 패키지에서 번역 조회 시험 · 코드
- PSH1114A06·PSH1114A12 · 푸시 전체. 권한 항목(`aps-environment`)은 빠져 있음 · 대표 몫(App ID에 Push Notifications, APNs 키와 서버 비밀값 `APNS_KEY_P8`·`APNS_KEY_ID`·`APNS_TEAM_ID`), 그 뒤 코드(권한 항목 되살리기)·실기기
- ACX1112A01 · 「확인 필요」 넣기·버리기와 예산 정하기를 기본으로 꺼 둘지, 받은 문자 원문을 어느 공유 수준부터 올릴지, 여행 모드·급여용 모델 API를 만들지 · 대표 결정
- SET1110A01 · 여행 프롬프트(피클 자동 연동)에 든 키도 짧은 1회용 주소로 바꿀지 · 대표 결정
- ACT1114A09·RMN1114A22 · 화면 함수가 없어 뺐던 동작 4개는 RMN1114A22에서 더함. 서버 값 목록(하루 카드 항목·알림 종류)은 앱 것을 옮겨 적어 앱에 값이 늘면 따로 고쳐야 함 · 실기기
- AI 연결 실기기 왕복이 남은 요청(코드·서버 배포 끝, 기기에서 실제 AI로 확인만 남음): ACL1112A01·ACA1112A01·ACB1112A01·ACC1112A01·ACD1112A01·ASK1112A01·AIC1112A01·TBG1112A01·HND1112A01·LPR1112B01·TDL1112A01·PAY1112A01·PAY1112A02·AIL1112A01·VFY1112A01·ASN1112A01·OAC1113A01·AIQ1111A01·PRL1112A01·GDE1111A01·CLD1111A01·GPT1111A01·CUE1110A01·CLD1110A01·MEM1110A02·PIN1110A01·REV1110A06·SEC1110A01·SEC1110A02·SEC1110A03·AIR1110A02·AIR1110A03·AIR1110A04·BUB1110A01·TRP1110A08·ACT1111A01·ACT1114A07·AIP1114A05·AIP1114A08·APV1114A16·ABA1114A15·AIB1114A01·CLM1114A01·AIH1114A01·AIU1114A01·AIW1114A01·AIM1114A01·AIC1114A01·AIG1114A01·AIS1114A01·AIT1114A01·AIK1114A01·AIN1114A01·AID1114A01·KRT1114A01·ASM1115A01·UIF1115A01·INB1114A01·SRL1116A01·AIT1116A01 · 실기기(`## 실기기 확인 목록` 「아이폰 11 Pro」 AI 줄). AIL1112A01은 `AssistantReviewFixTests` 타이밍 의존 시험 원인 확인도 남음(코드)
- SRL1116A01 · 공통 규칙 서버 배포·서명 키 만들기 · 대표 몫(대표 지시 뒤) · `docs/SHARED_RULES_PLAN.md`
- AIT1116A01 · 시뮬레이터 사진, 승차 후보 시험 재실행 확인 · 코드
- DOC1114A21 · `PRIVACY.md`의 새 문단(공개 방침) 확정 · 대표 결정

### 가계부·통행료

- NTR1119A02 · 앱: 가계부가 아닌 알림을 AI 태스크 `notification_review`로 맡기기·앱별 「AI 알림 분석」 스위치 · 코드·시험·번역 끝, 서버 배포(NTR1119A01)와 기기 확인 남음 · 대표 지시(2026-11-19)
- ICN1119A06 · 활동 「공연/영화 관람」 상세분류(티켓 아이콘·화랑·춘향·윤복 장면·일정 제목 규칙) · 코드·시험·번역 끝, 기기 확인 남음 · 대표 지시(2026-11-19)
- ICN1119A05 · 「AI가 한 일」 기록을 최근 한 달만 보관 · 코드·시험 끝 · 대표 지시(2026-11-19)
- ICN1119A04 · 「AI가 한 일」에 기록 지우기 단추 · 코드·시험·번역 끝, 기기 확인 남음 · 대표 스크린샷(2026-11-19)
- ICN1119A03 · 하단 반달을 사진이 펼쳐져 있어도 유지, 펼쳐지면 ﹀로 접기·접으면 ︿로 펼치기 · 코드·빌드 끝, 기기 확인 남음 · 대표 스크린샷(2026-11-19)
- ICN1119A02 · 홈 메모 패널의 지출 합계 줄을 「지출」 탭에서만 보임 · 코드·빌드 끝, 기기 확인 남음 · 대표 스크린샷(2026-11-19)
- ICN1119A01 · 가계부 주유·은행 아이콘 · 코드·시험 끝, 실기기에서 아이콘 확인 남음 · 대표 스크린샷(2026-11-19)
- TGT1119A01 · 길별 통행료 규칙(공항고속도로 2,500원 vs 평소 900원) · 코드·시험 끝, 실기기 확인 남음 · 대표 퇴근 기록(2026-11-18 빌드 350 아이폰 18 원본·로그)
- TGT1118A01·KDR1118A01 · 지난 톨게이트(도로공사)·카카오 길찾기 대비는 서버 배포(버전 `81e89e3e`)와 `EX_API_KEY`까지 끝. 남은 것: ① 실제 고속도로 이동으로 영업소 판정 거리(150m·80m) 맞추기 ② 실제 카카오 응답(`routes[0].summary.fare.toll`) 확인 ③ 카카오 통행료에 할인이 들었는지 확인 ④ 민자 도로를 매일 다니면 매번 「확인 필요」(출발·도착이 같아도 길별 규칙 여러 개 두기) ⑤ 한국어·영어가 아닌 언어로 쓴 통행료 제목을 통행료로 알아보지 못함(`isToll`) · 실기기(실제 운전) ①②③, 코드 ④⑤
- TOL1118A01 · 예전 규칙은 길 모양을 배우기 전 첫 한 번 「확인 필요」로 올라옴, 이틀 넘게 지난 50% 시간대 자동 통행료는 도착 시각으로 맞춤(알려진 제한) · 실기기(실제 운전)
- TOL1112B01·TOL1112A01·TOL1111A01 · 통행료 먼저 넣기·중복 없음·되돌아오는 길 · 실기기(실제 운전)
- TSA1117A02 · 공유 시작 때 자동 기록 지출의 몫 표지. 표지 칸·올리기 조건은 합침(`61039db6`). 대표 결정(2026-11-18): 표지 없는 자동 기록은 몫 칸을 처음에 「나만」으로 보임 — TSA1117A01 쪽에서 이어서 · 코드
- LED1111A02 · 단축어 동작 문구 12개 언어(지금 한국어·영어), 국내 카드 실제 문자 5건 대조, 기기 화면. 교통카드 잔액·택스리펀드·숙소 체크인·해외 구글 지도는 이번 범위 밖 · 코드, 실기기
- NTF1112A01 · 링크를 받는 쪽(아이폰 11)에서 여덟 줄이 꺼진 채 오는지, 아이폰 18에 없는 은행·카드 앱은 그 앱이 깔린 기기에서 링크를 다시 뽑기, 실제 결제 문자·알림으로 들어가는지, AI에 자동화 구성 알리기 · 실기기, 대표 몫
- 가계부·결제 기기 확인이 남은 요청: LDN1114A20·PAS1113A01·TRF1113A01·OCR1112A01·RPA1114A01·RPO1114A01·OCB1114A01·OCF1114A01·DUP1114A01·INT1114A01·PIX1114A01·HLT1114A01·SMS1114A01·INY1114A01·SGI1114A01·LGP1113A01·SCG1115A01 · 실기기
- RDX1114A01·RDF1114A01·RDQ1114A01·RDL1114A01 · 버스·지하철 이름표·노선 고르기·지난 구간 올리기. 지나간 날의 노선 조회는 여전히 돌지 않음 · 실기기, 코드(지난 날 조회)

### 여행·공유

- FLT1119A01 · 여행 모드 항공편(1~5단계 코드·시험 끝, 커밋은 메인에서 푸시). 남은 것: ⑴ 6단계 공유 확장 코드·시험 끝(2026-11-20, 대표 「진행」), 실기기·TestFlight 전에 개발자 계정에 앱 ID `com.taption.plan.share`(App Group `group.com.taption.plan`) 등록 확인 ⑵ 화랑이 말풍선 ⑶ 지구본 환승 공항 작은 점 ⑷ 대표 몫: 공공데이터 키 발급·`wrangler secret put ICN_API_KEY`/`KAC_API_KEY`·배포, 키를 받은 뒤 `scripts/flights-probe.mjs`로 상류 칸 이름 확인 ⑸ 번역 확인·실기기 확인(아래 표) · 실기기, 대표 몫
- TSH1114A26 · 여행 공유 1차. 남은 것: 두 기기(아이폰 11 + 다른 기기)로 실제 WebSocket 왕복·화면 눈 확인. 대표 결정(2026-11-15)으로 「공유 여행의 일정 상태 바꾸기」는 기기 확인 뒤 열기 · 실기기(두 기기) · `docs/TRIP_SHARE_PROTOCOL.md`
- LOC1116S01 · 동행 실시간 위치. 위치정보법 검토·신고 전에는 배포하지 않음(내부 TestFlight는 켜 둔 채 가능, 외부 시험·출시 전 `TripLiveLocationService.isAvailable` 끄기) · 대표 몫(법 검토·신고), 실기기(두 기기) · `docs/TRIP_LIVE_LOCATION_PLAN.md`
- TVM1117A02 · 여행 결함 일곱 고침 끝. 남은 것: 아이폰 11에서 여행 화면 스크롤·재생 헤드 끌기 체감, 지도 접기·손잡이 막대·확대·축소 단추의 넓힌 자리 눈 확인 · 실기기
- TVX1116A01·TVY1116B01·TVZ1116C01 · 여행 A·B·C안. B안은 번역 `extract.py` → `check.py` → `generate.py`가 main에서 남음(합친 뒤 확인), 세 안 모두 대표 기기 눈 확인 · 실기기, 코드(B안 번역 확인)
- TVV1113A01 · 실제 사진이 뜨는지(여행 중·지난 여행), 지도 핀을 큰 사진 동그라미로, 패드·가로 · 실기기, 코드 · `docs/COURSE_FIRST_PLAN.md`
- TVM1111A01·TVB1112A01·TVA1113A01·TVU1113A01·TVQ1112A01·TVR1112A01·TVP1112A01·TVS1112A01·TVW1112A01·TVX1112A01·TVY1112A01·TVZ1112A01·TVD1112A01·TVC1112A01 · 여행 모드 단계 T1~T4의 화면·기기 확인과 남은 코드(TVW1112A01: 위쪽 핀 고양이 가림·빈 시간 막대 숨기기·관광 전용 고양이 그림, TVS1112A01: 여권 잉크 지도 색·인터넷 없을 때 경계 그림, TVR1112A01: 패드에서 찾은 4가지·듀오, TVQ1112A01: 끌어서 옮기기·같은 열 겹침·AI 다시 가져올 때 손 입력 지키기) · 코드, 실기기 · `docs/TRAVEL_MODE_PLAN.md`
- TRP1111A01 · Trip 이식 남은 단위의 결정: 공금(U9, 기존 「공금 없음」), 지갑·가중평균 환율(U10), 환불 연결 · 대표 결정 · `docs/TRIP_PORT_ANALYSIS.md`
- TAU1110A01 · 여행 자동화의 가계부 이후 단계(시차·숙소·택스리펀드·교통카드·귀국 정산) · 코드
- RMN1114A23 · 도착 카드 설정 설명, 붙여넣기 배너와 도착 카드 쌓기, 계획과 실제의 날짜 이동, 카카오 지도 겹쳐 보기 · 코드
- PVR1114A13·ARC1114A14·ARN1114A17·PLB1114A18 · 계획과 실제·도착 카드·꺼진 앱 도착 알림·일반 일정 장소 · 실기기
- 여행 기기 확인이 남은 요청: TFM1114A01·TPB1114A01·WPS1114A01·WPA1114A01·TFP1114A01·TFP1113A01·PSN1114A01·PHX1114A01·PHS1114A01·GPH1114A11·TRP1110A09·TRP1109A01 · 실기기
- PHS1114A01·GPH1114A11 · 꺼진 사진 출처 키(`GOOGLE_PLACES_KEY`·`MAPILLARY_TOKEN`·`TOUR_API_KEY`·`UNSPLASH_ACCESS_KEY`·`PEXELS_API_KEY`) 넣기 · 대표 몫

### 홈·UI

- FLT1120A01 · 국내선 항공편 찾기(스카이스캐너형 화면 B + 서버 시각 필드 A-1) 구현·시험 완료. 남은 것: C(결제 문자→가격·자동 카드)·D(기차·버스·배)·E~I와 서버 배포(대표 승인 확인)·키 등록(`KAC_API_KEY`·`ICN_API_KEY`, 대표 몫) · 실기기, 대표 몫, 코드 · 대표 직접 지시 2026-11-20
- PHG1120A01 · 데이터 보호 진단 업로드를 PostHog로(로그 + 어제·오늘 원본 GPS, 개발자 메일 삭제): 코드·시험·문서 완료. 남은 것: PostHog 키를 `AppSecrets.local.xcconfig`에 넣고 실기기 전송 1회(이벤트 수·가장 큰 이벤트·`app = bokki-plan` 필터), 이력에 남은 옛 키 회전 판단 · 실기기, 대표 몫 · 대표 직접 지시 2026-11-20
- BUB1120A01 · 일정(event) 말풍선은 앱을 켤 때 한 번 먼저(10초, 누르면 즉시) 보이고 시간대 말풍선으로 넘어감. 남은 것: 아이폰 11 Pro에서 켜고 끄며 확인 · 실기기 · 대표 직접 지시 2026-11-20
- CTR1120A01 · 시간 사이드바가 열려 있을 때 집 버튼이 사이드바를 빼지 않고 화면 정가운데로 옮기던 것 → 현재 위치와 같은 「가려지지 않은 지도의 가운데」(`visibleAreaCenter`)로 · 실기기(아이폰 11 Pro 눈 확인) · 대표 지시 2026-11-20
- SEA1119A01 · 시즌 이벤트 팩 프레임워크(`Packages/SeasonPackKit`)와 첫 팩(크리스마스) 진행 중. 남은 것: 아이폰 11 Pro에서 DEBUG 미리보기 눈 확인, R2 업로드·배포(대표 몫), 번역 대기 문구 · 코드, 실기기, 대표 몫 · `docs/SEASON_PACK_PLAN.md`
- ENC1119A01 · 컨디션 에너지 곡선 코드·시험 끝. 남은 것: 아이폰 11 Pro에서 하루 요약 카드 눈 확인, 번역 대기 문구 8건(`generate.py`는 메인 세션 몫), 걸음 수 입력은 엔진만 받고 카드는 넘기지 않음 · 실기기, 대표 몫
- ANN1119A01 · 공지 앱 연동 코드·시험 끝. 남은 것: 대표가 R2 공지를 올린 뒤 아이폰 11 Pro에서 배너·닫기 확인(R2PUB1119A01 업로드가 먼저), 번역 대기 문구 4건(공지·새 공지가 없습니다·이 공지 닫기·자세히 × 12개 언어, `generate.py`는 메인 세션 몫) · 실기기, 대표 몫
- FUL1118A01 · 아이폰 11 Pro 풀 테스트. 실기기 단위 시험·시뮬레이터 단위·UI 시험은 끝. 남은 것: 눈 확인 점검표 17개(아이폰 18 TestFlight로 보기로 함) · 실기기 · `build/validation/FUL1118A01/checklist.md`
- HUX1116A01 · 홈 검토 문서·시안. 대표가 시작할 제안을 고름(제안 1~8은 HUX1116A02~A06으로 진행) · 대표 결정 · `docs/HOME_UX_REVIEW.md`
- HUX1116A02~A06 · 홈 제안 1~8 구현 끝(main 합침 뒤 재시험 통과). 남은 것: 아이폰 11 눈 확인. 아래 메뉴 이름 글자 하한은 짧은 이름 번역이 먼저(HUX1116A02 제한) · 실기기
- TBH1116A01·STY1116A01 · 여행 단추 높이·머리 둥근 단추·전환 효과. 남은 것: 아이폰 11 눈 확인, 공유 초대로 저절로 열릴 때·시트가 떠 있을 때 누름·동작 줄이기 열기 페이드 확인 · 실기기 · `docs/STYLE_UNIFY.md`
- UIR1111A01 · UI 다듬기의 남은 화면: 여행 화면, 하루 요약 화면(집이 등록된 기기에서) · 코드, 실기기
- VEC1111A01 · 다음 TestFlight에서 Live Activity 아이콘·도감 그림 선명도 확인, 랜드마크·집 성장 그림은 같은 방식 미적용 · 실기기
- KMP1114A04·KMP1114A03·KMP1113A01 · 카카오 지도를 다른 지도와 같게(K1~K5). 화면 좌표 단위·회전 방향·경로선 굵기 등 가정은 기기에서만 확인 가능 · 실기기 · `docs/ACCURACY_PLAN.md`
- BGM1115A01 · 재생 음악 10곡 교체 끝. 대표가 귀로 확인(가사 섞임 여부 포함) · 실기기
- 홈·지도 기기 확인이 남은 요청: TDW1114A01·TDC1114A01·TDB1114A01·TDP1113A01·MDF1114A01·MCR1114A01·WTH1114A01·GPV1114A01·HLV1113A01·PLR1112A01·ARC1114A14 · 실기기
- WUI1112A01 · watchOS 시뮬레이터 런타임을 받을지 · 대표 결정
- HOM1111A01 · 성탄절 같은 특별한 날 집 아이콘 화랑이 코스튬 · 대표 「나중에」

### 기록·분류·Watch

- MSC1119B01 · 오분류 표본 「서버로 보내기」(앱 미리보기·확인·전송·비우기)와 맥 집계 스크립트(`classifier-report.mjs`) 코드·시험 끝. 남은 것: 대표가 서버 마이그레이션 0002·`CLASSIFIER_ADMIN_TOKEN`·서버 배포 → 새 앱 빌드 TestFlight → 기기에서 보내기 눈 확인 · 실기기·배포, 대표 몫 · 근거 `server/trip-relay/README.md` 「맥에서 표본 집계」
- MSC1119A01 · 오분류 교정 표본 수집(옵트인·기기 안 저장·내보내기) 코드·시험 끝. 남은 것: 아이폰 11 Pro에서 설정 › 내 데이터 눈 확인, 번역 대기 8문구(`generate.py`는 메인 세션 몫), 서버 전송·모델 학습·배포는 다음 요청(대표 결정) · 실기기, 대표 몫
- WSN1112A01·WSN1112A02·WSN1112A03 · Watch 센서 기록 점검: 하룻밤 잔 뒤 로그 내보내기, 수면 중 집안일 재확인, 도착 지연·덮인 비율, 예전 103.8시간 기록, 임계값 재검토(며칠치 쌓인 뒤) · 실기기(Watch), 자료. 대표 결정 대기: 앱 화면·AI로 나가는 예전 근거의 기기 이름도 가릴지, 평상시 Watch 라벨을 iPhone 행동 엔진에 잇기(「실제 기록 확인 뒤」로 보류)
- HSW1114A01 · 집안일 기준을 높인 숫자는 어림, 실제 기록으로 맞추기 · 자료
- PAY1114A01·SPC1114A01·BCF1114A01·BRV1114A01·BRF1113A01·BSV1113A01·BST1113A01·BRT1113A01·KKP1113A01·MOV1110A01 · 결제 시각으로 머문 곳 확정·카카오 후보·탑승 확인·버스 판정·자동차 오인. 남은 코드: 기록 편집 화면의 후보 고르기(SPC1114A01), 가게 이름을 카카오 장소 검색으로 찾을지(BRF1113A01, 대표 결정), 집 반경 안 가게가 「집」으로 묶이는 문제 · 실기기(실제 이동), 코드, 대표 결정
- ACC1114A01 · 정확도 제안 순서(B1·B3 → C1·C5 → A2~A4 → D) · 대표 결정 · `docs/ACCURACY_PLAN.md`
- DBM1111A01 · 실제 DB 크기 재기 — 아이폰 11 앱 컨테이너에 저장소가 없어 백업을 복원한 뒤 잼 · 대표 결정(복원해도 되는지)
- HMM1101A01·ALG1102A01 · 버스 탄 날 원본으로 버스 판정 재생, 도로 매칭이 실제 자료에서 도는지 · 자료

### 성능·구조

- REL1121A01 · 출시 전 점검(2026-11-21, 읽기 전용 점검 3건): **고친 것** 상단·하단 알림과 계획 도착 카드 전환·접근성, 항공편 시트 목록 스타일·오류 색·스왑 라벨·스켈레톤·공항 코드 폭, 「모든 데이터 삭제」가 PostHog 원본 사본·상태·동의·익명 ID를 지움, 소켓 알림이 갱신과 겹칠 때 버려지지 않음, `resync` 뒤 커서, 연결 해제 뒤 옛 실패 문구, 「박」 판정 · **남은 것(코드)** 가계부 저장 실패 삼킴(`LedgerCore`)·말풍선 파일 읽기 실패 시 덮어쓰기(`AssistantBubble.load`)·`DayStoreV3` 동시 열기 간헐 실패·CI app job 격리 오류·`FlightFare` 소수 금액 반올림·`liveSocket` URLSession 재사용·편집 카운터 짝 어긋남 · **남은 것(UI)** 데이터 보호 카드 패딩·11pt 설명·저장 단추 높이, 여행 모드 고정 높이·흰 카드 배경·9pt 글자, 항공편 시트 글자 토큰화, `.orange/.red` 49곳 일괄, 공지 배너 `Button`화 · **남은 것(성능, 대표 승인 필요)** 지도 위 표지 층 24~30Hz→Core Animation, 첫 읽기 장소 9.5MB, 날짜 전환 끊김, 모달 위 홈 정지(`MapHomeCover` 확장), 사진 썸네일 캐시 한도·iCloud 내려받기 · 코드, 대표 승인 · 점검 보고 2026-11-21
- LAG1120A01 · 시즌 팩 적용 뒤 시작 버벅임: 원인은 눈꽃송이 층(매 프레임 다시 그림), Core Animation으로 옮겨 켬−끔 대기 CPU 차이가 +1,000ms → −100ms. 남은 것: 아이폰 18 Pro Max(120Hz)에서 체감 확인 · 실기기 · `docs/PERFORMANCE_PLAN.md`
- CRV1120A01 · 코드 검토 문서(2026-11-20) P0 16건 중 15건 고침. 남은 것: T-08(대표 결정 대기), S3 Cloudflare 속도 제한 규칙(대표 몫, `server/trip-relay/README.md`), 서버 배포(대표 몫), P1·P2 94여 건 · 코드, 대표 몫
- PRF1117A01 · 설치 직후 콜드 실행 3,000ms 이하(지금 3,422ms). 다음 후보는 첫 읽기 12MB 중 장소 9.5MB. 2026-11-17 대표 결정으로 멈추고 다음 항목으로 · 코드(재개 때) · `docs/PERFORMANCE_PLAN.md`
- PRF1117A02 · 아이폰 11 집 그림 눈 확인, 날짜 40ms 넘는 끊김 3 이하, 긴 날로 재생 다시 재기 · 실기기, 코드
- PRF1116A01·PRF1116A02 · 시간 막대 `drawingGroup` 합치기 끝(지도 끌기 717). 대표 기기 눈 확인 · 실기기
- PRF1101A01·SHT1102A01·CTR1103A02·OPT1102A01 · ProMotion(120Hz) 프레임 측정 — 아이폰 11은 60Hz이고 아이폰 18은 대표가 고를 때만 씀 · 대표 결정(아이폰 18로 잴지)
- RFT1116A01·RFT1116A02 · `MapHomeTimeSidebar`·`AppShellView`는 성능 작업 뒤, 긴 함수 2개(`classify`·`receiveEnvelope`)는 결과 고정 시험을 늘린 뒤. RFT1116A02: 전체 시험을 한 번 더 깨끗이, 「여행 계획 추가」 번역 하나 빠지는 것을 받아들일지, 더 걷을 후보(`MapHomeTripPlanSheet`·`TravelTripSchedule`·`TravelPlanBand`) · 코드, 대표 결정(메인 세션) · `docs/REFACTOR_TOP20.md`
- DPL1024A01 · P2 표 분리·P3 이진 코덱은 재개 조건이 될 때만 · 자료 · `docs/DATA_PIPELINE.md`
- ROADMAP(2026-11-10) · 계획 대비 실제 결산+CSV/엑셀, 뒤 일정 자동 밀기, 애플 캘린더 양방향 — 가계부 다음 후보 · 대표 결정(순서)
- PROPOSALS 「바로」 중 못 한 것 · 배럴 제거(1-1), 정적 캐시 통일(1-5), 그림자·칩 토큰(5-1·5-6), 목록 글자 절제(5-3), 긴 함수 나누기(9-5) · 코드 · `docs/PROPOSALS.md`
- 묵은 코드 일(요청 상세 「코드로 할 일」): LOC1104A01·LAG1107A01·SHL1111A01·REV1107A02·TRP1109A01(전체 시험 결과 줄)·LCH1108A01(`idle_s`·`device_model` 적고 닫기) · 코드

### 배포·운영·출시

- ADM1120A03 · 운영 페이지 「초기화」 탭(공지·팩 카탈로그·기간 되돌리기, 백업·되돌리기) 구현·시험 완료. 남은 것: 실제 서버에서 한 번 실행·되돌리기해 보고 앱이 받는 시간 실측 · 대표 몫(콘솔 실행) · `tools/admin-console/README.md`
- CI(app job) · 기존 `TravelModeView.swift` 978행 `cannot call value of non-function type 'TravelPlanTableModel'`(Xcode 26, actor 격리)로 실패 중 · 대표 지시로 건드리지 않음
- CI(packages job) · `DayStoreV3Tests.testConcurrentColdOpensInitializeOneV3Schema`가 「database is locked」로 간헐 실패(로컬 15번 중 2번) · 코드
- CLS1119A01 · 오분류 표본 서버 엔드포인트 코드·시험 끝(280건 통과). 남은 것: 대표가 D1 마이그레이션 0002 적용·`CLASSIFIER_ADMIN_TOKEN` 비밀값·서버 배포, 앱의 「보내기」 단추와 맥 학습 스크립트는 MSC1119B01에서 만듦(배포·빌드 업로드는 대표 몫) · 대표 몫 · `server/trip-relay/README.md` 「오분류 교정 표본 모으기」
- R2PUB1119A01 · 코드·서버 시험 끝(271건 통과). 남은 것: 대표가 R2 버킷 만들기·`wrangler.local.toml`에 바인딩 추가·서버 배포·첫 공지 `--remote` 업로드. 앱 연동은 후속 요청 · 대표 몫 · `server/trip-relay/README.md` 「공용 공지·정적 데이터」
- D1R1119A01 · 코드·단위 시험 끝. 남은 것: 대표가 터미널에서 D1 만들기·마이그레이션 적용·서버 배포, 이관 끝난 뒤 KV 바인딩 떼기 · 대표 몫(배포) · `server/trip-relay/README.md`
- 출시 전 점검 · `TripLiveLocationService.isAvailable` 끄기(외부 시험·출시 전 반드시), 푸시 권한 항목, PCC 스위치·`PRIVACY.md` 짝 맞추기 · `## 실기기 확인 목록` 「출시 전 점검」
- HST1114A01 · 커밋 기록의 가게·동네 이름을 완전히 지우려면 GitHub 지원 요청, 다른 복제본은 다시 받기 · 대표 몫
- COM1016A01·IAP905G002·IAP907A001 · IAP·판매·심사 제출은 별도 재개 요청 전까지 보류. 개인정보 라벨·해외 대기질 제공자·Watch 동작 센서 iCloud 백업 포함 여부 · 대표 결정
- LNG1104A01 · 앱 스토어 메타데이터 13벌 · 대표 결정(출시 때)
- WEB1103A01 · 회사 사이트 갱신 대표 승인·반영 확인 · 대표 몫
- TFB1104B06 · 지인의 최신 외부 빌드 설치 확인 · 대표 몫
- UIT1110A01·UIT1111A01 · 실기기 UI 시험은 「Timed out while enabling automation mode」로 막혀 대표 결정(2026-11-18)으로 건너뜀 · 대표 결정(다시 시도할지)
- Cloudflare 유료 전환(`KV_DAILY_WRITE_BUDGET`), 번역 사람 검수, 지메일 권한 심사 · 대표 결정

### 대표 결정 대기

위 영역에서 「대표 결정」으로 막힌 것만 모았습니다. 물을 때는 객관식으로, 추천을 첫째에 「(추천)」으로 둡니다.

- CRV1120A01 · T-08 생체 보호 스냅샷(`BiometricProtectedSnapshotStore`) 기능 전체가 화면에 연결돼 있지 않음(`protectCurrentDataWithBiometrics`·`validateBiometricProtectedData`·`refreshBiometricDataProtectionStatus` 모두 호출처 없음). 설정 화면에 연결할지, 기능과 `BiometricDataProtectionStatus`를 지울지 · 대표 결정
- CRV1118A01 ① 메모 저장 상한 1,000자와 다듬기 상한(1,500·12,000)을 어떻게 맞출지 ② 좌표가 든 메모를 사용자가 직접 연결된 AI에게 맡길 때 막을지
- PCC1118A01 승인 뒤 `PRIVACY.md` 문구 확정(초안은 AI·PCC 줄)
- ACX1112A01 세 가지, SET1110A01 피클 키 방식, AIX1114A01 줄 수 기준선·6묶음 전 결정, DOC1114A21 `PRIVACY.md` 새 문단
- TRP1111A01 공금·지갑·환불, ACC1114A01 정확도 제안 순서, BRF1113A01 카카오 장소 검색으로 가게 이름, HUX1116A01 다음 제안
- WSN1112A01 예전 근거의 기기 이름 가리기, WUI1112A01 watchOS 시뮬레이터 런타임, DBM1111A01 아이폰 11에 백업 복원
- PRF1101A01 등 ProMotion 측정에 아이폰 18을 쓸지, RFT1116A02 번역 하나·더 걷을 후보
- COM1016A01 개인정보 라벨·해외 대기질·Watch iCloud, IAP 재개, 앱 스토어 메타데이터, Cloudflare 유료, UI 자동화 다시 시도

### 요청 상세

#### AI1121A01 · 앱 안 AI 대화(AWS Bedrock)
- 원인: 앱 안에서 말·글로 여행·하루 계획을 짜고 일정·메모·가계부를 바로 넣는 AI가 없었다(외부 AI 앱 + 연결 키만 있었음).
- 해결: 서버 `src/bedrock.js`(SDK 없이 Web Crypto SigV4 + Converse), `src/assist.js`(`POST /ai/converse`, 주인 키만, 답 + 확인할 명령 후보, 큐에 넣지 않음, 더하기 6종만, 좌표·카드번호·주민번호 지우기, 하루 호출·토큰 한도 429). 앱 `AssistantConverse`(패키지: 본문·지우기·답 읽기·길 고르기 ① 「메모:」 규칙 → ② 다듬기는 Apple PCC·기기 → ③ 나머지는 Bedrock), `AssistantConverseView`(메모 패널 「AI」 탭 단추, 기기 안 음성 인식, 고른 것만 「반영」, 여행 초안은 여행 가져오기 미리보기로).
- 검증 기준: 서버 시험 전부 통과, 패키지 시험 통과, 앱 Debug 빌드, 아이폰 11 Pro에서 대화 → 제안 → 반영 → 「AI가 한 일」에서 되돌리기.
- 상태: 코드·시험 완료(2026-11-21), 서버 배포·키 등록 전. 비밀값 `AWS_ACCESS_KEY_ID`·`AWS_SECRET_ACCESS_KEY`·`AWS_REGION`·`AWS_BEDROCK_MODEL_ID`.

#### MUS1120A01 · AI 연결에 Muse 공식 제공자
- 원인: 「AI 연결」 목록에 Muse(Muse from Meta, iOS 앱)가 없어 사용자가 Muse에 연결 키·MCP 주소를 넣는 안내를 받을 수 없었다.
- 해결: `AssistantAIProvider.muse`(App Store 6760173601, 무료, 스킴 없음, 연결 키 방식)를 `featured` 끝에 더하고, Cue와 같은 연결 키 섹션(권한·기간·MCP 주소·키 복사·1회용 연결 안내)을 공통화해 Muse에도 쓴다. `museSetupText`는 MCP 우선. 연결 단계 문구는 커넥터/MCP 등록 흐름. 웹 채팅 주소·앱 스킴은 확인되지 않아 넣지 않는다. 피클 항목은 그대로.
- 검증 기준: `AssistantPhase3Tests`(featured·Muse appStoreURL·title·planBadge) 통과, 앱 Debug 빌드 성공, 실기기에서 Muse 앱에 MCP 커넥터를 등록해 읽기 도구가 응답하는지.
- 정정(MUS1120A02, 2026-11-20): `https://itunes.apple.com/kr/lookup?id=6760173601`이 다시 봐도 `resultCount: 0`이라 `appStoreID`는 nil(미국 ID 하드코딩 금지, 시험 `XCTAssertNil(.muse.appStoreURL)`). Muse 앱에는 「MCP 서버 추가」 설정 화면이 없다는 제3자 확인에 따라 안내 글(`museSetupText`: 「원격 MCP 서버 맞춤 커넥터를 만들어 달라고 요청, 키는 보안 자격증명 입력창」)·`keySteps`·연결 단계·붙여 넣기 안내를 고치고 「공식 MCP 설정 화면」이라고 단정하지 않는다. 한국 미출시라 앱이 없으면 웹으로 이용한다고 안내(주소는 확인된 것이 없어 넣지 않음). 바뀐 문구 9개는 12개 언어로 `scripts/l10n/translations`에 넣었고 `check.py` 실패 0, `generate.py`는 메인 세션 몫.
- 상태: 진행 중(2026-11-20).

#### MUS1120A03 · Muse 연결 방식을 Muse 전용으로
- 원인: Muse 단계·「직접 등록」 안내가 Cue 방식(MCP 서버 추가 화면, 서버 주소·인증 칸, 키 포함 주소)을 베껴, Muse 앱에 없는 화면을 가리켰다.
- 해결: `TripRelay.museSetupText(host:language:)`가 키 값 없이 「뽀끼 플랜 연결을 위해 커스텀 커넥터를 만들어 줘…」(영어는 BOKKI Plan) 요청문을 만들고, 키를 만들면 이 글을 복사한다(1회용 주소·키 포함 주소 없음). `keyConnectorSetupText`는 Muse에 nil. 단계는 ① 키 만들기 ② Muse 채팅에 붙여 넣기(안내 다시 복사) ③ 보안 입력에 키 넣기(키 복사) ④ Muse 연결 확인 후 앱에서 확인. 각 단계에 `AssistantGuideShotView`(에셋 `MuseGuide1Key`~`MuseGuide4Done`, 없으면 캡션만 든 빈 칸). 「직접 등록」의 MCP 주소 복사·연결 안내 한 번에 복사는 Muse에서 지우고 「Muse 채팅에 붙여 넣을 안내 복사」와 키 복사만 둔다. 새 문구 15개를 12개 언어로 옮겼다(`check.py` 실패 0, `generate.py`는 메인 몫).
- 검증 기준: 앱 단위 시험 통과, 아이폰 11 Pro에서 단계별 확인과 화면 사진 촬영.

#### MUS1120A04 · Muse 보안 키 입력 5단계와 시즌 팩 시험 고정
- 원인: Muse 안내가 키는 뺐지만 API 안내(읽기·쓰기·AI 작업)가 없었고, 키 복사 옆 안내와 5단계 구분이 없었다. 또 오늘이 크리스마스 기간이라 시즌 팩이 켜져 시험 2건(`testDefaultBubblePoolIsStablePerHalfHour`, `testHomeGlyphDrawsEquippedHat`)이 날짜에 흔들렸다.
- 해결: `TripRelay.museSetupText(host:language:scope:expiresAt:)`가 요청문(키는 보안 입력 화면으로 따로, 채팅에 적지 말 것) 뒤에 `assistantSetupText`를 키 자리 `<connection key>`로 붙인다(권한·기간은 만든 키의 것). 키 값·`/mcp/<키>` 주소는 없다. 키를 만들어도 안내는 자동 복사하지 않고 2단계에서 따로 복사한다. 단계: ① 키 만들기 ② 설정 안내 복사(키 없음) ③ Muse 채팅에 붙여 넣기 ④ 보안 입력에 키(키 복사) ⑤ 연결 확인, 사진 에셋 `MuseGuide1Key`·`MuseGuide2Copy`·`MuseGuide3Paste`·`MuseGuide4Secure`·`MuseGuide5Done`. 키 줄 아래에 「키를 복사한 뒤, Muse가 보여주는 보안 입력 화면에 붙여 넣어주세요…」. 시험은 `MapHomeDefaultBubblePool.phrase(..., seasonPhrases:)`에 고정 대사를 넘기고 글리프 시험은 `usesSeasonPack: false`로 날짜·팩 상태에 기대지 않게 했다. 새 문구 14개 12개 언어 번역(`check.py` 실패 0, `generate.py`는 메인 몫).
- 검증 기준: 앱 단위 시험 0 실패, 아이폰 11 Pro 확인 표 MUS1120A04.

#### KEY1120A01 · 연결 키 권한·기간을 키 만들기 단계 안으로
- 원인: 「기록 수정 허용」·「사용 기간」이 단계 카드 아래 「권한과 기간」 칸에 따로 있어, 단계(키 만들기)와 설정이 떨어져 있고 「새 키로 다시 만들기」 단추도 중복이었다.
- 해결: `AssistantGuideSection`이 키 만들기 단계(id `key`)에서 `keyOptions`(권한 토글·기간 선택·설명)를 단추 위에 보이고, `AssistantProviderView`가 Claude(OAuth)를 뺀 모든 키 방식 AI에 넘긴다. 기본값은 Cue·Muse 읽기 전용, 나머지는 예전처럼 기록 수정 허용, 기간 90일. 아래 「권한과 기간」 칸·「새 키로 다시 만들기」·피클/기타/Gemini의 「연결하기」·ChatGPT의 「연결 키 만들기」 단추를 지웠다. 키는 단계별 연결 1단계에서만 만들며 다시 하면 새 키가 만들어지고 옛 키는 끊긴다(`afterPIN`). 직접 등록 안내 글과 단계 설명의 「위에서 권한·기간을 고르고…」 문구를 「위 「단계별 연결」의 키 만들기 단계에서…」로 고쳤고 바뀐 문구 9개는 12개 언어로 번역했다(`check.py` 실패 0, `generate.py`는 메인 몫). Claude의 「연결 주소 만들기」(OAuth 대안)는 그대로 둔다.
- 검증 기준: 앱 단위 시험 통과, 아이폰 11 Pro 실기기 확인 표 KEY1120A01.

#### NTR1119A01 · 서버 notification_review 일 종류
- 원인: 앱이 받은 글 중 가계부로 처리되지 않는 일반 알림(예매·예약·배송)은 서버 일 종류에 없어 AI가 처리할 길이 없었다.
- 해결: `server/trip-relay`의 `TASK_KINDS`·`TASK_PRIORITY`(결제 계열 뒤)에 `notification_review` 추가, MCP `INSTRUCTIONS`·`get_ai_tasks` 설명(공연·영화는 `addSchedule`+`setCalendarTitleDetail` `activity.performanceMovie`, 일시 있는 예약은 일정, 단순 기록은 메모, 광고는 ignored 완료), openapi 설명, `docs/ACTIVITY_RELAY_API.md` 9.1.
- 검증 기준: `npm test` 전체 통과, 업로드 검증·MCP/`GET /tasks`의 kind·context·지침 문구 시험.
- 상태: 코드·단위 시험 끝(검증 기록 참고). 한계: 서버 배포는 대표 몫, 배포 전에는 앱이 올려도 서버가 모르는 종류로 거절한다.

2026-11-18(DOC1118A01)에 `temp.md`에서 내용을 바꾸지 않고 옮겼습니다. 제목 단계만 낮췄고, 「대표 실기기 확인」 목록은 `## 실기기 확인 목록` 「2026-11-11 이전 목록」 표로 옮겼습니다. 요청을 닫을 때는 여기 절과 위 색인 줄을 함께 지우고 결과를 `## 검증 기록`에 남깁니다.

#### 진행 중
- NTR1119A02: 대표 지시(2026-11-19, 「단축어·알림으로 들어오는 텍스트 처리 구조 확장」). 가계부(결제·수입·취소) 흐름(`LedgerCapture`·`LedgerMessageParser`·`LedgerMessageRules`·`PaymentTextCapture.process`)은 그대로, 가계부 글이 아닌 알림(`isPaymentCandidate` 거짓)은 버리지 않고 `PaymentTextCapture.delegateToAI`가 AI 태스크 `notification_review`(text=가려진 알림 글, date=받은 날, context `sourceApp`·`receivedAt`)로 올림(`AITaskQueue.Kind.notificationReview`). 제외: 「넣지 않을 낱말」·무시 규칙·내 계좌 이체(`process`가 먼저 걸러 여기 오지 않음), 광고·인증번호·국제발신·비밀번호·OTP·수신거부(`LedgerMessageParser.isAIReviewCandidate`), 돈이 오간 글(결제 낱말+금액), 8자 미만. `PaymentAlertSources.Source.aiAnalysis`(대표 결정 2026-11-19 객관식: 문자는 결제 문자만, 앱은 사용자가 고른 앱만 → 기본 꺼짐, 문자·메신저 앱은 하드코딩으로 선택 불가(`isMessenger`); 예전 저장값 그대로 읽힘)와 「결제 알림 받기」 앱별 「AI 알림 분석」 토글(메신저는 꺼진 채 잠김, 문자는 안내 글만), `AITaskPanel` 제목·아이콘. 번역 4문구 12개 언어. 서버(`notification_review` 종류·MCP 지침)는 NTR1119A01(에이전트 브랜치 `worktree-agent-ab14491fed65e17fe`, 서버 `npm test` 240건 통과)이며 합치기·배포는 대표 몫. 검증 기준: 관련 단위 시험, 앱 Debug 빌드, 서버 배포 뒤 예매 알림 → AI 태스크 → 일정·메모. 상태: 앱 코드·시험 끝, 서버 배포·기기 확인 전. 제한: 서버 배포 전에는 서버가 모르는 종류라 업로드가 거절됨(큐에 남아 다시 시도), `addSchedule`에 상세분류 `detailId`(대분류.상세, 예 `activity.performanceMovie`)를 더함(대표 결정 2026-11-19): 앱은 그 대분류에 두고 상세 이름을 일정 중분류로 남기며 대분류가 다르면 `unknown_category`로 거절, 서버·MCP 지침도 `detailId`로 안내(옛 앱은 모르는 칸을 무시해 제목 규칙으로 분류됨), 받은 문자함의 결과는 기존 「AI에게 맡김」 표시를 같이 씀.
- ICN1119A06: 대표 지시(2026-11-19). 활동 대분류에 상세분류 `activity.performanceMovie`(「공연/영화 관람」·Show / Movie, behavior `performanceMovie`, `ticket.fill`, `userAdded`)를 더함. 연결: `record-classification.json`, `MapHomeStickmanAction.performanceMovie`(장면·제목·애니메이션 목록), `MapHomeStickmanActionResolver`(제목·behavior 짝), `MapHomeDetailPattern`(무늬), `MapHomeDefaultBubblePool`(휴식 묶음), `HwarangScene.performanceMovie`(6초 한 바퀴: 무대·스크린 빛줄기, 앞 3초 박자에 맞춰 고개 흔들며 앞발 박수, 뒤 3초 발바닥 도장 티켓을 듦, 눈 옆 반짝이·음표; `HwarangPainter`·`HwarangCoat`를 그대로 써 화랑·춘향·윤복 모두 같은 장면), `TaptionCuteIcon`의 `ticket.fill`(통통한 표·양옆 홈·점선·발바닥 도장), 일정 제목 규칙(`CalendarTitleClassification`: 한국어 16개·영어 10개 낱말, 맨 끝 규칙이라 친구·가족·데이트 낱말이 먼저 이김, 집에 있을 때의 자동 판정은 안 씀). 번역 12개 언어 1문구. 검증 기준: 관련 단위 시험, 앱 Debug 빌드, 기기에서 상세분류를 고르면 장면이 나옴. 상태: 코드·시험 끝, 기기 확인 전. 제한: 잠금화면·위젯용 자세 그림(`TaptionHwarangPose`)은 미리 뽑은 자산이 필요해 이번에 추가하지 않음(앱 안 장면만). 영어 「show」「film」 같은 낱말은 일정 제목에서 넓게 잡힘.
- ICN1119A05: 대표 지시(2026-11-19, 「AI가 한 일 목록은 최대 한 달 저장」). `AssistantActionLog`가 `appliedAt` 30일이 지난 기록을 읽을 때 빼고 새로 쓸 때 지움(개수 한도는 200 → 1,000, 한 달 안 기록이 200개를 넘어도 남기려고). 검증 기준: `AssistantMoreActionTests`. 상태: 코드·시험 끝. 제한: 앱을 열지 않으면 파일에서는 안 지워지고 다음에 기록이 늘 때 지워짐(읽을 때는 항상 빠짐).
- ICN1119A04: 대표 요청(2026-11-19, 「AI가 한 일」 스크린샷 「기록 지우기 버튼 추가」). 해결: `AssistantActionLogView` 오른쪽 위에 「기록 지우기」(기록이 있을 때만) → 확인 창(「AI가 한 일 기록을 모두 지울까요?」, 「지운 기록은 되돌리기를 쓸 수 없어요. 이미 반영된 변경은 그대로 남아요.」) → `AssistantActionLog.clear()`(파일 삭제 + 변경 알림, 열려 있는 「AI가 정리한 N건」도 다시 읽음). 새 문구 3개를 12개 언어 번역에 넣음(`extract.py`·`check.py` 실패 0·`generate.py`). 검증 기준: 단위 시험, 기기에서 지우기 → 목록이 비고 이미 반영된 변경은 그대로. 상태: 코드·시험 끝, 기기 확인 전. 제한: 지우면 그 기록의 되돌리기를 쓸 수 없음(확인 창에 적음), 서버의 AI 기록·맡긴 일은 건드리지 않음.
- ICN1119A03: 대표 요청(2026-11-19, 홈 하단 스크린샷 「반달 사진이 열려 있는 경우에도 유지하고 화살표 반대 방향으로 아이콘 표시해서 닫기 동작, 닫은 뒤에는 다시 열기 아이콘 유지」). 원인: 하단 메뉴 위 반달(︿)은 사진링이 접혔을 때만 그려져, 펼치면 반달이 사라지고 접는 길은 지도 누르기·링 안 단추뿐. 해결: `showsPhotoRingTab`이 접힘 조건을 빼고 사진이 있는 날이면 늘 반달을 그림. 펼쳐져 있으면 ﹀(`chevron.down`, 접기), 접혀 있으면 ︿(펼치기), 누르면 `isPhotoRingFolded` 반전. 사진링 그리는 분기는 「접힘」일 때만 비워 둠. 검증 기준: Debug 빌드, 기기에서 펼친 상태에도 반달·﹀, 누르면 접히고 ︿. 상태: 코드·빌드 끝, 기기 확인 전. 제한: 펼친 링과 반달 겹침·하루 요약 띠 위치는 화면으로 못 봄(기기 확인 필요).
- ICN1119A02: 대표 요청(2026-11-19, 홈 메모 패널 스크린샷 「지출을 제외한 나머지 항목에서 제거」). 원인: `LedgerMemoHeader`의 「₩ 오늘 · 이번 달 금액 ＋」 줄이 모든 탭(확인·일정·메모·내역·AI)에 붙어 있음. 해결: 그 줄을 「지출」 탭(`.today`)에서만 그림. 확인 탭의 결제 확인 띠(`LedgerReviewBand`)는 그대로. 검증 기준: Debug 빌드, 기기에서 확인 탭 등에 지출 줄이 없고 지출 탭에는 있음. 상태: 코드·빌드 끝, 기기 확인 전. 제한: 지출 탭이 아닌 상태로 열리면 가계부 ＋ 단추(`memo-ledger-add`)·줄 단추(`memo-ledger-open`)도 그 탭에서는 없음(가계부는 메뉴·지출 탭에서 엶), UI 시험 `TaptionPlanSmokeUITests`는 이 줄을 홈 첫 화면에서 찾으므로 시작 탭이 지출이 아닐 때 영향 가능(돌리지 않음).
- ICN1119A01: 대표 요청(2026-11-19, 가계부 스크린샷 「기름값은 주유건 아이콘으로 은행은 은행 아이콘으로」). 원인: 가계부 행 아이콘이 분류 아이콘뿐이라 주유소(교통)는 전철, 은행 입금(기타)은 점 세 개로 보임. 해결: `LedgerEntrySymbol.name(for:)`(`LedgerHighwayShield.swift`)가 제목에 주유·오일뱅크·에스오일·칼텍스·SK에너지 등이 있으면 `fuelpump.fill`, 은행·뱅크·bank가 있으면 `building.columns.fill`, 아니면 분류 아이콘. 이름에 뱅크가 든 주유소가 은행으로 보이지 않게 주유를 먼저 봄. 통행료 표지는 그대로. 검증 기준: 단위 시험, 앱 Debug 빌드, 가계부에서 두 항목 아이콘 확인. 상태: 코드·시험 끝, 기기 확인 전. 제한: 가계부 목록(`LedgerRow`)에만 적용(메모 패널·내보내기·여행 장부는 분류 아이콘 그대로), 이체(transfer)가 있는 기록은 주유 판정에서 뺌.\n- TGT1119A01: 대표 신고(2026-11-19, 「어제 공항고속도로 퇴근이 가계부에 제대로 적용 안 됨」 → 금액·표시 틀림, IC로 나와 2,500원, 경인고속도로로 이어짐). 원인: 아이폰 18 기기 설정의 통행료 규칙이 출발→도착 이름 한 쌍당 하나뿐이라 11-12에 배운 900원(정가)이 길이 달라도 되풀이됨. 어제 퇴근은 빌드 350(영업소 판정 없음)이었고, 351도 같은 이름 쌍의 규칙이 있으면 카카오 길찾기에 가기 전에 900원을 넣고, 길 모양을 모르는 규칙(`unknown`)은 배운 금액을 「확인 필요」로 올림. 해결(대표 결정 2026-11-19 「길별 규칙으로 수정」): 규칙을 `출발→도착`(첫 길)·`출발→도착#<길 첫 칸>`(다른 길)로 길마다 두고(쌍당 최대 4개, 저장 형식은 그대로 호환), 이동의 길 모양과 같은 규칙만 쓰며, 길 모양을 모르는 규칙은 위치가 충분하면(칸 4개 이상) 금액을 되풀이하지 않고 카카오 길찾기가 이어받음(위치가 없을 때만 예전처럼 확인 필요). 「확인 필요」에서 금액을 고쳐 남기거나 카카오 금액을 확인해 남기면 그 길의 정액 규칙으로 배움(`Rule.flat`, 출퇴근 할인 없음). 영업소 목록이 있는데 도로공사 영업소를 안 지난 이동에서 손으로 넣은 금액도 정액으로 봄. 검증 기준: 관련 단위 시험, 앱 Debug 빌드, 대표가 어제 퇴근 항목을 2,500원으로 고쳐 남기고 다음 퇴근에서 2,500원이 들어감. 상태(2026-11-19): 코드·시험 끝, 실기기 확인 전. 제한: 아이폰 18 기기 설정에 이미 있는 규칙(900원, 길 모양이 11-18 이동으로 채워짐)은 대표가 어제 항목을 2,500원으로 고쳐 남겨야 그 길 규칙이 2,500원으로 바뀜(안 하면 같은 길이라 900원 반복 가능). 어제 이동은 이미 처리됨이라 자동으로 다시 보지 않음.
- R2PUB1119A01(비야 브리지 `20261119-1655-r2-public-announcements`): 모두에게 같은 전체 공지·POI 팩·모델을 줄 공용 정적 저장소가 없었다. 해결: R2 바인딩 `PUBLIC_BUCKET`(`taption-trip-public`)과 인증·CORS·속도 제한 앞에서 읽기 전용으로 답하는 `GET /public/announcements`·`GET /public/assets/<announcements|packs|models>/…`(`src/public.js`). 바인딩·파일이 없어도 공지는 200 빈 목록. Worker에는 R2 쓰기·삭제 없음. 검증 기준: `npm test` 전부 통과·기존 시험 수 유지, 304·206·416·400·404·405와 쓰기 0건 확인. 상태: 코드·시험 끝, 배포·버킷 생성·업로드는 대표 몫(수행 안 함). 앱 연동은 별도 후속 요청.
- ANN1119A01(비야 브리지 `20261119-1828-announcements-ios`): 서버가 주는 공용 공지(`GET /public/announcements`)를 앱이 받아 홈 위쪽에 보여 줘야 한다. 해결: `TaptionPlan/Core/AnnouncementFeed.swift`(모델·거르기·정렬·언어 고르기·30분 쿨다운·ETag·닫은 공지 90일/200개), `TaptionPlan/UI/AnnouncementBanner.swift`(배너 1건+시트, 홈 알림 칸에 공지→여행 가져오기 순서), `MapHomeView+Support.swift`의 기존 두 자리에서 `refresh()`. 목록은 메모리에만, 실패는 조용히, 모달 없음. 검증 기준: 새 `AnnouncementTests` 14건, Debug 빌드, 전체 단위 시험 수치, 구조 점검. 상태: 코드·시험 끝, 대표 몫: 공지 업로드 뒤 실기기 확인, 번역 대기 4건.
- SEA1119A01(비야 브리지 `20261119-2212-season-pack-framework`): 기간 한정 이벤트(성탄 등)를 앱 본체를 고치지 않고 매니페스트로 붙일 구조가 없다(신규 기능, HOM1111A01 「나중에」의 재개). 해결: 새 패키지 `Packages/SeasonPackKit`(배급·판정·표현·상호작용 4층, 아이콘 레지스트리)과 앱 쪽 `TaptionPlan/Core/SeasonPackAdapter.swift`·마운트, 번들 시드 팩 `sample`·`christmas`. 검증 기준: `swift test --package-path Packages/SeasonPackKit`, 앱 Debug 빌드, 전체 단위 시험, 구조 점검 두 가지, 매니페스트에서 아이콘 항목을 지우면 아이콘이 사라짐. 상태: 진행 중(2026-11-19, 워크트리 `season-pack-sea1119a01`).
- ENC1119A01(비야 브리지 `20261119-1943-energy-curve-visualizer`): 하루 요약에 시간축 위 곡선이 없어 그날 컨디션과 일정 부담을 한눈에 보기 어렵다(신규 기능). 해결: `TaptionPlan/Core/EnergyCurveEngine.swift`(지난밤 수면 시작값 + 15분 칸 변화량, 순수 계산)·`TaptionPlan/UI/MapHomeEnergyCurveCard.swift`(Canvas 곡선·수면 띠·일정 띠·인사이트)·`MapHomeInfoSheets.swift`/`MapHomeView+Presentation.swift` 연결 두 곳. 검증 기준: `EnergyCurveTests`, Debug 빌드, 전체 단위 시험, 구조 점검. 상태: 코드·시험 끝, 기기 눈 확인과 번역 대기는 후속.
- MSC1119A01(비야 브리지 `20261119-2104-misclassification-samples`): 활동 분류 개선용으로 사용자가 분류를 손으로 고친 자료(자동 분류 → 사용자 분류)를 모으는 코드가 없다(신규 기능). 해결: 비식별 표본(`MisclassificationSample`: 시간대·요일·길이·분류·확신도·규칙 버전·속도/걸음/거리 등 특징값, 좌표·이름·제목·날짜 없음)을 옵트인(기본 꺼짐) 켠 경우에만 `Application Support/MisclassificationSamples/samples.jsonl`에 쌓고(5,000건 상한·백업 제외), 설정 › 내 데이터의 한 행에서 켜기·요약·내보내기·지우기, 「모든 데이터 삭제」에서 함께 삭제. 교정 5곳(`updateActualActivity`·`correctActualFragment`·`classifyUnconfirmedSpan`·`saveActivitySectionEdit`·`confirmTravel`)에서 정말 바뀐 경우만 저장 뒤 한 건. 검증 기준: `MisclassificationCollectorTests`, 전체 단위 시험, 구조 점검. 상태: 코드·시험 끝, 기기 눈 확인·번역 대기, 서버 엔드포인트는 다음 요청.
- MSC1119B01(대표 지시 2026-11-19, 후속 두 가지): ① 앱 「서버로 보내기」 ② 맥 집계 스크립트. 원인: 서버 `POST /classifier-samples`·`GET /classifier-samples/admin`은 CLS1119A01로 있으나 앱에서 보낼 화면과 서버 표본을 분석할 길이 없다. 해결: ① 설정 행에 「서버로 보내기」(옵트인이 꺼져 있거나 0건이면 비활성) → 시트에서 건수·활동/이동·규칙 버전·최근 5건·실제 JSON 한 건을 보여 주고 「N건 보내기」를 눌러야 전송. 주인 키(`AssistantRegistration.prepare`)로 200건씩 `POST`, 201을 받은 묶음만 기기에서 비움(이유: 서버가 같은 id를 무시하고 곁 파일에 「보냄」 열이 없어 남기면 5,000건 상한만 차지하며 기기에 남는 데이터가 줄어듦, 거절된 표본도 다시 보내도 같아 같이 비움). 429(하루 2,000건)·5xx·오프라인·등록 실패·사생활 잠금은 표본을 그대로 두고 이유를 안내. 표본 형식은 그대로(날짜·좌표·이름 없음). ② 서버에 읽기 길이 이미 있어 서버 변경 없음: `server/trip-relay/scripts/classifier-report.mjs`가 운영자 토큰(환경변수·`--token-file`, 출력 안 함)으로 500건씩 받아 「자동 → 사용자」 쌍 집계와 규칙 후보 문장을 만듦. 검증 기준: `MisclassificationUploaderTests`·`MisclassificationCollectorTests`, 전체 단위 시험, `npm test`(286건 유지 + 새 시험), 구조 점검, l10n `check.py`. 상태: 코드·시험 끝, 서버 배포·앱 빌드 업로드는 대표 확인 뒤, 기기 눈 확인 대기.
- CLS1119A01(대표 객관식 선택 2026-11-19: 서버 엔드포인트 바로 만들기·보관 1년·한 번 200건/1MB·하루 2,000건): MSC1119A01이 기기에 모으는 표본을 서버에 모을 곳이 없다. 해결: `POST/DELETE /classifier-samples`(주인 키)와 운영자 읽기 `GET /classifier-samples/admin`(`CLASSIFIER_ADMIN_TOKEN`), D1 표 `misclass_samples`, 앱 형식 그대로의 허용 목록 검사(열쇠·짧은 영문 코드·범위), 같은 id 무시, 올릴 때 1년 지난 표본 삭제. 검증 기준: `npm test` 전부 통과·기존 시험 수 유지. 상태: 코드·시험 끝, 배포·마이그레이션·비밀값은 대표 몫, 앱 업로드 단추는 후속.
- D1R1119A01: 중계 서버 저장소를 KV(`env.PLANS`)에서 Cloudflare D1(`RELAY_DB`, `taption-trip-relay`)로 전환. 원인: KV 무료 한도(하루 쓰기 1,000)가 사용자 증가의 병목이라 `KV_DAILY_WRITE_BUDGET` 900에서 쓰기가 막힘(REV1110A06). 해결: `src/d1kv.js` KV 호환 어댑터(`handle`에서 `RELAY_DB`가 있으면 `env.PLANS`를 어댑터로 바꿈, 호출부 변경 없음), `migrations/0001_kv_entries.sql`, 쓰기·삭제는 D1만·읽기는 D1 먼저 → 옛 KV에서 남은 TTL로 복사(Dual-Read), 삭제는 옛 KV에 같은 키가 있을 때만 D1 삭제 표식, list는 두 쪽을 합쳐 「마지막 이름」 cursor, 쓰기 예산 서버 전체 80000·주인별 5000. 검증 기준: `npm test` 전부 통과(어댑터 TTL·이관·삭제 표식·list·옛 KV 없음·KV 쓰기 0건 시험 포함). 상태(2026-11-19): 코드·시험 끝. 대표 몫: `wrangler d1 create`·`d1 migrations apply --remote`·배포, 이관 뒤 KV 바인딩 제거(배포·마이그레이션은 에이전트가 하지 않음). 한계: 옛 KV가 붙어 있는 동안 list는 접두어 아래 옛 키를 끝까지 읽음, 읽힌 적 없는 만료 없는 옛 키는 이관 전에 KV를 떼면 사라짐, `metadata` 미지원(호출부 사용 없음), 실제 D1에서의 확인은 배포 뒤(시험은 `node:sqlite` 가짜).

- TGT1118A01: 지난 톨게이트(영업소)를 기기에서 알아내 가계부 통행료에 「인천 영업소 → 서울 영업소 · 900원 · 출퇴근 할인 20%」처럼 남김(대표 결정 2026-11-18 객관식: 요금은 중계 서버가 한국도로공사 OpenAPI에 묻고 앱은 영업소 코드·차종만 보냄 / 확실하면 바로 넣음 / 불확실하면 「확인 필요」). 원인: 같은 길 통행료(TOL1111A01·TOL1118A01)는 어느 요금소를 지났는지 몰라 배운 금액만 되풀이하고, 처음 가는 길이나 다른 출구로 나간 날은 금액을 모름. 해결: 서버에 `GET /ex/units`(영업소 위치 `locationinfoUnit` 모든 쪽을 모아 정리, 오래 캐시)·`GET /ex/fare?from&to&car`(영업소간 통행요금 `bhoinstIntoTollList`, 정상요금만 정리)를 덧붙이고(키는 Worker 비밀값 `EX_API_KEY`, 없으면 503 `ex_key_missing`, 좌표는 받지 않음), 앱은 영업소 목록을 통째로 받아 기기에 캐시(크기 제한, 실패하면 다음에)한 뒤 이동의 정확한 위치(대략 위치·오차 100m 초과 제외)와 견줘 지난 영업소를 순수 함수로 판정. 두 곳 이상이면 처음=입구·끝=출구(폐쇄식), 하나면 본선 영업소(개방식, 같은 코드로 요금 조회). 금액은 정상 1종 요금에 기존 `LedgerTollDiscount`(통과 시각 기준). 확실하면 넣고 아니면 `LedgerReviewStore.add(…, reason: .toll)`, 영업소를 못 알아내거나 요금을 못 받으면 지금의 같은 길 방식. 한 이동 한 번·지운 것 다시 넣지 않음(`handled`)은 그대로. 검증 기준: 서버 `npm test` 3회 통과(새 시험: 쪽 모으기·정리·키 없음·잘못된 코드·상류 실패), 앱 새 단위 시험(판정·확실함·표시·넣기/확인 필요)과 `LedgerTollRepeatTests`, `-only-testing:TaptionPlanTests` 전체 실패 0, 앱 Debug 빌드, 구조 지표 `--check`·import 경계, 번역 `extract.py`·`check.py` 실패 0. 서버 배포·키 발급·실기기 확인은 대표 몫(로그 `build/validation/TGT1118A01/`). 상태(2026-11-18): 서버·앱·시험·번역 점검 끝(`test.md` TGT1118A01: 서버 234건·전체 단위 3,060건 실패 0). 남은 기준: 메인 `generate.py`, 대표가 `npx wrangler secret put EX_API_KEY`·서버 배포, 아이폰 11 실제 고속도로 기록으로 거리 기준(150·80m) 확인. 그 전까지 지우지 않음.
- AIF1118A01: REV1117A02 남은 AI 연결 결함 고침(대표 지시 2026-11-18). 상태(2026-11-18): 높음·중간·낮음 대부분과 대표 결정(AI 몫 shareChosen) 끝, 전체 단위 3,010건 실패 0·서버 228건·Assistant `swift test` 실패 0(`test.md` AIF1118A01). 남은 기준: main 합침 뒤 재확인, 서버 배포(대표 지시 때), 남은 낮음 항목(`setTripItemPhoto` tripId·하루 카드 시간 창·DateFormatter 시간대·말풍선 파일 크기·올리기 Task)은 다음 묶음. 대표 결정 셋(규칙 옮기기·AI 새 지출 방에 올리기·오프라인 판단)도 끝(전체 3,027건 실패 0). 그 전까지 지우지 않음.

- TVM1117A02: REV1117A01 여행 모드 화면·모델 결함 일곱(대표 지시 2026-11-17, `docs/reviews/REV1117A01.md` 남은 후보). 원인: ① 오늘 카드가 전날부터 이어진 숙소·잠(그날 0시부터 걸친 칸)을 「지금」으로 고름 ② 칸·재생 헤드에서 「지출 넣기」 시각을 여행 시간대의 「지금」 시차(`secondsFromGMT()`)로 만들어 출국 비행 전·서머타임 날에 틀림 ③ 여행 화면 본문 한 번에 `table(entry)`가 약 20번 불려 계획표 모델(일정·실제 기록 투영·지출 합)을 매번 새로 만듦 ④ 열 편집 시트가 줄을 자리 번호(`indices`)로 만들어 옮기기·지우기 뒤 이름 칸이 다른 열을 가리키거나 범위를 벗어남 ⑤ 동선 정리가 겹친 일정의 음수 틈을 0으로 펴 구간이 길어져 다음 고정 일정(예약·숙소·이동)을 넘음 ⑥ 여행 화면의 작은 단추(카드 ⋯ 34×26, 계획표 확대·축소 22×24, 지도 접기 44×22, 되돌리기 40×32, 재생 헤드 시각 46×24, 손잡이 막대 15pt, 붙여넣기 배너 닫기 32×44)의 누르는 영역이 44pt보다 작음 ⑦ `moveTripItem`이 곳을 먼저 저장하고 세부를 하나씩 따로 저장해, 세부 하나가 캘린더 고정이면 곳만 옮겨지고 성공을 돌려줌. 해결: ① 그날 0시 전에 시작한 숙소·잠은 「지금」 후보에서 뺌 ② 일정 칸은 그 일정의 시차, 시각만 있으면 `TravelTimeZones.offset`(그 날·그 분) ③ 계획표 모델을 본문마다 한 번만 만들게 내용 번호(스냅숏 내용·장부·날·분·열) 열쇠 캐시 ④ 열 줄에 고정 번호를 붙여 번호로 찾음 ⑤ 겹친 일정이 있는 구간은 정리하지 않음 ⑥ 보이는 모양은 그대로 두고 누르는 영역만 44pt ⑦ 곳과 세부 전체를 먼저 검사·계산해 한 번에 저장(하나라도 고정이면 아무것도 안 바뀜). 하지 않음: 도착 시각 입력 UI, TripShare*·패키지·서버. 검증 기준: 결함마다 시험 먼저·커밋 하나, `TravelTodayTests`·`TravelDayBoardTests`·`TripItemStatusTests` 등 관련 단위 시험, `-only-testing:TaptionPlanTests` 전체 실패 0, `TaptionPlanTravel*UITests`, 구조 점검 둘, ③은 시뮬레이터 전후 측정(만들기 횟수·시간). 상태(2026-11-18): 일곱 다 고침, 단위 전체 실패 0·여행 화면 시험 5건 통과·구조 점검 통과, 끝 커밋 `d3e28be5`(main 합침 전). 남음: 아이폰 11에서 여행 화면 스크롤·재생 헤드 끌기 체감 측정, 지도 접기·손잡이 막대·확대·축소 단추의 넓힌 자리 눈 확인. 결과는 `test.md` TVM1117A02.

- TSA1117A02: 공유 시작 때 자동 기록 지출의 몫 표지(대표 결정 2026-11-18, 출시 전이라 「정확하게」). 원인: 결제 문자·알림으로 들어온 지출과 사용자가 「다 같이」로 정한 지출이 같은 값(`shareNames = nil`)으로 저장돼 구분 못 함. 해결: 지출에 선택 칸 「사용자가 정함」 표지를 더하고, 공유 시작 때 자동 기록은 표지 있는 것만 올림. 예전에 나만으로 바뀐 지출 되돌리기 코드는 넣지 않음, 「다 같이」 몫은 게스트 포함 모든 일행. 검증 기준: 표지·올리기 단위 시험, 예전 기록·백업(TAPTBK02/03) 디코딩 고정 시험, `TaptionLedgerCore` `swift test`, `TaptionPlanTests` 전체 실패 0, 구조 점검 둘. 진행: 표지 칸·올리기 조건 합침(`61039db6`, 전체 단위 2,996건 실패 0). 대표 결정(2026-11-18): 표지 없는 자동 기록은 몫 칸을 처음에 「나만」으로 보임(보이는 몫 = 실제 몫) — TSA1117A01 에이전트가 이어서.
- FUL1118A01: 아이폰 11 프로 실기기 풀 테스트(대표 지시 2026-11-18). 원인: 지금까지 REV1117A01~04·LGC·PRF·WLA·WSY·FRT·TSR·TSA·AIF·HOF 고침이 시뮬레이터 시험만 거침. 해결: 위 에이전트 작업을 모두 main에 합치고 단위·UI 전체가 통과한 뒤, 기기 잠금 `/tmp/bokki-device-00008030-001628201AD2802E.lock`(mkdir·owner)을 잡고 `xcrun devicectl`로 설치(Debug)·실행하고 실기기 시험(단위 `TaptionPlanTests`, UI `TaptionPlanUITests`, 시간대·가계부 시트·집 그림·내 데이터 줄·Watch 동기화 눈 확인 항목)을 돌림. 아이폰 18은 쓰지 않음. 검증 기준: 기기 시험 결과를 시뮬레이터와 구분해 `test.md`에 기록(`build/validation/FUL1118A01/`), 실패는 원인을 읽어 고치거나 기존 실패로 기록. 상태: 에이전트 작업 대기 중. 상태(2026-11-18 12:40): 합침 끝. 시뮬레이터 단위 3,029 실패 0(`1b94ed70`)·UI 56 실패 0(`c762fd37`, 첫 실행 결함은 FUL1118A02로 고침). 실기기 단위 3,029 중 실패 1(Mac 파일 읽는 시험 → 실기기 건너뜀 `1b94ed70`), 실기기 UI는 자동화 켜기 시간 초과로 대표 결정에 따라 건너뜀. 남는 기준: 대표 눈 확인 점검표 17개(`build/validation/FUL1118A01/checklist.md`) 결과 기록.

- PCC1118A01: Apple Foundation Models 우선 3단계 길(대표 지시 2026-11-18: 메모 다듬기·지출·일정 초안·하루 요약을 유료 외부 API 없이). 원인: 메모 다듬기는 기기 안 모델(`SystemLanguageModel`, 4K 문맥) 하나와 연결된 AI 중계(`MemoPolishQueue`·`AITaskQueue`)뿐이라, iOS 27의 Private Cloud Compute 모델(`PrivateCloudComputeLanguageModel`)을 쓰지 못하고 한도·오프라인·입력 길이에 따라 길을 고르는 판단도 없음. 해결: `TaptionAssistantKit`에 순수 판단 `AppleModelRouter`(입력: PCC 가용·한도, 기기 모델 가용, 온라인, 입력 길이, 작업 종류, 기기 밖으로 보내도 되는지 → 출력: 길 PCC/기기/중계 큐 + 인라인 안내 상태). 1순위 PCC(한도 임박은 안내만, 한도 도달이면 다음 길), 2순위 기기 모델(짧은 메모·단순 분류만, 작업별 글자 한도를 넘으면 3순위), 3순위 지금의 중계 큐. 좌표가 든 글은 PCC로 보내지 않음(AI 공유 「끔」이어도 PCC는 씀, 승인 전에는 스위치 `isPrivateCloudComputeEnabled = false`로 PCC 끔 — 대표 결정 2026-11-18). 실제 모델 호출은 앱의 얇은 층(`#if canImport(FoundationModels)`·`#if compiler(>=6.4)`·`@available(iOS 27)`), PCC가 실패하면(한도·네트워크·서비스·entitlement 없음) 다시 판단해 기기 모델로. 1차 연결은 메모 다듬기만(중계로 넘길 때는 기존 「연결된 AI에게 맡기기」 상태를 켬). `.entitlements`·서명은 건드리지 않고 승인 뒤 할 일은 `docs/APPLE_FOUNDATION_MODELS.md`. 검증 기준: 라우터 단위 시험(PCC 가용→PCC / 한도 초과→기기+안내 / 오프라인→기기 / 기기 입력 초과→큐 / 미지원·iOS 26 미만→큐), 패키지 `swift test`, `MemoTextPolishTests`, 앱 Debug 빌드, 구조 지표 `--check`, import 경계, 번역 `extract.py`→번역→`check.py`. 실기기 확인 없음(entitlement 승인 전이라 PCC 실제 호출은 확인 불가). **상태(2026-11-18)**: 라우터·메모 다듬기 연결·시험·Debug 빌드·지표·번역 점검 끝(`test.md` PCC1118A01). 남은 것: 메인 `generate.py`, `PRIVACY.md` 문구 대표 확인, entitlement 승인 뒤 지원 기기 확인, 지출·일정 초안·하루 요약 연결, 전체 단위 시험.
- TBH1116A01: `docs/STYLE_UNIFY.md` 5·6번 구현(대표 결정). 원인: 여행 묶음 단추 높이가 44·40·36·34·32·30·28(·46) 여러 가지, 지구본·여행 화면 머리 둥근 단추는 테두리가 한쪽만 있고 집 단추 글꼴이 17pt 굵게/16pt 중간 두 가지. 해결: `Theme.swift`에 작은 토큰(주 단추 44·둥근 단추 40·칩 32·둥근 단추 글꼴) 하나를 더해 여행 단추 높이를 셋으로 모으고, 머리 둥근 단추를 한 도구(보이는 40·누르는 44·테두리 `TaptionBorder.width`·글꼴 하나)로. 문구·접근성 이름·식별자·동작은 그대로. 검증 기준: `TravelModeTransitionTests`·`TravelTodayTests`·`TravelDayBoardTests`·`TripItemStatusTests` 통과, 앱 Debug 빌드, UI 시험 `TaptionPlanTravelScreensUITests` 한 번, 전후 사진 `build/validation/TBH1116A01/`. 상태(2026-11-16): 코드·단위 45건·Debug 빌드·UI 시험·전후 사진 끝(`test.md` TBH1116A01). 남는 기준: 아이폰 11 눈 확인 — 그 전까지 지우지 않음.
- STY1116A01: 일상 ↔ 여행 전환 효과·전환 아이콘·앱 전체 스타일 통일(대표 지시 2026-11-16). 끝난 것: 단추 자리에서 원이 퍼지고 오므라드는 전환(동작 줄이기는 크로스페이드), 「가는 곳」 아이콘(일상 비행기·여행 집), 모서리 네 단계·옛 `TaptionRadius` 연결·테두리 1pt(대표 객관식 결정), 조사 표 `docs/STYLE_UNIFY.md`. 남은 것(완료 기준): 여행 화면 단추 높이 44·40·32 맞춤은 TBH1116A01에서 함(기기 확인 남음), 공유 초대로 저절로 열릴 때·시트가 떠 있을 때 누름·동작 줄이기 열기 페이드 확인, 아이폰 11 실기기 확인. 근거 `test.md` STY1116A01.

- HUX1116A02~A06 상태(2026-11-16): 코드·단위 시험(141개)·Debug 빌드 통과, 브랜치 `claude/home-ux-review-db404e`에 커밋, main 합침 후 재시험 통과. 남은 기준: 대표 기기 눈 확인(아이폰 11) — 그 전까지 지우지 않음.
- HUX1116A02: 홈 화면 제안 1·2·3 구현(대표 선택 2026-11-16 「1·2·3 먼저」, `docs/HOME_UX_REVIEW.md`). 원인: 그림만큼만 눌리는 작은 단추(40·26·22pt), 여행 단추와 아래 「집」의 같은 집 그림, 기록 없는 날·권한 꺼짐에 안내가 없음. 해결: ① 그림 크기는 그대로 두고 누르는 자리만 넓힘(돋보기·여행·여권 돌아가기 44, 사이드바 펼치기 화살표·시간선 +/−·일정·메모 배지), 날짜 줄 칸 VoiceOver 이름, 날짜 배지 설명을 실제 동작에 맞춤, 사이드바의 한국어 고정 이름을 번역 문구로, 사이드바·날짜 배지 튕김에 동작 줄이기 반영. ② 여행 단추 아래 작은 이름 「일상」/「여행」(그림은 대표 지시대로 그대로), 「집」 VoiceOver 설명. ③ 해당할 때만 아래 메뉴 위 한 줄 띠 — 지난 날에 기록이 없으면 「이 날은 기록이 없어요 · 달력」, 오늘 자동 기록 권한이 모자라면 「자동 기록에 필요한 권한이 꺼져 있어요 · 보기」(메뉴의 권한 카드로, 새 권한 창 없음). 닫으면 그날은 다시 안 뜸(기기 설정 값). 메뉴 아래 상태 문구도 권한을 봄. 홈 배치·화랑이 크기·저장 형식은 그대로. 검증 기준: 띠 판정 단위 시험, 앱 Debug 빌드, 구조 지표, 번역 12개 언어 점검, 대표 기기 눈 확인. 제한: 아래 메뉴 이름 글자 하한은 긴 언어 이름(11자)이 잘려 이번에 넣지 않음(짧은 이름 번역이 먼저), 「가까운 기록 날짜로 가기」 대신 달력 열기. **대표 결정(2026-11-16 객관식, 여러 개 고르기)**: 1·2·3은 대표의 직접 지시(「1·2·3 먼저」). 이어서 4(날짜 배지·달력)·5(할 일 판 개수)·6·7(길잡이·메뉴)·8(하루 요약 띠, 시험 옵션) 모두 넣기로 함 → 빌드 잠금 순서대로 하나씩 구현 예정(HUX1116A03~).
- HUX1116A03: 홈 제안 4(날짜 배지·달력, 대표 「4번 진행해」 2026-11-16). 원인: 오늘이 아닌 날 배지를 누르면 날짜 줄 대신 오늘로 튀고, 달력 시트에서 날짜를 골라도 시트가 화면을 가려 그날 경로를 볼 수 없음. 해결: ① 달력 시트에서 날짜를 누르면 작은 높이(화면 42%)로 내려가고 뒤 지도를 만질 수 있게 하며 그날 경로로 지도를 맞춤(넓은 화면 패널은 그대로). ② 메뉴 › 표시 › 사이드바 「날짜 줄 늘 펼치기」 시험 옵션(기본 끔=지금 동작): 켜면 어느 날에서든 배지가 날짜 줄을 펼치고 오늘이 아니면 줄 맨 앞에 「오늘」 칸. 검증 기준: 앱 Debug 빌드·MapHomeLiveMapTests, 구조 지표, 번역 점검, 기기 눈 확인(미실시).
- HUX1116A04: 홈 제안 5(할 일 판 탭 개수, 대표 「5번 진행해」 2026-11-16). 원인: 6칸 분할 탭이 칸마다 약 41pt라 긴 언어에서 잘리고, 확인할 것이 있는지 탭을 눌러야 앎. 해결: 판 자리·폭·첫 탭은 그대로, 고른 탭만 이름을 쓰고 나머지는 그림으로 줄인 탭 줄, 「확인」(주황)·「일정」·「메모」·「내역」에 개수 점(99+). 「AI」는 맡긴 일을 비동기로 읽어 이번엔 개수 없음. 검증 기준: LedgerTests·MapHomeLiveMapTests, Debug 빌드, 구조 지표, 번역 점검, 기기 눈 확인(미실시).
- HUX1116A05: 홈 제안 6·7(길잡이·메뉴, 대표 「6·7번 진행해」 2026-11-16, 순서는 6·7 다음 8로 객관식 확정). 원인: 숨은 손짓이 화면 어디에도 없고, 지출 넣는 빠른 길이 숨어 있으며, 메뉴가 20줄 넘고 시트를 열어도 메뉴가 뒤에 남음. 해결: ① 「홈 사용법」 한 장(손짓 8개, 메뉴 › 설정·메뉴 찾기). ② 처음 세 번 실행에만 아래 안내 띠 「화랑이를 누르면 카운터…· 사용법」(닫으면 다시 안 뜸, 권한 띠가 먼저). ③ 할 일 판 ₩ 줄 오른쪽 ＋ → 가계부를 열며 바로 지출 입력. ④ 메뉴 맨 위 찾기 칸(이름·덧붙인 말, 두 언어)과 최근에 연 3줄. ⑤ 시트를 여는 메뉴 줄은 메뉴를 먼저 닫음. ⑥ 메뉴 화살표 대비 올림. 묶음 4개·순서는 그대로. 기기 설정 값만 더함(최근 줄·길잡이 횟수). 검증 기준: 단위 시험(띠 판정·찾기·최근), LedgerTests·MapHomeLiveMapTests, Debug 빌드, 구조 지표, 번역 점검, 기기 눈 확인(미실시).
- HUX1116A06: 홈 제안 8(하루 요약 띠, 시험 옵션·기본 끔, 대표 「8번 진행해」 2026-11-16). 원인: 「오늘 어땠나」를 보는 길이 집 단추·지도의 집 아이콘이라 이름으로 찾기 어려움. 해결: 메뉴 › 표시 「하루 요약 띠 (시험)」을 켜면 아래 메뉴 위에 「머문 곳 N · N걸음 · ₩」 한 줄, 누르면 하루 요약. 값은 그날 자료·가계부가 바뀔 때(오늘은 1분마다)만 다시 셈, 글이 같으면 다시 그리지 않음. 사진링이 접혀 있으면 반달 위로 띠를 올리고, 펼친 동안엔 숨김(문서의 「반달을 띠 오른쪽 끝으로」 대신 — 사진링 배치를 바꾸지 않음). 홈 배치 기본값은 그대로. 검증 기준: 단위 시험(글·캐시), LiveGate·LiveMap·Ledger 시험, Debug 빌드, 구조 지표, 번역 점검, 기기 눈 확인(미실시).
- HUX1116A01: 메인 홈 화면 UI·UX 검토와 미리보기(대표 지시 2026-11-16 「메인 홈 화면도 ui, ux 관점에서 개선 포인트 제안 및 미리보기 제시」). 원인: 홈에 기능이 계속 붙으면서 진입점·제스처·시트가 늘었고 2026-10-24 진단 뒤로 다시 훑은 적이 없음. 해결: 앱 코드는 바꾸지 않고 ① 홈 구조 지도(요소·탭 수·숨은 제스처·시트·중복 진입점·빈 상태·접근성) ② 기존 진단의 고친 것·남은 것 ③ 참고 앱 ④ 개선 제안 5~8개(기본 배치를 건드리는 것은 시험 옵션으로만, 마스코트 크기 그대로) → `docs/HOME_UX_REVIEW.md`, 「지금 → 바꾼 뒤」 시안 `design/HUX1116A01/preview.html`. 검증 기준: 문서와 시안이 브랜치에 있고 시안이 밝은·어두운 화면에서 외부 자원 없이 열림, 대표가 객관식으로 시작할 제안을 고름. 문서·시안 전용이라 앱 시험·빌드 없음. **진행(2026-11-16)**: 문서와 시안 끝(`test.md`). 남은 것: 대표가 시작할 제안을 고름(물음 초안은 문서 5절).

- RFT1116A01: 리팩토링 상위 20개(대표 지시 2026-11-16 「코드 리팩토링이 필요한 상위 20개 파일을 별도 세션으로 리팩토링 진행」). 겹치지 않는 14개 중 13개 완료·1개 보류(`docs/REFACTOR_TOP20.md`, 검증 `test.md`). 남은 것: `MapHomeTimeSidebar`·`AppShellView`는 성능 작업 뒤(나머지 4개와 `isTravelMode` 죽은 코드는 RFT1116A02), 긴 함수 2개(`classify`·`receiveEnvelope`)는 결과를 고정하는 시험을 늘린 뒤(`performSensorTimelineRefresh`는 RFT1116A03에서 완료, `test.md`). 검증 기준: 같음(관련 단위 시험·Debug 빌드·구조 점검, 파일마다 커밋 하나).
- RFT1116A02: RFT1116A01에서 「합친 뒤」로 미룬 것 중 성능 작업과 겹치지 않는 것(대표 지시 2026-11-16). 원인: `MapHomeView`의 `isTravelMode`는 `false`로만 바뀌어 닿을 수 없는 옛 「지도 여행 모드」 코드가 남았고, `SettingsView`(2,096줄)·`MapHomeView+Support`·`MapHomeLocationPresentation`·`MapHomeLiveMapPolicies`가 한도(1,200줄)에 붙어 있거나 넘음. 해결: ① 닿을 수 없음을 확인하고 근거를 `docs/REFACTOR_TOP20.md`에 적은 뒤 그것만 쓰는 코드를 걷음(여행 단추의 동작·모양·「여행으로 가기」는 그대로, 성능 작업 파일은 손대지 않음) ② 네 파일을 줄 범위 그대로 책임별 파일로 옮김(extension, 필요한 private만 internal). `MapHomeTimeSidebar`·`AppShellView`는 「성능 작업 뒤」. 검증 기준: 파일마다 관련 단위 시험·Debug 빌드·구조 점검·import 경계, 번역 추출 뒤 `UIText.xcstrings`에서 빠지는 번역 없음, 마지막에 `TaptionPlanTests` 전체 한 번, 파일(묶음)마다 커밋 하나. **진행(2026-11-16)**: 죽은 코드 걷기와 네 파일 가르기 끝, 커밋 5개(`test.md` RFT1116A02). 남은 것: 전체 시험에서 여행 공유 시험 하나가 순서 의존으로 실패(따로 돌리면 통과)해 전체를 한 번 더 깨끗이 돌리기, 메인 머지 뒤 「여행 계획 추가」 번역 하나 빠지는 것을 메인 세션이 받아들일지, 더 걷을 후보(`MapHomeTripPlanSheet`·`TravelTripSchedule`·`TravelPlanBand`) 판단.
- AIT1116A01: 튜토리얼에서 AI 연결을 앞으로 + 「조각 맞추기」로 AI와 일정 만들기(대표 지시 2026-11-16 「우리 앱의 자랑은 AI랑 대화한 내용을 AI가 다듬어 준 다음 비주얼라이제이션을 우리 앱으로 한다는 것… AI 연결이 제일 중요한 항목이니 앞에 나오게… 일정을 조각 맞추는 느낌으로」). 원인: AI 연결 단계가 튜토리얼 18번째(연결과 보호 장)에 있고 설명이 「하루 기록을 읽고 정리」뿐이라 앱의 핵심 가치가 안 보임. 해결 1부: 첫 소개 바로 다음으로 옮기고 3컷 시연(대화→AI가 올림→앱이 일정표·지도·가계부로 보임)·할 수 있는 일 3가지·「지금 연결」 주 단추·작은 「나중에」, 건너뛴 사람에게 AI로 만들기 창에서 한 번만 안내, 12개 언어. 해결 2부: 세 안(조각 판·빈 자리 채우기·한 턴=조각 하나)을 `docs/AI_PUZZLE_PLAN.md`와 `design/AIT1116A01/preview.html`로 견주고 대표 객관식 답을 받아 고른 안의 1차(저장 형식 변경 없는 범위) 구현. 검증 기준: 순수 계산 단위 시험, 앱 Debug 빌드, 시뮬레이터 튜토리얼 새 순서·AI 연결 장면 사진, 번역 점검. 못 하는 것: 실기기·실제 AI 왕복. 남은 것(2026-11-16 세션 종료 시): 시뮬레이터 사진, 승차 후보 시험 재실행 확인, `generate.py`, 서버 배포(대표 지시 뒤).
- SRL1116A01: 공통 규칙 — 서버에서 받아 쓰기와 수집·검토·배포(대표 지시 2026-11-16 「문자 메시지 룰이랑 알람 룰, AI가 했던 것들 중에 공통으로 적용할 수 있는 룰들은 서버에서 업데이트를 받아서… 내가 확인해서 수집해 업데이트할 수 있게 약관에도 넣어줘」, 객관식 답: 동의 = 「AI 연결 때 함께 묻기」(기본 꺼짐), 수집 범위 = 「가게→분류도 포함」(두 기기 이상일 때만 검토 목록), 알림 규칙 = 「앱별 기본값도 포함」, 받기 = 「기본 켜짐」). 원인: 규칙 저장소(AIX1114A01 P3)는 사용자마다 따로라 한 사람의 AI가 알아낸 형식이 다른 사람에게 가지 않음. 해결: 설계 `docs/SHARED_RULES_PLAN.md`. 서버 `src/shared.js`(받기 `GET /shared/rules`, 후보 올리기 `POST /shared/candidates`, 관리 `GET /shared/admin/candidates`·`POST /shared/admin/publish`), 대표 Mac에서 서명해 내보내는 `scripts/shared-rules/admin.mjs`, 앱은 서명 확인 뒤 사용자 규칙 다음 차례로 적용·전체/규칙별 끄기·올리기 전 거르기. `PRIVACY.md`와 새 `TERMS.md`에 초안 문구. 검증 기준: 서버 `npm test`, `TaptionRules` 패키지 시험, 앱 관련 단위 시험, Debug 빌드. 서버 배포·서명 키 만들기·실기기 확인은 대표 지시 뒤.
- TVX1116A01: 여행 모드 A안 「한 화면으로 정리」(대표 지시 2026-11-16 「A안부터」, B안 TVY1116B01·C안 TVZ1116C01은 따로 만든 작업 공간 세션에서 병렬). 원인: 여행 카드를 두 번 눌러야 열리는데 단서가 없고, 고치기·지우기·순서 바꾸기·지우기가 길게 누르기·밀기로만 되며, AI 가져오기는 예전 지도 여행 모드로 건너가야 하고(6~7번 탭), 가계부에 그 여행이 없으면 「지출 넣기」가 폼 대신 가계부를 열고, 빈 화면에 누를 단추가 없음. 해결: 카드·깃발 한 번 탭으로 날아가 바로 열림, 카드에 ⋯ 메뉴(깃발 색·고치기·지우기, 길게 누르기도 그대로), 여행 화면 + 메뉴와 지구본 아래에 「AI로 만들기」, 붙여넣기 배너·중계로 받은 계획도 가져온 뒤 새 여행 화면으로 열림(「지도에서 일정 보기」와 예전 지도 여행 모드 진입은 없앰 — 남은 죽은 코드는 따로 걷어냄), 코스 목록에 「순서 편집」 단추(손잡이·지우기 보임), 「지출 넣기」는 여행 장부가 없으면 만들고 바로 폼, 여행이 없을 때 안내와 핀이 없을 때 「곳 더하기」 단추. 저장 형식 변경 없음. 검증 기준: 관련 단위 시험, 앱 Debug 빌드, 시뮬레이터 화면 사진(카드 한 번 탭 → 여행 화면, ⋯ 메뉴, 순서 편집, + 메뉴), 대표 기기에서 손으로 확인.
- BGM1115A01: 영상 재생 음악 10곡을 일레븐랩스 뮤직으로 바꾸기(대표 지시 2026-11-15 「그래 우리 음악 10곡 바꾸자」). 원인: 지금 곡은 코드로 합성한 소리(BGM1104A01)라 단조로움. 해결: 같은 파일 이름·곡 제목(`MapHomePlaybackMusicTrack`)에 맞는 분위기로 곡당 약 1분, 반복해 이어도 어색하지 않게 만들어 `TaptionPlan/Audio/PlaybackMusic/*.m4a`만 교체(AAC 44.1kHz 스테레오, 코드 변경 없음). 검증 기준: 10개 파일 길이·코덱 확인, 음량 맞춤(LUFS), 관련 단위 시험·Debug 빌드, 영상 내보내기에서 음악이 들림(시뮬레이터), 쓴 크레딧 기록. **진행(2026-11-16)**: 10곡 교체·주석 갱신. `MapHomePlaybackMusicTests` 13건 통과(2026-11-16, 시험 2곳 고침). 남은 것: 대표가 귀로 확인(가사 섞임 여부 포함).
- PRF1116A01 남은 것(2026-11-16): 고침 2(지도 위 표지 비동기 그리기)·고침 3(시간 끌기 카메라 직접 전달)은 기기 전후 측정·단위 시험·Debug 빌드 통과로 끝남(`docs/PERFORMANCE_PLAN.md` 「전후」, `test.md` PRF1116A01). 남은 기준: 지도 끌기 12초 360프레임(합격선 648). 실험에서 시간 막대를 `drawingGroup`으로 한 장으로 합치면 715~718프레임·끊김 0~1(시간 끌기도 321~337)이 됐으나 유리 면(`ultraThinMaterial`)이 바뀌어 보일 수 있어 대표가 화면을 보고 정해야 함. 그 밖에 콜드 실행 3.7초(합격선 3초), 날짜 바꾼 뒤 끊김, 가계부 다시 열기 148ms, 하루 재생 20ms 넘는 틱 17%는 그대로.
- PRF1116A02: PRF1116A01의 남은 성능 일(대표 결정 2026-11-16: 지도 끌기 = (가) 「유리는 두고 위만 합침」, 진행 = 「세 작업 끝난 뒤 메인 세션에서」). 원인: 지도 끄는 동안 시간 막대 안 조각 수십 개(구간·눈금·글자마다 그림자 8겹)가 MapLibre 위에서 따로 합성됨. 해결 1: 숫자 칸·구간·눈금·시각 글자만 `drawingGroup` 한 장으로 합치고, 유리 바탕(`TaptionRaisedFace`의 `ultraThinMaterial`)·터치 면·손잡이는 밖에 둠. **해결 1 끝(2026-11-16 밤, `test.md` PRF1116A02: 지도 끌기 717·시간 끌기 345, 대표 기기 눈 확인만 남음).** 해결 2 이후: 콜드 실행·날짜 바꾼 뒤 끊김·가계부 다시 열기·재생 틱·대기 CPU를 하나씩. 검증 기준: 시뮬레이터 전후 사진으로 화면 같음, 관련 단위 시험·Debug 빌드, 아이폰 11 Pro Release+BENCH 3회 중앙값(지도 끌기 648프레임·크게 끊김 2 이하), 맥 부하 기록. **덧붙임(MRG1117A01, 2026-11-17)**: 시간 막대 `drawingGroup`이 들어간 385341ba부터 시뮬레이터 시험 호스트가 막 뜬 뒤 메인 스레드가 0.7~2.9초 바빠짐(바로 앞 2fbb6009는 0.6~0.8초, `test.md` MRG1117A01). 기기 콜드 실행(전 3,799 → 후 3,997ms)에 같은 비용이 있는지 확인 필요. → PRF1117A01에서 기기 번갈아 6회씩 재 보니 차이 없음(범위 안).
- PRF1117A01: 아이폰 11 Pro 콜드 실행(`launch ready_ms`)을 합격선 3,000ms 아래로(대표 지시 「다 끝나면 합치고 성능 작업 진행해」). 지금 가운데 값 약 3,800~4,000ms. 원인 후보: (1) PRF1116A02의 시간 막대 `drawingGroup` 첫 그리기 비용(시뮬레이터 시험 호스트 근거), (2) 앱 시작→첫 화면→하루 자료 적재 중 어느 단계가 큰지 아직 안 잼. 해결: 측정 전용으로 시작 게이트마다 프로세스 시작부터의 시각을 `PRFBENCH stage` 줄로 찍고, 콜드 실행만 재는 짧은 모드를 더한 뒤, 같은 판에서 `-benchHide=flat` 있음/없음을 번갈아 5회 이상 재고, 큰 단계부터 하나씩 줄인다. 화면 모양·홈 배치·저장 형식·권한은 그대로, 효과가 오차 안이면 되돌린다. 검증 기준: 아이폰 11 Pro Release+BENCH 번갈아 5회 이상 가운데 값(범위·맥 부하), 콜드 실행 3,000ms 이하가 목표, 바꾼 파일의 단위 시험·Debug 빌드, 마지막 `TaptionPlanTests` 전체 실패 0. 로그 `build/validation/PRF1117A01/`. 상태(2026-11-17 새벽): `drawingGroup` 첫 그리기 비용은 기기에서 없음(번갈아 6회씩, 차이 범위 안). 고침 4(시작 막대 값을 셸 본문 밖으로) 끝 — 연속 실행 어제 기준 2,539 → 2,109ms(합격), 설치 직후 3,882 → 3,422ms(아직 넘음). 첫 읽기 미리 걸기는 오차 안이라 되돌림(`docs/PERFORMANCE_PLAN.md` 「콜드 실행」, `test.md` PRF1117A01). 남은 기준: 설치 직후(디스크 읽기) 콜드 실행 3,000ms 이하 — 첫 읽기 12MB 중 장소 9.5MB가 다음 후보. 그 전까지 지우지 않음.
- PRF1117A02: 남은 성능 항목을 차례로(대표 지시 「성능 작업 진행해」, 2026-11-17 결정: 콜드 실행은 멈추고 다음 항목으로). 대상: ① 날짜 바꾼 뒤 3초 끊김(프레임 116~118, 최대 간격 145~154ms) ② 대기 10초 메인 CPU(약 2.65초) ③ 하루 재생 20ms 넘는 틱 17% ④ 가계부 다시 열기 최대 간격 148ms. 원인(지금 아는 것): ②는 지도 위 표지 층이 대부분(빼면 0.2초) — 화랑이(30Hz)·집 고양이·집 하늘·집 날씨(각 24Hz) `TimelineView`가 따로 돌아 초당 여러 번 SwiftUI 갱신이 일어남. ①③④는 함수 단위 원인을 못 봄(Time Profiler가 기기를 오프라인으로 봄). 해결: 측정 전용(BENCH)으로 메인 스레드 표본기(1ms마다 메인 스택을 떠 앱 함수는 주소만 숫자로 찍고 맥에서 `atos`로 풂)와 항목만 고르는 `-benchOnly=`·재생 측정을 더해 원인을 가른 뒤, 큰 것부터 하나씩 줄인다. 화면 모양·홈 배치·마스코트 크기·저장 형식·권한·저장소 읽는 범위는 그대로, 직접 그리기 120Hz·SwiftUI 레이아웃 60Hz 상한을 지킨다. 효과가 오차 안이면 되돌리고 패치·근거만 남긴다. 검증 기준: 같은 판에서 비교 인자로 번갈아 항목당 3회 이상 가운데 값(범위·맥 부하), 아이폰 11 Pro Release+BENCH; 바꾼 곳의 단위 시험·Debug 빌드, 화면이 바뀔 수 있으면 시뮬레이터 전후 사진, 마지막 `TaptionPlanTests` 전체 실패 0. 로그 `build/validation/PRF1117A02/`. 상태(2026-11-17 낮): 고침 5(집 그림 따로, 대기 2,957 → 2,001ms)·6(범위 정렬, 날짜 최대 간격 148 → 65ms)·7(사진 찾기, 재생 최대 간격 100 → 54ms)은 기기 번갈아 3회로 확인, 날씨 다시 풀기는 오차 안이라 되돌림(`test.md` PRF1117A02). 이어서: 관련 시험 939건·`TaptionPlanTests` 전체 3,012건 실패 0, 고침 5 화소 비교 시험 통과, 언어 설정 고침은 오차 안이라 뺌, 가계부는 홈 덮기가 원인 아님(빼면 185ms로 나빠짐) — 시트 전환 중 루트 갱신이라 대표 결정 대기. 남은 기준: 아이폰 11 집 그림 눈 확인, 가계부 다시 열기(약 112ms), 날짜 40ms 넘는 끊김 3 이하, 긴 날로 재생 다시 재기. 그 전까지 지우지 않음. 고침 9(대표 결정 2026-11-17 밤, 끝 — 다시 열기 123 → 112ms, 모양 같음, `test.md`): 가계부 도구 막대 「…」 메뉴를 UIKit 단추(`UIMenu` + `UIDeferredMenuElement`)로 바꿔 눌렀을 때만 항목을 만든다(SwiftUI `Menu`는 시트를 열 때 내용을 미리 만들어 약 11ms). 기준: `-benchBefore=lmenu`(예전 SwiftUI 메뉴)와 같은 판 번갈아 3회 이상 범위가 갈라지고, 단추 모양·위치·접근성 이름·메뉴 항목·내보내기 공유가 같음(라이트·다크 전후 사진 `build/validation/PRF1117A02/menu/`). 아니면 되돌리고 패치·숫자만.
- INB1114A01: 위젯 「AI」 탭을 「내역」과 「AI」로 나누고 날짜별로(대표 지시 2026-11-14 「수신한 날짜랑 선택된 날짜랑 동일하게… 문자 수신한 거는 내역으로 나눠… AI 탭은 AI한테 맡긴 일 전체, 메인 메뉴의 AI가 한 일을 날짜별로」). 해결: 탭 「지출·확인·일정·메모·내역·AI」. 「내역」은 받은 결제 문자·알림 가운데 받은 날이 고른 날인 것, 「AI」는 그날 맡긴 일(맡긴 때 기준, 아직 못 올린 것은 오늘) + 그날 「AI가 한 일」(전 → 후, 어느 AI, 시각; 되돌리기는 메뉴에 그대로) + 「AI에게 요청하기」. 맡긴 일이 없을 때 판이 길게 늘어나던 빈 스크롤도 없앰. 검증 기준: 단위 시험(날짜 거르기), 앱 Debug 빌드·시뮬레이터 화면, 대표 기기에서 날짜를 바꿔 그날 것만 보임.
- PSH1114A06: 푸시 알림(계획 P6). 해결: 서버가 APNs로 푸시를 보냄(`src/apns.js`, 키는 서버 비밀값 `APNS_KEY_P8`·`APNS_KEY_ID`·`APNS_TEAM_ID`, 없으면 건너뜀). AI가 명령을 보내거나 일을 끝내거나 규칙을 바꾸면 조용한 푸시로 앱을 깨워 바로 반영, 질문·확인 필요는 보이는 알림(내용 없이 일반 문구만). 기기 토큰은 봉인해 저장, 모두 끊기·PIN 초기화 때 삭제. 한도: 조용한 푸시 하루 60·보이는 알림 20. 앱: 푸시 권한 항목, AI 연결이 있을 때만 등록, 토큰 올리기, 푸시를 받으면 명령·답·규칙·일 목록을 바로 맞춤. 5분 확인은 예비로 그대로. 검증 기준: 서버·앱 단위 시험, 대표가 키를 넣은 뒤 잠긴 폰에 질문 알림이 오고 조용한 푸시로 30초 안에 반영. 제한: 실제 전달은 한 번도 확인 못 함, App ID에 Push Notifications가 켜져 있지 않으면 TestFlight 서명이 실패할 수 있음(자동 갱신에 기대는 중), 백그라운드에서 질문 푸시를 받으면 일반 문구 알림과 상세 알림이 둘 다 남음, 강제 종료·저전력에서는 iOS가 조용한 푸시를 안 줄 수 있음. 대표가 할 일: App ID에 푸시 켜기, APNs 키 만들어 세 값 넣기.
- KMP1114A04: 카카오 지도를 다른 지도와 완전히 같게(대표 객관식 답 2026-11-14 「다른 지도와 완전히 같게」, `docs/ACCURACY_PLAN.md` K1~K5). 해결: 카카오 지도 위에 다른 지도와 같은 화면 층을 올림. 카카오에는 좌표→화면 변환이 없어 화면 세 점의 지도 좌표로 식을 만들어 매 화면 계산(`MapHomeKakaoProjection`), 기울이기는 끔. 카메라 명령(현재 위치·집·따라가기)·누르기·길게 누르기·끌기·재생·경로선(지난·실제·예상·지하철)까지 같은 입력으로 받음. 앞서 넣은 한 장 그림 방식(KMP1114A03)은 걷어 냄. 검증 기준: 단위 시험(변환식 8건), 앱 Debug 빌드, 대표 기기 카카오 지도에서 핀·화랑이·말풍선·사진·발자국·날씨가 다른 지도와 같고 지도를 끌면 붙어 다님. 제한(기기에서만 확인 가능): 화면 좌표 단위(점/화소) 가정이 틀리면 표시 전체가 어긋남, 끌 때 표시가 지도보다 살짝 늦게 따라올 수 있음, 카메라 높이 비율을 처음에 추정하고 보정해 시작 때 배율이 한 번 바뀌어 보일 수 있음, 회전 방향 가정, 경로선 굵기 단위 가정(틀리면 굵게 보임), 예상 경로는 점선 대신 옅은 선+점 무늬, 카카오 로고가 아래 메뉴에 가리는지, 전국 단위로 축소하면 가장자리 표시가 조금 어긋날 수 있음. 지도를 한 번 누르면 진단 기록 `kakao_map_projection_check`가 남아 어긋남 정도를 볼 수 있음.
- AIP1114A05: 앱 파이프라인(계획 P5)과 서버에서 미뤄 둔 두 가지. 해결: 일 목록을 새 모양(`/tasks?v=2`)으로 받아 「답 기다림」·「기한 지남」·맡은 AI·n번째 시도를 보임, 명령의 `taskId`를 「AI가 한 일」에 남겨 일 줄 아래에 그 일로 바뀐 것을 보이고 한 번에 되돌림, 거절된 명령도 사유와 함께 기록, 새로 끝난 일은 알림 하나(앱이 앞에 있으면 띠), 못 올린 일 재시도. 서버: 일 가져가기·완료는 쓰기 권한(읽기 연결은 목록과 안내만), 명령 대기열 100건·넘치면 `queue_full`로 거절. 검증 기준: 앱·서버 단위 시험, 서버 배포, 대표 기기에서 알림·일 줄의 편집 목록·되돌리기. 제한: 화면·알림은 기기 확인 전, 배포하면 읽기 전용 연결의 AI는 일을 맡지 못함(「기록 수정 허용」을 켜야 함), 본문을 못 읽은 명령·끊긴 연결·사용자가 거부한 묶음은 거절 기록에 안 남음, 같은 편집이 일 줄 아래와 「AI가 한 일」 두 곳에 보임.
- TSH1114A26: 여행 공유 1차(대표 지시 2026-11-14 밤 「여행 공유 1차 구현 시작해」, 객관식 답: 범위 「계획 + 가계부 + 공지」, 「지금 바로 같이」). 설계는 `docs/AI_RELAY_PLAN.md` E절. 범위: 주인이 링크+비밀번호로 공유를 만들고 최대 10명이 닉네임으로 참여, 여행 계획을 함께 고침(고치는 칸만 잠금·누가 고치는 중인지 보임), 여행 가계부(공유/개인 공개/개인 비공개 — 비공개는 올리지 않음)와 정산, 공지(확인 누르기·누가 확인했는지). 서버는 여행 하나를 방(Durable Object) 하나로 맡고 **기기에서 암호화한 자료만** 받음(서버가 아는 것은 방 id·참여 기기 수·시각·크기). 주인만 지우기·비밀번호 바꾸기·내보내기. 방은 여행 끝 +30일에 자동 삭제. **넣지 않는 것: 친구 위치 공유(위치기반서비스사업 신고가 먼저)**. 푸시가 꺼져 있어 화면을 닫고 있을 때의 공지 알림은 앱이 다음에 깨어날 때까지 늦음. 정할 것의 1차 기본값(내 판단, 대표 확인 필요): 인터넷이 없으면 보기만(편집은 연결됐을 때), 주인이 정산을 마감하면 공유 지출 잠금, 개인(공개) 지출은 쓴 사람만 고침, 앱 없는 일행은 주인이 이름만 더해 몫을 나눔, 예산은 공유 예산 하나. 순서: ① 규약 문서와 서버(방·참여·잠금·실시간·보관) ② 앱(암호화·동기화·화면) ③ 서버 배포·TestFlight. 검증 기준: 서버·앱 단위 시험(암호화 왕복·잠금·인원·만료·비밀번호 잠금), 두 기기(아이폰 11 + 다른 기기)로 함께 고치기·가계부·공지 확인. 대표 결정(2026-11-15 객관식): 장소는 이름만 보내고 좌표는 올리지 않음 / 초대 링크는 앱 전용 링크만(붙여넣어 참여) / 공유 중인 여행은 AI의 여행 편집·날짜 통째 옮기기·계획표 되돌리기를 1차에 막음 / 자동으로 들어온 지출은 올리지 않음(선호 없음 → 권고안). 공유 예산은 「내 일상에서 보낸 예산」과 따로 둠(메인 세션 결정). **진행(2026-11-15)**: 서버·패키지·앱 0단계·묶음 A·B·C를 main에 합침, 번역 12개 언어, 전체 단위 시험 2,918건 통과(`test.md` TSH1114A26). 서버 배포·빌드 344 올림(2026-11-15, `test.md` TFB1114A344). 남은 것: 두 기기 실기기 확인(실제 WebSocket 왕복·화면 눈 확인), 대표 결정(자동 기록을 손으로 「공동」으로 올리는 것 허용 여부, 일정 상태 바꾸기·기한 늘리기 화면). **대표 결정(2026-11-15 객관식)**: 자동 기록을 손으로 「공동」으로 바꾸면 올라가는 것 = 지금처럼 허용; 공유 여행의 일정 상태 바꾸기 = 기기 확인 뒤 열기; 패키지 이동 3단계 = 예전 동작을 하나씩 새 등록부 동작으로.
- SCG1115A01: 단축어 추가 안내의 하단 단추 모양이 쪽마다 다름(대표 지시 2026-11-15, 화면 캡처 2장 「하단 메뉴 스타일을 동일하게, 알람이랑 문자도 동일하게」). 원인: 1쪽은 큰 단추 하나, 2쪽부터 회색 단추+이전·다음을 따로 그림. 알림 따라 하기 창은 또 다른 배치. 해결: 공용 `BokkiGuideActions`(큰 단추 + 이전·다음 줄)를 문자용·알림용 팝업과 알림 따라 하기 창이 함께 씀. 새 문구 없음. 검증 기준: Debug 빌드, 구조 점검, 번역 점검, 시뮬레이터 화면 확인(1쪽·2쪽·마지막 쪽). **진행(2026-11-15)**: 구현·빌드·점검 끝. 남은 것: 화면 눈 확인(대표 기기).
- ASM1115A01: AI 연결 화면 정리(대표 지시 2026-11-15 캡처 「사용자가 굳이 몰라도 되는 내용… 30일 말고 일주일… 여기 있는 메뉴 다 지우고 싶은데」, 객관식 답: 연동 키 = 「데이터 보호 화면으로 옮기기」, 기록 공유 = 「지금 값 유지, AI가 물으면 바꾸기」). 원인: 기록 공유·서버 보관 기간 고르기와 연동 키 구역이 AI 연결 화면에 그대로 드러남. 해결: 두 구역을 화면에서 없앰. 공유 수준은 저장된 값 그대로(기본 하루 요약), AI의 요청·승인 경로는 그대로. 보관 기간은 30일로 둔 기기를 한 번 7일로 내리고 서버의 날들을 지워 다시 올림(`AssistantRetention.retireMonth`). 「새 키로 바꾸기」는 데이터 보호 화면 맨 아래 「AI 서버 기록 모두 지우기」로 옮김. 검증 기준: `retireMonth` 단위 시험(30→7·지우기 요청, 1·7은 그대로), 관련 Assistant 시험, Debug 빌드, 구조 점검, 번역 12개 언어 점검. **진행(2026-11-15)**: 구현·시험 끝(`test.md`). 남은 것: 대표 기기 눈 확인.
- UIF1115A01: AI가 할 수 있는 일·AI가 한 일·AI 규칙·단축어·Siri·받은 문자 화면의 글자가 너무 크고 진함(대표 지시 2026-11-15 캡처 4장, 이어서 「받은 문자」 캡처 「전체 앱의 스타일에 맞게 통일」). 원인: 이 화면들은 글자 크기를 정하지 않아 앱 기본값(17+2)으로 그려짐. AI 규칙은 목록 배경도 시스템 회색. 해결: 다른 설정 목록과 같은 `.font(.taptionStyle(.subheadline))`·`tpListStyle`·`tpSurface` 줄 배경. 「되돌리기」 단추는 footnote 굵게. 검증 기준: Debug 빌드, 구조 점검, 대표 기기 눈 확인. **진행(2026-11-15)**: 구현·시험 끝(`test.md`). 남은 것: 대표 기기 눈 확인.
- RMN1114A22: AI 쪽 남은 것(대표 승인 계획 2026-11-14 밤 「남은작업 중 니가 할 수 있는거 모두 구현」). 해결: ① AI가 일정의 장소·예상 지출을 읽고(장소 이름은 공유 수준이 「머문 곳 이름」일 때만, 좌표는 싣지 않음) 쓰기(`addSchedule`/`updateSchedule`에 장소 이름+좌표·예상 지출·장소 지우기), ② 빠졌던 동작 4개(장소 종류 바꾸기·지도 활동 색·근처 메모 알림 스위치·장식 벗기 — 모델 함수를 더함, 화면은 그대로), ③ 「AI가 정리한 N건」 배너가 새 기록에 바로 갱신. 새 동작은 빌드 344부터. 검증 기준: 앱·서버 단위 시험, 서버 배포, 대표 기기 확인.
- RMN1114A23: 일정·여행 화면 남은 것(같은 계획). 해결: 도착 카드 설정 설명을 일반 일정 포함으로, 붙여넣기 배너와 도착 카드가 겹치지 않고 쌓이게, 계획과 실제에 날짜 이동, 카카오 지도일 때 계획·실제 경로 겹쳐 보기(깔끔하게 안 되면 Apple 지도로 두고 보고). 검증 기준: 단위 시험, 시뮬레이터 스크린샷, 대표 기기 확인.
- RMN1114A24: 묵은 코드 일(같은 계획). LOC1104A01(GPS 끊김 표시 시험)·LAG1107A01(시작 직후 예상 경로 중복 재고 줄이기)·SHL1111A01(Siri 호출 문장 12개 언어)·REV1107A02(가로 화면 시뮬레이터 확인)와, 패키지 코드가 앱 번들의 번역을 찾는지 보는 시험(패키지 이동의 선행 조건). 검증 기준: 항목별 시험·스크린샷. 각 항목의 원래 줄은 「코드로 할 일」에 있음.
- RMN1114A25: 패키지 이동의 나머지(같은 계획, `docs/AI_RELAY_PLAN.md` 「P4의 남은 순서」 1~4). 위 셋을 합치고 전체 시험이 통과한 뒤 시작. 5단계(적용·되돌리기 본체·화면)는 하지 않음. 검증 기준: 단계마다 앱 시험, 마지막에 Release 빌드, TestFlight 344.
- DOC1114A21: 개발 문서를 343 기준으로 맞춤(대표 지시 2026-11-14 「개발 문서 업데이트 하고 남은 작업 알려줘」). 해결: `DEVELOPMENT.md`에 2026-11-14 규칙(AI 동작 더하는 법·서버 먼저 배포·일정의 선택 칸·도착 카드·계획과 실제·사진 차례)과 함정 4건, `docs/AI_RELAY_PLAN.md`에 단계별 진행 상태와 패키지 이동의 남은 순서, `docs/NEXT_PLAN.md`를 343 기준으로 다시 씀(먼저 볼 것 8가지·다음 코드 일), `PRIVACY.md`에 AI에게 맡기는 일·AI 규칙의 서버 보관·장소 사진 출처·일정 장소 문단, README 링크. 문서 전용이라 앱 시험·빌드 없음. 남은 것: `PRIVACY.md`의 새 문단은 대표가 읽고 확정(공개 방침), 영어 문단은 구글 사용자 데이터 절에만 있어 그대로.
- LDN1114A20: 가계부 목록은 최신이 위로(대표 지시 2026-11-14, 화면 캡처와 함께). 원인: LDU1111A01에서 날짜도 같은 날 안도 오래된 것부터로 정해 둠. 해결: 날짜 묶음과 같은 날 안 모두 최신이 위. 검증 기준: 묶음 단위 시험, 대표 기기에서 가계부를 열면 오늘이 맨 위.
- APV1114A16: AI 승인 항목을 바로 실행으로(계획 AIX1114A01 D절, 대표 객관식 답 「전부 바로 실행」 2026-11-14, 다시 고름 2026-11-14 밤). 해결: 지금 `requestApproval`로 승인을 받는 항목(공유 범위·보관 기간·백업 등)을 항목별 스위치가 켜져 있으면 바로 실행하는 동작으로. 되돌릴 수 없는 것은 「지우는 일」 묶음·「되돌릴 수 없는 일이에요」 표시. 앱 잠금·PIN·전부 지우기는 넣지 않음(대표 결정). 검증 기준: 앱·서버 단위 시험, 서버 배포, 대표 기기 확인. 구현됨(새 동작 6개, 빌드 343부터): 공유 수준 낮추기(켬)·높이기(꺼짐), 보관 기간 줄이기(켬)·늘리기(꺼짐), 건강 연동 끄기(꺼짐·되돌릴 수 없음), 백업 화면 열기(켬). 공유 수준·보관 기간을 되돌리면 서버의 날들을 지우고 다시 올림.
- ARN1114A17: 앱이 꺼져 있어도 도착 알림(대표 선택 2026-11-14 밤). 해결: 오늘의 좌표 있는 일정을 위치 알림(`UNLocationNotificationTrigger`)으로 예약, 감시 지역 20개 한도를 근처 메모와 나눠 씀, 가까운·이른 일정 우선, 날마다·일정이 바뀔 때 다시 맞춤, 알림을 누르면 도착 카드. 검증 기준: 예약 대상 고르기 단위 시험, 앱 Debug 빌드, 대표 기기에서 앱을 끈 채 도착 알림. 구현됨. 대표 결정: 그날 아침부터 예약. 제한: 앱이 그날 한 번도 깨어나지 않으면 예약 안 됨, 예약할 때 이미 반경 안이면 안 울림, 일정 창 1시간보다 더 전에 울린 것은 도착으로 치지 않아 두 번 울릴 수 있음, iOS가 늦추거나 거를 수 있음, 도착 자리 8~10곳.
- PLB1114A18: 일반 일정에 장소(좌표)·예상 지출 칸(대표 선택 2026-11-14 밤). 해결: `PlanRecord`에 선택 칸을 더하고 일정 편집 화면에서 넣게 함, 도착 카드와 「계획과 실제」의 비용 비교가 여행 밖 일정에서도 되게 함. SQLite가 정본이므로 기존 기록·백업(TAPTBK03/02) 읽기 호환을 시험으로 입증. 검증 기준: 저장·읽기·백업 왕복 단위 시험, 앱 Debug 빌드, 대표 기기 확인. 구현됨(`PlanRecord`에 선택 칸, 스키마·포맷 버전 그대로). 대표 결정: 쓴 돈은 그 일정을 실제로 한 시간 안의 지출 전부. 제한: 342 이하 빌드가 일정을 고치면 그 일정의 장소·예상 지출이 사라짐, 지출은 추정이라 상관없는 것이 섞일 수 있음(흐리게 표시), 예상 지출을 넣은 일정에만 적용, 캘린더 고정 일정·반복이 만든 하위 일정에는 장소 없음. 남은 일: AI 앱 상태와 일정 더하기·고치기 명령에 새 칸 싣기, 도착 카드 설정 설명 문구 갱신.
- PKG1114A19: AI 코드 패키지 이동 4단계(대표 선택 2026-11-14 밤, PKG1114A10의 남은 일). 해결: 호스트 프로토콜·`AssistantEnvironment` 정의, `relayRequest`의 잠금·공유 수준 주입, 동작 등록부를 읽기/적용으로 나눠 명령·파서 이동, 가능한 데까지 적용·되돌리기·화면 이동. 동작 변경 없음. 검증 기준: 앱 시험·Release 빌드 통과. 1·2단계 완료(환경 주입으로 등록·PIN·연결 키·맡긴 일·질문 저장소·요청 만들기를 Kit으로, 동작 등록부의 이름표·읽기를 Protocol로), 3단계는 전송 조각만. 남은 일(멈춘 이유: 「AI가 한 일」에 저장되는 동작 종류가 앱의 동작 목록을 읽어 복원돼 등록 순서를 바꾸면 저장 로그 항목이 사라질 수 있음, 적용까지 옮기면 호스트 메서드 40개 초과): 값 타입 이동 → 동작 46개를 읽기형·적용 extension으로 → 명령·파서 본체 → 좁은 `AssistantCommandHost`(6~8개) 위에 저널·실행기·로그 → 묶음별 호스트. 문구가 든 코드 이동은 패키지에서 번역 조회가 되는지 시험이 먼저. 패키지가 `TaptionWatchSync`에 의존하게 됨.
- PVR1114A13: 「계획 vs 실제」 비주얼라이저(대표 지시 2026-11-14). 해결: 전용 뷰 파일로 — 타임라인에서 계획(반투명 점선)과 실제 기록(실선)을 겹치거나 나란히, 시간·비용 차이에 「+25분」「-5,000원」 뱃지, 지도에서 계획 경로(점선)·실제 경로(실선)를 토글 하나로 겹쳐 보기, 지연·예산 초과가 감지되면 「남은 일정 AI로 재조정」 버튼(차이 요약을 AI 일로 중계 서버에 올림). 검증 기준: 차이 계산 단위 시험, 앱 Debug 빌드, 대표 기기에서 화면 확인. 큰 기존 파일에 덧붙이지 않음. 구현됨(메뉴 › 앱 › 「계획과 실제」, 홈에서 고른 날). 제한: 비용 비교는 여행 일정만(일반 일정에 예산 칸 없음), 일반 일정은 기록을 일정에 이어야 실제가 보임(시간 겹침으로 짝짓지 않음), 계획 경로는 곳을 순서대로 이은 선, 카카오 지도 겹쳐 보기 없음, 화면 안 날짜 이동 없음, 서버를 앱보다 먼저 배포해야 함(새 일 종류 `replan`).
- ARC1114A14: 일정 장소에 도착하면 뜨는 컨텍스트 카드(대표 지시 2026-11-14). 해결: 전용 매니저·뷰 파일로 — 당일·여행 일정 중 좌표가 있는 곳의 반경(150~200m) 진입을 포착, 일정당 한 번만, 앱 상단 카드(백그라운드면 로컬 알림을 누르면 카드), 내용은 장소 이름·메모·체크리스트(완료 토글)·예상 예산/결제 수단. 검증 기준: 도착 판정·쿨다운 단위 시험, 앱 Debug 빌드, 대표 기기에서 실제 도착 때 카드. iOS가 실제로 준 위치 이벤트만 씀. 구현됨. 제한: 좌표가 있는 일정은 여행 일정 핀뿐(일반 일정에 장소 칸 없음), 앱이 꺼져 있으면 도착을 모름(지오펜스를 새로 등록하지 않음), 결제 수단 줄 없음(모델에 칸 없음), 체크 완료는 기기에만 저장(백업·동기화 안 됨), 일정이 끝난 뒤 도착하면 안 뜸, 여행 붙여넣기 배너와 자리가 겹칠 수 있음.
- ABA1114A15: AI가 정리·교정한 내역의 전/후 보기(대표 지시 2026-11-14). 해결: 전용 컴포넌트·스토어 파일로 — AI 명령이 반영될 때 변경 전·후 요약을 기기 이력에 남기고, AI 요약 영역에 「AI가 정리한 N건」 배너 → 전/후 비교 카드 목록, 항목별 「원래대로 되돌리기」. 이미 있는 「AI가 한 일」 기록·되돌리기를 다시 씀. 원본 센서 자료는 건드리지 않음. 검증 기준: 요약·되돌리기 단위 시험, 앱 Debug 빌드, 대표 기기에서 확인. 구현됨(메모 패널 「AI」 탭의 배너, 바뀐 기록의 날짜로 묶음). 제한: 이동–지출 연결 요약은 없음(지출에 이동 구간을 잇는 칸 없음), 배너 건수는 패널이 뜰 때와 시트를 닫을 때만 갱신, 이전 기록은 예전 글 그대로, 화면은 띄워 보지 않음.
- PSH1114A12: 푸시 권한 항목(`aps-environment`)을 잠시 뺌. 원인: TestFlight 341 아카이브가 「프로비저닝 프로파일에 Push Notifications가 없다」로 서명 실패(App ID에 푸시가 아직 켜져 있지 않음). 해결: 앱·Debug 권한 파일에서 `aps-environment`만 빼고 나머지 푸시 코드는 그대로 둠 → 341은 푸시 없이 나가고 5분 확인이 그대로 일함(토큰 등록만 실패). 되살리는 법: 대표가 Apple 개발자 사이트에서 App ID `com.taption.plan`에 Push Notifications를 켠 뒤 두 권한 파일에 `aps-environment`(배포 `production`, Debug `development`)를 다시 넣고 빌드. 검증 기준: 341 아카이브·업로드 성공. 남은 것: 푸시 전체(App ID 설정, APNs 키와 서버 비밀값 3개, 권한 항목 되살리기, 실기기 확인).
- PKG1114A10: AI 코드 패키지 이동(계획 AIX1114A01 P4) 1~3단계. 해결: 동작을 바꾸지 않고 위치만 옮김 — 명령 값·순수 읽기 함수·질문·가리기 → `TaptionAssistantProtocol`, 가계부 값 타입·정산 계산 → `Packages/TaptionLedgerCore`, 중계 키 보관·주소·보내기 → `TaptionAssistantKit`. 앱은 `@_exported import`로 그대로 씀. 검증 기준: 앱 시험·Release 빌드 통과, TestFlight 341 아카이브, 대표 기기에서 기존 AI 연결이 유지됨(키체인). 남은 일(멈춘 이유: 옮기기만으로는 안 되고 구조를 바꿔야 함): 호스트 프로토콜·`AssistantEnvironment` 정의와 `relayRequest`의 잠금·공유 수준 주입, 동작 등록부를 읽기/적용으로 나눈 뒤 명령·파서 이동, 등록·PIN·큐·질문 저장소, 적용·되돌리기·UI 이동, 문구가 든 코드를 옮길 때 번역 추출의 패키지→타깃 지도, 옮긴 타입의 시험을 패키지 시험으로, P13(옛 KV 일 코드·옛 별칭·옛 키 제거 — 현장의 334~340이 쓰므로 341 확인 뒤).
- GPH1114A11: 여행 카드 사진 출처에 구글 장소 사진을 다시 넣음(대표가 구글 콘솔에서 Places 하루 30건 상한을 걸고 객관식으로 「다시 넣기(341에 포함)」 2026-11-14. 앞선 「구글 빼자」를 바꾼 결정). 해결: 서버 `/photo/search?source=google`이 Places(New) 공식 API로 이름(+좌표 둘레 2km) 검색 한 번, 첫 사진 주소 조회 한 번을 하고 사진 주소와 「올린 사람 · Google」만 돌려줌. 키는 서버 비밀값 `GOOGLE_PLACES_KEY`(헤더로만 보냄, 없으면 꺼짐). 앱 순서: 찍은 사진 → 위키백과 → 구글 → 위키 공용 → 관광공사 → 카카오 → Mapillary → Unsplash → Pexels → 주변 보기 → 지도 그림. 검증 기준: 서버 단위 시험, 서버 배포, 대표가 키를 넣은 뒤 기기에서 카드에 사진과 출처. 제한: 장소 하나에 구글 호출 두 번(검색·사진)이라 하루 약 30곳까지이고 넘으면 다음 출처로 넘어감, 구글 응답 모양은 실제 호출로 확인하지 못함, 받은 사진을 기기에 하루 두는데 구글 약관의 사진 보관 조건은 대표가 확인해야 함, 못 찾은 곳은 7일간 다시 묻지 않음. 대표가 할 일: `npx wrangler secret put GOOGLE_PLACES_KEY --config wrangler.local.toml`, 키에 Places API(New)만 허용.
- ACT1114A09: AI 동작 묶음 5·6과 규칙 남은 항목(계획 AIX1114A01 P11~P12, B절). 대표 결정(객관식 2026-11-14): 앱 잠금·PIN은 넣지 않음, 전부 지우기는 넣지 않고 복원만. 해결: 분류 차례·내가 만든 분류 지우기, 장소 층, 내 정류장 더하기·고치기·지우기, 하루 카드 항목·시각, 알림 종류 켜고 끄기, 고양이 장식 입히기, 보폭·Watch 수집·Watch 보내기 설정, 새로고침·iCloud 동기화 실행, 추적 끝내기, 캘린더 연결 끊기, 위치 수집·사진 끄기, 백업 복원(비밀번호를 AI가 다루지 않도록 복원 화면 열기만, 스위치 기본 꺼짐). 되돌릴 수 없는 일은 「AI가 한 일」에 「되돌릴 수 없는 일이에요」. 장소 쌍 규칙(`place_pair_mode`)을 이동 수단 판정에 적용(사용자 교정이 없는 구간만, 확정 구간은 건드리지 않음). 새로 받은 AI 규칙을 「AI가 한 일」에 남기고 되돌리기=끄기. 새 동작은 빌드 341부터. 검증 기준: 앱·서버 단위 시험, 서버 배포, TestFlight 341, 대표 기기에서 동작 확인. 제한: 장소 종류 바꾸기·지도 활동 색·근처 메모 알림 스위치·장식 벗기기는 화면에 부를 함수가 없어 하지 않음, 기존 승인 항목(공유 범위·보관 기간·백업)을 바로 실행으로 바꾸는 것은 하지 않음, 서버의 값 목록(하루 카드 항목·알림 종류 등)은 앱 것을 옮겨 적어 앱에 값이 늘면 따로 고쳐야 함, 위치·사진 끄기를 되돌리면 iOS 권한 창이 뜰 수 있음, 장소 쌍 규칙은 장소 표시 이름이 정확히 같아야 맞음, 하루 카드 알림 재예약·Watch 전달·iCloud 동기화·구글 캘린더 끊기는 기기에서만 확인됨.
- ACT1114A07: AI 동작 등록부(앱)와 동작 묶음 1~4(계획 AIX1114A01 P7~P10). 원인: 동작 하나를 더하려면 11곳을 고쳐야 했고, 가계부·일정·기록·설정의 많은 일을 AI가 못 함. 해결: 앱에 `AssistantOperation` 등록부(서버 `actions.js`와 견본 파일로 이름·칸 일치 시험), 가계부(받은 문자 고르기·환율·알림 앱 스위치·넣지 않을 낱말·여행 가계부 만들기/고치기/지우기, 지출의 여행·몫·메모·날짜), 일정(분류·중요·상위 루틴, 완료·미루기·옮기기·멈춤, 시간 있는 여행 일정 더하기/고치기/지우기), 기록(수단 4개, 직접 넣은 기록 지우기, 기록↔일정 잇기, 메모 때 옮기기, 탑승 확인·거절), 설정 표(카카오 지도·사이드바·탈것·메모 표시·화면 열기 5곳). 새 동작은 빌드 341부터(`since`). 검증 기준: 앱·서버 단위 시험, 서버 배포, TestFlight 341, 대표 기기에서 묶음마다 동작 3~4개. 제한: 5·6묶음(분류·장소 순서·색, 알람, Watch 설정, 위치 수집·사진 끄기, 새로고침·동기화)은 하지 않음, 화면 열기 새 대상·표시 옵션 즉시 반영·탑승 후보는 기기에서만 확인됨, 탑승 후보는 지도 화면이 그날을 계산한 뒤에만 있음, 341로 남긴 「AI가 한 일」을 340 이하로 내려가 열면 목록이 비어 보임, 지운 기록을 되돌려도 기록 연결은 복원되지 않음.
- AIP1114A08: AI가 여행 카드 사진 주소 넣기(대표 객관식 답 2026-11-14 「AI 사진 주소」 포함). 해결: 동작 `setTripItemPhoto`(일정 번호 + 사진 주소 + 출처 표시, 또는 떼기). 주소는 https이고 자유 이용 사진 서버 세 곳(위키미디어 공용 업로드·Unsplash·Pexels 사진 서버)만 받음 — 앱과 서버가 같은 목록으로 검사. 주소와 출처 표시만 기기 설정에 두고 사진은 카드가 보일 때 기기가 직접 받아 하루만 둠. 되돌리기 가능. 검증 기준: 앱·서버 단위 시험, 대표 기기에서 AI가 넣은 사진이 카드에 출처와 함께 보임. 제한: 여행 화면이 열려 있는 동안 넣은 사진은 화면을 다시 열어야 보임, 주소가 죽어 있으면 앱이 원래 찾던 사진으로 돌아감, AI가 실제로 찾은 주소인지는 앱이 확인 못 함(허용 서버 밖은 거절).
- PHS1114A01: 여행 카드 사진 출처를 더 늘림(대표가 전달한 대안 2026-11-14, 객관식 답: Apple 주변 보기·Mapillary·관광공사 TourAPI·Unsplash·Pexels 모두. 구글은 대표 결정으로 뺌). 해결: 순서 — 찍은 사진 → 위키백과 → 위키 공용 주변 사진 → (국내) 관광공사 → 카카오 웹 검색 → Mapillary 거리 사진 → Unsplash → Pexels → Apple 주변 보기 → 작은 지도 그림. 관광공사·Mapillary·Unsplash·Pexels는 서버 `/photo/search`가 대신 부르고(키는 서버 비밀값 `TOUR_API_KEY`(없으면 버스 노선의 `TAGO_SERVICE_KEY`)·`MAPILLARY_TOKEN`·`UNSPLASH_ACCESS_KEY`·`PEXELS_API_KEY`, 없으면 그 출처는 꺼짐) 사진 주소와 출처 표시만 돌려줌. 주변 보기는 키 없이 기기에서 그림. 검증 기준: 앱·서버 단위 시험, 서버 배포, 대표 기기에서 카드에 사진과 출처. 제한: 관광공사 주소·응답 모양은 문서를 보지 못하고 쓴 것이라 실제 호출로 확인해야 함(`KorService2/searchKeyword2`), 공공데이터포털에서 TourAPI 활용 신청이 돼 있어야 함, Unsplash·Pexels는 그 장소가 아니라 이름으로 찾은 분위기 사진이라 엉뚱할 수 있음, 각 서비스의 약관·표시 요건은 키를 만들 때 대표가 확인, 주변 보기는 없는 지역이 많음. 대표가 할 일: 쓰고 싶은 출처의 키를 만들어 `npx wrangler secret put <이름>`으로 넣기.
- PHX1114A01: 여행 카드 사진을 더 많이(대표 지시 2026-11-14 「카드에 사진을 최대한 받아오고 싶은데 방법을 찾아줘」, 객관식 답: 위키 공용 주변 사진·웹 이미지 검색·AI가 사진 주소 넣기·없으면 작은 지도 그림 모두). 해결: 찍은 사진이 없는 일정은 ① 위키백과 대표 사진 ② 위키미디어 공용에서 좌표 300m 안의 공개 사진(JPEG·라이선스 있는 것) ③ 장소 이름으로 웹 이미지 검색(서버 `/kakao/image`가 카카오 검색을 대신 부르고 사진 주소·출처 사이트만 돌려줌, 사진은 그 사이트에서 바로 받아 긴 쪽 640으로 줄임) ④ 그래도 없으면 그 자리의 작은 지도 그림 순으로 채움. 위키·공용 사진은 작가·라이선스, 웹 사진은 출처 사이트 이름을 카드에 적음. 웹 사진은 기기에 하루만 두고, 지도 그림은 저장하지 않음. 검증 기준: 앱·서버 단위 시험, 서버 배포, 대표 기기에서 식당·카페 카드에 사진이 뜨고 출처가 적힘. 제한: 웹 사진은 남의 블로그·카페 사진이라 저작권 부담이 있고 엉뚱한 사진이 잡힐 수 있음(이름으로만 찾음), 심사에서 지적될 수 있음, 서버 배포 전에는 ③이 안 됨, 위키 연락처가 없는 빌드는 ①②를 건너뜀, 카카오 검색 하루 한도(검색과 함께 씀)를 씀, 공용 주변 사진은 그 가게가 아니라 근처 풍경일 수 있음. 남음: 「AI가 사진 주소 넣기」(여행 일정에 사진 주소 칸을 더하고 AI 명령·가져오기 형식에 넣기).
- PSN1114A01: 여행 계획 판의 손잡이를 끌면 덜덜 떨림(대표 신고 2026-11-14 캡처 「그냥 한 방에 풀로 보여질 만큼 올리고, 디테일하게 조정할 필요 없어」). 원인: 끄는 동안 4pt마다 판 높이를 바꿔 계획표·지도 맞춤이 계속 다시 계산됨. 해결: 끄는 동안에는 높이를 바꾸지 않고, 손을 떼면 위로 끌었으면 가장 넓게·아래로 끌었으면 반반으로 한 번에 감. 검증 기준: 단위 시험, 앱 Debug 빌드, 대표 기기에서 떨림 없이 한 번에 올라감. 제한: 중간 높이로 맞추는 것은 없어짐(손잡이 옆 지도 접기 단추는 그대로).
- KMP1114A03: 카카오 지도에서 캐릭터 그림이 다르고 집 아이콘·말풍선이 안 나옴(대표 신고 2026-11-14 캡처). 원인: 카카오 지도는 다른 지도의 화면 층을 쓰지 못해 경로선·머문 곳·화랑이만 따로 그리고(KMP1114A02), 화랑이도 요약 화면용 그림(배경 포함)을 썼음. 해결: 화랑이를 다른 지도와 같은 그림(탈것·꾸미기·노선 이름표)으로 바꾸고 말풍선을 오른쪽에 붙임, 집은 다른 지도의 집 그림과 「○일째」를 놓음. 모두 한 장 그림을 지도에 얹는 방식. 검증 기준: 앱 Debug 빌드, 대표 기기 카카오 지도에서 화랑이·말풍선·집이 보이고 화랑이가 다른 지도와 같은 그림. 제한: 움직이지 않는 한 장 그림(걷는 동작·날씨 변화 없음), 말풍선은 늘 오른쪽이고 눌러 접기 안 됨, 집을 눌러 요약을 여는 것·핀·사진·발자국·날씨는 여전히 없음, 시뮬레이터에는 카카오 지도 키가 없을 수 있어 화면 확인 못 함. 다른 지도와 완전히 같게 하는 것은 `docs/ACCURACY_PLAN.md`의 K1~K5.
- AIX1114A01: 외부 AI ⇄ 중계 서버 ⇄ 앱 강화(대표 지시 2026-11-14 `/plan`, 계획 승인). 계획서 `docs/AI_RELAY_PLAN.md`. 결정: 규칙은 바로 적용·되돌리기, 위험한 일도 바로 실행(항목별 토글), 푸시 포함, AI 전체 패키지화, 여행 공유는 설계만. 끝남: P1(서버 동작 등록부)·P2(일 목록 DO 이전·연결 고리)·P3 서버(규칙 저장소) — 배포됨. P0 일부·P3 앱(이 항목): 패키지 `Packages/TaptionAssistant`의 `TaptionRules`(규칙 모델·모양 검사·평가기, 서버와 같은 견본으로 시험), 앱 `Core/AssistantRuleStore.swift`(서버 사본·보낼 것·동기화·ack·기존 규칙 올리기), 1차 적용 자리(넣지 않을 낱말·결제 아닌 글·내부 이체·결제 문자 정규식·가게 분류·내 계좌·앱별 스위치·영수증 판정·일정 제목·버스·지하철 노선), 「AI 규칙」 화면(끄기·지우기), 맡긴 일 상태를 5분 확인·백그라운드에서도 갱신. 검증 기준: `swift test`, 앱 단위 시험·Debug 빌드, 대표 기기에서 AI가 `put_rules`로 넣은 규칙이 「AI 규칙」에 보이고 같은 가게가 그 분류로 들어가며 끄면 돌아옴, 서버 `get_rules`의 app.version이 서버 버전과 같아짐. 제한: 장소 쌍 이동 수단 규칙은 아직 판단에 쓰지 않음(서버에 건너뜀으로 알림), 가게 규칙의 이름 바꾸기(title)는 쓰지 않음, 규칙이 들어온 것이 「AI가 한 일」에는 아직 안 남음(「AI 규칙」 화면에서만 봄), 규칙이 맞아도 AI 다듬기 일을 생략하지는 않음, 일정 제목 규칙은 기기에서 직접 정한 것 다음 순서. 남음: P0 나머지(번역 추출 지도·경계 검사·ADR-005)·P4~P13. 대표가 할 일: P6 전에 APNs 키, P9 전 줄 수 기준선 승인, 6묶음 전 앱 잠금·전부 지우기 다시 결정.
- TGT1120A01: 지난 톨게이트로 넣은 통행료가 「인천 영업소 통행료」로 들어가 고속도로 표지 없이 기차 아이콘이 붙고, 「확인 필요」 사유가 「통행료 할인 시간에 걸침」이라 출근 할인이 빠진 것처럼 보임(대표 신고 2026-11-20 아이폰 18 가계부 캡처, 09:35 −900원). 확인: 09:35는 출퇴근 할인 시간(평일 05~07시 50%, 07~09시 20%) 뒤라 경인고속도로 정상요금 900원이 맞음(어제 10:08 「(출근)」 기록도 같은 900원). 해결: ① 영업소 목록의 노선 이름(`경인선`)을 고속도로 이름(`경인고속도로`)으로 바꿔 제목에 넣어 노선 표지가 붙게 함(입구·출구 노선이 다르면 예전처럼 영업소 이름) ② 「확인 필요」 사유를 「통행료 금액 확인 필요」로 바꿈(영업소를 확실히 못 잡았거나 요금을 모를 때도 같은 사유를 써서 할인 문제처럼 읽혔음), 두 문구 12개 언어. 검증: 단위 시험(제목·노선 번호 120·100, 노선이 바뀌는 길), 통행료 시험 28건, 전체 단위 시험. 제한: 이미 들어간 「인천 영업소 통행료」 기록은 그대로(제목을 고치면 표지가 붙음), 기기 로그는 아직 iCloud에 안 내려와 영업소를 확실히 못 잡은 이유는 확인 못 함.
- TGT1120A02: 어제 퇴근길(회사 → 영화관 → 차로 집) 통행료가 안 들어옴(대표 신고 2026-11-20). 원인: 출발지가 등록 안 한 「머문 곳」이면 자동차 이동을 통째로 빼서 지난 톨게이트 확인도 하지 않았다. 해결: 이름 모르는 곳이 낀 차 이동도 지난 톨게이트로는 보고(`named = false`), 같은 길·카카오 방식은 지금처럼 이름 있는 이동만 본다. 검증: `testUnnamedStartDriveIsKeptForGatesOnly`, 통행료 시험 전부 통과.
- TGT1120A03: 지난 톨게이트 통행료가 「인천 영업소 통행료」로 남아 기차 아이콘이고 「(출근)」이 없어 다른 통행료와 모양이 다름(대표 신고 2026-11-20, 빌드 357 화면). 원인: 지난 톨게이트 기록에는 출퇴근 꼬리표를 붙이는 곳이 없었고, 이미 들어간 기록은 제목을 다시 맞추지 않았다. 해결: 집·회사로 가는 길이면 제목 끝에 「(출근)」「(퇴근)」을 붙이고(12개 언어), 최근 14일의 예전 제목(영업소 이름·꼬리표 없음)은 같은 이동의 지난 톨게이트로 새 형식으로 고친다(손으로 고친 제목은 그대로, 가계부와 「확인 필요」 모두). 검증: `testTitleGetsCommuteSuffixAndOldTitlesAreRetitled`, 통행료·확인 필요 시험 43건 통과.
- BGN1120A01: 앱이 백그라운드여도 공지·업데이트 안내를 받게(대표 지시 2026-11-20). 원인: 공지는 홈 화면이 열릴 때만 받고 앱 안 배너로만 보였다. 해결: 기존 백그라운드 새로 고침(`com.taption.plan.widget-refresh`)에서 Pro 잠금과 상관없이 공지를 받고, 아직 알리지 않은 보이는 공지를 로컬 알림으로 띄운다(한 번에 최대 3건, 같은 공지는 한 번만, 앱 안에서 이미 본 공지는 알리지 않음, 누르면 공지 시트). 시즌 팩도 백그라운드에서 받아 둔다. 푸시(APNs)는 대표 결정·키 전이라 iOS가 깨워 줄 때만 받는다. 검증: `testBackgroundNotifiesNewAnnouncementsOnce`, `testAtMostThreeNoticesAtOnce`, 공지 시험 16건 통과.
- SPL1120A01: 시즌 팩 그림을 다이나믹 아일랜드·잠금화면에도(대표 지시 2026-11-20, 「둘 다」). 위젯은 앱의 팩 저장소를 못 읽어 앱이 그룹 공간 `SeasonPackArt/`에 모자·아이콘(첫 메뉴 아이콘) PNG를 96px 이하로 두고, 팩이 꺼지면 지운다. 작은 칸(아일랜드 양쪽·최소)은 고양이에 모자, 펼친 아일랜드 오른쪽과 잠금화면에는 시즌 아이콘도. 검증: `SeasonPackWidgetArtTests` 2건 통과. 모자 위치는 화면으로 확인 못 함.
- UIT1120A01: 여행 계획 UI 시험 `testEmptyCellSelectsThenPlusOpensEntryAndBlockTapShowsSelectionBar`가 새벽 3시·오후 2시 49분 모두 실패. 원인: 견본 일정은 시각이 고정인데 재생 헤드가 지금 시각을 따라 움직여, 「식사 열 머리말과 재생 헤드 한가운데」가 일정(공원 점심) 위가 되면 「+」 대신 그 일정이 눌렸다. 해결: 식사 열에서 일정이 없는 자리(위아래 40pt 여유)를 찾아 누르고, 빈자리가 없는 시각이면 건너뛴다. 검증: 14:52 통과.
- SEA1120A02: 회의·데이트 장면의 상대 고양이(춘향이·윤복이)도 시즌 복장을(대표 지시 2026-11-20). 상대는 소품을 벗겨 그렸는데, 시즌 팩이 준 모자·목도리·리본만은 같이 입힌다(팩이 주지 않은 칸은 화랑이가 고른 소품이라 그대로 벗김). 검증: `testCompanionCatWearsSeasonOutfitOnlyDuringTheSeason`.
- REV1120A01: 오늘 변경분 리뷰 수정(대표 지시 「전체 흐름 검사·리뷰」). 공지: 새로 켜진 실행은 첫 요청에서 쿨다운·ETag를 건너뛰어 빈 목록에 머물지 않고, 알림을 눌러 켜질 때 시트 요청을 1분간 기억, 알림 기록 정리는 목록을 받은 실행에서만. 시즌 그림: 팩을 다 읽은 뒤에만 그룹 공간에 내보냄(켤 때마다 지워지던 것). 통행료: 이름 모르는 이동은 5분 안 조각만 합침·모르는 쪽 이름은 비워 처리 키 고정, 쉬는 날은 출퇴근 꼬리표 없음, 제목 고칠 때 그 시각을 품은 이동 우선, 지선은 「○○고속도로 지선」. 검증: 전체 단위 시험 3224건 0 실패.
- LAG1120A01: 시즌(산타) 팩 적용 뒤 앱 시작 버벅임(대표 신고 2026-11-20). 측정: 같은 판 팩 켬/끔 번갈아, 조각별 빼기. 원인: 눈꽃송이 층이 매 프레임 가지를 다시 그림(+1,000ms/10초 메인 CPU). 콜드 실행은 팩과 무관(측정상 영향 없음). 고침: 송이를 Core Animation 레이어로, 그림은 크기별 캐시. 검증: `snowflakeTrackReproducesTheDrawnMotion`, `snowSpritesAreSharedBySizeBucket`, SeasonPackKit 113건 통과. 한계는 `docs/PERFORMANCE_PLAN.md` 「시즌 팩 콜드 실행」. 눈 모양·속도를 화면으로 전과 비교하지는 못함.
- BUB1120A01: 일정 말풍선 켤 때 한 번(대표 지시 2026-11-20 통화). 원인: event가 그날 하루 종일 1순위라 아침에 어제 요약을 event로 넣으면 시간대 말풍선이 전부 가려짐. 해결: `AssistantBubbleLaunchReveal`(순수 규칙, 상수 `seconds`=10)과 보드의 세션 상태. 콜드 런치와 백그라운드 복귀만 새 시작(`.inactive`·화면 재생성은 아님), 앱 잠금이 덮은 동안은 시작하지 않고 풀리면 시작. 연출 중 말풍선 탭은 접기가 아니라 연출 종료. 재생·핸들(`viewedTime`)은 예전 규칙 그대로, 옮기면 연출 취소. 켠 뒤 창이 열린 새 event(항공편 등)도 그 event는 한 번만 먼저 보임. 못 한 것: 시작 스플래시·첫 실행 안내가 덮은 시간은 가리지 못함(`AppShellView` 동결). 검증: 새 시험 6건(+보드 2건), 말풍선 시험 124건 통과.
- RTA1120A01: 통화 중 지시가 앱 화면에 바로(대표 지시 2026-11-20, 기본 3초·통화 중 1초). 원인: 전면 확인이 10초(대화 중)·5분(평소)이었고 `/plan`은 앱을 열 때만 확인. 해결: `AssistantLiveSync`가 갱신 입구 하나(`refresh`), 끔/3초/1초(`AgentSyncMode`, 1초는 30분 뒤 3초 복귀, 저전력 1초→3초, 과열 10초), 3초·1초 확인은 명령 받기·반영·보고만 하고 규칙·영수증·질문 올리기는 5분 경로, 여행 화면이 열려 있으면 `/plan`도 같은 주기로 확인해 「새 계획이 도착했어요 — 반영/나중에」 카드(자동 덮어쓰기 없음), 편집 시트가 열려 있으면 명령 반영을 다음 주기로 미룸(서버 큐에 그대로), 연속 3회 실패 시 5분에 한 번 한 줄. 서버는 `POST /command`가 이미 조용한 `cmd` 푸시를 보냄(`apns.js` `pushForCommand`) — 앱의 `AssistantPush`가 같은 확인을 돈다. 못 한 것: 항목 단위 편집 보호·5분 충돌 표시·새 항목 1.2초 강조는 이번에 넣지 않음(편집 시트 단위로 미룸), 실기기 실측. 검증: `AssistantLiveSyncTests` 9건 통과.
- ADM1120A03: 운영 페이지 「초기화」 탭(대표 지시 2026-11-20 통화, 베타 기간). 서버(`tools/admin-console`)만 고침: `GET /api/reset/state`, `POST /api/reset/preview`·`apply`·`restore`. 실행 전 공지·카탈로그를 `build/admin-console/reset-<시각>/before-*.json`에 백업(git 제외), 공지 → 카탈로그 순, 미리보기 때 읽은 version·카탈로그 해시가 다르면 409, 확인 글 「초기화」를 서버도 검사, 되돌리기 `dir`은 모양·BUILD_ROOT 안·두 파일만으로 제한. R2 팩 파일은 지우지 않음. 기기에 받은 팩은 앱의 모든 데이터 삭제 몫. 검증: `node --test tools/admin-console/server.test.mjs` 25건 통과(연습 모드·가짜 응답만, 실제 R2 업로드·앱 수신 시간은 미실측).
- PHG1120A01: 데이터 보호의 iCloud 로그 업로드를 PostHog로(대표 지시 2026-11-20, 원본 GPS 전송은 대표가 채팅에서 직접 확인). 해결: `PostHogDiagnosticsUploader`(이벤트 만들기·조각/배치 자르기·gzip 전송·실패 사유 그대로), `PostHogUploadModel`(상태·재시도·동의 1회·로컬 사본), 카드 교체(고지·동의·다시 묻기·키 없음 상태), 개발자에게 보내기 삭제(`MapHomeDeveloperMail.swift`는 장소 요청 메일이 써서 유지), 벤치는 로컬 패키지만. `AGENTS.md` 좌표 예외 5번·`PRIVACY.md`·`PrivacyInfo.xcprivacy`·`DEVELOPMENT.md` 같은 커밋. 키는 로컬 xcconfig에만(비어 있음). 검증: `PostHogDiagnosticsUploaderTests` 8건 통과. 못 한 것: 실기기 전송·PostHog 화면 확인·ASC 개인정보 라벨 확인.
- FLT1120A01(B·A-1만): 여행 모드 항공편 찾기를 조회 조건 카드(출발·도착 공항 버튼, ⇄, 날짜 스트립 어제~+7일, 출국/귀국 구분) + 결과 리스트(출발·도착 시각, 소요, 직항 배지, +1, 어림 표시)로 다시 짬. 국내선(인천 제외 한국 공항끼리)은 출발 공항 dep + 도착 공항 arr를 편명으로 합치고 공동운항은 제외·건수 표시, 조건이 바뀌면 300ms 뒤 자동 조회(늦은 응답은 토큰으로 버림), 정렬 3종·직항만(기억), 최근 공항 4개, 404/503/429/호스트 없음 문구, 실패해도 직접 넣기·알림 붙여넣기 유지. 서버 `flights.js`에 `departureTime`·`arrivalTime`·`durationMinutes`와 캐시 30분. 검증: 앱 `FlightSearchTests` 10건(+기존 `FlightLookupTests`·`FlightPlacementTests` 통과), 서버 `npm test` 316건 통과. 못 한 것: 화면을 눈으로 확인, 상류 칸 이름 확인(키 없음), 서버 배포, C~I절.
- FLT1120A01 서버 배포 기록: 2026-11-21 대표 승인(채팅 「지금 제가 배포」)으로 `npx wrangler deploy --config wrangler.local.toml` 실행. 직전 배포(코드 변경 이전 마지막) 버전 `e3391acd-ab28-4d34-b5e0-304cfd53eb9b`(2026-11-19 16:25 UTC, 비밀값 변경), 새 배포 `d0a000d8-6e74-4d97-a39e-42e32ae196a0`(2026-11-20 14:33 UTC). 함께 나간 서버 변경: `CRV1120A01`(53bb8157), `FLT1119A01 2단계`(a5698f9b), `R2PUB1119A01`·`CLS1119A01`·`TGT1119A03` 등 `git log -- src/`의 항목과 이번 `FLT1120A01 A-1`. 배포 뒤 인증 없는 호출: `/flights/schedule`·`/flights/status` 401(경로 살아남, 이전 404), `/public/announcements` 200, `/rt/ws` 404(RTA1120A02 미구현). 키·토큰이 없어 라이브 조회 건수·응답 바이트는 미실측. 되돌릴 때: `npx wrangler rollback --config wrangler.local.toml`.
- FLT1120A01 C(1단계): 항공권 결제 문자→카드 가격. `FlightFare`(항공사·OTA 표, 편명 읽기, 숙박 단서 제외, 항공권/애매/아님 판정, 취소·부분취소·할부 상태), `TravelTripItem`에 가격 칸 4개(`fareAmount`·`fareCurrency`·`fareSource`·`fareExpenseID`, 비어 있으면 키를 쓰지 않아 예전 바이트 그대로), 카드↔지출 매칭(편명 → 항공사, 왕복 한 건은 한 카드에만, 이미 가격 붙은 카드 건너뜀, 여럿이면 후보만), 결제를 가계부에 넣은 직후 연결·취소 시 「취소됨」·지출 삭제 시 연결 해제(카드는 남음). 검증: `FlightFareTests` 7건 + 기존 `LedgerTests` 38건 통과. 못 한 것: 카드 화면에 금액을 그리는 부분, AI 판정 되돌림(`.operation` 등록), C-9(문자·알림만으로 카드 자동 생성·병합·여행 묶기)·C-10(알림톡 확인).
- RTA1120A02(A01 폴링 → A02 소켓): 서버 `src/realtime.js`(`RealtimeRoom`, 이벤트 200건 보관·50건씩 따라잡기·`resync`·연결 5개 상한·`ping` 자동 응답·타이머 없음)와 `GET /rt/ws`(주인 키만), 발행 자리 `store`(`queueCommand`→`cmd`, plan·memo·app·tasks·day→`patch`)·`rules`(patch), 주인 키 쓰기는 발행 안 함. 앱 `AssistantRealtime`(파서·커서·백오프·3회 실패 폴링 전환·30분 재시도), 소켓이 살아 있으면 짧은 폴링 정지, 설정 스위치. 검증: 서버 `npm test` 326건, 앱 `AssistantRealtimeTests` 9건. `wrangler deploy --dry-run`에서 `REALTIME_ROOM` 확인(배포하지 않음). `POST /plan`은 푸시가 없고 소켓 `patch/plan`만 민다.
- RTA1120A02 서버 배포 기록: 2026-11-21 대표 승인(채팅 「지금 제가 배포」)으로 `npx wrangler deploy --config wrangler.local.toml` 실행. 직전 `d0a000d8-6e74-4d97-a39e-42e32ae196a0`(2026-11-20 14:33 UTC) → 새 `178b8af9-87ce-47a7-afcc-d61e05c6dae0`(2026-11-21 00:47 UTC). migration `v3-realtime-room` 적용(되돌릴 수 없음), 바인딩 `REALTIME_ROOM` 확인. 서버 시험 326건·dry-run 통과 뒤 배포. 배포 직후 인증 없는 호출: `GET /rt/ws`에 `Upgrade: websocket` 헤더 → **401**(라우트 살아 있음), 업그레이드 없는 비인증 GET은 404(비인증 요청에 경로 존재를 알리지 않는 기존 동작), `/flights/schedule` 401, `/public/announcements` 200. 실제 소켓 접속·반영 초·배터리·DO 대시보드 요금은 실기기·배포 뒤 확인 필요. 되돌릴 때 코드는 `npx wrangler rollback --config wrangler.local.toml`(migration은 되돌리지 못함).
- ARCH1120A01 1단계·2단계 시작(대표 확인 2026-11-21 「이대로 진행」·「2단계: 도시 팩 파이프라인」): 카드 모델에 `source`·`packRef`·`externalLink`·`externalProvider`(예전 저장본 바이트 그대로), 시드 검증·팩 생성기 `scripts/trip-pack/`(python 시험 6건·가짜 시드 `seed/trip/_fixture`), 앱 `TripPackModels.swift`(읽기·거르기·병원약국 90일·일정 칸 변환), 시드 내용은 대표 수기 조사분만(저장소에는 가짜만), `docs/TRIP_PACK_PLAN.md`. 검증: `TripPackTests` 6건·`FlightFareTests` 10건·python 6건 통과. 못 한 것: 서버 올리기(콘솔)·앱 카탈로그 받기·목록 화면·조립기·알골리아(SRCH1121A01).
- HSW1120A01: 회사에 있던 시간에 「집안일」이 기록됨(대표 신고 2026-11-20, 아이폰 18 11/19 캡처 12:23 회사). 원인: 시계 묶음이 집 체류와 1초만 겹쳐도 묶음 전체를 집으로 봄 — 11/19 09:24–10:17 묶음이 집 체류(–09:31)와 겹쳐 출근길 차·회사 도착 뒤까지 집안일로 저장됨(아이폰 18 08:51 원본). 해결: ① 묶음 가운데 집에 있던 부분(`WatchHomeWindow`)에만 집안일을 두고, 일부만 겹친 부분이 1분보다 짧으면 버림 ② 이미 저장된 자동 집안일 기록에서 집이 아닌 곳 체류·차량 이동과 겹친 부분을 하루 새로 고침 때 걷어 냄(사용자가 고친 기록 제외). 검증: 단위 시험 3건(창 자르기·엔진 자르기·저장 기록 다듬기), 전체 단위 시험. 제한: 12:23–12:27 칸은 08:51 원본 재생에서 「식사」로 나와 화면의 집안일 칸이 어느 기록에서 왔는지는 원본으로 다시 만들지 못함 — 회사 체류와 겹친 자동 집안일이면 ②가 지움, 다른 길이면 새 빌드에서 다시 확인 필요.
- HSW1114A01: 집안일 판정 기준을 높임(대표 지시 2026-11-14 「집안일 좀 더 기준을 강화해줘」). 해결: ① 휴대폰 움직임 패턴 — 나눠 움직인 횟수 3 → 4번, 움직인 시간 5 → 8분, 머문 시간 가운데 비율 15 → 20%, 가장 긴 한 번의 비율 70 → 60% 이하, 화면을 켠 채 움직인 비율 50 → 35% 이하, 움직임으로 치는 흔들림 문턱을 높임, 머문 시간 15분 이상. ② Apple Watch 손목 움직임 — 표본 3개 이상·흔들림 0.018이던 것을, 집안일로 볼 때는 표본 20개 이상이 5분 넘게 걸쳐 있고 흔들림 0.03 이상, 머문 시간 15분 이상. 검증 기준: 단위 시험, 앱 Debug 빌드, 대표 기기에서 잠깐 움직인 시간이 집안일로 잡히지 않음. 제한: Watch의 10분 묶음이 「섞인 활동」으로 판정돼 집안일 기록이 되는 길(평상시 요약)은 그대로 둠 — 어느 길에서 잘못 잡혔는지 몰라 가장 느슨한 두 곳만 높임, 이미 만들어진 기록은 다시 분류될 때까지 그대로, 숫자는 실제 기록으로 맞춘 것이 아니라 어림.
- RDX1114A01: 337이 지난달 지하철 구간의 노선 확인을 20건씩 AI 목록에 올림(2026-11-14 AI 목록에서 확인: 10월 15일~11월 2일 구간, 서로 겹치는 구간도 있음). 원인: 맡길 구간을 「끝난 지 10분 넘음」으로만 걸러, 앱이 불러 둔 지난 기록 전체가 대상이 됨(RDQ1114A01의 결함). 영향: 큐 20칸을 채워 다른 일이 밀릴 수 있고, AI가 지난 기록의 노선을 줄줄이 물어볼 수 있음. 해결: (앱) 끝난 지 10분~36시간·4시간 이하 탑승만, 새것부터 한 번에 3건. (서버) 사흘 넘은 날짜의 노선 확인 일은 받지 않음 — 337이 계속 올려도 막힘. 이미 올라온 20건은 실패로 정리함. 검증 기준: 앱·서버 단위 시험, 서버 배포, AI 목록에 지난달 구간이 다시 안 올라옴. 제한: 서버 배포 전에는 337이 남은 지난 구간을 계속 올림(200건을 넘기면 같은 구간도 다시), 337 자체는 새 빌드로만 고쳐짐.
- RDF1114A01: AI는 「버스 요금 · 80번」으로 적었는데 지도의 버스에는 「?」(대표 신고 2026-11-14 캡처, 어제 기록). 원인: 이름표는 구간별 노선 조회 결과(기기 저장)만 봄. AI가 고친 것은 가계부 지출 제목이라 이름표와 이어져 있지 않고, 노선 조회는 오늘 구간만 돌아 어제 구간은 결과가 없음. 해결: 이름표가 못 정하면 ① 구간 근거에 적힌 노선(「노선 80」) ② 탄 시각 앞뒤 30분의 교통 지출 제목에 적힌 번호(「80번」, 하나일 때만)를 쓰고, ②로 찾으면 그 구간의 노선으로 기억. 검증 기준: 단위 시험, 앱 Debug 빌드, 대표 기기에서 어제 그 버스에 「80」. 제한: 지출이 탄 시각 30분 밖에 적혀 있으면 못 찾음, 지나간 날의 노선 조회 자체는 여전히 돌지 않음.
- AIB1114A01: AI가 검토를 끝낸 영수증 사진에 「AI」 표시(대표 지시 2026-11-14 「ai가 판단해서 완료했으면 AI 표시도 미리보기 크게보기 둘다 넣어」). 해결: 사진의 글자를 AI에게 맡길 때 사진 id와 그 일의 id를 기기에 짝지어 적고, 서버 목록에서 그 일이 완료로 오면 사진에 표시를 남김. 지도 아래 큰 사진 칸과 크게 보기 모두 「OCR」 옆에 「AI」. 끝난 일을 지워도 표시는 남음. 검증 기준: 단위 시험, 앱 Debug 빌드, 대표 기기에서 AI가 영수증을 처리한 뒤 사진에 「AI」. 제한: 이 빌드부터 맡긴 사진만(전에 맡긴 것은 짝이 없어 표시 없음), 완료만 표시하고 실패는 표시 없음, 앱이 서버 목록을 받아야(5분 주기·「AI」 탭 열기) 반영, 표시는 사진을 다시 띄울 때 바뀜.
- CLM1114A01: AI 고치기 명령의 하루 한도를 30 → 100(대표 지시 2026-11-14 「100건으로 올려」, 「AI」 탭에 규칙 요청들이 「일일 편집 한도 모두 사용」으로 실패). 해결: 서버 한도 100, 안내문·문서의 숫자 고침. 앱이 받아 가기 전 쌓아 두는 대기열은 50 그대로. 검증 기준: 서버 시험, 배포, 대표의 AI가 30건 넘게 고쳐도 429가 나지 않음. 제한: 앱이 오래 잠들어 있는 동안 AI가 50건 넘게 보내면 오래된 명령부터 버려짐(대기열 50), 한도는 연결별이 아니라 계정 전체 합, 한도로 실패한 규칙 요청은 다시 올라오지 않아 받은 문자에서 「학습」을 다시 눌러야 함.
- OCF1114A01: 사진을 크게 봐도 「OCR」 표시(대표 지시 2026-11-14 캡처 「확대 해도 OCR 표시해줘」). 해결: 전체 화면 사진의 사진 왼쪽 위에도 같은 표시(조금 크게). 검증 기준: 앱 Debug 빌드, 대표 기기에서 영수증 사진을 크게 봤을 때 표시가 보임. 제한: 영수증으로 판정해 적어 둔 사진에만.
- RDQ1114A01: 번호·노선을 모르는 버스·지하철은 AI가 먼저 검토하고, 그래도 모르면 「?」를 띄워 누르면 후보를 고르게, AI가 사용자에게 물어보게(대표 지시 2026-11-14 「ai검토를 먼저해서 확정 시키고 그래도 확인이 안되면 ?로 뜨게 해 주고 누르면 후보가 나오게 해서 사용자가 선택하게 하고 그리고 사용자에게 버스 지하철 노선 물어보게 시켜」). 해결: ① 이름표는 못 정하면 「?」. ② 「?」가 떠 있을 때 화랑이를 누르면 고르기 창 — 버스는 두 정류소를 함께 지나는 노선(6개까지)·노선 모름·자동차, 지하철은 근거의 역을 지나는 노선(없으면 노선 목록 앞 12개). 고르면 이름표에 바로 반영. ③ 끝난 지 10분 넘은 그런 구간을 구간마다 한 번 AI에게 `route_check`로 맡김(구간 id·수단·후보·정류소 이름). ④ AI 안내: 후보 하나가 분명할 때만 스스로 정하고, 아니면 `ask_user`로 후보를 보기로 물어본 뒤 답이 오면 `set_travel_mode`에 새 `line`(20자까지)으로 넣음. 앱은 `line`을 받아 버스는 그 번호 하나로, 지하철은 정해 준 노선으로 기억. 검증 기준: 앱·서버 단위 시험, 앱 Debug 빌드, 서버 배포, 대표 기기에서 「?」→고르기→번호 표시, AI 질문이 「AI」 탭에 옴. 제한: 지하철에서 정해 준 노선은 이름표에만 쓰이고 경로(역 순서)는 만들지 않음, 지하철 후보는 근거에 역 이름이 없으면 엉뚱한 노선이 섞임, 고르기 창은 지금 불러온 날(대개 오늘)의 구간만 뜸, 이름표는 최대 3초 늦게 바뀜, AI가 실제로 묻는지는 AI에 달림, 정류소·노선 이름이 AI에게 감(기록 공유 범위와 별개로 이 일에만).
- RPO1114A01: 「앨범 영수증 자동 확인」 스위치를 없애고 늘 켜짐(대표 지시 2026-11-14 「메뉴 없애고 무조건 켜짐」). 배경: 어제 찍은 영수증이 AI 목록에 없었음 — 서버에 영수증 건이 하나도 없고 가계부에도 그 금액이 없어, 스위치(기본 꺼짐)가 꺼져 있던 것으로 추정. 해결: 가계부 메뉴의 스위치를 없애고, AI가 연결돼 있고 사진 접근이 허락돼 있으면 늘 돎. 처음 돌 때 하루 전 사진부터. 사진 접근을 아직 묻지 않은 기기는 AI가 연결돼 있을 때 앱을 열면 한 번 물음. 검증 기준: 단위 시험, 앱 Debug 빌드, 대표 기기에서 스위치 없이 영수증 사진이 「AI」 탭에 올라옴. 제한: 끌 방법은 iOS 설정의 사진 접근뿐, 예전에 스위치를 켰던 기기는 그때 적어 둔 자리부터 이어 봄, 336에는 스위치가 그대로 있음.
- AIH1114A01: Claude가 10분 예약을 만들지 못함(대표가 붙여 넣은 Claude의 답 2026-11-14: 자동 권한 검사가 예약 작업 쓰기를 거부, 예약 최소 간격이 1시간). 원인: ① 예약 지시가 사용자 말이 아니라 서버 안내문에서 와서 AI 쪽 권한 검사가 막음 ② 10분은 그 앱에서 불가능. 해결: (앱) 「AI에게 요청하기」와 연결 뒤 첫 인사 글에 「가장 짧은 간격(최소가 1시간이면 1시간)으로 예약 하나를 만들어 달라」를 넣음 — 사용자가 보내는 글이라 사용자 지시가 됨. (서버·연결 안내) 스스로 만들지 말고 한 줄로 물어본 뒤 만들게, 간격은 「10분 또는 허용되는 가장 짧은 간격(흔히 1시간)」. 검증 기준: 단위 시험, 대표의 Claude가 요청 글을 받고 1시간 예약을 만듦. 제한: AI 앱의 권한 설정에 따라 여전히 막힐 수 있음, 1시간 간격이면 맡긴 일이 최대 1시간 늦음, 서버 안내문은 배포 전.
- GPV1114A01: GPS 로그 보내기를 메뉴 「GPS 및 센서 데이터」 아래로 옮기고 기간 선택·미리보기(대표 지시 2026-11-14 캡처 「Gps log보내기는 메인에 gps및 센서데이터 하위로 이동. 기간 선택 가능하게 하고 선택된 일자 기간에 대해 미리보기가 가능하게」). 해결: 데이터 보호 화면의 「GPS 로그」 카드를 없애고, 메뉴의 「GPS 및 센서 데이터」 줄을 누르면 아래로 펼쳐짐. 시작·끝 날짜를 고르면(오늘까지) 그 기간의 자취 그림(선만, 지도 바탕 없음)·점 수·이동 거리·처음~마지막 시각이 나오고 「공유」로 GPX를 보냄. 날짜를 바꾸면 미리보기와 파일을 다시 만듦. 검증 기준: 단위 시험(기간·미리보기 계산), 앱 Debug 빌드, 시뮬레이터 화면, 대표 기기에서 기간을 바꿔 미리보기·공유. 제한: 기기에 남은 기록만, 미리보기는 최대 600점 안팎으로 줄여 그림, 긴 기간은 만드는 데 시간이 걸림.
- AIU1114A01: 끝난 AI 일이 같은 id로 다시 올라옴(대표가 붙여 넣은 「AI 태스크 중복 재업로드 버그 수정 요청」, 2026-11-14 — 연결된 AI의 보고로 보임). 확인: 앱은 올리기 응답이 2xx일 때만 큐에서 지움. 서버가 받았는데 응답을 못 받으면(백그라운드에서 끊김 등) 그 일은 큐에 남아 계속 다시 올라가고, 서버는 목록에 있는 동안은 무시하지만 「끝난 일 지우기」·넘침으로 목록에서 빠진 뒤에는 같은 id를 새 일로 되살림. 해결: (앱) 서버가 받은 id를 기기에 적어 두고(최대 300개) 올리기 성공·서버 목록 받기 때 큐에서 지우며 다시 올리지 않음. (서버) 앱이 지운 끝난 일의 id를 목록 옆에 남겨(최대 300개) 같은 id가 다시 와도 되살리지 않음. 검증 기준: 앱·서버 단위 시험, 배포, 대표 기기에서 끝난 일이 다시 「대기」로 나타나지 않음. 제한: 실제로 이 경로로 생긴 것인지는 기기 로그로 확인 못 함(코드로 본 추정), 넘침(100건)으로 밀려난 끝난 일은 서버가 기억하지 않음(앱 쪽 기억으로 막음), 335까지의 앱은 서버 쪽 방지만 받음. 남음: 서버 배포(대표 지시 뒤).
- TFM1114A01: 여행 카드를 누르면 아래 단추가 바로 바뀌게(대표 지시 2026-11-14 캡처 「카드 누르면 아래 메뉴가 바로 바뀌게 해줘」). 원인: 아래 단추는 지구가 그 여행지로 도는 비행이 끝난 뒤에야 「카드로 짜기·상세로 짜기」로 바뀌고, 그동안은 「새 여행·오늘 당일치기」가 보임. 해결: 누르는 즉시 그 여행의 두 단추로 바꾸고, 비행 중에 단추를 누르면 비행을 끝내고 바로 들어감. 검증 기준: 앱 Debug 빌드, 대표 기기에서 카드를 누르자마자 단추가 바뀌고 도는 중에 눌러도 계획 판이 열림.
- RDL1114A01: 버스 그림 위에 버스 번호, 지하철에는 노선(대표 지시 2026-11-14 캡처 「버스 아이콘 위에 버스 번호 추가. 지하철도 노선 추가. 1호선 2호선 등등」). 해결: 화랑이가 버스·지하철 그림일 때 그 시각의 이동 구간에서 번호·노선을 찾아 그림 바로 위에 작은 이름표 — 버스 「80」(후보 둘이면 「80·81」), 지하철 「1호선」(갈아탔으면 「1호선→2호선」, 셋까지). 지금·고른 시각·재생 모두(애플 지도·벡터 지도). 검증 기준: 단위 시험, 앱 Debug 빌드, 대표 기기에서 버스 탄 시각에 번호가 보임. 제한: 노선을 못 찾았거나 후보가 셋 이상인 버스, 노선 경로가 없는 지하철 구간은 표시 없음, 갈아탄 지하철은 지금 어느 노선인지 가리지 않고 탄 순서대로 모두 보임, 영상 내보내기·카카오 지도에는 없음, 화면 확인 못 함(시뮬레이터에 버스 기록 없음).
- AIW1114A01: AI가 연결되면 BOKKI Plan과 이어진 대화가 열리게(대표 지시 2026-11-14 「클로드. 제미나이. 챗지피티. 큐. 피클등 연결되면 bokki plan과 연결된 채팅이 나오게 해줘」). 해결: 연결 화면에서 「연결 확인」으로 방금 연결된 것이 확인되면 첫 인사 글(연결 확인·할 수 있는 일 소개·기다리는 일 처리·10분 예약, 개인 정보 없음)을 복사하고 그 AI를 엶 — Claude·ChatGPT는 글이 채워진 새 대화 주소로, 그 밖(제미나이·Cue·피클)은 앱만 열려 붙여 넣어야 함. 이미 연결된 AI의 「○○ 열기」도 같은 동작. 검증 기준: 앱 Debug 빌드, 대표 기기에서 연결 확인 뒤 AI 대화가 열림. 제한: 보내기는 손으로, Claude는 연결을 Claude 앱 안에서 끝내므로 앱으로 돌아와 「연결 확인」을 눌러야 열림, 제미나이·Cue·피클은 글을 주소로 받는지 몰라 복사만 함, 기기 확인 못 함.
- AIM1114A01: AI 연결이 여럿일 때 같은 일을 겹쳐 처리하지 않게(대표 지시 2026-11-14 「ai 연결이 여러개인 경우 혼선 안생기게 해줘. 나 지금 3개 연결함」). 원인: 서버 `claimTasks`가 처리중인 일까지 부르는 연결 모두에게 돌려줌 → 10분 예약을 건 AI 셋이 같은 영수증을 각자 넣을 수 있음. 해결: 가져간 연결을 일에 적고(`claimedBy`) 그 연결에게만 돌려줌, 30분 넘게 끝내지 않으면 다른 연결이 넘겨받음. 연결 안내문에 「받은 일만 처리, 넣기 전에 그날 기록 확인」 추가. 검증 기준: 서버 시험(두 연결·넘겨받기), 배포, 대표 기기에서 같은 결제가 두 번 들어가지 않음. 제한: 메모 다듬기(`/polish`)와 대화 중 직접 시킨 일은 나누지 않음, 먼저 부른 AI가 가져가므로 어느 AI가 맡을지는 정해지지 않음, 완료 보고가 동시에 오면 덮어쓰는 문제(AIR1114A01)는 그대로.
- INY1114A01: 「넣지 않음」으로 정한 글이 받은 문자에 남아 있음(대표 신고 2026-11-14 캡처 「넣지 않음 했는데 안 없어짐」, 통신사 할인 안내 글). 원인(추정): INX1114A01은 고르는 순간에만 지우므로, 그 전 빌드에서 「넣지 않음」으로 정해 둔 글은 표시만 된 채 남음. 캡처의 글도 이미 「넣지 않음」이 켜진 상태. 해결: 목록을 읽을 때 「넣지 않음」으로 정한 글(내부 이체 제외)을 거름 — 예전에 정한 것도 사라지고, 다음 저장 때 기기에서도 지워짐. 검증 기준: 단위 시험, 대표 기기에서 그 글이 「내역」에 없음. 제한: 335에서 다시 눌렀는데도 남았다면 다른 원인이 있을 수 있음(기기에서 재현 못 함), 「내부」로 정한 글은 그대로 남음.
- AID1114A01: 「AI」 탭의 「AI에게 요청하기」·「끝난 일 지우기」도 고른 날짜 기준으로(대표 지시 2026-11-14 캡처 「이것도 해당 날에 맞는것만 나오게」). 원인: 두 단추는 날짜와 상관없이 전체 목록에 기다리는·끝난 일이 있으면 보였음. 해결: 고른 날에 맡긴 일 가운데 기다리는·끝난 일이 있을 때만 보임. 검증 기준: 앱 Debug 빌드, 대표 기기에서 맡긴 일이 없는 날에는 단추가 없음. 제한: 다른 날에 맡긴 일이 기다리고 있어도 그날을 골라야 단추가 보임(누르면 AI는 날짜와 상관없이 기다리는 일을 모두 가져감), 「끝난 일 지우기」는 누르면 날짜와 상관없이 끝난 일을 모두 지움.
- AIK1114A01: 연결 키(REST)로 붙는 AI의 연결 안내에 맡긴 일 자동 처리 규칙(대표가 붙여 넣은 「AI 작업(요청) 자동 처리 규칙」 4항, 2026-11-14). 확인: 붙여 넣은 내용은 서버와 맞음(`/tasks/claim`·`/tasks/result`, 결과 300자, `/command` 24시간 30회). 원인: 앱이 복사해 주는 연결 안내(`assistantSetupText`)에 맡긴 일 주소가 아예 없어 키로 붙은 AI는 맡긴 일을 모름. 해결: 안내의 Read에 `/tasks/claim`·`/tasks/result`, Timing에 10분 예약을 하나 만들라는 규칙과 429면 멈추고 알리기를 더함. 검증 기준: 관련 단위 시험, 앱 Debug 빌드, 대표가 연결 안내를 다시 복사해 준 AI가 맡긴 일을 읽고 끝냄. 제한: 이미 연결된 AI는 「연결 안내 복사」를 다시 해서 줘야 함, Cue는 키만 복사하므로 서버 MCP 안내(AIS1114A01)를 따름, 고치는 명령이 필요해 쓰기 키의 안내에만 넣음(읽기 전용 키 안내에는 없음).
- AIC1114A01: 「AI에게 요청하기」가 요청 글이 채워진 대화를 바로 열게(대표 질문 2026-11-14 「채팅으로 바로 열어서 메세지 보내는 기능은」). 해결: Claude·ChatGPT는 요청 글을 주소에 실은 새 대화 주소(`…/new?q=`·`…/?q=`)로 엶. 복사도 그대로 해 두어 안 채워지면 붙여 넣으면 됨. 그 밖의 AI는 지금처럼 앱만 엶. 검증 기준: 단위 시험(주소), 앱 Debug 빌드, 대표 기기에서 눌러 Claude 앱 새 대화에 글이 채워짐. 제한: 앱이 이 주소를 받아 글을 채우는지·자동으로 보내는지는 AI 앱에 달려 있고 기기에서 확인 못 함(앱이 안 받으면 사파리에서 열림), 보내기는 대개 손으로 눌러야 함.
- KRT1114A01: AI 연결 목록에서 「기록 수정 허용」 스위치가 아래 「연결 끊기」를 덮음(대표 지시 2026-11-14 캡처 「아이콘 위치 수정」). 원인: 스위치가 글 한 줄보다 큰데 줄 높이·간격(6)이 글 기준. 해결: 스위치 줄 최소 높이 40 + 아래 여백 6. 검증 기준: 앱 Debug 빌드, 대표 기기에서 스위치와 「연결 끊기」가 겹치지 않음.
- AIS1114A01: 외부 AI가 연결되면 스스로 10분 예약을 만들게(대표 지시 2026-11-14 「외부 ai 연결시 중계서버에 요청 10분에 한번씩 읽어오게 룰에 추가해서 스케쥴을 만들어라고 시키면 되잖아」). 원인: 안내문이 「예약 실행을 할 수 있으면 10분마다 확인」뿐이라 AI가 예약을 만들지는 않음. 해결: 서버 연결 안내문(`mcp.js`)에 SCHEDULE 규칙 — 처음 연결됐을 때와 예약이 없는 대화 시작 때 10분(안 되면 가장 짧은 간격) 예약 작업을 하나만 만들어 세 목록을 읽고 처리, 만들었으면 한 줄로 알림, 예약 기능이 없으면 그렇다고 한 번 말함. 검증 기준: 서버 시험 통과, 배포 뒤 `initialize` 안내문에 SCHEDULE, 대표의 Claude가 새 대화에서 예약을 만들고 「대기」가 손대지 않고 사라짐. 제한: 예약 기능과 이 커넥터를 예약 실행에서 쓸 수 있는 AI 앱만 됨(앱마다 다름, 확인 못 함), 예약은 AI 앱이 떠 있는 기기에서만 돌 수 있음, 이미 연결된 AI는 안내문을 다시 받아야(새 대화·다시 연결) 따름.
- OCB1114A01: 글자를 읽은 영수증 사진에 표시(대표 지시 2026-11-14 캡처 「OCR됐으면 됐다고 사진프레임 안 왼쪽 위에 "OCR"이라고 표시해」). 해결: 앨범 영수증 자동 확인이 영수증으로 본 사진의 id를 기기에 적어 두고(최대 400개), 지도 아래 큰 사진 칸(한 변 100 이상) 왼쪽 위에 「OCR」 표시. 표시가 생기기 전 하루 치 사진은 한 번만 다시 읽어 표시만 채움(AI에게 다시 보내지 않음). 검증 기준: 단위 시험(표시 적기·상한), 앱 Debug 빌드, 대표 기기에서 영수증 사진 칸에 「OCR」. 제한: 자동 확인을 켜 둔 기기에서만, 영수증으로 보지 않은 사진은 글자를 읽었어도 표시 없음, 작은 지도 핀·전체 화면 사진에는 없음, 표시는 사진을 다시 띄울 때 반영.
- DUP1114A01: 결제 문자와 영수증 사진이 같은 결제면 한 건만(대표 지시 2026-11-14 「결제 시간이랑 금액이랑 장소랑 같으면 한 건만」). 해결: 앨범 영수증을 AI에게 보낼 때 가계부에서 같은 결제(금액 같음 + 영수증 시각 앞뒤 10분, 시각이 없으면 같은 날 + 가게 이름 겹침, 영수증에서 이름을 못 읽었으면 시각이 있을 때만)를 찾아 그 기록 번호를 함께 넘김 → AI는 새로 넣지 않고 그 기록을 확인·고침. 검증 기준: 단위 시험, 대표 기기에서 문자로 들어간 결제의 영수증을 찍어 가계부에 한 건만 남음. 제한: 영수증을 먼저 넣고 문자가 뒤에 오는 순서는 다루지 않음, 가게 이름은 사진 글자 읽기에 달려 있어 못 맞추면 AI가 따로 가려야 함.
- AIG1114A01: 「대기」가 있으면 눌러서 AI가 받아가게(대표 답 2026-11-14 「App에 대기가 있으면 요청하기 눌러서 ai가 받아가게 해」). 원인: 서버·앱은 닫혀 있는 AI를 깨울 수 없음. 해결: 할 일 판 「AI」 탭에 기다리는 일이 있으면 「AI에게 요청하기」 — 요청 글(할 일을 읽어 처리하라는 영어 한 문단, 개인 정보 없음)을 기기에만 10분 복사하고 연결된 AI 앱(고른 AI → OAuth 앱 이름 → 없으면 Claude)을 엶. 사용자는 붙여 넣고 보내기만 하면 됨. 검증 기준: 단위 시험(여는 AI 고르기), 앱 Debug 빌드, 대표 기기에서 눌러 Claude 앱이 열리고 붙여 넣은 뒤 「대기」가 사라짐. 제한: 글을 자동으로 넣어 보내지는 못함(붙여 넣기·보내기는 손으로), Claude 앱이 `claude://`로 안 열리면 App Store가 열림, 334에는 없음(다음 빌드).
- TDW1114A01: 할 일 목록 판을 단추 없이 늘 왼쪽 맨 위에(대표 지시 2026-11-14 캡처 「버튼 눌러서 나오게 하지 말고 저 네모를 제일 위로 올려주고 나머지 버튼들 오른쪽에 배치… 맨 앞은 오늘 지출만 딱 보여주게」). 해결: 판이 늘 왼쪽 위 첫 줄에 있고 찾기·여행 단추는 그 오른쪽에 세로로. 맨 앞 탭 「오늘」(기본)은 탭 줄 + 지출 한 줄만, 다른 탭을 고르면 아래로 펼쳐짐. 판 밖을 누르면 「오늘」로 접힘(TDC1114A01의 닫기가 접기로 바뀜). 왼쪽 아래 단추(TDB1114A01)는 없앰. 폭은 화면에 맞춰 220~280. 검증 기준: 앱 Debug 빌드, 시뮬레이터 화면에서 판·단추·날짜 배지가 겹치지 않음, 대표 기기 확인. 제한: 탭이 7개라 좁은 폭·긴 언어에서 글이 잘릴 수 있음, 확인할 것 개수 배지는 단추와 함께 없어짐, 대표의 예전 지시(홈 배치는 고르는 시험으로만)와 달리 바로 바꿈 — 이번 지시가 직접 요청이라 따름.
- SGI1114A01: 결제 문자 자동화 안내 4·5번째 그림에 줄이 하나(「원」)만 보임(대표 지시 2026-11-14 캡처 「모든 항목이 보이게 캡처 다시 해서 넣어줘」). 해결: 낱말 8개(원·승인·출금·취소·입금·결제·일시불·할부) 줄이 모두 보이는 그림으로 바꿈(스위치 꺼짐·켜짐 두 장). 실제 화면을 다시 찍은 것이 아니라 기존 캡처의 한 줄을 복사해 조건 글만 낱말별로 다시 써서 합성(단축어 앱 자동화 화면은 대표 기기에만 있음). 검증 기준: 앱 Debug 빌드, 안내 화면에서 그림이 잘리지 않고 글이 읽힘. 제한: 그림이 길어져 화면에 맞추면 작게 보임, 글꼴이 실제 화면과 조금 다름, 줄 순서는 실제와 다를 수 있음.
- RPA1114A01: 앨범에 들어온 영수증 사진을 자동으로 AI에게(대표 지시 2026-11-14 「가계부 화면에서 하는 게 아니라 앨범에 있는 걸 자동으로 확인… 앨범에 뭔가 들어왔을 때 영수증인지 사진인지 확인해서 AI한테 분석하게」). 원인: 영수증 읽기는 가계부에서 사진을 직접 고르거나 단축어로 넘길 때만 돌았고, 읽어 낸 것은 AI에게 가지 않음. 해결: 가계부 메뉴 「앨범 영수증 자동 확인」(켜야 돎, 사진 접근 허락·AI 연결 필요). 켜면 하루 전 사진부터, 그 뒤로는 새 사진만 오래된 것부터 한 번에 6장까지 기기 안에서 글자를 읽고(Vision), 결제 글 모양 + 4줄 이상 + 영수증 낱말 2개 이상이면 글자만(카드·전화번호 가림) `receipt_text`로 AI 목록에 올림. 사진과 영수증이 아닌 사진의 글자는 기기를 떠나지 않음. 도는 때: 앱이 살아 있는 동안 앨범이 바뀌면 바로(`PHPhotoLibraryChangeObserver`), 명령 확인 때(앞 5분마다·당겨서 새로고침), 백그라운드 실행의 남은 시간. 검증 기준: 판정·켜기 단위 시험, 앱 Debug 빌드, 대표 기기에서 영수증을 찍은 뒤 `get_ai_tasks`에 `receipt_text`(context.from photo_album) 도착. 제한: iOS가 앱을 재워 두면 다음 깨어남까지 늦음, 기기 잠금 중에는 사진을 못 읽어 다음에 다시 봄(1시간 넘게 못 읽으면 건너뜀), 아이클라우드에만 있는 사진은 받지 않음, 같은 결제의 문자가 이미 가계부에 있으면 AI가 중복을 가려야 함(서버 도구 설명에는 아직 없음), AI가 깨어 있어야 처리됨.
- AIT1114A01: AI가 10분마다 할 일을 읽어 가게(대표 지시 2026-11-14 「서버에 ai 연결 시 규칙으로 등록하자. 서버에 할일 읽어오게 10분 간격으로」). 확인: 서버 연결 안내문(`mcp.js` TIMING)에 이미 「예약 실행을 할 수 있으면 10분마다 get_ai_tasks·get_polish_requests·get_command_results를 확인」이 있고 배포돼 있음 → 바꾼 것 없음. 제한: 서버는 AI를 깨울 수 없어, AI 쪽에 예약 실행이 없으면(대화가 닫힌 Claude 등) 규칙만으로는 돌지 않음.
- AIN1114A01: 「AI가 한 일」의 「보낸 연결」이 「OAuth」로만 보임(대표 지시 2026-11-14 「클로드가 한 거면 클로드라고 표시… 어느 AI가 수정한 건지」). 원인: 이름은 기기에 적어 둔 이름표·고른 AI에서만 찾는데 OAuth로 붙은 연결(Claude 등)은 둘 다 없어 방식 이름으로 떨어짐. 서버 `/keys`는 그 연결의 앱 이름(`client`)을 이미 줌. 해결: 연결 목록을 받을 때 연결 id → 앱 이름을 기기에 적어 두고 이름으로 보임, 「OAuth」로 적힌 예전 기록도 화면에서 같은 이름으로. 검증 기준: 단위 시험, 대표 기기 「AI가 한 일」에 AI 이름. 제한: 이름은 AI 앱이 스스로 적어 낸 것(20자까지).
- TDC1114A01: 할 일 목록 밖을 누르면 닫히게(대표 지시 2026-11-14 캡처 「팝업 이외의 영역 터치하면 닫히게」). 원인: 닫는 길이 단추뿐. 해결: 목록이 열려 있는 동안 목록 아래에 화면 전체를 덮는 투명 층을 두고 누르면 닫음(지도·오른쪽 시간 줄 위, 하단 독·날짜 배지는 그대로 눌림). 검증 기준: 앱 Debug 빌드, 대표 기기에서 밖을 눌러 닫히고 목록 안 단추는 그대로 동작. 제한: 열려 있는 동안 지도 끌기는 첫 손짓이 닫기에 쓰이지 않고 막힘(누르기만 닫음).
- INT1114A01: 받은 문자의 고르기에 「내부」 추가(대표 지시 2026-11-14 「지출 수입 옆에 내부 추가. 내 계좌간 거래 혹은 지역카드 충전 버스카드 충전 같은 내부 이체건」). 해결: 지출·수입·내부·넣지 않음 네 칸. 「내부」는 지출도 수입도 아니라 가계부에 넣지 않고, 그 글로 이미 들어간 기록(직접 넣은 것 제외, 같은 금액, 받은 때 앞뒤 10분 안에 만든 것)이 있으면 지움, AI에게 같은 모양을 넣지 않는 규칙을 부탁(사유 「내부 이체」). 코드·시뮬레이터 시험 끝. 남음: 화면(네 칸이 좁은 폭·긴 언어에서 넘치지 않는지), 대표 기기에서 지역카드 충전 글에 눌러 보기. 가계부에 「이체」 종류를 따로 두는 것(잔액 추적)은 하지 않음.
- PIX1114A01: 받은 문자 화면의 아래 메뉴를 위로(대표 지시 2026-11-14 캡처 「아래 메뉴를 위에 올려서 학습 / 삭제 넣어주고 아래에 개발자에게 반영요청」). 해결: 지출·수입·넣지 않음 줄 바로 아래에 「학습」(AI에게 규칙 추가 요청)·「삭제」 두 단추, 맨 아래에는 「개발자에게 반영 요청」만. 코드·시뮬레이터 빌드 끝. 남음: 화면·대표 기기 확인.
- MDF1114A01: 지도 기본을 계절로, 「판타지 지도」 이름을 「판타지」로(대표 지시 2026-11-14, 객관식 답 「새 설치 + 목록 맨 위」). 해결: 새 설치 기본·지도 값이 없는 옛 설정의 기본·오픈맵 기본을 계절로, 고르는 목록 맨 위를 계절로, 이름 바꿈(12개 언어). 이미 지도를 고른 기기(대표 기기의 판타지 포함)는 그대로. 코드·시뮬레이터 시험 끝. 남음: 대표 기기 메뉴 확인.
- HLT1114A01: 진료과 이름만 있는 결제(「○○통증의학과」)가 가계부 「기타」로 들어감(대표 신고 2026-11-14 「이거 의료 건강임」). 원인: 분류 낱말이 병원·약국·의원·치과뿐. 해결: 의학과·외과·내과·피부과·이비인후과·소아과·산부인과·비뇨기과·한의·클리닉·메디컬·검진을 더함. 어제 두 건은 AI 명령으로 의료·건강으로 고침(앱을 열면 적용). 코드·시뮬레이터 시험 끝. 남음: 대표 기기 확인.
- MCR1114A01: 지도 스타일 「실외(고대비)」 삭제(대표 지시 2026-11-14). 해결: 고르는 목록에서 빼고, 저장된 값·AI 명령·옛 「갈색」 테마로 들어와도 계절 지도로 읽고 그림(`retiredRawValues`·`runtimeStyle`). 함께 없어진 것: 고대비 지도에 묶여 있던 갈색 화면 테마. 코드·시뮬레이터 시험 끝. 남음: 대표 기기 메뉴 확인, 서버 `MAP_STYLES`·AI 안내문의 고대비 이름은 그대로(보내면 계절 지도가 됨).
- WTH1114A01: 지난 날을 재생하는데 집 날씨가 오늘 것(대표 신고 2026-11-14). 원인: 집 핀의 날씨 표시가 늘 「지금」 시각으로 날씨를 골랐음. 해결: 재생 중이면 재생 시각, 지난 날이면 사이드바에서 고른 시각, 오늘이면 지금(10분 칸으로 묶어 계산). 그 시각 90분 안에 저장된 날씨가 없으면 표시하지 않음. 코드·시뮬레이터 시험 끝. 남음: 대표 기기에서 과거 재생 중 집 날씨가 그날 것으로 바뀌는지(재생 중 집 핀이 다시 그려지는 주기 포함).
- SMS1114A01: 문자 자동화를 앱에서 쉽게 고치기(대표 지시 2026-11-14 「문자 자동화도 여기에 메뉴로… 앱 접근 권한 받아서 바로 수정 못하냐」「최대한 쉽게 수정하게 하는 방법 찾아서 적용」). 확인: 단축어 자동화는 앱이 만들거나 고칠 수 없음(iOS에 그런 권한·API 없음). 해결: 자동화는 넓게 받게 두고(트리거 낱말 「원」 등 8개) 거르기를 앱으로 — 「결제 알림 받기」 맨 위에 「문자」 칸(지출·수입 스위치, 앱 이름 없는 글은 문자 출처), 「넣지 않을 낱말」(최대 30개, 든 글은 넣지 않고 받은 문자함에 남김). 코드·시뮬레이터 시험 끝. 남음: 대표 기기 화면·실제 문자로 확인.
- ACC1114A01: 정확도 전체 검토와 제안(대표 지시 2026-11-14). 문서 `docs/ACCURACY_PLAN.md`(약한 곳 10가지, 제안 A~D, 순서). 남음: 대표가 순서를 정하면 B1·B3 → C1·C5 → A2~A4 → D 순으로 구현.
- PAY1114A01: 결제 시각으로 머문 곳·대분류 확정(대표 지시 2026-11-14 「영수증 지출 내역이랑 시간이랑 비교해서 머무른 장소 확정… 대분류가 바뀐 경우 반영, 오늘 병원 갔다 왔으니까」). 해결: `PaymentStayAnchor` — 이름 없는 체류 안의 결제는 그 가게·활동으로(근처 후보가 있으면 이름이 맞을 때만), 「집에서 휴식」 안의 결제는 앞뒤 10분 걸음이 있으면 결제 15분 전~2분 뒤를 외출 기록으로 떼어 냄(같은 가게 연속 결제는 한 방문, 집·집안일 기록은 그 시간만 잘림), 가게 종류 → 대분류(의원·약국 건강, 식당 식사, 카페 휴식, 장보기 일상), 센서 갱신 끝에 적용. AI가 `eating`·`housework`·`shower` 분류를 보내도 받음. 코드·시뮬레이터 시험 끝. 남음: 실기 시험, 다음 빌드에서 어제 오후가 병원·약국·카페로 나뉘는지(잠금 물려받기 때문에 다음 갱신에서 되돌아가지 않는지 — ACC B1), 가계부만 바뀌었을 때 다시 도는 길. 보강(2026-11-14): 입력이 같아 분류만 다시 도는 길에서도 장소 이름·결제 확정을 다시 붙임.
- BCF1114A01: 탈것 탑승 확인과 AI 검토(대표 지시 2026-11-14, 객관식 답 「탑승 확인부터」). 넣은 것: `RideConfirmation`(확정 안 된 버스·기차·배·비행기·자전거 구간, 차량인데 승하차가 둘 다 정류소인 구간), 질문 `MapHomeLaunchPrompt.ride` — 버스면 「○○ 정류소 → △△ 정류소」와 두 정류소를 함께 지나는 노선(최대 6개)·「노선 모름」·「자동차」, 그 밖은 「맞아요」·「자동차」(자전거는 「걷기」도), 보고 있는 날 것을 물음(지난 날도 그날을 열면), 답은 `confirmRide`로 사용자 확인·노선 근거·기록 이름 「버스 · 80번」, 할 일 목록 「확인」에 뜨고 AI에게 넘길 수 있음, AI는 요약 단계에서도 이동 구간 번호·수단·시각(장소 이름 없음)을 받아 `set_travel_mode` 가능, 정류소 이름은 TAGO·서울 응답에서 기억. 코드·시뮬레이터 시험 끝. 안 한 것: 지하철 시트에 노선·역 고치기(C2), 최근 7일 모아 묻기(C5), AI 전용 답 명령·자전거·배 수단(D2), 잠금 물려받기 규칙 바꾸기(B1·B2 — 원본 재생으로 재 보고 바꿔야 해 미룸). 남음: 실기·대표 기기에서 질문이 뜨는지.
- KMP1114A03: 카카오 지도를 오픈맵과 같은 화면으로(대표 지시 2026-11-14). 조사 결과: 오픈맵의 핀·화랑이·말풍선은 지도 위 SwiftUI 층이라 카카오를 화면 점 계산 엔진으로 만들면 그대로 쓸 수 있음. 단계 K1~K5는 ACCURACY_PLAN 3절. 구현 안 함(지금은 2단계: 경로선·점·한 장짜리 화랑이).
- HST1114A01: 커밋 기록에서 대표가 간 가게·동네 이름 지우기(대표 지시 2026-11-14 「다시 써」). 2026-11-13부터의 커밋 41개를 다시 써 강제 푸시함(main 777202a1, 내용은 같음). 그 전 커밋 번호(예: a7ac507a·fb2d97ef 등 test.md에 적힌 11/13~14 번호)는 더 맞지 않음. 남음: GitHub가 옛 커밋을 번호로는 한동안 보여 줄 수 있어 완전히 지우려면 대표가 GitHub 지원에 요청해야 함, 같은 저장소를 쓰는 다른 세션·복제본은 다시 받아야 함.
- TDB1114A01: 할 일 목록 단추를 왼쪽 아래(하단 막대 위)로(대표 지시 2026-11-14 캡처 「아이콘 왼쪽 하단으로 이동」). 해결: `bottomLeftTodo`(단추, 패널은 그 위로 펼침, 메뉴가 열리면 숨김), 왼쪽 위는 돋보기·집만, 오픈맵 출처 (i) 단추는 보이지 않게 함(대표 지시 2026-11-14 「안 보이게, 메뉴에 출처 있으니까」 — 출처는 메뉴 › 「지도 출처」). 코드·시뮬레이터 사진 끝. 남음: 패널이 위로 펼쳐진 모습·넓은 화면(패드)·대표 기기 확인.
- BRV1114A01: 333에서도 2026-11-13 저녁 세컨카로 간 짧은 이동이 「버스」, 기록은 「자전거」·「버스」(대표 신고 2026-11-14). 원인(원본): 예전 규칙이 만든 버스 구간이 잠겨 새 규칙(BRF1113A01)으로 되돌아가지 않음. 해결: 등록 차가 있고, 다른 판정의 대중교통 근거·노선이 없고, 정차 모양도 아닌 버스 구간은 자동차로(근거 「버스 판별 되돌림」), 이 규칙이 「버스」로 바꾼 기록은 버스 구간이 없어지면 「자동차」로. 코드·시뮬레이터 시험 끝. 남음: 실기 시험(기기 잠금이 다른 세션에 있었음), 다음 빌드에서 그 시간이 자동차로 바뀌고 자전거 조각이 사라지는지.
- SPC1114A01: 머문 곳 카카오 후보와 식사(대표 신고·지시 2026-11-14: 식당에 간 것이 다른 가게 이름으로, 식당이면 식사로, 근처 가게 목록으로 좁히기). 원인: 333은 50m 안 가장 가까운 가게를 골라 같은 건물의 빵집이 됨. 해결: 카카오 분류까지 받아 그 자리 후보 8곳을 기억, 점심·저녁에 30분 넘게 머물면 간식·카페가 아닌 가까운 식당을 골라 「식사 · 가게」(분류 식사), 나머지 후보는 근거 「근처 후보: …」로(AI·사용자가 고를 수 있게). 이름만 기억한 자리도 후보를 다시 조회. 코드·시뮬레이터 시험 끝. 남음: 실기 시험, 다음 빌드에서 식사로 바뀌는지, 기록 편집 화면의 후보 고르기(아직 없음), 집 반경 안 가게가 「집」으로 묶이는 문제는 따로.
- TFP1114A01: 332에서도 「언젠가」 일본 깃발이 바다(대표 신고 2026-11-14 「그 해당 공항으로 다 꽂히게」). 원인: TFP1113A01은 좌표 없는 여행만 고쳤는데, 새 여행 화면이 나라 네모 가운데(바다)를 여행 좌표로 저장해 그 값이 먼저 쓰임. 해결: 나라만 정한 여행의 저장 좌표가 그 네모 가운데와 같으면 무시하고 대표 공항, 새로 만들 때부터 공항(시·도는 땅 위)을 저장. 완료 기준: 단위 시험·Debug 빌드·대표 기기.
- TPB1114A01: 지구본에서 여행을 고르면 하단 두 단추가 「카드로 짜기」(코스)·「상세로 짜기」(계획표)로 바뀌어 바로 들어감(대표 지시 2026-11-14 캡처). 완료 기준: Debug 빌드·화면 확인.
- WPS1114A01: 「언젠가」 여행도 날짜 없이 1일차·2일차로 카드·상세 계획(대표 지시 2026-11-14). 해결: 1일차 기준일 2100-01-01(화면에는 날짜 안 보임, `planStartDay`·`planEndDay`), 언젠가도 계획 판을 씀(「날짜 정하기」 띠 대신 여행 고치기), 날짜를 정하거나 바꾸면 기준일에서 그날로 일정 전체를 옮김. 완료 기준: 단위 시험·Debug 빌드·대표 기기.
- WPA1114A01: 위키 사진은 자동으로 받게 메뉴에서 「위키백과 사진 받기」 삭제(대표 지시 2026-11-14, 여행 계획 화면 캡처). 해결: 스위치(`travelWikiPhotos`)를 없애고 늘 받음(위키미디어 연락처가 없으면 받지 않는 기존 조건은 유지). 완료 기준: 여행 단위 시험·Debug 빌드, 대표 기기에서 메뉴에 스위치가 없는지.
- KMP1113A01: 카카오 지도를 고르는 지도로(대표 지시 2026-11-13 밤, 객관식 답: 고르는 지도 하나로·SDK 넣어도 됨; 대표가 카카오 디벨로퍼스에 번들 ID 등록·네이티브 앱 키 발급·카카오맵 활성화). 해결: KakaoMapsSDK 2.9.4(카카오 공식 SPM, 제품 `KakaoMapsSDK_SPM`), `KAKAO_NATIVE_APP_KEY`(AppSecrets.xcconfig 빈 값 → 로컬 파일 → Info.plist), `MapDisplayStyle.kakao`(키 없으면 메뉴에 안 보이고 Apple 지도로 그림), `MapHomeKakaoMap`(1단계: 지도·내 위치·오늘 경로선·머문 곳 핀). 코드·실기 빌드·단위 끝(test.md KMP1113A01). 남음: ① [대표] 키를 `TaptionPlan/AppSecrets.local.xcconfig`에 `KAKAO_NATIVE_APP_KEY = …`로 넣기(키 입력은 Claude가 하지 않음) ② 키를 넣은 빌드로 실제 지도가 뜨는지·인증 성공·경로선·핀 확인 ③ 2단계(KMP1114A02, 대표 신고 2026-11-14 「화랑이도 안 나오고 검은 표시만」): 그날 경로선 전체(오픈맵과 같은 경로 자료)·10분 넘게 머문 곳만 색 점(직접 그린 비트맵 — 기호 그림은 카카오가 검게 그림)·보고 있는 시각의 화랑이(동작별 한 장 그림, 재생·따라가기 때 지도도 따라감) 코드·시뮬레이터 확인 끝. 남음: 대표 기기에서 재생·경로선 확인, 화랑이 움직이는 그림·말풍선·발자국·날씨·사진·지도 누르기·길게 누르기는 카카오 지도에 아직 없음.
- BRT1113A01: 버스 노선 API(대표 지시 2026-11-13 밤 「버스노선 api 추가하자」, 객관식 답: 키는 대표가 발급해 서버에 넣음, 이름에 번호·요금 종류·버스 판별에도). 해결: 서버 `/tago/stops`·`/tago/routes`(국토교통부 TAGO 버스정류소정보, 비밀값 `TAGO_SERVICE_KEY`, 카카오와 같은 검색 한도), 앱 `BusRouteCheck`·`BusRouteLookupRunner`(승하차 둘 다 정류장인 차량·버스 구간만, 가까운 정류소 50m → 두 정류소를 함께 지나는 노선 기억), `BusRideRecognizer`는 공통 노선이 없다고 확인되면 버스 아님·있으면 근거 「노선 80」, 기록 이름 「버스 · 80번」, 요금은 노선 종류로 간선지선·광역·직행좌석. 코드·서버 시험·실기 단위 끝(test.md BRT1113A01). 서울(BRT1113B01): TAGO에서 정류장을 못 찾으면 서울특별시_정류소정보조회(`/seoul/stops`·`/seoul/routes`, 같은 공통 키)로 찾음, 결과 코드가 정상일 때만 「없음」을 믿음. 대표 진행(2026-11-13 밤): 서울 정류소정보·서울 버스위치·TAGO 버스위치 승인 — 노선 찾기에 필요한 「TAGO 버스정류소정보」는 아직 신청 안 됨(버스위치와 다른 서비스). 남음: ① [대표] 공공데이터포털에서 「국토교통부_(TAGO)_버스정류소정보」 활용 신청 → 일반 인증키(Decoding)를 `server/trip-relay`에서 `npx wrangler secret put TAGO_SERVICE_KEY --config wrangler.local.toml`로 넣기 ② 「서버 배포」 지시 때 배포(`/tago` 경로가 아직 서버에 없음) ③ 키가 들어간 뒤 기기에서 오늘 아침 버스가 80번으로 나오는지(TAGO는 서울 시내버스는 빠질 수 있음, 인천은 포함).
- KKP1113A01: 카카오맵 API로 머문 곳 이름(대표 지시 2026-11-13 밤 「카카오맵 api 추가하자」, 객관식 답: 국내는 카카오 먼저, 기록 이름에도; 질문 「지도 자체도 추가 되냐?」→ 카카오맵 iOS SDK로 가능하나 대표가 카카오 개발자에서 번들 ID 등록·네이티브 앱 키 발급이 필요하고 지도 그리기를 모두 옮기는 큰 일이라 따로). 이미 있던 것: 서버 `/kakao/keyword`·`/kakao/category`(키 등록됨), 앱은 Apple 지도 먼저·없을 때만 카카오 식당·카페. 해결: 국내는 카카오 먼저(12개 분류, 50m 안 가장 가까운 곳), 찾은 이름을 기기에 기억(300곳), 센서 갱신 끝에 10분 넘게 머문 「머무름」 자동 기록 제목을 그 이름으로(근거 「장소 이름(지도 검색)」, 사용자가 고친 기록은 그대로). 코드·실기 단위 끝(test.md KKP1113A01). 남음: 대표 기기에서 오늘 저녁 식당 이름이 붙는지(다음 빌드), 카카오 하루 호출(앱 등록당 500) 넉넉한지, 카카오맵 지도 자체는 대표가 키를 발급하면 따로.
- BRF1113A01: 2026-11-13 18:32경 세컨카 레이로 간 길이 버스·자전거로 잡힘, 간 곳은 저녁 식당(대표 신고 2026-11-13 밤). 원인(22:24 원본): 18:34~18:39(약 950m, 5분) 이동 구간이 「버스」(높음), 차 블루투스 연결 없음, 대중교통 표시 없음. `BusRideRecognizer`가 등록 차가 있으면 「승하차 둘 다 정류장」만으로 버스라 함 — 집·가게 모두 정류장 가까움. 기록은 18:34~18:38 「자전거」(빈 시간 메우기, 버스 구간 힌트), 18:38~18:40 「버스」(이름 맞추기). 머문 곳 18:39~20:13은 Apple 지도 건물 이름(오피스텔)·「머무름」. 해결: 버스는 정차 모양(1km·짧은 정차 4번 이상)이 늘 맞아야 하고 정류장은 「둘 다 아니면 차」·확신 높임에만. 코드·실기 시험 끝(test.md BRF1113A01). 남음: ① 오늘 기록 고치기(이동 구간은 잠겨 있어 새 규칙으로 저절로 돌아가지 않음, AI 연결 서버 오류로 못 함) ② 가게 이름을 카카오 장소 검색으로 찾을지 대표 결정 ③ 자전거 조각이 자동차 구간에서 사라지는지 다음 빌드에서 확인.
- LGP1113A01: 가계부를 열어 스크롤하면 뚝뚝 끊김(대표 신고 2026-11-13 밤). 원인(코드 조사): `LedgerSheet` 본문이 그릴 때마다 이 달 기록 4번·이월잔액 3번(매번 장부 전체, 기록마다 여행 목록 훑기)·여행별 정산·월급 설정 읽기를 다시 함, 같은 날 묶기가 기록마다 배열 복사, 가계부 호스트가 지도 화면이 그려질 때마다 여행 목록을 새로 만들어 넘김. 해결: 이 달 숫자를 `LedgerMonthSummary`로 장부 revision·달·여행이 바뀔 때만 계산, `dailyEntries`는 여행 번호 Set, 묶기는 한 번에, 호스트는 열 때 한 번만. 코드·실기 단위 시험 끝(test.md LGP1113A01). 남음: 대표 기기에서 스크롤 확인(여전히 끊기면 통행료 판별 줄마다 문자열 검사를 다음으로).
- HLV1113A01: 집 레벨은 날짜대로, 주간 보상은 미확인 조건 없이(대표 지시 2026-11-13 밤 「집레벨은 그냥 매일 매일 날짜에 따라… 오늘이 몇일째인지 알게. 미확인 다 해야 레벨업 되는거 지우고 그냥 일주일 보상만」). 객관식 답: 보상은 날짜로 7일마다, 앱을 안 연 주는 쌓아 두기, 「며칠째」는 성장 화면·지도 집 라벨·하루 카드. 레벨은 이미 그해 몇째 날(HOM1111A01)이었고, 보상만 연속 달성(기록 있고 미확인 0인 날) 7일마다였음. 해결: `grantWeeklyRewards`(레벨÷7 − 고른 수, 남은 보상은 줄이지 않음)를 `refreshDailyLevel`에서, 연속 달성 보상 줄 지움, 「317일째」 표시. 코드·실기 시험 끝(test.md HLV1113A01). 남음: 대표 기기에서 보상 수·표시 확인.
- TFP1113A01: 여행 지구본에서 나라만 정한 「언젠가」 여행(일본) 깃발이 동해 바다에 꽂힘(대표 신고 2026-11-13 18:30 화면 캡처, 「공항에 꽂아야지」). 원인(코드): 핀·좌표가 없으면 깃발이 나라의 가장 큰 땅을 감싼 네모의 가운데(`TravelGlobeRegion.anchor`)인데 혼슈는 휘어 있어 그 점이 바다. 해결: 나라만 있으면 대표 국제공항(기존 `TravelAirports` 표, 일본 NRT), 표에 없는 나라·시도는 네모 가운데가 땅 밖이면 땅 경계의 가장 가까운 점. 코드·실기 시험 끝(test.md TFP1113A01). 남음: 대표 기기 확인.
- TDP1113A01: 지도 홈 왼쪽 위 메모·일정·확인할 것을 할 일 목록 단추 하나로 모으기(대표 지시 2026-11-13 저녁, 화면 캡처 18:25 「이 팝업에 확인할 거 탭 추가하고 일정도 여기에 추가한 다음에 왼쪽 상단에 할 일 목록 아이콘만 남기고 그걸 누르면 이 팝업」). 객관식 답: 메모·G(일정) 단추만 없애고 돋보기·할 일 목록·집은 그대로, 「일정」 탭은 앱 계획+달력 일정, 처음 탭은 확인할 것이 있으면 「확인」 아니면 「전체」, 「전체」는 모두 섞기(확인할 것 맨 위, 나머지 시간순). 해결: 메모 패널 거르기에 「확인」·「일정」을 더하고, 할 일 목록 단추가 시트 대신 이 패널을 열고 닫음. 확인할 것 줄(내가 확인·AI에게 넘기기)은 시트와 같은 줄 뷰를 씀. 코드·실기 단위·시뮬레이터 사진 끝(test.md TDP1113A01). 남음: 대표 기기 확인.
- BSV1113A01: 331에서도 오늘 10:14 귀가가 지도 경로·재생과 달력·하루 요약에서 버스로 안 보임(대표 신고 2026-11-13 18:30 무렵, 객관식 답 「지도 경로·재생, 달력·하루 요약」). 확인: 331 로그(18:24) `bus_stop_lookup` 2곳 중 2곳 정류장, 이동 구간 bus=1. AI 연결로 올라온 기록(18:34, 빌드 331)에는 10:14~10:30 기록이 「버스」 — 시간표 기록 이름 맞추기(BST1113A01)는 됨. 대표 화면 캡처(18:24)로 좁힘: 기록 편집의 상세 활동은 「버스 10:15–10:30」, 재생할 때 움직이는 애니메이션만 자동차. 원인(코드): 재생 캐릭터 수단은 움직임 센서 원본(`MapHomeWBSPlayback.movementMode`, 자동차)이고 이동 구간으로 덮는 `MapHomePlaybackLocation.ridingMode`가 지하철만 봄. 해결: 버스 구간 안의 자동차 모션도 버스로(걷기·달리기·자전거는 그대로). 코드·실기 시험 끝(test.md BSV1113A01). 남음: 다음 빌드에서 대표 기기 재생이 버스 모양인지 확인. 그대로 둔 것: 재생 속도 구간(`playbackMode(for:)`)은 여전히 센서 원본 기준.
- BST1113A01: 버스 승하차 지점이 정류장인지 확인(대표 지시 2026-11-13, 「오픈맵에 버스 정류장 나오던데」로 카카오 대신 지도 타일). 코드·시뮬레이터 시험 끝(test.md BST1113A01), 330 다음 빌드에 들어감. 남음: 다음 빌드에서 오늘 10:14 시간표 기록이 「버스」로 바뀌는지(330은 구간만 버스, 기록은 자동차 — 이름 맞추기 추가함), 기기 진단 기록 `bus_stop_lookup`, 버스 번호·종류(간선·지선·광역)는 대표가 집에서 노선 API를 연결해 주기로 함(2026-11-13) — 정답 예: 2026-11-13 10:15 버스 → 귀가는 80번.
- TRF1113A01: 버스·지하철 요금 자동 넣기(대표 지시 2026-11-13 「버스 한 번 탔는데 그것도 알고리즘으로 구현해」). 코드·시뮬레이터 시험 끝(test.md TRF1113A01). 버스 판별(`BusRideRecognizer`)도 끝(test.md TRF1113A01 버스 판별). 남음: 오늘 10:14 버스·1,500원 명령이 아이폰 18에 적용됐는지 확인(앱을 열면), 330 설치 뒤 다음 버스 이동이 스스로 버스·요금으로 잡히는지, 서버 배포(대표 지시 때).
- PAS1113A01: 결제 알림을 앱별로 고르고 그 앱 알림 가운데 수입·지출만 넣기, AI 이용(대표 지시 2026-11-13 「내가 원하는 앱 알람 선택후 앱이 보내는 알람중에 수입 지출만 넣고 싶음. 인천 이음뿐만 아니라 사용자가 원하는 앱의 알람, 그리고 알람의 종류를 선택해서 적용할 수 있게 해줘. AI를 이용해서」; 객관식 답: 앱별 스위치 + 예시로 AI 규칙, 단축어가 앱 이름도 넘기게, 앱 더하기는 안내 화면). 원인: 자동화가 넘긴 알림이 어느 앱 것인지 앱이 모르고(단축어가 내용만 넘김), 사용자가 앱·종류를 고를 곳이 없으며, 받은 알림을 보고 「지출/수입/넣지 않음」을 알려 줄 길이 「AI에게 규칙 요청」 하나뿐(종류를 못 정함). 해결: ① 「결제 알림 넣기」 동작에 선택 칸 「앱」을 더하고 단축어 「BOKKI 결제 알림」이 알림의 앱 이름을 넘기게 고침(아이폰 18에서 고치고 공유 링크 다시 뽑기) ② 앱이 알림을 받은 앱마다 「지출」「수입」 스위치(기본 켬, 충전·광고·잔액 안내는 늘 뺌) — 꺼진 종류는 넣지 않고 받은 문자함에 「넣지 않게 해 둠」 ③ 받은 알림 하나를 열어 「지출로·수입으로·넣지 않음」을 고르면 그 글은 바로 그렇게 처리하고, 연결된 AI에게 고른 종류와 앱을 붙여 같은 모양의 규칙(addPaymentRule)을 부탁 ④ 「결제 알림 받기」 화면: 앱별 스위치와 「앱 더하기」 안내(단축어 › 자동화 › BOKKI 결제 알림 › 앱 +, 단축어 열기 단추) ⑤ 서버 설명에 payment_rule의 context.kind·app을 적음(배포는 대표 지시 때). 저장: 문자함 항목에 선택 칸 `source`(없으면 키 없음), 앱별 설정은 새 키. 검증 기준: 앱별 허용·종류 판정·문자함 옛 데이터 읽기 단위 시험, 아이폰 11 Pro 시험, 화면 시험이나 시뮬레이터로 새 화면 확인, `check.py` 실패 0, 구조 점검, 서버 `npm test`. 진행(test.md PAS1113A01): 코드·시뮬레이터 시험·화면·번역·서버 시험과 아이폰 18 단축어 수정 끝. 남음: 아이폰 11 Pro 단위 시험, 330 설치 뒤 실제 결제 알림으로 앱 이름·종류 판정 확인, 서버 배포(대표 지시 때)와 AI 왕복.
- TVV1113A01: 대표 지시(2026-11-13) 「코스를 먼저 작성하고 상세 일정으로 가는 방향」 — 실행 계획 `docs/COURSE_FIRST_PLAN.md`(C1 코스를 기본으로 → C2 코스에서 곳 더하기 → C3 순서 바꾸기 → C5 핀 모양 → C6 사진 받아 오기 → C4 세부 계획 → C7 다듬기 → C8 묶어 확인, 정할 것 D1~D6; 대표 결정: 세부는 곳 아래에 딸림, 사진은 위키백과 → 없으면 아이콘, C1~C8 차례로). C1·C2·C3·C4·C5·C6 끝(test.md TVV1113A01). 위키 사진 연락처는 대표가 정해 이 맥의 로컬 설정(`AppSecrets.local.xcconfig`, 커밋되지 않음)에 적었고 시뮬레이터에서 사진이 뜨는 것을 확인함(test.md). 다른 기기·새 worktree에서 빌드하면 그 값이 없어 사진이 꺼진다. C7·C8도 끝(시뮬레이터). 남음(기기에서 손으로): 실제 장소 검색으로 곳 더하기, 끌어 순서 바꾸기·밀어 지우기, 세부 더하기와 곳 옮길 때 세부가 따라가는지, 코스 핀 겹침, 패드·가로, 반굵게 → 보통 규칙을 여행 화면에도 쓸지, 그리고 C1~C3의 아이폰 11 Pro 시험(기기 잠금 대기)과 끌기·실제 장소 검색 화면 확인. 코스 탭 1차는 코드·시험·시뮬레이터 화면 확인 끝(test.md TVV1113A01). 남음: (1) 실제 사진이 뜨는지 기기에서 확인(여행 중·지난 여행) (2) 지도 핀을 시안처럼 큰 사진 동그라미로 (3) 패드·가로. 여행 화면 「코스」 탭(대표 2026-11-13: 오디오 투어 앱 시안을 보이며 「이런 느낌으로 UI 만드는 거 어떠냐」, 객관식 답 「코스 탭을 더하기」·그림은 「여행 중 찍은 사진 자동」). 원인: 4열 계획표는 계획을 짜기엔 좋지만 여행 중 「지금·다음이 뭐지」를 보기엔 읽기 어렵다. 해결: 계획표 판의 일차 칩 옆에 「코스 | 계획표」 전환을 두고, 코스는 ① 지금 일정 카드(그림, 「n. 이름」, 시각·길이, 재생 헤드 기준 진행 막대, 이전·다음 단추) ② 그날 일정을 시간 순서로 번호 매긴 목록(그림·이름·시각·길이, 지금 일정 표시, 누르면 재생 헤드가 그 일정으로·다시 누르면 편집기). 그림은 그 일정 시간에 찍은 사진(사진 접근이 이미 허용돼 있을 때만, 화면 캡처 제외), 없으면 일정 색 바탕에 종류 아이콘. 여행 중인 여행은 코스가 먼저, 아니면 계획표가 먼저. 계획표와 그 조작은 그대로 둠. 검증 기준: 지금 일정 고르기·진행률·이전/다음 계산 단위 시험, 화면 시험으로 코스 탭 사진, 아이폰 11 Pro 시험, `check.py` 실패 0, 구조 점검 통과. 지도 핀을 시안처럼 큰 사진 동그라미로 바꾸는 것은 다음 단계.
- OAC1113A01: Claude 커넥터(OAuth)로만 연결한 기기에서 「AI 연결이 없어요」가 뜨고 「AI에게 넘기기」가 안 보임(AI 연결 세션 인계 2026-11-13). 원인: 연결 여부를 기기의 연결 이름표(`assistantKeyLabels`)로만 판단하는데 OAuth 연결은 이름표가 없음. 해결: 서버 `GET /keys`를 읽을 때마다 연결 수를 기기에 적어 두고(`assistantServerKeyCount`), 이름표 수와 그 수 가운데 큰 쪽으로 판단(`AssistantKeyLabels.connectionCount`), 앱 상태 `aiConnections`도 같은 값. 검증: 단위 시험 + Debug 빌드. 남음: 시험기(아이폰 11 Pro)에서 「AI」 탭 문구와 넘기기 단추가 뜨는지 — 329에서 대표 또는 기기 확인.
- TVU1113A01: 여행 일정 추가 흐름과 Trip 화면 그대로 옮기기(대표 지시 2026-11-13 「여행에서 일정 추가하는 UI/UX가 나쁘다. 먼저 셀로 시간을 선택하면 +가 나오게 하고, +를 누르면 입력창」, 이어서 「taption wbs ui / ux 전부 그대로 가져와. 스타일만 그대로 두고」 — 객관식 답: 범위는 「여행 모드 화면 전부」, 기준은 Taption Trip). 원인: 계획표의 빈 곳을 누르자마자 입력 시트가 떠(TVQ1112A01), 시간을 고르는 단계가 없고 잘못 눌러도 시트가 뜬다. Trip 원본은 빈 곳 한 번 누르기 = 셀 선택(`TimelineCanvasView.selectCell`), 추가 단추가 선택한 셀의 시작·열을 씀(`TripPlanningView.addQuickItem`). 해결 1단계(이 요청에서 끝낼 것): `TravelPlanTable`에 선택 셀 상태(열·15분 단위 시작) — 빈 곳을 누르면 선택 표시와 그 셀의 `+` 단추, `+`를 누르면 `onAdd`로 입력 시트(선택한 시각이 시작), 다른 셀을 누르면 옮겨 가고 시간축·있는 일정·칸 들어 올리기는 선택을 푼다. 선택은 값이 바뀔 때만 갱신. 있는 일정 눌러 고치기는 그대로. 해결 2단계 이후: Trip 화면 구성·조작과 지금 여행 모드의 차이 목록을 만들어 단위별로 옮김(스타일은 BOKKI 유지, 여행 모드 세션과 파일이 겹치므로 단위를 나눠 알림). 검증 기준(1단계): 선택 → `+` → 열기 순서의 단위 시험 통과, 아이폰 11 Pro에서 여행 시험 묶음 통과·Debug 빌드, `check.py` 실패 0, 구조 점검 통과. 화면을 눈으로 보지 못하면 그렇게 적는다. 1단계 끝(커밋 5bd73afd, test.md TVU1113A01). 대표 결정(2026-11-13 객관식): ① Trip에 없는 BOKKI 기능(지구본·실제 띠·고양이·한 줄 해석과 이어 넣기·끌어 옮기기·돈 막대)은 남기고 Trip 조작을 얹음, 부딪치는 곳만 Trip을 따름 ② 셀 안 「+」는 유지하고 Trip 방식(손잡이로 길이·아래 「+」가 선택 셀을 씀)도 추가 ③ 저장 형식을 바꿔야 하는 것(연결선·스티커·Plan B·분류 열 편집·일정 색·예상 지출)은 마지막에. 남은 단위(차이 목록과 Trip 쪽 근거는 세션 공유 노트 `TVU1113A01-trip-ui-port.md`): P4 셀 손잡이·아래 「+」와 P6 일정 선택 막대는 끝(test.md TVU1113A01 2단계, 화면 확인은 남음) → P3 하단 막대는 유지하고(대표 결정 2026-11-13) 「+」 메뉴에 Trip 항목(일정·이벤트·빠른 지출), 계획표 위에 되돌리기·다시 하기 → P5 편집기는 끝(대표 결정: 넣기·고치기 둘 다 Trip식, test.md TVU1113A01 3단계, 아이폰 11 Pro 실기 시험 남음) → P1 계획표 높이 3단계(지도 접기·손잡이 끌기)는 끝(test.md TVU1113A01 4단계, 실기 시험·가로 폭 조절 남음) → P2 머리말은 이름 누르기 = 여행 속성과 일차 칩 날짜까지 끝(test.md TVU1113A01 5단계; 공유·더보기·계획/실제 전환은 남김) → P7 표 손동작은 핀치 확대와 재생 헤드 지출까지 끝(test.md TVU1113A01 9단계; 두·세 손가락 탭과 열 폭 핀치는 남김) → P9 지도 조작은 핀 = 선택과 길게 눌러 일정 만들기까지 끝(test.md TVU1113A01 6단계, 화면·실기 확인 남음; 지도 검색으로 만들기는 남김) → P8 되돌리기·다시 하기는 시각 고치기와 일정 넣기·지우기까지 끝(test.md TVU1113A01 7·11단계; 편집기에서 고친 것은 남김) → P10 데이터 변경(대표 지시 2026-11-13 「일정 색·예상 지출부터」). P10a 일정 색·예상 지출은 끝(test.md TVU1113A01 8단계; 남음: 실기 화면에서 색·금액 저장 확인, 예상 지출 합계와 예산 비교, 핀 색) — 원인 — `TravelTripItem`에 색·예상 지출 칸이 없어 Trip 편집기의 색 팔레트·예상 지출을 옮길 수 없음. 해결 — 선택 칸 `colorHex`(`#RRGGBB`)·`plannedSpendKRW`(원)를 메모 칸과 같은 방식(없으면 키를 쓰지 않음)으로 더하고, 편집기에 색 견본 줄과 예상 지출 칸, 계획표 칸과 선택 막대에 반영, AI로 같은 여행을 다시 가져와도 같은 일정 번호의 색·예상 지출은 지킴. 검증 기준 — 두 칸이 없는 예전 바이트를 읽고 다시 쓰면 같은 바이트, 두 칸이 든 새 바이트를 예전 모양으로 읽어도 나머지가 읽힘(패키지 시험), 여행 단위 시험과 화면 시험 통과, 아이폰 11 Pro 시험. 형식 버전·백업 형식은 바꾸지 않음(설정 payload 안의 선택 키 추가뿐). 대표 결정(2026-11-13 객관식): 다음은 「빼 둔 것 채우기」, 예산 없는 장부는 「쓴 돈을 보이기」(끝, 11단계), 새 기능은 「연결선」만(스티커·Plan B는 고르지 않음). 빼 둔 것 중 남은 것: 지도 검색으로 일정 만들기, 공유(날짜별 PNG), 가로·패드 폭 조절, 편집기의 이동 경로·사용자 지정 색·여행지 통화, 하단 「+」의 이벤트. 그다음 연결선. P10b 분류 열 편집은 끝(test.md TVU1113A01 10단계; 남음: 열을 바꿔 저장한 화면과 실기 확인)(대표 지시 2026-11-13 「분류 열 편집부터」, 객관식 답 「열마다 종류를 묶기」): 원인 — 계획표 열이 이동·식사·관광·숙소 4개로 고정돼 여행에 맞게 바꿀 수 없음(Trip은 여행마다 분류 열을 편집). 해결 — 여행에 선택 칸 `columns`(열 이름 + 그 열에 놓을 종류들, 2~6열)를 더하고(없으면 기본 4열, 키를 쓰지 않음), 계획표가 그 구성으로 열 수·제목·칸 자리를 정함, 열 제목을 길게 누르거나 「+」 메뉴 「열 편집」으로 시트를 열어 이름·순서·더하기·지우기와 종류 배치를 고침. 일정은 종류만 가지므로 일정 저장 형식·AI 가져오기는 그대로. 검증 기준 — 열 구성이 없는 예전 여행 바이트가 그대로이고 예전 모양으로도 읽힘, 종류 12가지가 늘 한 열에 들어감(빠진 종류는 「기타」가 있는 열로), 기본 구성은 지금과 같은 자리(패키지·앱 단위 시험), 화면 시험, 아이폰 11 Pro. 연결선·스티커·Plan B는 그 뒤. `docs/TRIP_PORT_ANALYSIS.md` 4절 「일정 UI는 가져오지 않음」은 이 지시로 뒤집혔으니 고쳐야 함. `TravelModeView.swift`는 여행 모드 세션과 겹치므로 단위마다 미커밋 변경을 확인. 인계(HND1113T01, 2026-11-13 오후): main에서 시험 다시 확인 끝(test.md HND1113T01). 대표 결정 — 연결선 「보류」(코스를 써 본 뒤 다시), 「반굵게 → 보통」은 여행 화면에도 「전부 적용」(끝). 남음: 기기 화면에서 손으로 확인(코스·계획표·지도 길게 누르기·패드·가로·12개 언어 넘침). 아이폰 11 Pro 여행 단위 시험과 TestFlight 330은 끝(test.md).
- ASN1112A01: AI 질문·승인 요청이 온 줄 모름(대표 신고 2026-11-12 23:50 무렵: 시험기에서 알림만 기다렸는데 「안 보여요」). 원인(코드): 앱 안 알림 띠는 명령을 반영한 순간에만 뜨고 10초 뒤 사라짐 — 그때 화면을 보고 있지 않으면 놓치고, 다시 앱을 열어도 다시 뜨지 않음. iOS 알림(잠금 화면·배너)은 아예 없었음. 해결: ① 알림 띠는 누를 때까지 남고, 앱이 앞으로 올 때 답하지 않은 질문이 있으면 다시 띄움 ② 앱이 앞에 있지 않을 때 질문이 오면 iOS 알림을 보냄(알림 권한이 있고 앱 알림 설정이 켜져 있을 때만, 사생활 잠금 중에는 질문 글 없이 「앱에서 확인해 주세요」), 답하면 그 알림을 지움. 코드·시험·번역 끝(test.md ASN1112A01). 남음: 기기에서 띠와 iOS 알림 눈 확인(대표).
- VFY1112A01: 실제 Claude 왕복 확인과 거기서 찾은 서버 표시 문제(대표가 커넥터를 껐다 켠 뒤, 2026-11-12 23:20~23:50). 확인: test.md VFY1112A01. 찾은 것과 해결(서버만): ① 분류 아이콘 3개(caregiver·government·food)가 서버 목록에 없어 그 아이콘으로는 `addCategory`·`updateCategory`가 거절되고 읽을 때도 사용자 글로 감싸짐 → 목록에 더함 ② 여행 id(`trip-<UUID>`)·만든 분류 id(`custom.<UUID>`)가 사용자 글로 감싸짐 → id 꼴로 인정 ③ `settings.values`의 값이 모두 사용자 글로 감싸짐 → 설정 이름별 정해진 꼴(참/거짓·숫자 글·고르는 값)은 그대로 둠. 남음: 서버 배포 뒤 다시 읽어 확인, 대표가 앱에서 시험 질문·승인 요청에 답한 뒤 `get_answers` 확인, 숨겨 둔 「시험 분류」를 「AI가 한 일」에서 되돌리기, `aiConnections`가 0으로 나오는 것(OAuth 커넥터를 세지 않는 듯) 확인.
- TBG1112A01: 여행 예산을 Claude가 정하고 정산 상태를 읽음(완전 제어 B 묶음에서 미룬 것, 대표 지시 2026-11-12 밤 「다음 진행해」). 해결: 명령 `setTripBudget`(tripId, budgetKRW — 0이면 예산 없음) — 가계부 여행 장부가 있으면 예산만 바꾸고, 없으면 앱 여행(같은 번호)의 이름·기간으로 장부를 만들어 예산을 넣음(화면에서 여행을 골라 장부를 만드는 것과 같음). 저장하면 화면과 같이 일상↔여행 예산 이체 짝 기록이 맞춰짐. 읽기: 앱 상태 `ledger.trips`[{id,name,start,end,budgetKRW,myCostKRW,leftoverKRW,ended}](동행 이름은 올리지 않음). 되돌리기: 장부 전 값으로(없던 장부면 지움). 정산 금액·날짜를 손으로 고치는 것과 동행 편집은 넣지 않음(자동 정산이 기본이고 사람 이름이 오감). 코드·시험·번역 끝(test.md TBG1112A01). 남음: 서버 배포·다음 TestFlight 뒤 가계부 여행 화면 눈 확인과 실제 Claude 왕복.
- HND1112A01: 「확인할 것」 세 가지를 AI에게 넘기기(대표 결정 2026-11-12 밤, 객관식에서 셋 다 고름; 메인 세션 TDL1112A01의 후속). 해결: 명령 `resolvePlaceSuggestion`(decision register|dismiss, name?, kind? — 앱이 지금 제안 중인 자리 하나에만), `setCarAudio`(name, isMyCar — 최근 연결됐거나 이미 등록·거절한 기기 이름만), `setCalendarTitleDetail`(title, detailId 또는 none — 일정 제목으로 고를 수 있는 상세활동만)과 MCP 도구, 「AI에게 넘기기」 연결(`MapHomeLaunchPromptHandoff.task`). 읽기: 앱 상태에 `placeSuggestion`(장소 이름 공유 수준일 때만, 좌표 없음)·`carAudio`{registered,pending}. 일정 제목은 기기 밖으로 내보내지 않는 자료라 앱 상태에 올리지 않고, 대표가 그 항목에서 「AI에게 넘기기」를 누른 제목만 AI 확인 목록 글에 고를 수 있는 상세활동 목록과 함께 담음. 되돌리기: 장소 등록은 장소 목록 전·후, 내 차·일정 분류는 전 값으로(거절한 장소 제안은 되돌리지 않음 — 다시 묻지 않는 것이 규칙). 코드·시험·번역 끝(test.md HND1112A01). 남음: 서버 배포·다음 TestFlight 뒤 「AI에게 넘기기」 단추가 세 항목에 뜨는지 눈 확인과 실제 Claude 왕복.
- LPR1112B01·TDL1112A01: 「확인할 것」(체크리스트) 단추를 늘 보이게 하고, 누르면 목록에서 항목마다 「내가 확인」 또는 「AI에게 넘기기」(대표 지시 2026-11-12). 원인: 미룬 날에만 단추가 생겨 옆 단추가 밀렸고, 확인을 AI에 맡길 길이 없었음. 해결: 단추는 늘 같은 자리(미룬 날만 강조색), 누르면 `MapHomeTodoSheet`에 지금 확인할 것 전부. 「내가 확인」은 그 질문을 띄우고, 「AI에게 넘기기」는 AI가 명령으로 끝낼 수 있는 미확인 시간(`classify_unconfirmed`)·탑승 확인(`set_travel_mode`)만 `AITaskQueue`에 올리고 그날 다시 묻지 않음. 내 차·일정 분류·자주 가는 곳은 AI 명령이 없어 넘기기 없음. 검증: 단위 시험(전체 목록·넘긴 것 제외·넘길 수 있는 종류) + Debug 빌드 + 번역 점검. 남음: 대표 기기에서 목록과 AI 넘기기 왕복.
- PAY1112A02: 연봉 카운터에 「AI 연동」 스위치(대표 지시 2026-11-12 밤 「맞는데 사용자 옵션을 카운터 연봉에 추가. AI 연동 안함 가능하게」). 해결: 연봉 카운터 화면에 스위치 「AI 연동」(기본 켬, `mapHomeSalaryAILink`) — 끄면 급여 관련 설정 9개(방식·연봉·월급·시급·세전/세후·세금 방식·주휴수당)를 앱 상태에 올리지 않고 `setSetting`으로 바꾸는 것도 `salary_link_off`로 거절. 화면 머리말 「금액은 이 기기에만 저장돼요」는 스위치가 꺼졌을 때만 보이고, 켜져 있으면 「AI를 연결했다면 AI도 읽고 바꿀 수 있어요」로. 코드·시험·번역 끝(test.md PAY1112A02). 남음: 다음 TestFlight 뒤 화면 눈 확인, 끈 뒤 서버의 급여 값이 빠지는지 실서버 확인.
- PAY1112A01: 급여 설정은 AI가 읽기·바꾸기 모두(대표 결정 2026-11-12 밤, 단축어·AI 제어 fork 세션의 객관식 질문에 대한 답을 전달받음). 그 전: 연봉·월급·시급 금액은 `setSetting`으로 쓰기만 되고 앱 상태에 올리지 않음(ACB1112A01). 해결: 앱 상태 `settings.values`에 annualPay·monthlyPay·hourlyPay도 정해 둔 값이 있으면 올림(공유를 끄면 앱 상태 전체가 안 올라가는 것은 그대로), 연결 안내문·MCP `set_setting` 설명에서 「금액은 돌려주지 않는다」를 걷어 냄. 같은 전달의 (1) 확인 필요·예산 명령 기본 켬 (2) 받은 결제 문자 원문은 공유 수준 off만 아니면 올림 — 둘 다 지금 동작 그대로라 바꾼 것 없음. 코드·시험 끝(test.md PAY1112A01). 남음: 서버 배포(설명 글자)·다음 TestFlight 뒤 실제 Claude에서 금액이 읽히는지.
- AIL1112A01: 앱은 다녀갔는데 하루 기록이 안 올라온 이유를 AI가 알게 함(2026-11-12 실서버 확인에서 발견: `appLastSeenAt`은 21:49인데 그날 `updatedAt`은 09:13 그대로, `lastUploadAt` 없음). 원인(코드): 사생활 잠금 중에는 하루 기록·앱 상태 올리기를 쉬고 명령 확인만 함 — 응답에는 그 사실이 없음. 실제로 그때 잠금 중이었는지는 기기 기록을 읽지 못해 확인 못 함. 해결: 앱이 잠금 중이면 `x-bokki-client`에 `locked`를 붙이고, 서버가 `sync.uploadsPaused:"privacyLock"`으로 돌려줌(도구 설명에 「앱을 열어 잠금을 풀라고 안내」). 코드·시험 끝(test.md AIL1112A01). 남음: 서버 배포·다음 TestFlight 뒤 잠근 기기에서 실제로 보이는지, `AssistantReviewFixTests`의 타이밍 의존 시험(적게 골라 돌리면 가끔 실패) 원인 확인.
- ACD1112A01: 완전 제어 D 묶음 1차 — 막아 둔 일은 「승인 요청」으로(대표 지시 2026-11-12 「묶음 진행」, 상위 ACL1112A01). 원칙: AI는 요청만 보내고, 앱에서 대표가 「승인」을 눌러야 실행. 비밀번호·PIN은 AI가 다루지 않음. 해결: 명령 `requestApproval`(request, value?) → 앱 「AI」 탭과 알림에 승인 카드(앱이 쓴 문구) → 승인하면 값 설정은 바로 적용(AI 공유 수준 off|summary|visits — 낮추면 서버 기록 지움, 보관 기간 1|7|30일, 건강 연동 끄기), 화면이 필요한 일은 그 화면을 엶(전체 삭제 → 설정, 백업·복원 → 데이터 보호, PIN → AI 연결: 거기서 대표가 직접 확인·비밀번호 입력) → 승인·거절 결과는 `/answers`로 올라가 AI가 `get_answers`로 읽음. 「AI 비서」 메뉴에서 끌 수 있음. 이번에 빼는 것: GPX·영상 내보내기(위험한 일이 아니라 화면 열기 대상 — 여는 길을 확인한 뒤 `openScreen`에). 코드·시험·번역 끝(test.md ACD1112A01). 남음: 서버 배포·다음 TestFlight 뒤 승인 카드 눈 확인과 실서버 왕복, 건강 연동 끄기 실제 동작 확인.
- ACC1112A01: 완전 제어 C 묶음 1차 — 앱 설정과 화면 열기 늘리기(대표 지시 2026-11-12 「다음 진행」, 상위 ACL1112A01). 해결: `setSetting`에 앱 자료 쪽 설정 6개 — reduceMotion, weather, weatherSidebar, gpsIntervalSeconds(30~1800, 30초 단위), cat(white|calico|mackerel), notifications(끄기만) — 를 더하고 화면의 설정 함수 그대로 적용(GPS 간격은 수집 설정까지 다시 맞춤), 되돌리기도 같은 함수로. `openScreen`에 급여 설정·내 차·알람·장소 도감·여권·미확인 검토·여행을 더함. 앱 상태 `settings.values`에 지금 값(급여 금액 제외). 원칙: iOS 권한 창이 필요한 켜기(알림·건강·사진·캘린더·위치)는 AI가 하지 않고 화면을 열어 대표가 켬 — 알림 켜기는 `needs_permission`으로 거절. 이번에 빼는 것과 이유: 건강 연동 끄기(끄면 건강·Watch 기록이 지워져 D 묶음의 확인 단계가 필요), 글꼴·시간표 줄 순서·Watch 수집 프로필(다음 차). 코드·시험·번역 끝(test.md ACC1112A01). 남음: 서버 배포·다음 TestFlight 뒤 새 화면 7개가 실제로 열리는지 눈 확인과 실서버 왕복, 글꼴·시간표 줄 순서·Watch 수집 프로필.
- ACB1112A01: 완전 제어 B 묶음 1차 — 여행 만들기·고치기·지우기, 급여·통행료 차종 설정(대표 결정 2026-11-12 「B」, 상위 ACL1112A01). 해결: 명령 `addTrip`(title, start·end 날짜 또는 wishDays, countryCode?·regionName?·currency?)·`updateTrip`(tripId, title?·start?·end? — 첫날을 옮기면 화면처럼 일정 전체가 함께 옮겨짐)·`deleteTrip`(tripId, 일정·핀·일상 쪽 계획까지, 가계부 여행 장부는 둠)·`setSetting`(setting, value: 통행료 차종, 급여 방식·연봉·월급·시급·세금 방식·주휴수당·세전/세후)과 MCP 도구, 앱 상태에 `trips`[{id,title,start,end,country,region,currency,wishDays}]·`settings.tollVehicle`·`settings.salaryMode`(급여 금액은 AI에게 올리지 않음 — 쓰기만). 모두 「AI 비서」 메뉴에서 끄고 「AI가 한 일」에서 되돌림. 이번에 빼는 것과 이유: 여행 예산·정산 고치기(가계부 여행 장부는 자동 정산이고 되돌리기에 장부 전·후를 따로 담아야 해 다음 차), 가계부 내보내기(기기에 파일을 만드는 일이라 AI가 받을 길이 없음 — 화면 열기로 대신할지 C 묶음에서). 코드·시험·번역 끝(test.md ACB1112A01). 남음: 서버 배포·TestFlight 뒤 화면 눈 확인과 실서버 왕복, 일정이 든 여행의 옮기기·지우기 되돌리기 확인, 여행 예산·정산 명령.
- ACA1112A01: 완전 제어 A 묶음 1차 — 장소·분류(대표 결정 2026-11-12 「A」, 상위 ACL1112A01). 해결: 명령 `addPlace`(name, latitude+longitude?, radius?, autoRecord?)·`updatePlace`(placeId, name?·radius?·autoRecord?·latitude+longitude?)·`deletePlace`(placeId)·`addCategory`(name, color #RRGGBB, icon?)·`updateCategory`(categoryId, name?·color?·icon?·hidden?)와 MCP 도구, 앱 상태(`get_app_state`)에 `categories`[{id,name,color,icon,hidden,custom}]와 장소 이름 공유 수준일 때 `places`[{id,name,kind,radius,autoRecord,located}](좌표·주소는 내보내지 않음). 모두 「AI 비서」 메뉴에서 끌 수 있고 「AI가 한 일」에서 되돌림(그 뒤 장소·분류 목록이 바뀌었으면 되돌리지 않음). 이번에 빼는 것과 이유: 타이머 시작·정지(앱 본체에 그런 기능이 없음 — 위젯 쪽 기록뿐), 수동 기록 새로 넣기(빈 시간은 이미 `classifyUnconfirmed`로 됨, 있는 기록과 겹치게 넣을 때 화면·집계가 어떻게 되는지 확인하지 못해 보류). 코드·시험·번역 끝(test.md ACA1112A01). 남음: 서버 배포·TestFlight 뒤 화면 눈 확인과 실서버 왕복, 수동 기록 넣기는 겹침 동작을 확인한 뒤 결정.
- ACL1112A01: Claude로 BOKKI Plan 완전 제어(대표 지시 2026-11-12 「클로드를 통한 bokki plan의 완전 제어」, 대표 결정: 네 묶음 모두 + 만능 도구). 조사: 명령 36가지(askUser 포함)로 메모·일정·기록 교정·루틴·여행 핀·수면·가계부·결제 규칙·화면 6개·언어/테마/지도는 됨. 안 되는 것 — A 기록·장소·분류: 수동 기록 새로 넣기, 타이머 시작·정지, 자주 가는 장소 등록·이름·반경, 분류 추가·이름·색 / B 여행·가계부: 여행 만들기·지우기·정산, 급여·시급, 내 차·통행료 차종, 가계부 내보내기 / C 설정: 알림·알람, 날씨·건강 연동, 센서 수집·GPS 간격, 고양이 모양·글꼴·움직임 줄이기, 시간표 줄 순서, 화면 열기 늘리기(튜토리얼·Watch·위젯 등) / D 일부러 막은 것: 전체 삭제·백업/복원·PIN·공유 수준·보관 기간·GPX/영상 내보내기(열 때는 앱에서 한 번 더 확인하는 단계를 둠, iOS 권한 창은 AI가 누를 수 없음). 0단계 끝: MCP `list_actions`(지금 되는 명령과 칸을 도구 표에서 만들어 돌려줌)·`run_action`(아무 명령이나 같은 검사·한도로 보냄) — Claude 쪽 도구 목록이 옛것(35개)이어도 커넥터를 한 번만 다시 연결하면 그 뒤 늘어난 명령을 바로 씀(test.md ACL1112A01). A~D 1차 끝(ACA·ACB·ACC·ACD1112A01). 남음: 대표가 Claude 설정에서 BOKKI Plan 커넥터를 한 번 다시 연결한 뒤 실제 Claude로 전체 왕복 확인, 묶음마다 미룬 것(수동 기록 넣기, 여행 예산·정산, 글꼴·시간표 줄 순서·Watch 수집 프로필, GPX·영상 내보내기 화면).
- ASK1112A01: AI가 판단에 필요한 것을 앱에서 객관식으로 묻고 답을 받아 감(대표 지시 2026-11-12, 대표 결정: 「AI」 탭 + 앱 안 알림(누르면 답하는 화면), 보기 2~4개 + 직접 입력). 해결: 새 명령 `askUser`(question·options 2~4·multiSelect)·MCP `ask_user` → 앱이 질문을 기기에 적고(20개·7일) 알림과 「AI」 탭 「질문」 칸에 보임 → 답하거나 건너뛰면 `/answers`에 올림(주 키) → AI가 MCP `get_answers`·`GET /answers`로 읽음. 「AI 비서」 메뉴에서 끌 수 있고 「AI가 한 일」에서 되돌리면 답하지 않은 질문을 거둠. 질문 글은 AI가 쓴 글이라 앱은 글로만 보이고 링크로 만들지 않음. 코드·시험 끝(test.md ASK1112A01). 남음: 서버 배포·TestFlight 뒤 실제 왕복(질문 → 답 → `get_answers`) 확인, 화면 눈 확인, 새 문구 번역(메인 세션 `extract.py`·`generate.py`).
- AIC1112A01: Claude 연결 개선(대표 지시 2026-11-12, 대표가 고른 것: 연결 상태 알려 주기·앱이 뒤에 있을 때도 올리기·도구 설명·표시 바로잡기). 관찰(Claude Code에 붙은 커넥터로 읽음): 11/12 `get_activity`가 09:13에서 멈춤, 11/11은 하루 종일 「집에서 휴식」 — 이 연결은 집에 둔 시험기(아이폰 11 Pro)의 것이고 09:13은 시험 명령을 반영한 때. 일상폰은 키가 기기마다 따로라 다른 연결이며, 응답만으로는 어느 기기인지·언제 마지막으로 다녀갔는지·이동과 머문 곳이 공유 수준 때문에 없는지 알 수 없음. 원인: ① 응답에 기기·빌드·공유 수준·앱이 다녀간 시각이 없고 `updatedAt`은 내용이 바뀐 때만 바뀜 ② 올리기는 앱을 열 때·닫을 때·화면이 살아 있을 때의 저장·iOS 새로 고침뿐이라 위치 이벤트로 다시 켜졌을 때는 올리지 않음 ③ `get_ai_tasks`·`complete_ai_task`·`end_conversation`이 상태를 바꾸는데 읽기 전용으로 표시, 요약 분류와 기록 분류가 다른 이유 설명 없음, 빈 응답이 「No data stored.」뿐. 해결: ① 앱이 요청마다 `x-bokki-client`(기기 종류 식별자·빌드·공유 수준·시험 빌드 여부)를 보내고 서버 DO가 주 키 요청 시각(1분에 한 번)·올린 시각과 함께 적어 `get_activity`·`get_summary`·REST 응답의 `sync`로 돌려줌(비어 있어도 MCP는 `sync`를 줌) ② 위치 이벤트로 다시 켜졌을 때도 명령 받기·올리기를 하되 백그라운드에서는 5분에 한 번(기기에 적어 둠) ③ 표시·설명·빈 응답 문구 고침. 코드·시험 끝(test.md AIC1112A01). 남음: 서버 배포·다음 TestFlight(325) 뒤 커넥터로 `sync` 확인, 위치 이벤트로 다시 켜진 뒤 올라가는지 기기 확인. 제한: 커넥터 도구 목록이 옛것(35개)이라 `get_app_state` 등은 여전히 못 부름(클라이언트 쪽 캐시).
- PLR1112A01: 장소 등록 반경 기본 200m(대표 지시 2026-11-12). 해결: `FrequentPlace.defaultRadiusMeters = 200`(새로 등록하는 장소만, 저장된 장소·옛 기록의 빈 값 120m은 그대로), 반경 편집 화면의 처음 값도 같은 상수. 검증: 패키지·장소 관련 단위 시험 + Debug 빌드. 남음: 대표 기기에서 새로 등록한 장소가 200m로 나오는지.
- TOL1112B01: 통행료를 앱이 먼저 넣고 의심스러우면 확인 요청, 시간·차종 할인 반영, 차종 고르기, 튜토리얼(대표 지시 2026-11-12). 조사: 한국도로공사 구간 평일 05~07·20~22시 50%, 07~09·18~20시 20%(요금소 사이 20km 미만·하이패스), 경차 50%, 전기·수소차 2025년 40%·2026년 30%·2027년 20%(국토교통부 2024-11-15), 주말·공휴일 07~21시 1종 5% 할증, 큰 할인 하나만. 해결: `LedgerTollDiscount`(배운 금액에서 정가를 되찾아 이동 시각 할인으로 계산, 10원 단위), 출발·도착의 할인이 다르면 가계부 「확인 필요」에 올림(사유 「통행료 할인 시간에 걸침」), 자동으로 넣은 최근 14일 통행료를 차종·시각에 맞춰 조정(손으로 고친 금액은 두기), 차종 고르기 `LedgerTollVehiclePicker`를 튜토리얼 「내 차」와 메뉴 › 내 차 오디오에. 제한: 20km 조건과 민자 구간은 앱이 몰라 시각만 봄, 요금소 통과 시각 대신 이동의 가운데 시각을 씀. 검증: 단위 시험 + Debug 빌드 + 번역 점검. 남음: 대표 기기 확인.
- TOL1112A01: 퇴근 통행료가 같은 시각에 7번 들어감(대표 신고 2026-11-12, 11/11 19:47). 원인(코드로 확인한 것): 한 번 돌 때 같은 출발·도착 이동이 여러 개면 「이미 통행료 있음」 검사가 방금 넣은 것을 보지 않아 이동마다 넣음. 대표 기기 기록은 읽지 못해 실제로 조각이 7개였는지는 확인 못 함. 해결: 같은 출발·도착이고 겹치거나 30분 안에 이어지는 이동을 하나로 합침, 넣은 것을 바로 검사에 반영, 가계부를 못 읽었으면 넣지 않음, 자동으로 넣은 같은 통행료(제목·금액·메모 같고 90분 안)는 하나만 남기고 지움. 검증: 단위 시험(조각 7개 → 1건, 떨어진 두 번 → 2건, 중복 7개 → 6개 지움·손으로 넣은 것 유지) + Debug 빌드. 남음: 대표 기기에서 중복이 사라지는지.
- ACX1112A01: AI 연결로 앱 전체를 읽고 제어(대표 결정 2026-11-12: 안내 화면 띄우기·가계부 설정·읽기 확장·앱 설정 전반 + 「가능한 모든 메뉴」). iOS 단축어 앱의 자동화 켜기·만들기는 앱도 AI도 못 함(애플 제한) — 대표 아이폰 11은 Mac의 XCUITest로 대신 함(NTF1112A01). 해결: 읽기(가계부 내역·예산·확인 필요·받은 문자함·결제 규칙·앱 설정 상태), 쓰기(예산·내 계좌·급여·결제 규칙 삭제·여행 모드·안내 화면 열기 등)를 명령·MCP 도구·openapi로 추가. 코드·시험 끝(test.md ACX1112A01). 서버 배포 끝(ccbbdad6), 기존 쓰기 명령 `applied` 확인. 남음: 커넥터 도구 목록이 갱신되면 Claude Code MCP로 `get_app_state`·새 명령 끝까지, `openScreen` 눈 확인. 대표 결정 대기: 「확인 필요」 넣기·버리기와 예산 정하기를 기본으로 꺼 둘지, 받은 문자 원문을 어느 공유 수준부터 올릴지, 여행 모드·급여용 모델 API를 만들지.
- WSN1112A01·A02·A03: Apple Watch 센서 기록 점검과 행동 구분 고도화(대표 지시 2026-11-12). 코드·시험 끝, main에 있음(deb058be·7e802e6b·d01cb281, TestFlight 322·323·328). 근거는 test.md의 세 절, 사본·집계는 `build/validation/WSN1112A01/`·`WSN1112A03/`. 실기 확인된 것(아이폰 18, 빌드 325·327, 2026-11-12 23:02): Watch 요약 도착 지연 중앙 14~16시간→50분, 수면 유지, 집안일 기록이 묶음 단위(8·13분), 근거에 걸음·심박 값. 남은 일:
  1. [대표] TestFlight에서 아이폰 18·Watch를 328 이상으로 올리고 하룻밤 잔 뒤 앱에서 로그 내보내기(2026-11-13 아침 예정). 내보낸 파일이 `Diagnostics/Packages`에 생겼는지부터 확인 — 11-12 23:02 뒤에 누른 내보내기는 파일로 남지 않았음(원인 미확인).
  2. A03 실기 재확인: 수면 중 「집안일」이 새로 안 생기는지, 이미 저장된 11-11 02:29 기록(8분, `watch-har-v2`, 잠김)이 다시 계산돼 사라지는지. 안 사라지면 잠긴 예전 기록을 정리하는 경로가 필요.
  3. 도착 지연이 50분 수준으로 유지되는지, 11-12 낮에 하루의 19%만 덮인 이유(착용 여부 미확인), 실시간 응답 실패 14건.
  4. 예전 103.8시간 「집안일」 기록이 지워졌는지(11-10 이전 날짜는 2일치 내보내기에 없어 미확인).
  5. 임계값 재검토(며칠치 기록이 쌓인 뒤): 정지 하한 0.01g, 움직임 0.04g, 주기 0.45, 달리기 0.15g, 걸음 분당 50, 심박 120·평소 +45. 지금은 고친 뒤 집안일 기록이 2건뿐.
  6. Watch 앱 단독 Debug 빌드·실기 설치 확인은 A02·A03에서 따로 하지 않음(TestFlight 아카이브로만 빌드됨).
  7. [대표 결정 대기, 객관식으로] 앱 화면·AI로 나가는 예전 근거의 기기 이름도 가릴지(지금은 새 근거와 원본 내보내기만 가림).
  8. [대표 결정 「실제 기록 확인 뒤」로 보류] 평상시 Watch 라벨을 iPhone 행동 엔진(`ActivityClassifier`·공백 추정)에 잇기, Watch 라벨 이름을 분류표(meal·shower·chores)와 맞추기.
  - 지킬 것: 아이폰 18은 대표가 허락한 읽기 전용 복사(진단 묶음·원본 내보내기)만, 설치·실행·시험 금지. 센서 저장소 직접 복사는 iOS가 막음. 기기 이름 등 개인 정보는 기록·커밋에 남기지 않음. 알려진 아이폰 11 실패 `testImmediateSensorAnalysisKeepsEveryPendingDay`는 이 작업과 무관.
- WUI1112A01: Watch 페이스·위젯 UI 개편과 Watch 앱 화면·성능(대표 지시 2026-11-12). 코드·단위 시험·Watch/iPhone Debug 빌드·언어 점검 끝(test.md WUI1112A01, 커밋 1f1e6fd3 — TestFlight 327 커밋의 조상이라 327에 들어 있음). 남음: (1) 실제 Watch에서 화면 확인 — 「BOKKI 오늘」 모서리·원형, 새 「BOKKI 다음 일정」·「BOKKI 하루」, 스마트 스택 순서, 앱 4쪽(지금·오늘·일정·상태), 40mm 글자 잘림, 실시간 시간 글자 모양. 이 Mac에는 watchOS 시뮬레이터 런타임이 없어 눈으로 못 봄. (2) 대표 결정: watchOS 시뮬레이터 런타임을 받을지. 결정됨(2026-11-12): Watch 일정은 읽기만 유지하고 시작·완료 단추는 두지 않는다.
- NTF1112A01: 결제 문자·앱 알림 자동화를 트리거까지 한 번에 넣기. 끝(test.md NTF1112A01): 아이폰 18에서 여덟 낱말 「BOKKI 결제」와 앱 10개 「BOKKI 결제 알림」을 만들어 켜고 링크 두 개를 앱에 반영, 알림 자동화 단추·실제 캡처 튜토리얼, 같은 글 중복 걸러내기. 남음: ① 링크를 받는 쪽(아이폰 11 — 대표가 암호를 넣어 줄 때)에서 여덟 줄이 꺼진 채 오는지·켜는 수고 확인, 옛 「BOKKI 결제」와 탐색용 단축어 지우기 ② 아이폰 18에 없는 은행·카드 앱(KB·하나·농협·삼성·롯데 등)은 그 앱이 깔린 기기에서 넣어 링크를 다시 뽑아야 함 ③ 실제 결제 문자·알림으로 가계부에 들어가는지와 튜토리얼 눈 확인 ④ AI에 자동화 구성(낱말·앱)을 알려 주는 것은 AI 연결 세션과 조율.
- PRL1112A01: 받은 결제 문자를 「AI」 탭에 보이고, 눌러서 「AI에게 규칙 추가 요청」 → AI가 읽는 규칙을 보내면 앱이 저장해 그 뒤 같은 형식을 스스로 읽기(대표 지시 2026-11-12). 해결: `PaymentInbox`(자동화가 넘긴 글 최근 30건·7일, 번호 가림, 기기에만), `LedgerMessageRules`(정규식+이름 붙은 묶음 amount·merchant·month·day·hour·minute·currency, 종류 expense·income·ignore, 견본과 맞아야 저장, 20개까지), AI 일 종류 `payment_rule`, 명령 `addPaymentRule`(서버 validate·MCP·openapi), 규칙이 들어오면 못 읽은 문자를 다시 읽어 넣음. 코드·단위 시험·서버 시험 끝(test.md PRL1112A01). 서버 배포 끝(ccbbdad6). 남음: 아이폰 11에서 받은 문자 → 「AI에게 규칙 추가 요청」 → 규칙 반영 끝까지, 받은 문자 목록·상세 화면 눈 확인, 규칙이 온 뒤 다시 읽기 시험.
- OCR1112A01: 결제 화면 캡처 읽기(대표 지시 2026-11-12 「OCR 기능 구현하고 메인에 푸쉬」, 객관식에서 「결제 화면 캡처 읽기」 선택, 제안 8-10). 원인: 가계부에서 사진을 고르면 영수증 규칙(합계 줄·가장 큰 금액)으로만 읽어, 카드 앱 이용 내역·결제 문자 캡처는 틀리거나 한 건만 들어감. 해결: `LedgerScreenshotReader` — 합계 줄이 있으면 영수증, 날짜·시각이 붙은 금액 줄이 둘 이상이면 내역 목록, 아니면 결제 문자 규칙, 끝으로 영수증 규칙. 여러 건이면 미리보기에서 골라 넣고 이미 있는 것으로 보이는 줄은 꺼 둠. 사진·글은 남기지 않음. 검증: 단위 시험(영수증·문자 캡처·내역 목록·누적 금액 제외·중복 표시), 아이폰 11 관련 시험, Debug 빌드, 12개 언어 점검. 남음: 대표가 실제 카드 앱 캡처로 확인(실제 화면 형식은 확인 못 함), 단축어 영수증 동작은 그대로(한 건만).
- VEC1111A01: 앱 용량·벡터 시안(대표 지시 2026-11-11 「구현 안 된 것 벡터로 만들어 보여 줘, 적용 전에」). 조사: 배포 파일 91.8 MB(풀면 225 MB, 그중 기호 파일 110 MB는 기기에 안 감). 앱 이미지 묶음 26 MB 중 24 MB는 SVG 원본을 Xcode가 1x·2x·3x 비트맵으로 구운 것(장소 도감 777장 11 MB 등). 진짜 래스터 원본은 고양이 스프라이트 10장·Watch 고양이 126장·스플래시·Live Activity 아이콘·구글 로고 9.7 MB. 시안: `build/validation/VEC1111A01/svg`(138개)와 `compare.png`. 자동 변환한 고양이는 얼굴이 뭉개지고 크기도 12.6 MB로 늘어 쓸 수 없음, 스플래시·아이콘·구글 로고만 쓸 만함. 적용한 것(대표 결정): Live Activity 아이콘만 벡터, 도감 777장 기본 48pt + 벡터 유지(묶음 14.2 → 7.7 MB). 남음: 대표가 다음 TestFlight에서 Live Activity 아이콘·도감 그림 선명도 확인. 랜드마크·집 성장 그림은 같은 방식 미적용(재지 않음).
- 대표 결정(2026-11-11 밤, 객관식, `docs/PROPOSALS.md` 끝)에 따른 일 — 위에서부터 차례로:
  - ACT1111A01: 코드·시험·서버 배포(버전 db33bd33)·TestFlight 318 끝. 남음: 대표 기기에서 AI가 「경로 확인」·「머문 장소 확인」을 이 명령으로 끝내는지.
  - DBM1111A01: 실제 DB 크기 재기 — 아이폰 11 앱 컨테이너 사본에서 표·종류별 바이트를 재고 가장 큰 것부터 줄이는 안을 다시 냄. 형식은 바꾸지 않음(재기만). 2026-11-11 밤 확인: 아이폰 11 앱 컨테이너에 `taption-store.sqlite`가 없음(`Sensors/`에 잠금 파일만, 앱 그룹 컨테이너에도 없음) → 아이폰 11에서 백업을 복원해 실제 기록이 든 뒤에 잰다(대표 확인 대기).
  - UIR1111A01: UI 다듬기 — 그림자 세 단계·지도 위 칩 통일·시트 안 카드 얇은 선·목록 글자 절제 + 모서리 네 단계(8·12·16·24)를 전 화면에(대표 결정 「모서리 4단계까지 전 화면」). 홈 배치·화랑이 크기·사이드바·하단 메뉴 모양은 그대로. 화면 묶음마다 나눠 커밋, 시뮬레이터 전후 화면. 진행: 1묶음(가계부·메모 패널)·2묶음(설정·데이터 보호·급여 설정)·3묶음(지도 위 그림자) 끝(test.md). 4~6묶음(달력·하루 카드, 장소 도감 목록, 튜토리얼) 끝(test.md, 2026-11-13). 달력 시트·하루 카드·도감 목록은 시뮬레이터에서 확인(test.md). 남은 것: 여행 화면(여행 세션 작업이 끝난 뒤), 하루 요약 화면(집이 등록된 기기에서).
- TVA1113A01: 여행 화면 하단 막대를 메인 홈 하단 메뉴와 같게(대표 지시 「하단에 빈공간 안남게 채워주고 하단 메뉴바는 메인홈의 메인메뉴 하단바와 동일한 크기 위치 곡률로 적용」, 2026-11-12). 원인: 여행 화면의 아래 막대가 안전 영역 위에 떠 있어 그 아래가 비고, 높이·여백·모서리(18)가 메인 하단 메뉴(높이 56, 좌우·아래 14, 알약)와 다르다. 해결: 내려 있을 때는 손잡이 없는 높이 56 알약, 좌우·아래 여백 14, 안전 영역 아래까지 내려 놓는다. 계획표를 올리면 같은 자리에서 위로 커지고 모서리 곡률은 같다. 버킷리스트 여행의 아래 막대도 같은 규격. 막대의 글 쪽을 누르면 계획표가 오르내린다. 검증 기준: 여행 단위 시험 통과, 구조 점검 통과, 폰·아이패드 시뮬레이터에서 메인 하단 메뉴와 겹쳐 비교해 높이·여백이 같음을 화면으로 확인.
- TVZ1112A01: Trip과 비교해 빠진 것 채우기 3차(대표 「남은 거 계속」, 2026-11-12). 원인: 계획표 칸에서 그 일정에 얼마 썼는지 알 수 없고, 「지출 넣기」가 늘 장부 목록을 거쳐 지금 시각으로만 들어가며, 이동 일정의 탈것을 글로 쳐야 고양이 동작이 맞는다. 해결: (1) 지출 시각이 든 일정 칸에 쓴 돈 표시(큰 칸은 금액, 작은 칸은 원 표시). (2) 장부가 있는 여행은 「지출 넣기」가 바로 입력 칸을 열고, 계획표가 올라와 있으면 재생 헤드 시각으로 채운다. (3) 이동 일정의 이름 후보 맨 앞에 도보·지하철·버스·택시·기차·비행기·배. 검증 기준: 칸별 합계·후보 단위 시험, 여행 단위 시험 5묶음 통과, 구조·언어 점검 통과, 시뮬레이터에서 탈것 후보와 지출 입력 칸 확인.
- TVY1112A01: Trip과 비교해 빠진 것 채우기 2차(대표 「남은 거」, 2026-11-12). 원인: 핀 이름이 폰에서 겹치고, 핀 없는 여행은 지도가 왜 비었는지 알 수 없고, 일정에 메모를 못 적고, 곳 사이가 빠듯해도 표시가 없고, 돈 줄은 늘 전체 합계이며, 계획표 배율이 하나뿐이다. 해결: (1) 핀이 6개 이상이면 재생 시각에 머무는 곳만 이름. (2) 핀 없는 여행에 「일정에 장소를 붙이면 지도에 나옵니다」. (3) 일정 메모(입력 시트의 메모 칸, AI가 보낸 note 반영, 칸에 메모 표시). (4) 길찾기가 알려 준 소요 시간보다 사이가 짧은 일정에 달리기 표시. (5) 계획표가 올라와 있으면 돈 줄이 재생 시각까지 쓴 돈, 장부가 있는 여행 카드에 남은 돈. (6) 계획표 확대·축소 네 단계(기기에 기억). 검증 기준: 빠듯함 계산·메모 저장·배율별 자리 읽기 단위 시험, 저장 호환(메모 없으면 키 없음), 시뮬레이터에서 확대·축소와 메모 입력을 손으로 확인, 구조·언어 점검 통과.
- TVX1112A01: Trip 비교 1차(핀 누르기·핀 이름·지울 때 확인·여행 고치기와 지우기·장소 붙이기). 코드·시험·폰 시뮬레이터 일부 확인 끝(test.md TVX1112A01). 남음: (1) 장소 찾기·여행 고치기·여행 지우기를 화면에서 눌러 보기. (2) 폰에서 핀 이름 겹침 줄이기. (3) 여행 고치기에서 날짜를 옮겨 일정이 함께 옮겨지는 것을 화면에서 확인. (4) Trip 비교 나머지는 TVW1112A01 줄 참고.
- TVW1112A01: 버킷리스트 여행·고양이 동작. 코드·시험·폰 시뮬레이터 확인 끝(test.md TVW1112A01), TestFlight 324에 들어감. 남음: (1) 324 뒤 고칠 것: 위쪽 핀의 고양이가 머리말에 가림, 날짜 없는 여행의 빈 시간 막대 숨기기. (2) 관광 전용 고양이 장면(사진 찍기 등)은 새 그림이 필요 — 지금은 산책 장면. (3) Trip 비교에서 빠진 것(조사 2026-11-12, 영향 큰 순): ㉠ 손으로 넣은 일정에 장소 붙이기(일정 자료에 장소·좌표 칸이 없어 지도에 안 나옴, 장소 검색·지도에서 고르기) ㉡ 지도 핀을 누르면 그 일정으로 ㉢ 핀에 일정 이름 표시 ㉣ 일정 메모 ㉤ 여행 고치기·지우기(카드 메뉴, 이름·날짜·나라) ㉥ 지도에서 장소를 찾아 일정 만들기 ㉦ 계획표 확대·축소 ㉧ 곳 사이 예상 이동 시간과 빠듯함 경고 ㉨ 이동 일정의 수단 고르기 ㉩ 지울 때 확인 ㉪ 실제 GPS 길을 지도에 실선으로 ㉫ 여러 단계 되돌리기·다시 하기 ㉬ 계획 칸에 지출 표시, 재생 시각 기준 쓴 돈, 재생 시각에 빠른 지출 ㉭ 카드에 예산 요약, 환율·환전 기록, 하루를 그림으로 공유.
- TVS1112A01: 여행 화면 오픈맵. 코드·시험·폰 시뮬레이터 확인 끝(test.md TVS1112A01). 남음: (1) 여권 잉크 전용 지도 색. (2) 패드·아이폰 11 Pro 확인. (3) 표를 밀 때 오픈맵 위 고양이 움직임 다시 확인. (4) 인터넷 없을 때 경계 그림으로 돌아가기.
- TVP1112A01: 재생 헤드·고양이·길·바로 전환·집 표시. 코드·시험·폰 시뮬레이터 확인 끝(test.md TVP1112A01), TestFlight 323에 들어감. 남음: (1) 집 아이콘·집→여행지 점선을 집이 등록된 기기에서 확인, 「디밍 80%」가 불투명도 80%가 맞는지 대표 확인. (2) 패드에서 재생 헤드·오른쪽 판 지도 맞춤 확인. (3) 아이폰 11 Pro 시험. (4) Trip에서 아직 안 옮긴 것: 머무는 동안 제자리 돌기·자세별 그림, 이동 수단 아이콘, 재생 시각 기준 쓴 돈, 재생 헤드 자리에 새 일정·지출 넣기, 지도 핀을 누르면 그 일정으로. (5) 여행 머리말 순서(이름 줄 위·돈 줄 아래)는 323 다음 빌드부터.
- TVR1112A01: AI 여행 반영 검증·손 입력 개선·넓은 화면 배치. 코드·시험·폰과 패드 시뮬레이터 화면 확인 끝(test.md TVR1112A01). 남음: (1) 패드에서 찾은 4가지 고치기 — 지구본 처음 크기, 가로에서 계획표 판과 머리말 겹침, 새 여행 시트 단추 글자 대비, 돈 줄·머리말 폭(TestFlight 322 아카이브가 끝난 뒤). (2) 듀오 시뮬레이터(BOKKI-STL-Duo) 세로·가로 확인 — 조작 허용이 아직 안 잡힘. (3) 대표 기기에서 후쿠오카 미리보기가 뜨는지 확인. (4) 새 여행 화면 「+」에 「AI로 만들기」. (5) 프롬프트에 「이동 일정에는 travelFromPrevious를 넣지 않는다」 한 줄.
- TVQ1112A01(TVM1111A01 T4 앞부분): 손으로 빠르게 넣기. 코드·시험·시뮬레이터 화면 확인 끝(test.md TVQ1112A01). 아이폰 11 Pro 시험도 통과. 남음: (1) 실기기 화면에서 눌러 보기. (2) 이름 칸에 시각·길이를 쳐서 칩이 바뀌는 것을 기기 화면에서 확인(시뮬레이터는 붙여넣기가 안 됨). (3) 끌어서 옮기기·길이 바꾸기(T4 뒷부분), 같은 열 겹친 칸 나란히 놓기, 장소 붙이기(지도 핀), AI 다시 가져올 때 손으로 넣은 일정 지키기. (4) `generate.py`는 메인 세션이 돌려야 12개 언어에 새 문구가 보인다.
- TVD1112A01(TVM1111A01 T3): 계획표 시트(보기)와 작은 시간 막대. 코드·시험 끝(test.md TVD1112A01). 남음: (1) 기기에서 여행 화면의 시트 올리기·내리기와 계획표를 눈으로 확인. (2) 지금 지도는 경계 그림이라, 시트를 올려도 지도가 위쪽으로 다시 맞춰지지 않는다(거리 단위 여권 잉크 지도와 함께). (3) 실제 기록은 앱이 메모리에 든 기록에서 그날 것을 뽑는다. 오래된 날은 비어 보일 수 있다(그날 자료를 읽어 오는 길은 T6에서). (4) 칸을 누르면 예전 지도 여행 모드로 간다. 끌어서 옮기기는 T4.
- TVC1112A01(TVM1111A01 T2): 사이드바 두 줄(계획 띠 + 실제 띠)과 어긋남 판정. 코드·시험 끝(test.md TVC1112A01). 남음: (1) 실제 여행 날 기기 화면에서 두 줄이 읽기 좋은지 확인(색 띠 폭이 좁아 반으로 나누면 가늘다. 좁으면 여행 모드에서 띠 폭을 넓힌다). (2) 장소로 견주기와 이동 수단 비교는 T6에서. (3) 계획에 없던 방문(`unplanned`)은 계산만 하고 아직 화면에 표시하지 않는다(T3 계획표).
- TVB1112A01(TVM1111A01 T1): 여행 모드 첫 화면과 여행 화면 뼈대. 코드·시험 끝(test.md TVB1112A01, 대표 2026-11-12: 직접 그린 지구본·경계 자료 둘 다 내려받기). 남음: (1) 아이폰 11 화면에서 지구본 회전·깃발·확대가 끊기지 않는지 눈으로 확인(오프스크린 측정은 한 장 평균 34~39ms로 60Hz 기준을 넘는다. 화면에 직접 그릴 때의 값은 재지 못함. 끊기면 CALayer 직접 그리기로 바꾼다). (2) 거리 단위 지도(여권 잉크 벡터 스타일)는 T3에서. 여행 화면의 지도는 지금 경계만 있는 그림이다. (3) 일정 편집은 계획표(T3·T4)가 생길 때까지 예전 지도 여행 모드로 이어 준다.
- TVM1111A01: 여행 모드 개편 계획(대표 지시 2026-11-11 밤). 컨셉: 앱은 하나인데 여행 모드는 완전히 다른 컨셉, 일상에서 받아오는 것은 AI와 돈뿐, 계획/실제를 계속 비교하며 기록을 완성하고 AI가 돕는다. 대표 결정: 여행 모드 화면을 Taption Trip 방식으로 바꿈, 사이드바에 계획 줄 추가, 계획표가 올라오면 사이드바 숨김(둘의 연결이 핵심), WBS 선 연결, 일정 사이 이동 수단, 여행 전용 메인 메뉴, 여러 여행 구분(국내 당일치기 포함), 통화별 지갑·환전·카드 분리, 릴스 같은 세로 재생(이동 빠르게·사진 느리게·영상 2~3초). 원인: 지금 여행 모드는 하단 바와 사이드바 내용만 바꾸는 분기이고 여행 덩어리·일정 시각 편집·계획/실제 비교·지갑이 없다. 해결: `docs/TRAVEL_MODE_PLAN.md`에 단계 T0~T12와 순서. 완료 기준(이 항목): 계획 문서와 시안을 대표가 확인하고 시작 단계를 정함. 구현은 단계마다 새 요청 ID. T0 끝(TVA1111A01, test.md, 커밋 전). 다음 T1(여행 모드 화면: 지구본 첫 화면·여행 화면 뼈대).
- TRP1111A01: Taption Trip(`~/Documents/Taption WBS`)의 여행·정산 기능을 BOKKI Plan에 하나씩 옮기기 위한 분석(대표 지시 2026-11-11: 「분석만 자세히, 하나씩 뜯어서 가져옴」). 원인: BOKKI 여행 정산은 똑같이 나누기만 되고, 환율 없는 지출이 0원 처리되며, 동행을 추가하면 지난 지출이 다시 나뉘고, 환불이 내 수입으로 잡히고, 형식이 안 맞는 기록이 조용히 빠진다. 해결: `docs/TRIP_PORT_ANALYSIS.md`에 기능 대조, 결함 6건, 이식 단위 U1~U13(순서·선행 조건·가져올 함수·시험), 가져오지 않는 것을 정리. 완료 기준: 분석 문서(문서 전용, 앱 빌드·시험 없음). 구현은 단위마다 새 요청 ID로 진행한다. U1 끝(STL1111A01). U2 끝(LDS1111A01, test.md, 커밋 전). 여행 모드 개편은 TVM1111A01. 결정 필요: 공금(U9, 기존 「공금 없음」 결정), 지갑·가중평균 환율(U10), 환불 연결(PROPOSALS 8-4와 함께).
- AIQ1111A01: 메모 패널 「AI」 탭 — AI 확인 목록(대기·처리중·완료·실패, 끝난 일 지우기), 대표 결정: 앱이 못하거나 불분명한 것만 올림·AI 결과는 바로 반영(되돌리기)·번호는 가려서 보냄·단축어 결제 문자는 앱이 먼저 넣고 AI가 `update_expense`로 다듬기. 1단계 끝(test.md, 커밋). 서버 배포 끝(버전 1237c930, 대표 허락). 2단계 끝(AIQ1111A02). 남음: 대표 기기에서 단축어 문자가 AI 탭에 오르고 AI가 처리하는지.
- LED1111A02(가계부 화면·결제 감지·여행 정산, NGT1111A01 5~7단계, 추천안): 지도 왼쪽 위 여행 단추 옆 ₩(영어 $) → 가계부(달 요약·예산·오늘 손익·날짜별 목록·기록 넣기/고치기/지우기·단체 정산). 결제 문자는 (1) 가계부의 붙여넣기(PasteButton, 붙여넣기 허락 창 없음) (2) 단축어 동작 「결제 문자 넣기」(App Intent, 앱 안 열고 바로 저장). 영수증은 사용자가 고른 사진만 기기에서 글자를 읽어 합계·가게 이름으로 입력 화면을 채움(계획의 「앱을 열 때 새 사진 자동 읽기」 대신: 사진 권한·배터리·오인식 부담이 커서 추천안으로 바꿈). 여행 모드에서 열면 그날 여행에 묶고 「이 여행」에 통화별 합계·원화 합계(귀국 정산), 정산은 그 여행 전체. AI: `addExpense` 반영·되돌리기, 하루 기록에 `expenses`. 남음: 단축어 동작 문구 12개 언어(지금 한국어·영어 문구), 국내 카드 실제 문자 5건 대조(대표), 기기 화면 확인, 교통카드 잔액·택스리펀드·숙소 체크인(7단계 나머지)·해외 구글 지도(8단계)는 이번에 하지 않음.
- GDE1111A01: AI 연결을 튜토리얼처럼 단계별로, 다른 앱에 다녀와도 화면·단계 유지(대표 지시 2026-11-11). 원인: AI 연결 시트 안 화면이 다시 만들어지며 고른 AI·받은 코드·PIN 상태가 지워짐. 해결: `AssistantGuideMemory`(앱이 켜진 동안만, 30분), AI마다 단계 카드(`AssistantGuidePlan`), Claude는 코드·PIN을 따로 복사, 승인 화면 POST가 `Origin: null`로 막히던 것(referrer no-referrer)도 same-origin으로 고침(CLD1111A01). 남음: 대표 기기에서 Claude·ChatGPT 단계 끝까지.
- CLD1111A01: Claude 「바로 추가」(Claude 앱이 알려 준 `claude.ai/customize/connectors?modal=add-custom-connector&connectorName&connectorUrl` 형식, 확인 못 함). 대표 결정 2026-11-11: 링크에 키를 넣지 않고(암호화해도 그 값이 곧 열쇠라 의미 없음) 키 없는 주소 + OAuth 승인. 앱이 앱 비밀번호 → 연결 코드 복사·승인 PIN 표시 → Claude 추가 창. 남음: 대표 기기에서 링크가 추가 창을 여는지, Add 뒤 승인까지.
- GPT1111A01: ChatGPT 연결 안내 바로잡기(대표가 붙인 ChatGPT 답 2026-11-11). MCP 커넥터는 Business·Enterprise·Edu(Pro 읽기만)라 Plus는 맞춤 GPT Actions로. 해결: ChatGPT 화면 맨 위 「맞춤 GPT로 연결」(스키마 주소·연결 키 따로 복사·절차), 커넥터는 대상 요금제 표시. 남음: 대표 계정에서 맞춤 GPT 만들어 실제 호출.
- CUE1110A01: 「AI 연결」에 Cue(대표 결정 2026-11-10: 피클과 같은 방식, Cue는 「MCP 주소 + 연결 키 따로」, 키는 피클과 같이 기기 키체인에 보관). 해결: `AssistantAIProvider.cue`(App Store 번호·딥링크는 확인 못 해 넣지 않음), Cue 화면에 읽기/쓰기·사용 기간 선택 → 앱 비밀번호 → `POST /keys` → MCP 주소·연결 키 복사(키는 앞뒤 4자만 보임)와 Cue에서 직접 등록하는 절차, 「연결 키 관리」의 끊기에 대기 명령도 지워진다는 확인 창, 401·409·422·429 거절 문구와 네트워크 실패 문구. 남음: Cue 앱에서 실제로 헤더 인증 MCP를 받는지 대표 확인(안 받으면 `/mcp/<키>` 주소 하나 방식으로).
- SET1110A01: AI에 붙여 넣는 연결 안내를 짧은 1회용 주소로(대표 결정 2026-11-10: 「짧은 1회용 연결 코드」, 겉보기 암호화는 보안 이득이 없어 고르지 않음). 해결: 서버 `POST /setup`(주인)·`GET /s/<코드>`(10분·3번, 코드 HKDF 키로 잠금), 앱은 피클·ChatGPT·기타의 「연결 안내 복사」에서 주소 한 줄만 복사하고 서버에 닿지 못하면 전체 안내. 남음: 여행 프롬프트(피클 자동 연동)에 든 키도 같은 방식으로 바꿀지, 피클이 주소를 실제로 여는지 확인.
- CLD1110A01: Claude를 모바일에서 쉽게 연결(대표 결정 2026-11-10: 「주소에 키 넣기」). 원인: OAuth는 연결 코드·PIN을 Claude 승인 화면에 옮겨 넣어야 해 모바일에서 어려움. 해결: 서버 `/mcp/<연결 키>`(AI 연결 키만, 주 키 403, OAuth 안내 없음), 앱 Claude 화면 맨 위 「주소 하나로 연결 (추천)」 → 앱 비밀번호 → 주소 복사 → 붙여 넣기 안내(로그인 없음). 검증: 서버 시험, 앱 단위 시험, 배포 뒤 Claude iOS·웹에서 주소로 연결해 기록 읽기.
- MEM1110A02: 메모 「AI 다듬기」에서 Apple Intelligence 또는 연결된 AI를 고르고, AI가 고친 메모에 「AI가 수정함 · 이름」 표시(대표 결정 2026-11-10: 연결된 AI는 「서버에 다듬기 요청 남기기」, 표시는 「AI가 고친 메모」). 해결: 서버 `/polish`(앱 쓰기·AI 읽기·앱 지우기, 7일, MCP `get_polish_requests`, OpenAPI), 앱 `MemoPolishQueue`(저장할 때 목록에 넣고 올림, AI의 `updateMemo`가 반영되면 뺌)·`MemoAIEditMarks`(기기 설정에만, 글이 AI 글과 같을 때만 표시), 연결 안내문에 `GET /polish`. 검증: 서버 시험, 앱 단위 시험, 배포 뒤 피클로 실제 왕복.
- PIN1110A01: AI 연결 승인 PIN을 앱 비밀번호 6자리로 통일, 「AI 연결」 화면의 PIN 묶음 삭제(대표 결정 2026-11-10: 「통일하되 서버엔 다른 값」). 해결: 기기에서 앱 비밀번호 확인(`PlanSecurityService.verifyPIN`, 틀린 횟수 공유) → iCloud 키체인 무작위 값과 HMAC으로 만든 6자리를 서버 PIN으로(`AssistantPINDerivation`), 앱 비밀번호 바꾸면 서버 PIN 따라 바꿈(`AssistantPINStore.follow`), 예전 PIN은 한 번 받아 옮김, OAuth는 코드 옆에 「승인 화면 PIN」 표시. 서버 계약 그대로. 검증: 단위 시험(파생·무작위 값), 아이폰 18에서 피클 연결·예전 PIN 옮기기·앱 비밀번호 바꾼 뒤 연결.
- MOV1110A01: 2026-11-10 16:40~20:00 회사 근무가 「자동차 이동」으로 나옴(대표 신고, 아이폰 18 원본 `build/validation/MOV1110A01/device`). 원인: 16:43:55~20:13:10 앱이 꺼져 위치 표본 0개(로그 `idle_s=12556`), 20:13 CarPlay 연결로 다시 켜짐. 이동 구간이 마지막 회사 체류 끝(16:43:53)부터 20:44까지 하나로 이어졌고, 등록한 차(CarPlay) 연결이 그 구간을 자동차·확정·높음으로 바꿨다. Core Motion은 그 사이 걷기·정지뿐이고 자동차는 20:04:40부터. 해결(예정): 표본 없는 긴 공백 앞으로는 이동 구간을 늘리지 않고, 차 구간은 첫 근거(Core Motion 자동차·CarPlay·첫 GPS)부터 시작, 공백은 미확인으로 둔다. 검증: 이 원본 재생에서 차 구간이 20:04 무렵 시작, 16:44~20:04가 이동이 아님, 관련 단위 시험.
- TAU1110A01(지시서 이름 TRP1110-TRAVEL-AUTO): 여행 자동화 통합(계획·기록·정산). 지시서 사본 `build/validation/TAU1110A01/TRP1110-TRAVEL-AUTO.md`(git 무시). 범위: 지도 스택, 요금표, 장소 자동 채움·도감 일정 추천, 결제 감지·OCR, 여행 규칙 번들, 시차·항로·숙소·택스리펀드·교통카드, 귀국 정산. 구현 전 대조에서 나온 걸림: (1) iOS는 다른 앱 문자·푸시를 못 읽음 → 문자는 단축어 자동화+App Intent로만. (2) 지메일 읽기는 구글 제한 권한 심사 필요. (3) 구글 Places 결과는 약관상 구글 지도 위에만 표시, OSM 공용 타일은 앱 대량 사용 금지. (4) 카카오 공개 길찾기는 자동차용으로 알고 있음(대중교통 경로 제공 여부 확인 필요). (5) 청소년·어린이 요금은 비율이 아니라 별도 요금표. (6) 결제·정산·택스리펀드는 가계부(LED1110A01)가 먼저. 대표 결정(2026-11-10): 해외는 지도·검색 모두 구글로(해외 좌표일 때만 호출, 키·결제 설정은 대표 몫, 지도 화면 추가 필요). 순서: 요금표·규칙 번들·시차·항공편 대권 선 → 가계부(LED1110A01) → 결제 감지 → 정산. 1차 엔진 끝(test.md TAU1110A01). 화면 연결 끝(TAU1111A01: 대권 선·이동 시간 경고·요금 표시·공항 좌표표). 남음: 가계부 이후 단계(시차·숙소·택스리펀드·교통카드·귀국 정산). 검증 기준은 지시서 8장(1·5단계).

- REV1110A06: AI 연동 전체 리뷰 수정. 코드·시험 끝(test.md REV1110A06). 남음: 서버 배포(대표가 `PIN_PEPPER`·`KAKAO_REST_API_KEY` 비밀 넣은 뒤 새 TestFlight 빌드와 함께), 실서버 왕복 확인, 화면 확인(PIN 시트·확인 창·연결 목록 호스트·VoiceOver). 사용자가 늘면 Cloudflare 유료 전환 뒤 `KV_DAILY_WRITE_BUDGET` 올림.

- SEC1110A01: 중계 서버 KV 값 전체를 연동 키에서 HKDF로 만든 AES-256-GCM으로 서버에서 암호화(KV 이름 AAD). 암호화 전 `/plan` 평문 읽기 예외는 2026-11-14 뒤 삭제. 남음: 배포 뒤 실서버에서 기존 계획 읽기·새 값 암호화 확인. 키 방식 변경(대표 결정): AI마다 연결 키 하나(이름은 앱에만, 「기록 수정 허용」으로 읽기/쓰기 결정), 기간은 사용자가 30일·90일·1년·만료 없음 중 선택(기본 90일, 만료 없음은 경고), 7일 전 연장.

- AIR1110A02: AI 연동 강화(대표 선택 4가지 모두, 기본 연동 TRP1110-ACT 뒤에 이어서). (1) 앱을 안 열어도: 백그라운드 새로 고침으로 명령 받기·기록 올리기, 명령이 오면 푸시로 깨우기 검토(APNs 키·권한 필요 시 대표 확인). (2) 정식 연결: 중계 서버에 원격 MCP 서버와 맞춤 GPT용 OpenAPI 규격. (3) 권한·보안: 읽기 전용/쓰기 키 분리, 명령 종류별 켜기·끄기, 앱에 AI 작업 기록 화면과 되돌리기. (4) 할 일 늘리기: 일정 바꾸기·지우기, 기록 시간 고치기, 메모 고치기·지우기, 주간·월간 요약 읽기.

- SEC1110A01: 중계 서버 보안(대표 선택). (1) 저장 데이터 암호화: 연동 키에서 HKDF로 만든 AES-GCM 키로 서버가 저장값을 잠금(키는 저장 안 함, 저장 이름을 추가 인증 데이터로). 옛 평문 여행 계획은 3일 동안만 읽기 허용 — 기본 연동과 함께. (2) 명령 안전장치: 한 번·하루 명령 수 한도, 지우기 같은 큰 명령은 앱에서 확인, AI 작업 기록·되돌리기. (3) 권한 나눈 키와 폐기: 읽기 전용/쓰기 키, 키를 바꾸면 예전 키 데이터 즉시 삭제, 쓰기 키 90일 만료. (2)(3)은 AIR1110A02와 함께.

- TRP1110A08(PICKLE): 여행 AI 메뉴 맨 위에 피클 버튼(눈에 띄게). 누르면 연동 키가 든 프롬프트를 복사하고(키 없으면 만듦) 피클을 엶, 없으면 App Store(id6795790129 — 요청의 id6474135505는 없는 앱). URL 스킴 `pickle://`는 확인 안 됨. 중계 구역에 피클 바로가기.
- TRP1110A09(STATUS): 여행 일정 상태 예약/계획/미정. JSON `status` 선택(없으면 계획), 저장은 예약·미정만(계획은 저장 안 해 예전 바이트 유지). 미리보기 배지, 시간 막대(예약 진하게+표시, 미정 반투명), 지도 핀, 일정에서 3단 선택으로 바꾸기, 문서·샘플·프롬프트 갱신.

- SEC1110A02·AIR1110A03: 보안 점검 15건 모두 고침(대표가 객관식으로 정함: 여행 프롬프트는 AI별 연결 키, 앱이 키를 먼저 등록, 카카오는 설치마다 검색용 키, 지우기 확인은 20개 유지, 요약에도 가게·장소 이름은 보내고 주소는 「머문 곳」, 클립보드 이 기기만·10분, 동시 요청은 Durable Object) + OAuth 커넥터(claude.ai·ChatGPT) + 메인 메뉴 연결 → 「AI 연결」(피클·ChatGPT·Claude·Gemini, 앱 없으면 App Store) + AI 제어 범위 확대(위험한 것 제외 전부) + 6자리 PIN으로 연결 승인. 규격: build/validation/AIR1110A02/phase3-contract.md.

- AIR1110A04: 첫 실행 튜토리얼에 「AI 연결」 단계(피클·ChatGPT·Claude·Gemini). 각 AI 요금제 표시(대표 결정: 각 서비스 요금제): 피클 무료(대표 확인), Claude 무료 가능(무료는 커넥터 1개), ChatGPT 유료(Plus 이상), Gemini 유료·API 키 필요. 튜토리얼에서 바로 받기(App Store)·연결. 「AI 연결」 메뉴와 같은 표시.

- ROADMAP(비야 정리, 2026-11-10): 계획 대비 실제 결산+CSV/엑셀, 뒤 일정 자동 밀기, 애플 캘린더 양방향 — 가계부 다음 후보.

- BUB1110A01: AI 말풍선(대표 결정). 새 명령 setBubble{날짜·시간대·문구}로 AI가 미리 보낸 문구를 그 시간대 화랑이 말풍선에 동작 이름 대신 띄움. 80자(피클 제안 반영, 링크 주소·마크다운 문법은 빼고 셈, 아래로 5줄까지, 창 폭 40%에서 접고 다섯 줄에 안 들어가면 60%까지(대표 결정 2026-11-10, 실기기에서 한 줄로 옆으로 길게 지도를 가림)), 마크다운 링크 `[이름](https://…)` 지원, 링크 허용(대표 결정): 누르면 주소를 보여 주고 확인 뒤 https만 엶, 다른 앱을 여는 주소·전화번호는 열지 않음, 하루 48개(30개 명령 한도와 별도, 기록은 바꾸지 않음), 「AI가 할 수 있는 일」에서 끄기(기본 켜짐), 말풍선 길게 눌러 숨기기. 실시간이 아니라 앱을 열 때·백그라운드 새로 고침 때 받음.

- SEC1110A03: 서버 3단계 배포 전 결정(대표). PIN 확인은 서버 비밀값(pepper)과 섞어 한 번만 계산(PBKDF2 20만 번은 Cloudflare 한도·무료 CPU 초과) — 비밀값은 대표가 `wrangler secret put`으로 넣음. POST 제한 IP당 1분 20번 + 앱은 429면 기다렸다 다시. 배포는 새 TestFlight 빌드와 함께(그 전까지 1단계 서버 유지).
- TVY1116B01: 여행 모드 B안 「지도 + 날짜 보드」(대표 지시 2026-11-16 「기획 A·B·C 병렬 진행」). 원인: 일정을 다른 날로 보내려면 편집기의 「전날로/다음 날로」를 날 수만큼 눌러야 하고, 그날 코스를 가까운 순서로 줄 세우는 기능이 없음. 해결: ① 코스 목록의 일정을 길게 눌러 일차 칩에 놓거나 편집기 메뉴 「다른 날로…」에서 날을 고르면 그 날 코스 끝으로 옮김(시각은 `TravelCoursePlanner.nextSlot`, 길이는 그대로, 예약·잠은 시각 그대로 날만 바꿈, 세부 일정은 부모와 함께, 되돌리기 한 걸음, 공유 여행은 `TripSharePlanEditor.route`·`applyStep`) ② 「동선 정리」 단추: 핀 있는 곳을 가까운 순서로(가장 가까운 이웃 + 2-opt, `TravelCourseSort.swift`), 예약·숙소·잠·핀 없는 곳과 첫 곳은 제자리, 「이동 거리 약 N km → M km」를 보이고 확인하면 반영, 줄어들지 않으면 「이미 가까운 순서입니다」 ③ 여행 시작일을 바꾸면 일정이 함께 옮겨지는 것은 이미 `shiftTravelTrip`이 묻지 않고 함(대표 결정)이라 시험만 더함. 저장 형식은 바꾸지 않음. 새 코드는 `TravelDayBoard.swift`·`TravelCourseSort.swift`에 두고 `TravelModeView.swift`·`TravelModeSupport.swift`에는 연결 줄만. 검증 기준: 단위 시험(정렬·고정 유지·날 옮기기·세부 동반·되돌리기·날짜 통째 옮기기), 앱 Debug 빌드, 지정 시뮬레이터 화면 사진(`build/validation/TVY1116B01/`), 번역 점검. **진행(2026-11-16)**: 구현·단위 시험 14건·시뮬레이터 Debug 빌드·화면 사진·번역 점검 끝(`test.md`), 동선 정리는 이동·항공도 고정. 대표 객관식 답: 날짜 통째 옮기기는 지금처럼 묻지 않기, 예약·잠은 시각 그대로 날만. 남은 것: main에 합친 뒤 번역 `extract.py` → `check.py` → `generate.py`, 대표 기기 눈 확인.
- TVZ1116C01: 여행 모드 C안 「여행 중 오늘 중심」(대표 지시 2026-11-16, A·B·C 병렬). 원인: 여행 중에도 아래 판이 내려 있으면 「다음: …」 한 줄뿐이라 지금·다음·남은 돈을 한눈에 못 보고, 지난 일정을 갔는지 건너뛰었는지 남길 곳이 없으며, 「계획과 실제」는 홈 메뉴에서만 열림. 해결: 새 파일에 오늘 카드(지금 일정·남은 시간, 다음 일정·이동 분, 남은 돈, 「지출」·「곳 더하기」)를 두고 여행 기간 중·보는 날이 오늘·판이 내려 있을 때 한 줄 대신 보임. 지난 일정은 카드에서 갔음/건너뜀을 한 번 눌러 확정(기존 상태 칸 `status`에 `visited`·`skipped` 값을 더함 — 새 칸·형식 변경 없음, 예약·미정은 `visited/booked`처럼 뒤에 지켜 되돌리면 돌아옴), 자동 기록이 그 곳·시간과 맞으면 갔음을 미리 골라 보이되 저장은 누를 때만. 「확인할 일정 N개」 줄 → 차례로 묻는 창. 「계획과 실제」를 카드와 발판 메뉴에서 그날로 엶. 공유 여행은 공유 편집기로. 검증 기준: 순수 함수 단위 시험(지금·다음, 확정 대상, 자동 기록 맞춤, 일정 없는 날, 상태 값 왕복) 통과, 앱 Debug 빌드, 지정 시뮬레이터에서 견본 여행 화면 사진, 대표 기기 확인(실기기는 메인 세션이 합친 뒤).

#### 코드로 할 일
- `docs/PROPOSALS.md`의 「바로」 가운데 2단계에서 하지 않은 것(순서는 `docs/NEXT_PLAN.md` 3절)
- LOC1104A01: GPS 끊김 때 마지막 위치 표시의 단위 시험이 있는지 확인하고 없으면 더하기
- LAG1107A01: 시작 직후 예상 경로가 2초에 여러 번 다시 만들어지는 횟수 다시 재고 줄이기
- SHL1111A01 이어서: Siri 호출 문장(phrases) 12개 언어 — `AppShortcuts.xcstrings`
- REV1107A02: 듀오·아이패드 가로 화면 확인(시뮬레이터로 가능)
- TRP1109A01: 검증 기준의 전체 시험 결과 줄을 test.md에 채우기(뒤 전체 시험으로 갈음할지 포함)
- LCH1108A01: 기기 로그의 `idle_s`·`device_model`을 test.md에 적고 닫기

#### 보류·외부 대기
- HMM1101A01: 버스 이동 든 원본으로 버스 판정 재생(버스 탄 날 원본이 있어야 함)
- ALG1102A01: 도로 매칭이 실제 자료에서 도는지(실제 자료에서 요청 0건, 자료 대기)
- PRF1101A01·SHT1102A01·CTR1103A02·OPT1102A01: ProMotion(120Hz) 프레임 측정 — 아이폰 18은 2026-11-11부터 시험에 쓰지 않고 아이폰 11은 60Hz라 지금 기기로는 못 잼
- UIT1110A01·UIT1111A01: UI 시험 7개 실기기 「automation mode」 시간 초과 — 아이폰 11에서 UI 자동화 허용(설정 › 개발자 › UI 자동화, 기기 암호 확인)을 대표가 기기 앞에서 해야 함(대표 「나중에」 2026-11-11). 풀린 뒤 튜토리얼 UI 시험이 FRD1111A01 새 모양(이전 단추 위로)에 맞는지 확인.
- HOM1111A01: 성탄절 같은 특별한 날 집 아이콘 화랑이 코스튬(대표 「나중에」)
- LNG1104A01: 앱 스토어 메타데이터 13벌
- COM1016A01: 개인정보 라벨·해외 대기질·Watch iCloud 결정
- COM1016A01: IAP·판매 게이트 보류
- IAP905G002: 판매 재개 요청 대기
- DPL1024A01: P2 표 분리·P3 이진 코덱 재개 조건 대기
- SHT1102A01: 나머지 시트 120Hz 확대 결정
- WEB1103A01: 사이트 갱신 대표 승인·반영 확인
- TFB1104B06: 지인의 최신 외부 빌드 설치 확인

#### 예전 요청 (2026-11-09 이전)

##### TRP1109A01 · 여행 모드 (2026-11-09)
- 요청(대표): 돋보기 옆 여권 아이콘으로 여행 모드 진입(미래만 선택), 아이콘은 집으로 바뀌어 현실 모드 복귀. 도감의 비행기 버튼 삭제. 여행 계획 날은 날짜 줄·달력에 별표. 하단 메뉴·사이드바 변경은 다음 작업.
- 검증 기준: 앱 Debug 빌드, 전체 단위 시험, 시뮬레이터로 전환·과거 비활성·별표 확인, `test.md`.

##### PLB1109A03 · 여권 도장·시험 모드·장소 요청·여행 계획 (2026-11-09)
- 요청(대표): 공항·해외 도시에 여권 입국 도장, 도감 시험 모드, 개발자 장소 등록 요청(이름·설명·위치 JSON 메일), 여행 계획(날짜별 핀·경로, 계획 연동).
- 해결: 국내 공항 6곳 추가. 제목 5번 탭으로 시험 모드(앱 종료 시 소멸, 기록 저장 안 함). 메일은 기존 개발자 메일 경로. 여행 일정은 설정의 `travelPlanStops`(옛 저장본 호환)와 그날 계획으로 저장.
- 검증 기준: 도장 대상·시험 방문·요청 JSON·일정 순서·저장 호환 단위 시험, 번역 점검, 앱 Debug 빌드, 시뮬레이터 화면, `test.md`. 실기기 메일 전송·경로 확인(대표).

##### PLB1109A02 · 장소 도감 세 줄 메뉴와 카드 사이 지도 (2026-11-09)
- 요청(대표): 등록한 곳을 뺀다. 한 줄이 바뀌는 메뉴 대신 나라·지역 등 3단계를 줄로 쌓는다. 명소를 누르면 지금 화면에서 위아래로 벌어지며 그 안에 지도가 뜬다.
- 결정(대표): 펼친 지도에 「큰 지도에서 보기」를 둔다. 다른 나라를 고르면 2·3줄은 빈 자리로 유지한다. 해외는 직항 공항을 모두 핀으로 표시한다.
- 검증 기준: 메뉴·목록 단위 시험, 번역 점검, 앱 Debug 빌드, 시뮬레이터 화면 확인, `test.md`. 실기기 확인(대표).

##### VER1109A01 · 장소 도감 미검증 항목 실행 (2026-11-09)
- 요청(대표): 지도 이동 불안정, 전체 시험, 해외 공항 핀, 반달 터치, 빠진 27곳, 드라이브길 판정, 아이콘을 실행해 본다. 시뮬레이터는 임의 GPS로 검증하고 결정할 것을 알린다.
- 추가 결정(대표): GPS·센서 기록 간격 메뉴와 튜토리얼 단계를 삭제하고 값을 5분으로 고정한다. 이어서 머문 자리에서는 GPS를 켜지 않고 10분에 한 번만 실측하며 움직임·구역 이탈 시 바로 켠다(대표 결정, 위치를 지어내지 않음). 간격을 늘려도 이동 중·앱 정지 중 배터리에는 거의 영향이 없기 때문이다. 옛 저장 값·백업 값은 읽지 않는다.
- 검증 기준: 고정값 복원 시험, 임의 GPS 단위 시험, 시뮬레이터 카드 반복 탭·공항 핀·반달 탭 화면 확인, 전체 단위 시험, 27곳 재검색 결과, `test.md`.

##### RNG1109A01 · 반달 버튼 터치 영역 위로 50% 확대 (2026-11-09)
- 요청(대표): 반달 버튼의 터치 영역을 위로 50% 확대.
- 해결: `MapHomePhotoRingTab.touchExtra` 14 → 32pt(세로 36 → 54pt). 반달 모양·폭은 그대로.
- 검증 기준: 앱 Debug 빌드, 시뮬레이터에서 위쪽 넓힌 자리 탭으로 펼쳐지는지·주변 배치 그대로인지, `test.md`. 실기기 터치 확인(대표).

##### PLB1109A01 · 장소 도감 전국 시·도 명소, 해외 비활성화 (2026-11-09)
- 요청(대표): 서울 명소를 먼저 많이 넣고 광역시·도 단위로 전국을 만든다. 해외는 일단 비활성화.
- 원인: 도감 랜드마크가 주간 보상용 카탈로그(한국 7곳)를 그대로 쓴다.
- 해결: 보상 카탈로그는 두고 국내 도감 전용 목록을 만든다. 상단은 나라 대신 17개 시·도 전환(처음 서울). 좌표는 Wikidata(CC0)와 대조해 `scripts/place-book/`에서 생성한다. 아이콘은 명소별 실제 모양·지역 특징을 살린 도감 전용 SVG(`PlaceBook_<id>`, 대표 지시)로 그리고 주간 보상 그림은 그대로 둔다. 기존 7곳 id는 유지해 도장이 이어진다.
- 추가 지시(대표): 명소를 더 넣고 반계리 은행나무 같은 노거수·자연 명소도 넣는다. 해외는 비활성화 대신 국내 국제공항 전체 기준 직항 도시만 도시 단위로 표시한다. 메뉴는 한 줄 하이라키(1차 나라, 2차 한국의 지역별·종류별, 3차 시·도·종류)와 위로가기. 다른 나라는 그 나라 직항 도시만. 카드를 누르면 지도에 표시하고 해외는 공항 위치.
- 검증 기준: 시·도 묶기·id 중복·좌표 범위·기존 id 유지 단위 시험, 앱 Debug 빌드, 구조 검사, 번역 점검, 시뮬레이터 화면 확인, `test.md`. 실기기 확인(대표).

##### ALG1108A01 · 저녁에 시작해 그날 끝나는 휴대폰 수면 오탐 (2026-11-08)
- 요청(대표): 11-02 18:55–22:37 충전 정지 수면은 자지 않았다(오탐).
- 원인: `SleepFusion.acceptsPhoneOnly`가 낮 창(9~21시) 안에 다 들어가는 후보만 버려, 21시를 넘겨 끝나면 저녁 정지도 수면이 된다.
- 해결: 휴대폰만으로 잡힌 후보가 9~21시에 시작해 그날 자정 전에 끝나면 버린다. 규칙 버전을 `classifier-v1r4`로 올려 지난 기록을 한 번 재계산한다. 워치·HealthKit·낮잠·사용자 기록은 그대로.
- 검증 기준: 경계 단위 시험, 대표 원본 재생 전후 비교(11-02 사라짐, 다른 밤 유지), 앱 Debug 빌드, 구조 검사, `test.md`. 실기기 재계산 확인(대표).

##### REV1107A02 · 리뷰 수정 퇴행(대경선·좌표 없는 역)과 넓은 화면 메뉴·달력 (2026-11-07)
- 요청(대표): 2차 리뷰 4건 수정, 아이폰 듀오·아이패드 메뉴는 두 열 대신 한 열 스크롤로 화면에 최대한 맞춤, 아이패드 달력은 넓은 폭 그대로 한 열 재배치.
- 원인: REV1107A01이 좌표 있는 역이 없는 노선(대경선)을 빈 무리로 돌려주고, 좌표 없는 역 80개를 사슬에서 뺐다. 선로 노선 토큰이 '철도'·'라인'처럼 넓다. 메뉴는 가로 낮은 화면에서 `.columns`, 달력은 1050pt 이상에서 두 열.
- 해결: 생성 스크립트가 OSM 역 노드 이름으로 좌표 없는 역 좌표를 채워 `SubwayTrackData.stationFill`로 넣고 앱이 역 목록에 보탠다. 좌표 있는 역이 없는 노선은 예전처럼 순서대로 잇는다. 토큰은 노선별 별칭표. 메뉴는 늘 한 열 + 높이 모자라면 촘촘한 줄. 달력은 넓은 폭에서 한 열, 지표 단추 6개씩.
- 검증 기준: 노선별 사슬 유지·좌표 채움 단위 시험, 넓은 화면 정책 시험, 시뮬레이터 듀오·아이패드 화면 확인, 구조 검사, `test.md`.

##### REV1107A01 · 11-06 이후 변경 다방면 리뷰 수정 (2026-11-07)
- 남은 일: 실기기에서 회사 재생 말풍선 "회사에서 업무", 상세 묶기, 지하철 선로(노선 우선) 확인(대표). 아이폰 18·11이 BOKKI Cam 사용 중이라 시뮬레이터로만 시험했다.

##### LAG1107A01 · 실행·이동 중 심한 렉 (2026-11-07)
- 요청(대표): 실행하고 움직일 때 갑자기 렉이 심하다. 로그 올림.
- 원인: 아이폰 18의 앱이 TestFlight 290이 아니라 단위 시험이 설치한 Debug 시험 호스트였다(`devicectl` `builtByDeveloper: true`, 빌드 번호 같음). Debug는 최적화가 꺼져 지도·화랑이 그리기가 느리고, 시험 중에는 앱이 거듭 다시 켜졌다(로그 `app_model_initialized` 2초에 20번, 저장소 `injected`). 실데이터는 그대로(실적 1,454·이동 975).
- 해결: 시험 뒤 Release 빌드를 다시 설치한다(규칙으로 남김). 부수 관찰: 실행 직후 예상 경로를 같은 입력으로 2초에 6번 다시 만든다(`expected_route_projection_built`) — 자료가 작아 주원인은 아니며 따로 줄일 후보.
- 검증 기준: Release 설치 확인(`builtByDeveloper`·구성), 대표 체감 확인.

##### CTR1107A01 · 화랑이 탭으로 카운터 창 열고 닫기 (2026-11-07)
- 요청(대표): 화랑이를 누르면 카운터 위젯이 나오고 한 번 더 누르면 숨긴다. 카운터를 열었을 때 아래 화살표는 지운다.
- 해결: 화랑이 탭(벡터·애플 지도, 보이스오버)을 카운터 보이기·숨기기로 바꾼다. 숨긴 동안은 접힌 아이콘도 그리지 않고 누를 자리도 없다. 펼친 창 아래 접기 화살표와 그 판정(`MapHomeCounterFold`)을 지운다. 하루 요약은 집 아이콘에서 연다(예전 화랑이 탭 동작 ARC1030A07을 대체).
- 검증 기준: 앱 Debug 빌드·관련 시험(iPhone 18), 구조 검사, `test.md`. 실기기 탭 확인(대표).

##### PLY1106A01 · 회사 재생 동작·말풍선, 상세 묶기, 사용자 분류 메뉴·아이콘 (2026-11-06)
- 요청(대표): 오늘 재생에서 회사 시간이 걷기만 나온다 → 업무·휴식·걷기를 그 시각에 맞게. 말풍선은 "회사에서 걷기"·"회사에서 휴식"처럼 장소+활동. 이어진 상세 활동(걷기)을 너무 잘게 나누지 말고 묶기. 대분류 메뉴의 사용자 분류(비행기)를 따로 묶기. 분류 추가 화면 아이콘과 메뉴 아이콘을 고양이 그림으로 맞추기.
- 원인(코드): ①`railAction`이 구간 전체 상세 중 가장 짧은 것(1분 걷기)을 골라 근무 내내 `업무 걷기`. ②움직임 센서 걷기가 1~2분 조각과 틈 메움 기록으로 따로 저장되고 등록 지점 걷기까지 겹쳐 클립이 잘게 나뉨. ③사용자 분류가 기본 목록 뒤에 그대로 붙어 위로 열리는 메뉴 맨 위에 섞임. ④추가 화면은 SF 기호를 고르고 메뉴는 이름으로 고른 고양이를 그림(고른 화랑이 동작도 메뉴에 안 쓰임).
- 해결: 재생 시각에 걸친 상세만 보기. 말풍선 문구 변경(회사에서 업무/걷기/휴식, 학교에서 학습/휴식). 맞닿은(1분 이내) 같은 상세는 한 클립으로 묶고 원본 ID를 모두 지님. 메뉴에 "내가 만든 분류" 절. 추가 화면은 메뉴와 같은 고양이 그림으로 동작을 고르고 기호는 자동.
- 검증 기준: 재생 동작·묶기·사용자 분류 그림 단위 시험, 번역 점검, 앱 Debug 빌드(iPhone 18), 구조 검사, `test.md`. 실기기 재생·클립 편집 화면 확인(대표).

##### BRK1106A01 · 회사 근무 중 휴식 판정 (2026-11-06)
- 남은 일: 실기기 회사 하루에서 휴식(화면 켜고 손에 든 시간)이 잘려 나오는지 확인.

##### DIR1106A01 · 이동 수단 좌우 방향 (2026-11-06)
- 남은 일: 실기기 재생에서 지하철·버스·걷기 좌우 전환 확인.

##### SUB1106A01 · 출발역 근처 집 체류가 지하철로 잡힘 (2026-11-06)
- 남은 일: 다음 빌드 실기기 확인, 이미 확정해 저장된 11-06 경로 구간도 바뀌는지 확인.

##### WCH1106A02 · Watch 가속도 수집이 약 36분 뒤 멈춤 (2026-11-06)
- 남은 일: 실기기 하루 착용에서 가속도가 끝까지 들어오는지 확인.

##### MAP1106A01 · 지하철 회색 발자국 겹침·확정 뒤 발자국·사진링 (2026-11-06)
- 남은 일: 실기기에서 탑승 확정 전후 발자국(끊긴 조각만 회색)과 사진링 축소 터치 확인.

##### FBK1104B01 · 대표 피드백 묶음: 식사·회의·장소·사진·메모·수면 위치 (2026-11-04)
- 남은 일: 실기기에서 등록 식당 식사 판정, 회의 분리, 슬라이드바 수면→집 이동, 재생 메모 상단 3초 표시 확인.
- 남은 일: 애플 지도 사진·메모 핀, 회사·식당 아이콘 눌러 설정, 지도 위 화랑이 말풍선 화면 확인(시뮬레이터에서도 못 봄).

##### LNG1104A02 · 언어 메뉴에 14개 언어 표시 (2026-11-04)
- 남은 일: 언어 메뉴 14개 목록 화면 확인, 고른 언어의 워치·위젯 전달 확인(옛 저장값 호환 포함).

##### ANI1104A01 · 업무 휴식·업무 걷기 애니메이션 (2026-11-04)
- 남은 일: 아틀라스는 이미 반영돼 있음(2026-11-08 확인·지킴 시험 추가). 실기기 화면 확인만.

##### BGM1104A02·PLR1104A02 · 영상 음악과 기간 선택 (2026-11-04)
- 남은 일: 실기기에서 음악 든 영상 렌더 완주, 1년 기간 긴 영상 렌더, 미리듣기 소리·시트 화면 확인.
- 남은 일: 곡 끝 무음 잘라 반복 이음(2026-11-08 구현) 실기기 청취.

##### LNG1104A01 · 기기 언어를 따르는 12개 언어 팩 (2026-11-04)
- 남은 일: 실기기 확인(네 제품 문구, 위젯·잠금 화면 언어·통화, 미지원 언어→영어, `es-419`·`zh-HK`·`pt-PT`, 앱별 언어, 지도 드래그·시간표 프레임, 언어별 잘림).
- 남은 일: 앱 스토어 메타데이터 13벌(워치 언어 전달은 2026-11-08 정리).
- 남은 일: 일본어 밖 언어의 달력·클립 편집 화면 확인(L10N1105A01 이어받음). 번역은 2026-11-08 AI 검수로 649건 고침, 사람 검수는 하지 않음.

##### BKL1104A01 · 다른 기기 iCloud 백업이 목록·복원에 안 뜬다 (2026-11-04)
- 남은 일: 아이폰 2대·아이패드에서 한쪽 백업이 다른 쪽 목록에 뜨고 내려받아 복원되는지 확인(NSMetadataQuery 실제 동작 포함).

##### MAP1104A01 · 벡터 지도에 상호·건물·역·정류장 이름 표시 (2026-11-04)
- 남은 일: 실기기에서 네 스타일 이름 표시와 지도 이동 끊김 확인(재생 영상 렌더러 영향 포함).

##### PLR1104A01 · 여러 날 여행 영상 1단계 (2026-11-04)
- 남은 일: 실기기에서 여러 날 60초 영상 렌더 완주·프레임 눈 확인·사진 저장.
- 남은 일: 렌더 시간·메모리·타일 초과·파일 크기 기록, 구간 선택 화면 확인.

##### NRM1104A01 · 지난 메모를 그 장소 근처에서 알린다 (2026-11-04)
- 남은 일: 실기기에서 실제 진입 알림·잠금 화면 글자, 강제 종료·재부팅 뒤 전달, 대략적 위치 동작, 재알림 1일 확인.

##### STK1104A01 · 메모 스티커 대량 추가 (2026-11-04)
- 남은 일: 실기기 고르기 화면 스크롤 프레임 측정, Release 앱 크기 전후 측정, 시트 21장 중 못 본 17장 눈 확인.

##### OPT1102A01 · 재생 마커·배터리·시작·앱 크기 최적화 (2026-11-02)
- 남은 일: 고정 레이어 분리(2026-11-08, `MapHomePlaybackStaticLayers.swift`) 뒤 아이폰 18 프레임 측정·겹침 순서 확인.
- 남은 일: 실기기 `scripts/playback-bench.sh`·Release 크기 측정, 실제 AirPods 재생 알림 확인(`NSAppleMusicUsageDescription` 없음 점검).

##### RIG1103A02 · 일상 분류 16개 남은 확인 (2026-11-03)
- 남은 일: 앱 화면에서 직접 골라 저장·표시 확인(재생 `.stay` 상세 장면은 SRC1107A01에서 처리).
- 남은 일: 워치 낮잠 자동 판정(2026-11-08 구현, 9~21시·4시간 이하로 대표 확정) 실기기 확인.

##### SKY1103A01 · 집 아이콘 하늘을 위치 기준 시간에 맞춘다 (2026-11-03)
- 남은 일: 지도 위 집에서 하늘 움직임 확인, 재생 중 프레임 부담 측정, 저전력·동작 줄이기 분기 실행.

##### IPD1102A01 · 아이패드용 UI 다시 만들기 (2026-11-02)
- 남은 일: 실제 분할 화면·듀오 펼침·접힘 전환·아이패드 실기기 확인(DUO1102A01 남은 일 포함).

##### AIM1102A01 · 메모 AI 문장 다듬기 (2026-11-02)
- 남은 일: 실기기(Apple Intelligence 켬)에서 실제 다듬기 생성과 원문 되돌리기 확인.

##### OVW1026A01 · 나뉜 클립을 한 번에 덮는다 (2026-10-26)
- 남은 일: 실기기에서 덮은 뒤 저장이 한 번에 나가는지(OVW1108A01이 한 번 저장으로 바꿈), 상세활동을 지운 자리가 새 분류를 잇는지 확인.

##### AIT1018A01 · 계획 제목·메모 추천 자동 작성 (2026-10-18)
- 남은 일: 지원 기기에서 계획 추가 화면의 자동 작성·추천 칩 품질 확인 (확인 필요).

##### COM1016A01 · 판매 가능 수준 품질 개선 (2026-10-16)
- 남은 일: 실기기에서 한국 대기질 실제 수신 확인.
- 남은 일: 대표 결정 — App Store Connect 개인정보 라벨, 해외 대기질 제공자, Watch 동작 센서 iCloud 백업 포함 여부.
- 남은 일: IAP·판매 게이트는 별도 재개 요청 전까지 보류.

##### BUG1909R01 · CPU0922A01 · watchdog/CPU/file-lock 재현
- 남은 일: 최신 빌드로 9/9 장시간 지도 재생과 9/20 백그라운드 raw 백업 workload를 재현하고 OS report·dSYM을 대조한다. (확인 필요: OPT1102A01·CRS1101A01 이후에도 필요한지)

##### WPC0920A01 · Watch 전송·운동 lifecycle 실기기
- 남은 일: paired Watch 강제 종료 후 재전송→iPhone 영구 저장→ACK 전환, 운동 시작/정지·purge 경합, 실제 HealthKit 삭제를 실기기로 확인한다. (확인 필요: WCH1105A01 이후 범위 재정리)

##### TP0913A001 · 실기기 장시간 품질
- 남은 일: 최신 TestFlight로 화면 켜기/복귀 30회·30분 사용, iPhone/iPad VoiceOver, 발열·배터리를 확인한다. (확인 필요: 범위 축소 여부)

##### CALA090601 · 실제 캘린더 계정
- 남은 일: Apple·Google·Naver 계정 교체·재허용 후 선택 상태와 일정 원본을 실기기에서 확인한다. 구글 OAuth는 2026-11-08 승인(`calendar.readonly`).

##### PKG0920A01 · App Group 경로 연속성
- 남은 일: Watch·위젯 각 프로세스에서 공유 Defaults와 기존 컨테이너 데이터 readback으로 경로 연속성을 확인한다.

##### IAP905G002 · IAP907A001 · 판매 작업 보류
- 남은 일: 재개 요청 시 계약·권한·StoreKit 상태와 실제 구매/복원을 확인한다.

##### GRW1021E01 · 랜드마크 그림 2개 (2026-10-21)
- 남은 일: 그림 추가됨(2026-11-08). 앱 안 모습 확인.

##### CARD1022N01 · 공유 카드 항목 선택 (2026-10-22)
- 남은 일: 항목 추가됨(2026-11-08). 실기기 하루 카드에서 확인.

##### DLK1024B12 · 위젯·알림 딥링크 복구 (2026-10-24)
- 남은 일: 실기기에서 위젯(today·sensor·cats)과 계획 알림을 눌러 지도 화면이 해당 날짜·현재 위치·하루 요약으로 옮겨 가는지 확인(진단 로그 `deep_link_routed`).
- 주의: `legacyUIEnabled`를 다시 켜면 딥링크가 동작하지 않음.

##### DPL1024A01 · 저장소 파이프라인 남은 단계 (2026-10-24)
- 남은 일: P2 표 분리(readings_hot/body)와 P3 이진 코덱은 재개 조건(docs/DATA_PIPELINE.md)이 충족될 때만 착수.
- 남은 일: `allReadings()`·`backupDateRanges()` 정리는 D6대로 보류(G4 계측 이전 필요).

##### LCH1027A02 · 확대한 사이드바 손잡이 위치 (2026-10-27)
- 남은 일: 기기에서 확대(＋ 단추·핀치) 뒤 손잡이가 선택 시각 눈금을 따라 내려가는지, 「현재 위치」로 시간선이 지금으로 돌아오는지 확인. (확인 필요)

##### LCH1027A03 · 시간선 창을 한 곳에서만 정한다 (2026-10-27)
- 남은 일: 기기에서 메뉴 왕복 뒤 확대 유지, 레일·캡슐·날씨 띠가 같은 창인지, "Modifying state during view update" 경고 없는지 확인. (확인 필요)

##### LCH1028A01 · 시작 겹침 (2026-10-28)
- 남은 일: 기기 로그에서 `background_refresh_yielded`와 겹친 회차의 준비·해독 시간이 정상치로 돌아왔는지 확인.

##### NLE1029A01 · 사이드바 두 번 눌러 클립 편집 (2026-10-29)
- 남은 일: 기기에서 사이드바 줄 아무 곳이나 두 번 눌러 그 시각 클립 편집이 열리는지 확인. (확인 필요)

##### NLE1029A02 · 클립 편집 전날로 이어 스크롤 (2026-10-29~30)
- 남은 일: 기기에서 위로 스크롤해 전날 클립을 편집하고 「적용」 뒤 각 날짜로 저장되는지 확인(NLE1104A01 재구성 뒤 동작 기준). (확인 필요)

##### ARC1030A03 · 8시 하루 카드·달력 점 (2026-10-30)
- 남은 일: 앱 예약은 로그상 정상(143건 모두 08:00 예약, LCH1108A01). 실기기에서 집중 모드·알림 설정 확인.
- 남은 일: 최근 날 달력 점이 날짜별 기록으로 채워지는지 기기 확인(가설). (확인 필요)

##### RVW1030A01 · 코드 리뷰 보류 항목 (2026-10-30)
- 남은 일: 4건 구현(2026-11-08, `test.md` RVW1030A01) 뒤 실기기 백업·복원·되돌리기 확인.

##### LOC1031A01 · 「현재 위치」가 가려지지 않은 영역 가운데로 (2026-10-31)
- 남은 일: 기기에서 하루 요약 시트가 열린/닫힌 상태로 현재 위치 버튼을 눌러 보이는 영역 가운데에 오는지, 배율 흔들림이 없는지 확인.

##### UIX1101A02 · 표시 메뉴 사이드바 묶음·시간 표시·간격 (2026-11-01)
- 남은 일: 기기에서 표시 > 사이드바 묶음, 12시간 표시(오전·오후 눈금·손잡이), 시간 간격 설정이 보이는지 확인.

##### PRF1101A01 · 성능·지도·터치 남은 일 (2026-11-01)
- 남은 일: ProMotion 실기기(아이폰 18)에서 재생·지도 프레임과 발열 측정(대표 승인 후).
- 결정(대표, 2026-11-07): 지도가 가려져도 포그라운드 GPS를 끄지 않는다(기록 촘촘함 우선). 영상 렌더러도 `MapHomePlaybackLookup`을 쓴다(2026-11-07 완료).

##### UIX1101B03 · 스플래시 크기 고정 (2026-11-01)
- 남은 일: 실기기에서 정지 그림→스플래시 전환 때 크기·자리가 안 바뀌는지 확인.

##### HMM1101A01 · 이동 수단 혼합 판정 (2026-11-01)
- 남은 일: 버스 탄 날 원본 replay(버스 원본 필요), 실기기 혼합 판정 로그.
- 남은 일: 전체 기간 재계산(2026-11-08 구현) 실기기 시간·발열 확인.

##### RIG1102A02 · 재생 화랑이 크기 통일 (2026-11-02)
- 남은 일: 실기기에서 재생 중 화랑이 크기가 집 글리프·현재 위치와 같은지 확인. (확인 필요)

##### ICN1102A01 · 위치 아이콘 8종 (2026-11-02)
- 남은 일: 지도 위 장소 아이콘 표시 화면 확인.

##### HAT1102A01 · 집 화랑이 모자 (2026-11-02)
- 남은 일: 실기기에서 집 핀 화랑이 모자 표시·그루밍 때 안 잘림 확인.

##### CAT1102A02 · 이동 수단별 화랑이 장면 (2026-11-02)
- 남은 일: 실기기 재생에서 자동차·지하철·버스·비행기·배 장면이 수단대로 나오는지 확인.

##### WTH1102A01 · 집 날씨 그림·걷기/달리기 구분 (2026-11-02)
- 남은 일: 실기기에서 집 아이콘 날씨 그림과 재생 중 걷기·달리기 장면 확인.

##### WTH1102A02 · 눈꽃·풍속·녹화 메뉴 항목 (2026-11-02)
- 남은 일: 실기기에서 눈·바람 그림과 녹화 메뉴(등록 지점·속도 가변·지도 고르기) 확인.

##### PIN1102A01 · 화랑이·집 위 핀치 줌 (2026-11-02)
- 남은 일: 실기기에서 화랑이·집·Apple 지도 핀 위 두 손가락 핀치 확인.

##### PAW1102A03 · 자동차 출근 지하철 오판 (2026-11-02)
- 남은 일: 자동차로 출근한 날 실기기 재생에서 수단 자동차·발자국 표시, 저장된 지하철의 자동차 전환 확인.

##### SHT1102A01 · 하단 시트 끊김 (2026-11-02)
- 남은 일: ProMotion 실기기에서 `popup_*` 프레임 값·체감, 달력 재열기 번쩍임 확인.
- 남은 일: 부족하면 시트 수식어 정리, 나머지 시트 120Hz 요청 확대 여부 결정.

##### CNT1102A01 · 핸들 시각까지 카운터 자르기 (2026-11-02)
- 남은 일: 실기기에서 핸들을 옮길 때 걸음·거리·연봉 값이 그 시각까지로 바뀌는지 확인.

##### UIK1102A01 · 아이콘·메뉴·시트 다듬기 (2026-11-02)
- 남은 일: 실기기에서 발바닥·메모 시트·하루 카드 장면·데이터 보호 버튼·영어 층 표기 확인.

##### REV1102A01 · 코드 리뷰 남은 2건 (2026-11-02)
- 남은 일: 튜토리얼 뒤 '항상' 1회 요청(2026-11-08 구현) 실기기 확인.

##### WEB1103A01 · 회사 사이트 내용·화면 갱신 (2026-11-03)
- 남은 일: 미리보기 링크·이미지·개인 위치 점검 후 대표 승인 받아 실제 사이트 반영·읽기 확인. (확인 필요)

##### ARC1103A01 · 전체 구조 성능 개선 (2026-11-03)
- 남은 일: 실기기 시작·저장 수치 측정과 대표 확인.

##### ACC1102A01 · 액세서리 착용 화면 (2026-11-03)
- 남은 일: 실기기에서 일일 카드 스카프·리본과 메뉴 칸 높이 확인.

##### ALG1102A01 · 알고리즘 7영역 (2026-11-02)
- 남은 일: 실기기에서 자동 일시정지 뒤 위치 재시작 확인, 11-02 라벨 대표 확인.
- 남은 일: 나머지 원본 5개 재생, 임시 경로 도로 매칭, `SleepFusion` 일원화·옛 이동 경로 삭제.

##### SUB1103A01 · 지하철 탑승 중 자동차로 바뀜 (2026-11-03)
- 남은 일: 실기기 지하철 출근에서 탑승 도중 표시와 예상 경로 확인(SUB1102A01 이어받음).

##### HGT1103A01 · 층수 저장 시 높이 기준점 (2026-11-03)
- 남은 일: 실기기에서 등록 지점 안에서 층수 저장 후 기준점(수동) 저장 확인(ALT1102A01 이어받음).

##### STN1103A01 · 역 이름 언어 통일 (2026-11-03)
- 남은 일: 실기기에서 탑승 후보·경로 라벨 역 이름이 앱 언어로 통일되는지 확인.

##### CAT1103A01 · 식당에서 화랑이 동작 (2026-11-03)
- 남은 일: 등록 식당에서 화랑이가 식사 동작인지 실기기 확인.

##### HAT1103A01 · N서울타워 모자 모양 (2026-11-03)
- 남은 일: 실기기에서 타워 실루엣 모자 확인(ACC1102A01 N 글자 이어받음).

##### CAL1103A01 · 오늘 일정 제목 위 시간 (2026-11-03)
- 남은 일: 실기기에서 일정 제목 위 시작–끝 시각 표시 확인.

##### PLB1103A02 · 지하철 예상 경로 겹침 (2026-11-03)
- 남은 일: 실기기에서 GPS 있는 구간에는 예상 경로가 안 그려지는지 확인.

##### SEA1103A01 · 계절 지도 (2026-11-03)
- 남은 일: 실기기에서 날짜를 넘길 때 계절 색 변화 확인.

##### MAL1103A01 · 개발자에게 로그 메일 (2026-11-03)
- 남은 일: 실기기에서 메일 작성 화면 첨부와 zip 해제 확인.

##### HWK1103A01 · 대분류-상세 2단계 분류표 v5 (2026-11-03)
- 남은 일: 실기기에서 실제 회사 일정이 있는 날 회의로 나뉘는지와 메뉴 분류 화면 확인.

##### PLY1103A01 · 재생 집 점프·미확인 구간·지하철 방향 (2026-11-03)
- 남은 일: 아이폰 18에서 같은 날 재생으로 집 점프 없음·방향·하차(걷기 3분 시작 시각) 확인(PLB1103A01 이어받음).
- 남은 일: 미확인 구간이 직전 수단·균등 속도 발자국·속도별 흰색~진회색으로 나오는지 확인.

##### CTR1103A02 · 애플 지도 재생 중 카운터 흔들림·끊김 (2026-11-03)
- 남은 일: 숫자 폭 고정 등 수정함(2026-11-08). 기기 영상·프레임으로 확인.
- 남은 일: 애플 지도 일부 다운로드 요청은 타일 저장 금지 규칙과 충돌함을 대표에게 보고.

##### LOC1104A01 · GPS 끊김 때 마지막 위치 표시 (2026-11-04)
- 남은 일: 단위 시험 존재 확인, 실기기에서 GPS 끊겼을 때 화랑이 마지막 위치 표시 확인. (확인 필요)

##### TAX1104A01 · 행동 분류 정리와 새 장면 (2026-11-04)
- 남은 일: 장면 시트(KTX·설거지·멍때리기) 대표 확인, 옛 기록 표시·행동 분류 추가에서 고르기 확인. (확인 필요)

##### GRW1104A01 · 집 성장 도감·패션쇼·하루 요약 집 아이콘 (2026-11-04)
- 남은 일: 화면에서 도감·패션쇼·하루 요약 집 아이콘 확인(SUM1103A01 이어받음). (확인 필요)

##### CAL1104A01 · 메뉴 캘린더 연결·애플 로고 (2026-11-04)
- 남은 일: 메뉴 연결의 캘린더 항목·애플 캘린더 로고 화면 확인. (확인 필요)

##### UIF1104A01 · 달 이동 계절 테마·요일 아이콘 삭제·길게 눌러 메모 (2026-11-04)
- 남은 일: 달 이동 시 계절 테마, 지도 길게 눌러 메모 추가 화면 확인. (확인 필요)

##### PLY1104A02 · 재생 사진 팝업·메모 타자·전체 경로 줌 (2026-11-04)
- 남은 일: 실기기 재생에서 사진 팝업·메모 타자 효과·줌 변화 확인.

##### CHR1104A01 · 고양이 고르기·주간 명언 (2026-11-04)
- 남은 일: 화면에서 걷는 캐릭터·이름·주간 명언과 지도에 고른 고양이 표시 확인(CHR1103A01 이어받음).

##### WGP1103A01 · 홈 화면 위젯 새 자세 (2026-11-03)
- 남은 일: 실기기 홈 화면 위젯에서 자세 그림 표시 확인.

##### GOO1104A01 · 구글 로그인 앱 이름 (2026-11-04)
- 2026-11-08 구글이 `calendar.readonly` 데이터 액세스 인증을 승인했다(대표가 받은 메일). 남은 일: 대표 기기에서 경고 없이 연결되는지 확인.

##### ICN1104A01 · 지도 홈 아이콘 입체감 (2026-11-04)
- 남은 일: 야간·계절 테마에서 날씨 칩·미확인·일정·메모 아이콘 화면 확인(THM1101A01 이어받음).
- 남은 일: 실기기 재생 체감 확인(대표).

##### NLE1103A04 · 클립 편집 수동 기록 중복 저장 (2026-11-03)
- 남은 일: 실기기에서 기존 중복이 지워지고 다시 저장해도 늘지 않는지 확인.

##### NLE1104A02 · 클립 편집 장소 줄 등록 지점·이동 중심 (2026-11-04)
- 남은 일: 실기기 실제 기록에서 미등록 장소 지도 이름과 「A → B」 이동 칸 확인.

##### CAL1104A02 · 구글 캘린더 연결 후 일정 수신 (2026-11-04)
- 남은 일: 대표 기기에서 구글 일정이 실제로 들어오는지 확인(시연 영상 촬영됨, 정상이면 삭제) (확인 필요)

##### PRV1104A02 · 구글 인증 전 일정 데이터 처리 (2026-11-04)
- 남은 일: 기기에서 구글 연결 해제·전체 삭제 시 일정 근거 삭제·연결 해제 확인.

##### TFB1104B06 · 외부 베타 테스터 수신 확인
- 남은 일: 지인이 공개 링크로 최신 외부 빌드(282)를 실제 설치하는지 확인. 링크 주소는 저장소에 적지 않는다. (확인 필요)

##### MLG1105A01 · 앱 언어 변경 시 오픈맵 글자 갱신
- 남은 일: 기기에서 메뉴로 언어를 바꿔 지도 글자가 바로 바뀌는지 확인.

##### FRT1105A02 · 튜토리얼 설명 그림·권한 표시
- 남은 일: 실기기에서 설명 애니메이션·권한 표시·하루 카드 시각 단계 확인.

##### RNG1105A01 · 등록 지점 반경 메뉴(오픈맵)
- 남은 일: 식당 시트의 반경 편집기·오픈맵 범위 지도를 기기에서 확인. (같은 ID가 사진 링 항목에도 쓰임)

##### MTG1105A01 · 회의 시간 고양이 동작과 빗금 무늬
- 남은 일: 회의 일정 중 고양이 회의 장면과 시간 막대 빗금을 화면에서 확인.

##### REC1105A01 · 녹화 화면 기간·날짜·BGM 선택
- 남은 일: 녹화 옵션 화면의 기간·날짜·음악 선택과 실기기 렌더링 확인.

##### CAT1105A01 · 행동 분류 상세 접기·펼치기
- 남은 일: 메뉴 행동 분류에서 화살표 펼침·기본 접힘 화면 확인. (확인 필요)

##### NLE1105A01 · 클립 편집 상세 활동 칸
- 남은 일: 기기에서 상세 활동 고르기·옮기기·자르기·지우기 저장 결과 확인.

##### MEM1105A01 · 메모 다듬기 강화·키보드 숨기기
- 남은 일: Apple Intelligence 켜진 기기에서 다듬기 결과와 키보드 숨기기 단추 확인.

##### MEA1105A01 · 등록 식당 체류를 식사로 판정
- 남은 일: 다음 등록 식당 식사가 실기기에서 식사로 나오는지 확인.

##### REC1105A02 · 화면 녹화에 고른 음악 넣기
- 남은 일: 실기기로 녹화해 저장된 영상에 고른 음악이 들어가는지 확인.

##### WCH1105A01 · Watch 앱 개선과 TestFlight 포함
- 남은 일: 실제 Watch에서 화면·동기화·하루 착용 수집·배터리, 튜토리얼 설치 안내·메뉴 설치 버튼 확인.
- 시계 페이스 위젯 문제는 WCH1106A01에서 이어 본다.

##### PHO1105A01 · 지도 사진 반달 넘겨 보기
- 남은 일: 지도 사진 핀 → 반달 넘기기 → 전체 화면을 실제 사진으로 확인.

##### CLP1105A01 · 클립 편집 날짜와 장소 우선 대분류
- 남은 일: 실기기 클립 편집 화면 확인.

##### PIN1105A01 · 등록 지점 위치 핀 지정
- 남은 일: 실기기에서 핀으로 위치를 옮겨 저장되는지, 메뉴 시트 화면 확인.

##### TUT1105A01 · 새 기기 튜토리얼 멈춤
- 남은 일: Watch 페어링된 새 기기에서 튜토리얼을 끝까지 진행해 권한 요청이 막히지 않는지 확인.

##### RFA1105A02 · 센서 갱신 계산을 주 스레드 밖으로
- 남은 일: 실기기 끊김 측정.

##### BDG1105A01 · 사이드바 메모·일정 표식 위치 (2026-11-05)
- 남은 일: 날씨 칩 끈 상태에서 표식이 막대를 가리지 않는지 화면 확인.

##### PRM1105A01 · 실시간 현황 권한 목록 (2026-11-05)
- 남은 일: 튜토리얼·메뉴 권한 목록 끝 실시간 현황 칸과 설정 열기 확인. (확인 필요)

##### CAT1105A02 · 사용자 행동분류 수정·삭제 (2026-11-05)
- 남은 일: 연필 단추 수정·삭제 화면 확인.

##### VID1105A02 · Apple 지도 스타일 여러 날 영상, 저장 기간 표시 (2026-11-05)
- 남은 일: Apple 지도 스타일에서 여러 날 영상이 시작·저장되는지, 저장 기간 안내 확인.

##### MNU1105A02 · 권한 모두 허용, 안개 탐험 드롭다운, 센서 주기 배터리 (2026-11-05)
- 남은 일: 모두 허용의 실제 요청 순서·거부 시 설정 열기, 안개 드롭다운·배터리 칸 화면 확인.

##### SAL1105A01 · 연봉·시급·용돈 탭과 금액 연동 (2026-11-05)
- 남은 일: 세 탭 입력·회색 환산 값·카운터 반영 화면 확인.

##### CAL1105A02 · 달력 활동 칼로리, 몸무게 권한 (2026-11-05)
- 남은 일: Watch 있는 기기·없는 기기에서 활동 칼로리 값과 몸무게 권한 창 확인.

##### PNC1105A02 · 화랑이 주변 좌우 핀치 (2026-11-05)
- 남은 일: 띠에서 시작한 지도 이동·손잡이 드래그·미확인 표시 탭 재확인.
- 남은 일: 대표 기기에서 화랑이 주변 좌우 핀치 확인.

##### GPS1105A01 · 머문 자리 30m 감시 구역 (2026-11-05)
- 남은 일: 같은 동선에서 `sensor_stay_region_armed`·`sensor_location_resumed` 로그로 실제 깨어남 거리·시간 확인.
- 남은 일: 11-04 11:06–15:36 위치 표본 공백 원인 찾기 (확인 필요).

##### TRN1105A01 · 지하철 탑승 중 표시 유지 (2026-11-05)
- 남은 일: 실제 지하철 탑승에서 자동차로 바뀌지 않는지 확인.

##### VID1105A04 · 일주일 영상 생성 시간 (2026-11-05)
- 남은 일: 기기 로그 `playback_video_render`의 `avg_frame_ms`와 지도 빈 칸 확인(VID1105A01 이어받음).

##### WCH1106A01 · Watch 반복 충돌, 시계 페이스 위젯 없음 (2026-11-06)
- 남은 일: 284 이후 Watch 충돌 기록이 더 생기지 않는지 확인.
- 남은 일: Watch를 Mac에 연결해 `chronod`·WidgetKit 로그와 충돌·Jetsam 기록을 받아 위젯 갤러리 미등록 원인 찾기.

##### HLT1106A01 · 새 설치는 설치 시각부터 건강 기록 (2026-11-06)
- 남은 일: 새 설치 기기에서 설치 전 건강 기록이 안 들어오는지, 기존 기기 기록이 그대로인지 확인.

### FLT1119A01 확장 · 공유 글을 일정으로(카카오톡 공유·문자 단축어) (2026-11-20, 대표 요청, 시뮬레이터 iPhone 17)
- 항공 알림이 아닌 공유 글: 기기 안 파서로 날짜·시각을 읽으면 일정(여행 기간이면 여행 일정), 못 읽으면 AI 연결이 켜졌을 때 `notification_review`로 AI에 맡기고, 없으면 메모. 단축어 동작 「글을 일정으로 넣기」 추가(문자는 메시지 앱에 공유 메뉴가 없어 단축어 자동화로).
- 표적 `ShareScheduleParserTests`·`FlightShareTests`·`FlightIngestTests` 35건 통과(`build/validation/FLT1119A01/sc2.xcresult`). 구조 점검·경계·`check.py` 통과(새 문구 8개 12개 언어).
- 앱 전체 `-only-testing:TaptionPlanTests` 3,260건 중 통과 3,233·실패 1·건너뜀 26(`full5.xcresult`). 실패는 `SensorDayStoreTests.testThirtyDayAppColdAndWarmLoadP95StaysInteractive` 시간 한도 시험으로, 맥 부하 평균 178(다른 세션 렌더 동시 실행)에서 단독 재실행도 실패. 이번 변경과 무관한 파일이며 부하가 낮을 때 다시 돌려야 한다.
- 확인 안 한 것: 실제 카카오톡 공유 시트, 단축어 자동화 실행, AI가 맡은 글을 일정으로 만드는지(서버·AI 쪽 실제 왕복).

### FLT1119A01 · 여행 모드 항공편 조회·다구간 환승·알림 파서 (2026-11-20, 비야 지시서 20261119-2330)
- 원인: 여행 계획에서 항공편 시간을 사람이 직접 적어야 하고, 항공사 알림(알림톡·SMS)이 와도 앱이 읽지 못한다. `FlightTimeMath`는 앱에 연결되지 않았고 `TravelAirports`는 시간대가 없다.
- 해결(커밋 순서): ① `FlightAirportCatalog`(공항 좌표·IANA 시간대·이름)·`FlightItinerary`(Leg·환승·도착 역산) ② `server/trip-relay` `/flights/schedule`·`/flights/status`(공공데이터, 캐시·일 호출 예산, 키 없으면 503) ③ 앱 조회 클라이언트·`FlightPickerSheet`·`TravelTripItem` 선택 필드 ④ `FlightAlertParser`·`FlightAlertMerge`(7유형, 병합 키)·`FlightIntents`·붙여넣기 ⑤ 지구본·지도 다구간 항로·당일 배너·로컬 알림·`TravelPrepItem` 준비물 카드 ⑥ 공유 확장 타깃(대표에게 먼저 알림).
- 경계: 0원(유료 API·가격·예약 없음), 예약번호·이름·전화번호는 기기 안에만(서버·AI·분석·로그로 보내지 않음), 파서는 읽기만 하고 모호하면 확인 팝업, 계획표 열 12종 불변, `FlightTimeMath`·`GreatCircle` 재사용.
- 검증 기준: `TaptionRouteEngine` 파서 7유형·병합·환승·역산·시간대 시험, 저장 호환(선택 필드 nil이면 예전 바이트), `npm test`(실행 수·실패 수 실측), 앱 Debug 빌드·`TaptionPlanTests` 전체, 구조 점검, 번역 12개 언어.
- 상태: 1~5단계 끝(2026-11-20, `## 검증 기록` FLT1119A01). 미착수: 6단계 공유 확장, 화랑이 말풍선, 지구본 환승 공항 점. 배포(`wrangler secret put ICN_API_KEY`·`KAC_API_KEY`, `wrangler deploy`)·공공데이터 키 발급은 대표 몫. 상류 응답 칸 이름은 문서로 확인하지 못해 후보 이름으로 읽으니, 키를 받은 뒤 `server/trip-relay/scripts/flights-probe.mjs`로 먼저 확인한다.

## 실기기 확인 목록

기기에서 손으로 봐야 끝나는 항목입니다. 결과 칸에 ○(됨) / ✕(안 됨, 한 줄 설명)와 날짜를 적고, 같은 내용을 `## 검증 기록`의 그 ID 절에도 남깁니다. 빌드·설치만으로 ○를 적지 않습니다. 기기 잠금(`/tmp/bokki-device-<UDID>.lock`)은 AGENTS.md 「실기기」를 따릅니다.

### 아이폰 18 Pro Max (대표가 고른 확인, Apple Intelligence가 필요한 것)

대표의 일상폰이자 BOKKI Cam 시험용입니다. 대표가 이 기기를 고른 확인만 여기에 둡니다(2026-11-18 PCC·통행료·FUL 점검표는 대표가 고름).

| ID | 할 일(손 순서) | 기대 결과 | 결과 |
| --- | --- | --- | --- |
| FUL1118A01 1~6 홈 | TestFlight 최신 빌드에서 점검표 `build/validation/FUL1118A01/checklist.md`의 홈 1~6(집 그림·화랑이, 메뉴 › 표시 줄 가장자리 누르기, 할 일 판 탭 줄, 기록 없는 지난 날 띠, 날짜 배지 → 달력, 메뉴 찾기 칸 「가계부」) | 점검표 각 줄의 문장대로 | |
| FUL1118A01 7~9 가계부 | 가계부 시트 열고 닫고 다시 열기, 「…」 메뉴 → 공유, 메뉴 › 설정 「내 데이터」 줄 | 끊김 없이 열림, 공유 시트가 뜸, 줄이 보이고 들어가짐 | |
| FUL1118A01 10~14 여행 | 일상 ↔ 여행 전환, 해외 일정 시간대·오늘 카드, 캘린더 고정 일정이 있는 곳을 다른 날 칩으로 끌기 → [옮기기], 겹친 날 「동선 정리」, 일정 편집 ⋯ 단추 아래 누르기 | 원이 퍼지고 오므라듦·테두리 고름, 여행지 시간대·전날 숙소를 「지금」으로 안 잡음, 「캘린더 일정 n개도 함께 옮길까요?」 뒤 캘린더 앱 일정은 그대로, 「겹친 일정이 있어 그 구간은 그대로 둡니다」, 메뉴가 열림 | |
| FUL1118A01 15~17 Watch·위젯·Live Activity | 아이폰에서 상태 바꾸기 → Watch 보기, 잠금 화면 Live Activity 멈추기, 기기 잠그기 | Watch로 넘어감(페이스·백그라운드), 앱을 열지 않고 멈춤·막대가 자람, 위젯·Live Activity 개인 내용이 숨음 | |
| PCC1118A01·CRV1118A01 ① | 메모에 「낼 친구랑 점심 먹엇음 넘 맛잇었고 담에 또 가기로 햇다」 입력 → AI 다듬기 | 기기 모델로 고쳐지고 되돌리기가 됨 | |
| PCC1118A01·CRV1118A01 ② | 짧은 좌표 메모 「약속 장소 12.3456, 123.4567 근처에서 3시에 만나기」 다듬기, 이어서 좌표가 든 1,500자 넘는 메모 다듬기 | 짧은 것은 기기에서 다듬어지고 중계로 안 감. 긴 것은 「위치 좌표가 든 글은 기기 밖으로 보내지 않아요.」 | |
| PCC1118A01·CRV1118A01 ③ | 연결된 AI가 있는 상태에서 1,500자 넘는 메모 다듬기 → 저장 | 「저장하면 연결된 AI에게 맡겨요…」가 뜸. 저장은 1,000자 상한으로 실패(지금 동작, CRV1118A01 후속 ① 대표 결정 대기) | |
| PCC1118A01·CRV1118A01 ④ | PCC 임시 켬 판(`build/validation/CRV1118A01/app-pcc-on`)을 설치해 메모 다듬기 | entitlement 없이도 멈추지 않고 기기 모델이나 중계로 넘어감 | |
| AIM1102A01·MEM1105A01·MEM1110A02·AIT1018A01 | Apple Intelligence 켠 상태로 메모 다듬기·계획 제목 추천 | 다듬기 결과·원문 되돌리기·키보드 숨기기 단추, 추천 칩이 쓸 만함 | |

### 아이폰 11 Pro (BOKKI Plan 시험 기본)

설치·실행은 `xcrun devicectl`로 합니다. 아이폰 11은 Apple Intelligence를 지원하지 않습니다.

| ID | 할 일(손 순서) | 기대 결과 | 결과 |
| --- | --- | --- | --- |
| AIG1122A01 Step 4 | 상단 돋보기 → 「주차」처럼 단어 입력 → 내 일정·내 이동 이력·내 메모·내 가계부(합계) 칸과 지도 결과가 함께 뜨는지, 줄을 누르면 그날로 옮기는지(가계부는 가계부도 열림) → 「지난달 주차비 얼마 썼지?」 입력 → [AI에게 물어보기]가 맨 위 → 누르면 미니 채팅이 바로 보냄 → 처음이면 동의 화면(학습은 기본 꺼짐), 「기기 안에서만 쓰기」 고르면 메모로 저장 칩과 [서버 AI 켜기] → 비행기 모드에서 말하기 → 「기기에 맡겨 두었어요」 → 연결 뒤 미니 채팅을 다시 열면 이어서 처리 | 단어 찾기는 서버·쿼터를 쓰지 않고, 문장 질문만 서버로 간다. 동의 전에는 아무것도 보내지 않는다 | |
| AIG1122A01 Step 3 | 하단 바 순서가 메뉴·달력·위치·AI·집·재생·녹화인지 → AI 탭(미니 채팅이 낮게 뜨고 바로 듣는지, 뒤 지도가 움직이는지) → 「아까 거기 주차비 2천 원」 말하고 1.3초 멈추기 → 확인 칩 [적용]/[수정]/[취소] → 위로 끌어 크게 → AI 길게 누르기(메모 편집기) → ✏️ 직접 쓰기·가계부 칩 → 서버 배포 전에는 「메모로 저장」으로 내려가는지 | 말이 멈추면 저절로 보내지고, 확신이 낮으면 칩으로 묻는다. 메모 단추가 없어도 메모를 쓸 수 있다 | |
| AI1121A01 | 서버 배포 뒤 메모 패널 › AI › 「AI와 대화로 계획하기」 → 「내일 3시 치과, 점심 12000원 썼어」 입력(마이크로도 한 번) → 제안 두 개 확인 → 「반영」 → 「AI가 한 일」에서 하나 되돌리기 | 일정·가계부가 반영되고 되돌리기가 된다. 반영 전에는 아무것도 안 바뀐다 | |
| FLT1120A01 | 여행 화면 › 항공편 추가 › 항공편 찾기: 출발 GMP·도착 CJU로 고르고 날짜 스트립에서 날짜 선택, 결과 한 줄 누름. ⇄로 맞바꿈. 인천↔도쿄처럼 국제선으로 바꿈 | 조건을 바꾸면 자동으로 조회되고 국내선은 출발·도착 시각과 소요·직항이 보임. 한 줄을 누르면 카드가 생기고 시트가 닫힘. 서버가 아직 새 경로를 배포하지 않았거나 키가 없으면 안내 문구와 직접 넣기가 보임 | |
| PHG1120A01 | 데이터 보호 › 「포스트호그 로그 업로드」 카드에서 로그 업로드 1회, 어제·오늘 원본 업로드 1회(처음엔 동의 확인), 비행기 모드에서 눌러 실패 뒤 해제하고 재시도 | PostHog Events에서 `app = bokki-plan`·`source = diagnostics`/`sensor_raw` 이벤트가 보이고 가장 큰 이벤트가 1MB 미만. 실패 때 사유와 재시도가 보이고 성공분은 건너뜀. 키가 없으면 두 버튼이 꺼지고 「PostHog 키가 설정되지 않았습니다」 | |
| RTA1120A01 | 여행 화면을 연 채 AI가 항공편 구간을 보냄(3초 모드 3회·1초 모드 3회). 앱을 백그라운드로 1분 둠. 편집 시트를 연 채 명령을 보냄. 비행기 모드 30초 | 구간이 3초 모드 보통 3~4초·최대 6초, 1초 모드 1~2초 안에 줄로 나타남. 백그라운드 1분간 확인 요청 0건. 편집 중에는 반영이 미뤄지고 닫으면 반영됨. 한 줄 「AI 연결을 확인하지 못했어요」가 뜨고 해제하면 사라짐 | |
| BUB1120A01 | 오늘 event 말풍선이 있는 상태에서 앱을 완전히 종료했다가 켬. 말풍선을 누름. 앱을 백그라운드로 보냈다 돌아옴 | event 문구가 먼저 보이고 약 10초 뒤(누르면 곧바로) 그 시각의 시간대 문구(없으면 기본 풀)로 바뀜. 백그라운드 복귀 뒤엔 다시 event부터 | |
| MUS1120A01 | 메인 메뉴 → 연결 → AI 연결 → Muse: 권한(읽기 전용)·기간 고르고 「Muse 연결 키 만들기」(「받기」 단추는 없어야 함) → 복사된 안내를 Muse 채팅(웹 또는 앱)에 붙여 넣고 맞춤 커넥터 생성 요청 → Muse가 묻는 보안 입력창에 연결 키 입력 → 「오늘 기록 읽어 줘」 | 목록에 Muse(무료)가 Cue 뒤에 보이고, Muse가 커넥터를 만들어 오늘 기록을 읽어 답하며 앱 상태가 「연결됨」. Muse가 키를 채팅 본문으로 받으려 하거나 안내와 다르게 동작하면 기록 | |
| KEY1120A01 | AI 연결 → Cue(또는 Muse·피클) → 「단계별 연결」 1단계에서 「기록 수정 허용」·「사용 기간」 고르고 키 만들기 → 다음 단계로 복사 → 단계 카드 「이전」으로 1단계로 돌아가 다시 키 만들기 | 권한·기간 칸이 1단계 카드 안에만 있고 아래 메뉴에 「권한과 기간」·「새 키로 다시 만들기」가 없음. 다시 만들면 옛 키가 끊기고 새 키가 복사됨(「연결 키 관리」에서 확인). 직접 등록 안내 글에 「위에서 권한·기간을 고르고」가 남아 있지 않음 | |
| MUS1120A03 | AI 연결 → Muse → 단계 1~4를 따라 키 만들기 → Muse 채팅에 붙여 넣기 → 보안 입력에 키 넣기 → 연결 확인. 이때 아래 화면을 찍어 대표가 넘김: ① 앱 1단계(키 만들기, 키 값이 보이지 않게) ② Muse 채팅에 안내를 붙여 넣은 화면 ③ Muse 보안 키 입력 화면(키 가림) ④ Muse가 연결됐다고 알리는 메시지 | 복사된 글에 키가 없고 /mcp/키 주소가 없음. Muse가 커넥터를 만들고 보안 입력을 띄우며 읽기 시험 뒤 연결됐다고 답함. 안내와 다르게 동작하면 기록 | |
| MUS1120A04 | AI 연결 → Muse → 5단계를 따라 키 만들기 → 설정 안내 복사 → Muse 채팅에 붙여 넣기 → 보안 입력에 키 → 연결 확인. 이때 찍어 넘김: ① 앱 1단계(키 값 안 보이게) ② 앱 2단계(설정 안내 복사) ③ Muse 채팅에 안내를 붙여 넣은 화면 ④ Muse 보안 키 입력 화면(키 가림) ⑤ Muse 연결 완료 메시지 | 복사된 글에 키 값이 없고 `<connection key>` 자리만 있음, 읽기 키면 쓰기 도구 안내 없음. Muse가 보안 입력을 띄우고 연결 시험 뒤 연결됐다고 답함 | |
| CTR1120A01 | 시간 사이드바(날씨 칸)를 켠 채 하단 「집」·「현재 위치」 누르기 | 집·화랑이가 사이드바 왼쪽 남은 지도의 가로 가운데에 옴(화면 정가운데보다 왼쪽) | |
| FLT1119A01 | 여행 모드 하단 「항공편 찾기」: 서버 키 배포 전이면 조회 실패 안내만 나오고 「직접 넣기」로 이어지는지, 직접 넣기로 출국편(인천 → 방콕 09:05) 넣기 | 오류 화면 없이 일정 칸이 생기고 도착은 방콕 현지 시각, 지도에 도착 공항 핀 | |
| FLT1119A01 | 단축어 자동화 「메시지를 받을 때」에 「항공 알림 넣기」를 걸고 가짜 문자(`FlightAlertParserTests`의 예약번호 안내·여정 두 통) 받기 | 두 통이 한 카드(출국)로 합쳐지고 귀국 카드가 생기며 같은 문자를 다시 받아도 중복 없음 | |
| FLT1119A01 | 단축어 「알림 › 앱 푸시」 자동화에서 카카오톡 알림톡을 대상으로 잡을 수 있는지 | 가능·불가를 사실대로 기록(불가면 복사·붙여넣기만 남김) | |
| FLT1119A01 | 알림톡 복사 → 「항공편 찾기」 시트 「항공사 알림 붙여넣기」 단추 | 카드에 붙고 홈 위쪽에 결과 안내, 후보가 둘이면 어느 카드인지 묻는 창 | |
| FLT1119A01 | 공유 확장: 카카오톡·메시지에서 가짜 항공 알림 글을 공유 시트 「BOKKI Plan에 넣기」로 보낸 뒤 앱 열기, `.pkpass` 파일을 파일 앱에서 공유 | 확장이 뜨고 「넣었어요」 뒤 앱을 열면 카드에 붙음(탑승권은 편명·공항·시각만), 읽지 못한 글은 안내 | |
| FLT1119A01 | 공유 글 → 일정: 카카오톡에서 「내일 오후 3시 강남역 미팅」 메시지를 꾹 눌러 공유 → BOKKI Plan, 날짜 없는 글도 한 번, 단축어 「글을 일정으로 넣기」를 문자 자동화에 연결 | 시각이 있으면 일정에 들어가고, 없으면 AI 연결 시 「메모 › AI」에 맡겨짐, 연결이 없으면 메모 | |
| FLT1119A01 | 여행 모드 지구본·지도에서 다구간 항로 | 도착 공항 핀끼리 대권 선으로 이어지고 지구 뒤쪽은 숨음(환승 공항 작은 점은 미구현) | |
| FLT1119A01 | 출발 전날 저녁 8시·4시간 전 알림, 출발 당일 여행 모드 하단 배너 | 알림이 오고 배너에 지연·터미널·탑승구·수하물과 「정기 스케줄 기준/실시간」 | |
| FLT1119A01 | 하단 「준비물」: eSIM·숙소·면세 가짜 알림 붙여넣기 | 준비물 목록에 카드가 쌓이고 링크 열기·완료 표시, 숙소 접수 → 확정은 같은 카드 | |
| TVM1117A02 | 여행 화면을 위아래로 스크롤하고 재생 헤드를 끌기, 지도 접기·손잡이 막대·확대·축소 단추의 그림 바깥(넓힌 자리) 누르기 | 끊김이 체감되지 않음, 넓힌 자리를 눌러도 동작함 | |
| TBH1116A01 | 여행 화면 단추 줄과 머리 둥근 단추 보기 | 높이가 44·40·32 세 가지로 맞고 테두리가 고름 | |
| STY1116A01 | 일상 ↔ 여행 전환, 공유 초대 링크로 앱 열기, 시트가 떠 있을 때 전환 단추 누르기, 설정 › 동작 줄이기 켜고 열기 | 원 전환, 저절로 열릴 때도 자연스러움, 시트 위에서도 깨지지 않음, 동작 줄이기면 페이드 | |
| HUX1116A02 | 돋보기·여행·여권 돌아가기·사이드바 화살표·시간선 +/− 그림 바깥 누르기, 여행 단추 아래 이름, 기록 없는 지난 날·권한 꺼짐 띠 | 누르는 자리가 넓음, 「일상」/「여행」 이름, 띠가 뜨고 닫으면 그날은 안 뜸 | |
| HUX1116A03 | 달력에서 날짜 누르기, 메뉴 › 표시 › 사이드바 「날짜 줄 늘 펼치기」 켜고 배지 누르기 | 시트가 42%로 내려가고 지도가 그날 경로, 줄 맨 앞 「오늘」 칸 | |
| HUX1116A04 | 할 일 판 탭 줄 보기 | 고른 탭만 이름, 나머지 그림 + 개수 점(99+) | |
| HUX1116A05 | 메뉴 › 「홈 사용법」, 새로 설치해 세 번 실행, ₩ 줄 ＋, 메뉴 찾기 칸, 시트 여는 메뉴 줄 | 손짓 8개 한 장, 길잡이 띠 3번만, 바로 지출 입력, 찾기·최근 3줄, 메뉴가 먼저 닫힘 | |
| HUX1116A06 | 메뉴 › 표시 「하루 요약 띠 (시험)」 켜기 | 「머문 곳 N · N걸음 · ₩」 한 줄, 누르면 하루 요약, 사진링 펼친 동안 숨김 | |
| PRF1116A02·PRF1117A02 | 홈 집 그림·시간 막대를 보며 지도 끌기, 날짜 바꾸기 | 집 그림·유리 면이 전과 같아 보임, 끊김 체감 없음 | |
| TSH1114A26·LOC1116S01 | 아이폰 11과 다른 기기 한 대로 같은 여행 공유 → 함께 고치기·가계부·공지 확인, 동행 위치 켜기·끄기 | 두 기기에 바로 반영, 잠금 표시, 공지 확인 수, 위치가 여행 기간에만·끄면 멈춤 | |
| TVX1116A01·TVY1116B01·TVZ1116C01 | 여행 카드 한 번 탭, ⋯ 메뉴, 순서 편집, + 메뉴 「AI로 만들기」, 날짜 보드로 일정 옮기기, 여행 중 오늘 카드 | 바로 여행 화면, 메뉴 항목대로 동작, 그날 것만 옮겨짐, 지금·다음이 맞음 | |
| KMP1114A04 | 카카오 지도로 바꾸고 끌기·확대·현재 위치·재생, 지도 한 번 누르기 | 핀·화랑이·말풍선·사진·발자국·날씨가 다른 지도와 같은 자리에 붙어 다님, 진단 `kakao_map_projection_check` 남음 | |
| BGM1115A01 | 영상 재생 음악 10곡 듣기 | 반복 이음이 어색하지 않고 가사가 섞이지 않음 | |
| SCG1115A01·UIF1115A01·ASM1115A01 | 단축어 추가 안내 1쪽·2쪽·마지막 쪽, AI가 할 수 있는 일·AI가 한 일·AI 규칙·받은 문자 화면, AI 연결 화면·데이터 보호 맨 아래 | 하단 단추 모양이 같음, 글자 크기·굵기가 다른 설정 목록과 같음, 빠진 구역 없음·「AI 서버 기록 모두 지우기」 있음 | |
| INB1114A01 | 할 일 판 「내역」·「AI」 탭에서 날짜 바꾸기 | 그날 받은 글·그날 맡긴 일과 AI가 한 일만 | |
| AI 연결 왕복 | 연결된 AI(Claude·ChatGPT·Cue·피클)로 질문·승인 요청·명령 몇 개(받은 문자 고르기, 여행 일정 더하기, 공유 수준 낮추기)·「AI가 한 일」 되돌리기·「AI가 정리한 N건」 배너·결제 문자 → AI 규칙 → 스스로 읽기 → 「AI 규칙」 끄기 | 앱 안 띠·iOS 알림이 뜨고 답이 AI에 감, 명령이 반영·되돌려짐, 규칙이 적용·꺼짐. 대상 ID는 `## 남은 작업` AI·PCC의 「AI 연결 실기기 왕복」 줄 | |
| PVR1114A13·ARC1114A14·ARN1114A17·PLB1114A18 | 메뉴 › 앱 「계획과 실제」, 일정에 장소 넣고 앱을 끈 채 그 장소 도착, 앱이 켜진 채 도착 | 막대·뱃지·지도, 「남은 일정 AI로 재조정」이 AI 일로, 도착 알림 → 누르면 카드, 상단 카드 | |
| 가계부·결제 | LDN1114A20·PAS1113A01·TRF1113A01·OCR1112A01·RPA1114A01·RPO1114A01·OCB1114A01·OCF1114A01·DUP1114A01·INT1114A01·PIX1114A01·HLT1114A01·SMS1114A01·INY1114A01·SGI1114A01·LGP1113A01·NTF1112A01·LED1111A02 — 가계부 열기, 실제 결제 문자·알림, 영수증 사진, 받은 문자 화면 | 오늘이 맨 위, 앱별 알림 판정, 「OCR」「AI」 표시, 같은 결제 한 건, 「내부」 고르기, 의료 분류, 스크롤 끊김 없음(각 상세 절의 검증 기준) | |
| 여행 | TFM1114A01·TPB1114A01·WPS1114A01·WPA1114A01·TFP1114A01·TFP1113A01·PSN1114A01·PHX1114A01·PHS1114A01·GPH1114A11·TRP1110A09·TVV1113A01·TVU1113A01·TVQ1112A01·TVD1112A01·TVC1112A01·TVB1112A01·TVP1112A01·TVS1112A01·TVR1112A01·TVW1112A01·TVX1112A01·TVY1112A01·TVZ1112A01·TVA1113A01 — 지구본·여행 카드·계획표·코스·지도 | 각 상세 절의 「남음」 문장대로(카드 누르자마자 단추가 바뀜, 깃발이 공항에, 사진이 뜸 등) | |
| 홈·지도 | TDW1114A01·TDC1114A01·TDB1114A01·TDP1113A01·MDF1114A01·MCR1114A01·WTH1114A01·GPV1114A01·HLV1113A01·PLR1112A01·RDL1114A01·RDQ1114A01·RDF1114A01·VEC1111A01·UIR1111A01 — 할 일 판, 지도 스타일 메뉴, 과거 재생 집 날씨, GPS 로그 보내기, 집 레벨, 버스 번호·노선 표시 | 각 상세 절의 「남음」 문장대로 | |

#### 2026-11-11 이전 목록 (temp.md 「대표 실기기 확인」을 그대로 옮김)

할 일과 기대 결과가 한 문장(「…되는지」)으로 적혀 있습니다. 「대표 기기」는 지금 규칙으로 아이폰 11 Pro입니다.

| ID | 확인할 것(할 일 → 기대 결과) | 결과 |
| --- | --- | --- |
| LRV1111A01·LCN1111A01·LIN1111A01 | 가게 이름을 못 읽은 결제 문자가 메모 › 지출 위 「확인 필요」 띠에 모이고 넣기·버리기가 되는지, 취소 문자가 원래 결제를 「취소됨」으로 표시하고 합계에서 빠지는지, 「급여」 입금이 수입으로 들어오는지, 가계부 메뉴 「내 계좌 이름」에 등록한 계좌로 가는 이체가 안 들어가는지 | |
| RTC1111A01·LPR1111A01 | 「백자」 지도에서 내 경로가 테라코타로 보이는지(다른 지도는 청록 그대로), 앱을 열 때 질문에서 「나중에 확인」을 누르면 그날은 안 뜨고 위쪽 단추 줄의 돋보기 오른쪽 「확인할 것」 단추로 다시 열리는지 | |
| PLN1111A01 2단계 | ① 메뉴 › 설정 › 데이터 보호 「GPS 로그」에서 기간을 골라 GPX를 만들고 다른 지도 앱에서 열리는지 ② 지도 모양 「백자」가 낮에 어떻게 보이는지(시뮬레이터는 밤 화면만 봄) ③ 결제 문자의 가게·카드 이름(롯데마트·하나로마트 등), 승인거절·카드대금이 안 들어가는지 ④ 메모 「라멘 1200엔」이 엔화로 ⑤ 비밀번호 카드의 「잊으면 백업을 열 수 없어요」, 미확인 한꺼번에 창의 큰 칩, 여행 JSON 오류의 경고색 | |
| TOL1111A01 | 통행료를 넣은 자동차 길을 되돌아오면(회사→집) 도착 뒤 10분쯤 지나 앱을 열 때 「…통행료 (퇴근)」이 같은 금액으로 들어오는지(오늘 저녁 것도 앱을 열면 들어와야 함) | |
| SCA1111A01·BAR1111A01 | 단축어 안내의 「단축어 앱 열기」·「「원」 복사」 단추, 하단 메뉴 회색 테두리 | |
| SHL1111A01 | 기기 언어를 영어·일본어 등으로 바꾸면 단축어 앱에서 BOKKI Plan 동작 이름·설명이 그 언어로 보이는지(Siri 호출 문장은 아직 한국어) | |
| TRP1110A01 재생 | AI로 가져온 여행의 미래 날짜를 고르고 재생하면 화랑이가 일정 핀을 시간 순서대로 따라가고 이동 사이엔 느려지는지(기록 있는 날은 그대로) | |
| TRP1110A01 좌표 경고 | AI 여행 가져오기 미리보기에서 AI 좌표가 지도 검색과 1km 넘게 다르면 주황 경고와 「검색 위치로」가 나오는지 | |
| TAU1111A01 | AI 여행 가져오기 미리보기에서 지하철·버스 구간 「예상 요금」, 위치 없는 항공편이 도착 공항에 놓이고 대권 선이 그려지는지 | |
| AIQ1111A02 | 메모 패널 「AI」 탭에 머문 곳·교통비·조각 합침·경로 확인이 올라오고, 연결된 AI가 고쳐 완료로 바뀌는지 | |
| 가계부(LED1111A03~A08·SPD1111A01) | 메모 금액→지출, 일상·여행 장부·정산, 달력 수입·지출, 하루 지출 카운터, 표·엑셀·이미지 내보내기 (아이폰 11 단위 시험 통과) | |
| FNT1111A01 | 글꼴을 바꾸면 AI 연결 화면 글자도 바뀌는지 | |
| UNC1111A01·NLE1111A01 | 미확인 여러 구간 한 번에 정하기, 클립 편집 미확인 덮어쓰기·여러 클립 덮기 | |
| BKS1111A02·A03 | 새 백업에 건강 표본 달·빈 미래 달이 안 생기는지 | |
| PBD1111A01 | 장소도감 지도 아래 설명 | |
| MAP1110A01 | 기록 없는 날로 넘기면 집이 가운데 | |
| BUB1110A02 | 재생·핸들로 지난 AI 말풍선이 다시 보이는지, 복원 뒤 되살아나는지 | |
| BKP1110A02 | 「비밀번호를 잊었어요」 Face ID로 백업 비밀번호 보기(시뮬레이터만 확인) | |
| CLN1110A01 | 유령 체류 빼기·쪼개진 이동 잇기가 실기기 재계산에서 맞는지 | |
| PSP1111A01 | 여권을 빠르게 넘겨도 꺼지지 않는지(빌드 308 크래시) | |
| SLP1110A01 | 워치 없이 잔 밤이 수면으로, 위치를 끈 시간이 미확인으로 보이는지(다음 날 재계산 뒤) | |
| TRP1110A03·A04 | 클립보드 배너, 연동 키로 AI 비서가 보낸 계획이 앱을 열 때 뜨는지(개인정보 처리방침에는 중계 서버가 반영돼 있음) | |
| SHT1110A01 | 위치 추가 팝업 제목이 잘리지 않는지 | |
| LDG1110A01 | 여권·도감이 바로 열리는지, 도장 수가 전과 같은지, 드라이브길 도장이 처음 한 번 계산 뒤 유지되는지 | |
| KKO1110A01 | 입력 중 추천과 검색 단추가 국내에서 카카오 결과로 나오는지(「사이언스」 같은 낱말에 근처 결과만 — SRC1108A01·A02를 이어받음) | |
| VIS1110A01·A02 | 실제 공항·섬 방문 때 도장이 찍히는지(실기록에는 진짜 방문이 없어 미확인) | |
| PSP1109A01 | 여권 도장 누르면 그 날짜로 이동, 재생 끝 화랑이, 링 영상, 도감 빨간 숫자 | |
| VID1109A01 | 시뮬레이터에서 영상이 링·지도에 뜨는 화면을 확인하지 못함. 위치 있는 영상이 지도 핀·하단 링에 재생 표시로 나오는지, 전체 화면에서 재생되는지, 기존 사진이 그대로인지 | |
| PSP1109A01 | 실제 방문 도장이 여권에 시간순으로 찍히는지, 앱 언어별 표지가 바뀌는지, 화랑이 문장이 마음에 드는지 | |
| DYN1108A02 | 워치 수신 중 잠금 화면 Live Activity에 빨간 심박이 보이는지 | |
| DYN1108A01 | 아일랜드 펼침에 분류 시간 2×2·걸음·거리가 잘리지 않는지, 백그라운드 갱신 | |
| PLY1108A01 | 11-05 22:30–22:53 재생에서 화랑이가 계속 보이고 환승 때 뒤로 튀지 않는지, 예상 경로 구간에서도 보이는지 | |
| INK1108A01 | 수묵 테마 지도 가독성, 등록 장소 도착 시 붉은 도장·날 바뀌면 점선, 장소 도감 여는 속도 | |
| RFT1108A01 | 리뷰 시계(원형·직선 시간표)·상세 화면이 리팩토링 전과 같게 보이는지 | |
| TRV1108A01 | 도시 여행 지도 영상 렌더 시간·사진 앱 저장·재생, 기존 하루·여러 날 영상 MP4 저장, 실제 기간의 도시 뽑기, 직접 입력 편집기 | |
| SUB1108A01 | 11-05 회색 발자국이 선로 위에만, 재생이 선로 따라·환승 지점에서 되돌아가지 않음, 지하철 거리 약 14.2km, 회색 발자국 메뉴 | |
| OVW1108A01 | 전체 덮기 「적용」 저장 시간, 되돌리기 한 번으로 지도·시간선·수면 합계 복원, 상세활동 지움·확인 창·알림 배치 | |
| MAP1108A03 | 와이파이에서 본 지역을 비행기 모드에서 다시 열 때 벡터 지도가 그려지는지 | |
| LCH1108A01 | 새 빌드 로그에 `device_model`·`idle_s`·`prewarmed`가 찍히는지(두 번째 기기는 아이폰 18 Pro Max로 확인됨) | |
| BAR1108A01·INF1108A01 | 하단 메뉴 반달 테두리·(i) 위치(테두리는 BAR1111A01로 회색 한 줄) | |
| RNG1108A01 | 하단 반달이 메뉴에 붙어 보이고 누르면 사진링이 펼쳐지는지 | |
| NTF1107A01 | 295에서 백그라운드 이동 중 "센서 기록 확인" 알림이 안 뜨는지 | |
| CALA090601 | Apple·Naver 계정 교체·재허용 확인 | |
| LOGFIX1108A01 | 이동 중 구역 걸기 횟수·잠금 중 배경 갱신 배너 없음 | |

묶어서 한 번에 볼 것(자세한 확인 내용은 아래 요청별 절에 있다. 절이 있는 요청은 이 목록에 다시 적지 않는다):
- 지하철 출근 재생 1회: SUB1103A01·PLB1103A02·TRN1105A01·SUB1106A01·MAP1106A01·SUB1108A01·PLY1108A01·REV1107A01·STN1103A01
- 식당 식사 하루: FBK1104B01·MEA1105A01·CAT1103A01 / 메모 다듬기: AIM1102A01·MEM1105A01(MEM1110A02가 화면 바꿈)
- 영상 렌더 한 번: PLR1104A01·VID1105A02·VID1105A04·BGM1104A02·REC1105A01·REC1105A02·TRV1108A01
- 반달·사진링: RNG1108A01·RNG1109A01·PHO1105A01
- 구글 캘린더 연결: GOO1104A01·CAL1104A02·CALA090601·PRV1104A02
- 수면 재계산 다음 날: ALG1102A01·ALG1108A01·HMM1101A01·RIG1103A02·SLP1110A01(SLP1111A01이 규칙 바꿈)
- 장소 도감: PLB1109A01·A02·A03·INK1108A01·LDG1110A01·PBD1111A01
- 백업·복원: BKL1104A01·RVW1030A01·BKS1111A02·A03 / 머무름 구역 로그: GPS1105A01·LOGFIX1108A01·VER1109A01
- Watch 하루 착용: WCH1105A01·WCH1106A01·WCH1106A02·WPC0920A01
- 가계부 하루: LED1111A03~A08·SPD1111A01·TOL1111A01·SCA1111A01

#### 2026-11-09 이전 요청의 기기 확인 (요청 상세 「예전 요청」 절의 「남은 일」)

| 요청(상세 절) | 남은 확인(상세 절의 「남은 일」) | 결과 |
| --- | --- | --- |
| PLB1109A03 · 여권 도장·시험 모드·장소 요청·여행 계획 | 검증 기준: 도장 대상·시험 방문·요청 JSON·일정 순서·저장 호환 단위 시험, 번역 점검, 앱 Debug 빌드, 시뮬레이터 화면, `test.md`. 실기기 메일 전송·경로 확인(대표). | |
| PLB1109A02 · 장소 도감 세 줄 메뉴와 카드 사이 지도 | 검증 기준: 메뉴·목록 단위 시험, 번역 점검, 앱 Debug 빌드, 시뮬레이터 화면 확인, `test.md`. 실기기 확인(대표). | |
| RNG1109A01 · 반달 버튼 터치 영역 위로 50% 확대 | 검증 기준: 앱 Debug 빌드, 시뮬레이터에서 위쪽 넓힌 자리 탭으로 펼쳐지는지·주변 배치 그대로인지, `test.md`. 실기기 터치 확인(대표). | |
| PLB1109A01 · 장소 도감 전국 시·도 명소, 해외 비활성화 | 검증 기준: 시·도 묶기·id 중복·좌표 범위·기존 id 유지 단위 시험, 앱 Debug 빌드, 구조 검사, 번역 점검, 시뮬레이터 화면 확인, `test.md`. 실기기 확인(대표). | |
| ALG1108A01 · 저녁에 시작해 그날 끝나는 휴대폰 수면 오탐 | 검증 기준: 경계 단위 시험, 대표 원본 재생 전후 비교(11-02 사라짐, 다른 밤 유지), 앱 Debug 빌드, 구조 검사, `test.md`. 실기기 재계산 확인(대표). | |
| REV1107A01 · 11-06 이후 변경 다방면 리뷰 수정 | 남은 일: 실기기에서 회사 재생 말풍선 "회사에서 업무", 상세 묶기, 지하철 선로(노선 우선) 확인(대표). 아이폰 18·11이 BOKKI Cam 사용 중이라 시뮬레이터로만 시험했다. | |
| CTR1107A01 · 화랑이 탭으로 카운터 창 열고 닫기 | 검증 기준: 앱 Debug 빌드·관련 시험(iPhone 18), 구조 검사, `test.md`. 실기기 탭 확인(대표). | |
| PLY1106A01 · 회사 재생 동작·말풍선, 상세 묶기, 사용자 분류 메뉴·아이콘 | 검증 기준: 재생 동작·묶기·사용자 분류 그림 단위 시험, 번역 점검, 앱 Debug 빌드(iPhone 18), 구조 검사, `test.md`. 실기기 재생·클립 편집 화면 확인(대표). | |
| BRK1106A01 · 회사 근무 중 휴식 판정 | 남은 일: 실기기 회사 하루에서 휴식(화면 켜고 손에 든 시간)이 잘려 나오는지 확인. | |
| DIR1106A01 · 이동 수단 좌우 방향 | 남은 일: 실기기 재생에서 지하철·버스·걷기 좌우 전환 확인. | |
| SUB1106A01 · 출발역 근처 집 체류가 지하철로 잡힘 | 남은 일: 다음 빌드 실기기 확인, 이미 확정해 저장된 11-06 경로 구간도 바뀌는지 확인. | |
| WCH1106A02 · Watch 가속도 수집이 약 36분 뒤 멈춤 | 남은 일: 실기기 하루 착용에서 가속도가 끝까지 들어오는지 확인. | |
| MAP1106A01 · 지하철 회색 발자국 겹침·확정 뒤 발자국·사진링 | 남은 일: 실기기에서 탑승 확정 전후 발자국(끊긴 조각만 회색)과 사진링 축소 터치 확인. | |
| FBK1104B01 · 대표 피드백 묶음: 식사·회의·장소·사진·메모·수면 위치 | 남은 일: 실기기에서 등록 식당 식사 판정, 회의 분리, 슬라이드바 수면→집 이동, 재생 메모 상단 3초 표시 확인. | |
| FBK1104B01 · 대표 피드백 묶음: 식사·회의·장소·사진·메모·수면 위치 | 남은 일: 애플 지도 사진·메모 핀, 회사·식당 아이콘 눌러 설정, 지도 위 화랑이 말풍선 화면 확인(시뮬레이터에서도 못 봄). | |
| LNG1104A02 · 언어 메뉴에 14개 언어 표시 | 남은 일: 언어 메뉴 14개 목록 화면 확인, 고른 언어의 워치·위젯 전달 확인(옛 저장값 호환 포함). | |
| ANI1104A01 · 업무 휴식·업무 걷기 애니메이션 | 남은 일: 아틀라스는 이미 반영돼 있음(2026-11-08 확인·지킴 시험 추가). 실기기 화면 확인만. | |
| BGM1104A02·PLR1104A02 · 영상 음악과 기간 선택 | 남은 일: 실기기에서 음악 든 영상 렌더 완주, 1년 기간 긴 영상 렌더, 미리듣기 소리·시트 화면 확인. | |
| BGM1104A02·PLR1104A02 · 영상 음악과 기간 선택 | 남은 일: 곡 끝 무음 잘라 반복 이음(2026-11-08 구현) 실기기 청취. | |
| LNG1104A01 · 기기 언어를 따르는 12개 언어 팩 | 남은 일: 실기기 확인(네 제품 문구, 위젯·잠금 화면 언어·통화, 미지원 언어→영어, `es-419`·`zh-HK`·`pt-PT`, 앱별 언어, 지도 드래그·시간표 프레임, 언어별 잘림). | |
| LNG1104A01 · 기기 언어를 따르는 12개 언어 팩 | 남은 일: 앱 스토어 메타데이터 13벌(워치 언어 전달은 2026-11-08 정리). | |
| LNG1104A01 · 기기 언어를 따르는 12개 언어 팩 | 남은 일: 일본어 밖 언어의 달력·클립 편집 화면 확인(L10N1105A01 이어받음). 번역은 2026-11-08 AI 검수로 649건 고침, 사람 검수는 하지 않음. | |
| BKL1104A01 · 다른 기기 iCloud 백업이 목록·복원에 안 뜬다 | 남은 일: 아이폰 2대·아이패드에서 한쪽 백업이 다른 쪽 목록에 뜨고 내려받아 복원되는지 확인(NSMetadataQuery 실제 동작 포함). | |
| MAP1104A01 · 벡터 지도에 상호·건물·역·정류장 이름 표시 | 남은 일: 실기기에서 네 스타일 이름 표시와 지도 이동 끊김 확인(재생 영상 렌더러 영향 포함). | |
| PLR1104A01 · 여러 날 여행 영상 1단계 | 남은 일: 실기기에서 여러 날 60초 영상 렌더 완주·프레임 눈 확인·사진 저장. | |
| PLR1104A01 · 여러 날 여행 영상 1단계 | 남은 일: 렌더 시간·메모리·타일 초과·파일 크기 기록, 구간 선택 화면 확인. | |
| NRM1104A01 · 지난 메모를 그 장소 근처에서 알린다 | 남은 일: 실기기에서 실제 진입 알림·잠금 화면 글자, 강제 종료·재부팅 뒤 전달, 대략적 위치 동작, 재알림 1일 확인. | |
| STK1104A01 · 메모 스티커 대량 추가 | 남은 일: 실기기 고르기 화면 스크롤 프레임 측정, Release 앱 크기 전후 측정, 시트 21장 중 못 본 17장 눈 확인. | |
| OPT1102A01 · 재생 마커·배터리·시작·앱 크기 최적화 | 남은 일: 고정 레이어 분리(2026-11-08, `MapHomePlaybackStaticLayers.swift`) 뒤 아이폰 18 프레임 측정·겹침 순서 확인. | |
| OPT1102A01 · 재생 마커·배터리·시작·앱 크기 최적화 | 남은 일: 실기기 `scripts/playback-bench.sh`·Release 크기 측정, 실제 AirPods 재생 알림 확인(`NSAppleMusicUsageDescription` 없음 점검). | |
| RIG1103A02 · 일상 분류 16개 남은 확인 | 남은 일: 앱 화면에서 직접 골라 저장·표시 확인(재생 `.stay` 상세 장면은 SRC1107A01에서 처리). | |
| RIG1103A02 · 일상 분류 16개 남은 확인 | 남은 일: 워치 낮잠 자동 판정(2026-11-08 구현, 9~21시·4시간 이하로 대표 확정) 실기기 확인. | |
| SKY1103A01 · 집 아이콘 하늘을 위치 기준 시간에 맞춘다 | 남은 일: 지도 위 집에서 하늘 움직임 확인, 재생 중 프레임 부담 측정, 저전력·동작 줄이기 분기 실행. | |
| IPD1102A01 · 아이패드용 UI 다시 만들기 | 남은 일: 실제 분할 화면·듀오 펼침·접힘 전환·아이패드 실기기 확인(DUO1102A01 남은 일 포함). | |
| AIM1102A01 · 메모 AI 문장 다듬기 | 남은 일: 실기기(Apple Intelligence 켬)에서 실제 다듬기 생성과 원문 되돌리기 확인. | |
| OVW1026A01 · 나뉜 클립을 한 번에 덮는다 | 남은 일: 실기기에서 덮은 뒤 저장이 한 번에 나가는지(OVW1108A01이 한 번 저장으로 바꿈), 상세활동을 지운 자리가 새 분류를 잇는지 확인. | |
| AIT1018A01 · 계획 제목·메모 추천 자동 작성 | 남은 일: 지원 기기에서 계획 추가 화면의 자동 작성·추천 칩 품질 확인 (확인 필요). | |
| COM1016A01 · 판매 가능 수준 품질 개선 | 남은 일: 실기기에서 한국 대기질 실제 수신 확인. | |
| COM1016A01 · 판매 가능 수준 품질 개선 | 남은 일: 대표 결정 — App Store Connect 개인정보 라벨, 해외 대기질 제공자, Watch 동작 센서 iCloud 백업 포함 여부. | |
| COM1016A01 · 판매 가능 수준 품질 개선 | 남은 일: IAP·판매 게이트는 별도 재개 요청 전까지 보류. | |
| BUG1909R01 · CPU0922A01 · watchdog/CPU/file-lock 재현 | 남은 일: 최신 빌드로 9/9 장시간 지도 재생과 9/20 백그라운드 raw 백업 workload를 재현하고 OS report·dSYM을 대조한다. (확인 필요: OPT1102A01·CRS1101A01 이후에도 필요한지) | |
| WPC0920A01 · Watch 전송·운동 lifecycle 실기기 | 남은 일: paired Watch 강제 종료 후 재전송→iPhone 영구 저장→ACK 전환, 운동 시작/정지·purge 경합, 실제 HealthKit 삭제를 실기기로 확인한다. (확인 필요: WCH1105A01 이후 범위 재정리) | |
| TP0913A001 · 실기기 장시간 품질 | 남은 일: 최신 TestFlight로 화면 켜기/복귀 30회·30분 사용, iPhone/iPad VoiceOver, 발열·배터리를 확인한다. (확인 필요: 범위 축소 여부) | |
| CALA090601 · 실제 캘린더 계정 | 남은 일: Apple·Google·Naver 계정 교체·재허용 후 선택 상태와 일정 원본을 실기기에서 확인한다. 구글 OAuth는 2026-11-08 승인(`calendar.readonly`). | |
| PKG0920A01 · App Group 경로 연속성 | 남은 일: Watch·위젯 각 프로세스에서 공유 Defaults와 기존 컨테이너 데이터 readback으로 경로 연속성을 확인한다. | |
| IAP905G002 · IAP907A001 · 판매 작업 보류 | 남은 일: 재개 요청 시 계약·권한·StoreKit 상태와 실제 구매/복원을 확인한다. | |
| GRW1021E01 · 랜드마크 그림 2개 | 남은 일: 그림 추가됨(2026-11-08). 앱 안 모습 확인. | |
| CARD1022N01 · 공유 카드 항목 선택 | 남은 일: 항목 추가됨(2026-11-08). 실기기 하루 카드에서 확인. | |
| DLK1024B12 · 위젯·알림 딥링크 복구 | 남은 일: 실기기에서 위젯(today·sensor·cats)과 계획 알림을 눌러 지도 화면이 해당 날짜·현재 위치·하루 요약으로 옮겨 가는지 확인(진단 로그 `deep_link_routed`). | |
| DPL1024A01 · 저장소 파이프라인 남은 단계 | 남은 일: P2 표 분리(readings_hot/body)와 P3 이진 코덱은 재개 조건(docs/DATA_PIPELINE.md)이 충족될 때만 착수. | |
| DPL1024A01 · 저장소 파이프라인 남은 단계 | 남은 일: `allReadings()`·`backupDateRanges()` 정리는 D6대로 보류(G4 계측 이전 필요). | |
| LCH1027A02 · 확대한 사이드바 손잡이 위치 | 남은 일: 기기에서 확대(＋ 단추·핀치) 뒤 손잡이가 선택 시각 눈금을 따라 내려가는지, 「현재 위치」로 시간선이 지금으로 돌아오는지 확인. (확인 필요) | |
| LCH1027A03 · 시간선 창을 한 곳에서만 정한다 | 남은 일: 기기에서 메뉴 왕복 뒤 확대 유지, 레일·캡슐·날씨 띠가 같은 창인지, "Modifying state during view update" 경고 없는지 확인. (확인 필요) | |
| LCH1028A01 · 시작 겹침 | 남은 일: 기기 로그에서 `background_refresh_yielded`와 겹친 회차의 준비·해독 시간이 정상치로 돌아왔는지 확인. | |
| NLE1029A01 · 사이드바 두 번 눌러 클립 편집 | 남은 일: 기기에서 사이드바 줄 아무 곳이나 두 번 눌러 그 시각 클립 편집이 열리는지 확인. (확인 필요) | |
| NLE1029A02 · 클립 편집 전날로 이어 스크롤 | 남은 일: 기기에서 위로 스크롤해 전날 클립을 편집하고 「적용」 뒤 각 날짜로 저장되는지 확인(NLE1104A01 재구성 뒤 동작 기준). (확인 필요) | |
| ARC1030A03 · 8시 하루 카드·달력 점 | 남은 일: 앱 예약은 로그상 정상(143건 모두 08:00 예약, LCH1108A01). 실기기에서 집중 모드·알림 설정 확인. | |
| ARC1030A03 · 8시 하루 카드·달력 점 | 남은 일: 최근 날 달력 점이 날짜별 기록으로 채워지는지 기기 확인(가설). (확인 필요) | |
| RVW1030A01 · 코드 리뷰 보류 항목 | 남은 일: 4건 구현(2026-11-08, `test.md` RVW1030A01) 뒤 실기기 백업·복원·되돌리기 확인. | |
| LOC1031A01 · 「현재 위치」가 가려지지 않은 영역 가운데로 | 남은 일: 기기에서 하루 요약 시트가 열린/닫힌 상태로 현재 위치 버튼을 눌러 보이는 영역 가운데에 오는지, 배율 흔들림이 없는지 확인. | |
| UIX1101A02 · 표시 메뉴 사이드바 묶음·시간 표시·간격 | 남은 일: 기기에서 표시 > 사이드바 묶음, 12시간 표시(오전·오후 눈금·손잡이), 시간 간격 설정이 보이는지 확인. | |
| PRF1101A01 · 성능·지도·터치 남은 일 | 남은 일: ProMotion 실기기(아이폰 18)에서 재생·지도 프레임과 발열 측정(대표 승인 후). | |
| UIX1101B03 · 스플래시 크기 고정 | 남은 일: 실기기에서 정지 그림→스플래시 전환 때 크기·자리가 안 바뀌는지 확인. | |
| HMM1101A01 · 이동 수단 혼합 판정 | 남은 일: 버스 탄 날 원본 replay(버스 원본 필요), 실기기 혼합 판정 로그. | |
| HMM1101A01 · 이동 수단 혼합 판정 | 남은 일: 전체 기간 재계산(2026-11-08 구현) 실기기 시간·발열 확인. | |
| RIG1102A02 · 재생 화랑이 크기 통일 | 남은 일: 실기기에서 재생 중 화랑이 크기가 집 글리프·현재 위치와 같은지 확인. (확인 필요) | |
| ICN1102A01 · 위치 아이콘 8종 | 남은 일: 지도 위 장소 아이콘 표시 화면 확인. | |
| HAT1102A01 · 집 화랑이 모자 | 남은 일: 실기기에서 집 핀 화랑이 모자 표시·그루밍 때 안 잘림 확인. | |
| CAT1102A02 · 이동 수단별 화랑이 장면 | 남은 일: 실기기 재생에서 자동차·지하철·버스·비행기·배 장면이 수단대로 나오는지 확인. | |
| WTH1102A01 · 집 날씨 그림·걷기/달리기 구분 | 남은 일: 실기기에서 집 아이콘 날씨 그림과 재생 중 걷기·달리기 장면 확인. | |
| WTH1102A02 · 눈꽃·풍속·녹화 메뉴 항목 | 남은 일: 실기기에서 눈·바람 그림과 녹화 메뉴(등록 지점·속도 가변·지도 고르기) 확인. | |
| PIN1102A01 · 화랑이·집 위 핀치 줌 | 남은 일: 실기기에서 화랑이·집·Apple 지도 핀 위 두 손가락 핀치 확인. | |
| PAW1102A03 · 자동차 출근 지하철 오판 | 남은 일: 자동차로 출근한 날 실기기 재생에서 수단 자동차·발자국 표시, 저장된 지하철의 자동차 전환 확인. | |
| SHT1102A01 · 하단 시트 끊김 | 남은 일: ProMotion 실기기에서 `popup_*` 프레임 값·체감, 달력 재열기 번쩍임 확인. | |
| SHT1102A01 · 하단 시트 끊김 | 남은 일: 부족하면 시트 수식어 정리, 나머지 시트 120Hz 요청 확대 여부 결정. | |
| CNT1102A01 · 핸들 시각까지 카운터 자르기 | 남은 일: 실기기에서 핸들을 옮길 때 걸음·거리·연봉 값이 그 시각까지로 바뀌는지 확인. | |
| UIK1102A01 · 아이콘·메뉴·시트 다듬기 | 남은 일: 실기기에서 발바닥·메모 시트·하루 카드 장면·데이터 보호 버튼·영어 층 표기 확인. | |
| REV1102A01 · 코드 리뷰 남은 2건 | 남은 일: 튜토리얼 뒤 '항상' 1회 요청(2026-11-08 구현) 실기기 확인. | |
| WEB1103A01 · 회사 사이트 내용·화면 갱신 | 남은 일: 미리보기 링크·이미지·개인 위치 점검 후 대표 승인 받아 실제 사이트 반영·읽기 확인. (확인 필요) | |
| ARC1103A01 · 전체 구조 성능 개선 | 남은 일: 실기기 시작·저장 수치 측정과 대표 확인. | |
| ACC1102A01 · 액세서리 착용 화면 | 남은 일: 실기기에서 일일 카드 스카프·리본과 메뉴 칸 높이 확인. | |
| ALG1102A01 · 알고리즘 7영역 | 남은 일: 실기기에서 자동 일시정지 뒤 위치 재시작 확인, 11-02 라벨 대표 확인. | |
| ALG1102A01 · 알고리즘 7영역 | 남은 일: 나머지 원본 5개 재생, 임시 경로 도로 매칭, `SleepFusion` 일원화·옛 이동 경로 삭제. | |
| SUB1103A01 · 지하철 탑승 중 자동차로 바뀜 | 남은 일: 실기기 지하철 출근에서 탑승 도중 표시와 예상 경로 확인(SUB1102A01 이어받음). | |
| HGT1103A01 · 층수 저장 시 높이 기준점 | 남은 일: 실기기에서 등록 지점 안에서 층수 저장 후 기준점(수동) 저장 확인(ALT1102A01 이어받음). | |
| STN1103A01 · 역 이름 언어 통일 | 남은 일: 실기기에서 탑승 후보·경로 라벨 역 이름이 앱 언어로 통일되는지 확인. | |
| CAT1103A01 · 식당에서 화랑이 동작 | 남은 일: 등록 식당에서 화랑이가 식사 동작인지 실기기 확인. | |
| HAT1103A01 · N서울타워 모자 모양 | 남은 일: 실기기에서 타워 실루엣 모자 확인(ACC1102A01 N 글자 이어받음). | |
| CAL1103A01 · 오늘 일정 제목 위 시간 | 남은 일: 실기기에서 일정 제목 위 시작–끝 시각 표시 확인. | |
| PLB1103A02 · 지하철 예상 경로 겹침 | 남은 일: 실기기에서 GPS 있는 구간에는 예상 경로가 안 그려지는지 확인. | |
| SEA1103A01 · 계절 지도 | 남은 일: 실기기에서 날짜를 넘길 때 계절 색 변화 확인. | |
| MAL1103A01 · 개발자에게 로그 메일 | 남은 일: 실기기에서 메일 작성 화면 첨부와 zip 해제 확인. | |
| HWK1103A01 · 대분류-상세 2단계 분류표 v5 | 남은 일: 실기기에서 실제 회사 일정이 있는 날 회의로 나뉘는지와 메뉴 분류 화면 확인. | |
| PLY1103A01 · 재생 집 점프·미확인 구간·지하철 방향 | 남은 일: 아이폰 18에서 같은 날 재생으로 집 점프 없음·방향·하차(걷기 3분 시작 시각) 확인(PLB1103A01 이어받음). | |
| PLY1103A01 · 재생 집 점프·미확인 구간·지하철 방향 | 남은 일: 미확인 구간이 직전 수단·균등 속도 발자국·속도별 흰색~진회색으로 나오는지 확인. | |
| CTR1103A02 · 애플 지도 재생 중 카운터 흔들림·끊김 | 남은 일: 숫자 폭 고정 등 수정함(2026-11-08). 기기 영상·프레임으로 확인. | |
| CTR1103A02 · 애플 지도 재생 중 카운터 흔들림·끊김 | 남은 일: 애플 지도 일부 다운로드 요청은 타일 저장 금지 규칙과 충돌함을 대표에게 보고. | |
| LOC1104A01 · GPS 끊김 때 마지막 위치 표시 | 남은 일: 단위 시험 존재 확인, 실기기에서 GPS 끊겼을 때 화랑이 마지막 위치 표시 확인. (확인 필요) | |
| TAX1104A01 · 행동 분류 정리와 새 장면 | 남은 일: 장면 시트(KTX·설거지·멍때리기) 대표 확인, 옛 기록 표시·행동 분류 추가에서 고르기 확인. (확인 필요) | |
| GRW1104A01 · 집 성장 도감·패션쇼·하루 요약 집 아이콘 | 남은 일: 화면에서 도감·패션쇼·하루 요약 집 아이콘 확인(SUM1103A01 이어받음). (확인 필요) | |
| CAL1104A01 · 메뉴 캘린더 연결·애플 로고 | 남은 일: 메뉴 연결의 캘린더 항목·애플 캘린더 로고 화면 확인. (확인 필요) | |
| UIF1104A01 · 달 이동 계절 테마·요일 아이콘 삭제·길게 눌러 메모 | 남은 일: 달 이동 시 계절 테마, 지도 길게 눌러 메모 추가 화면 확인. (확인 필요) | |
| PLY1104A02 · 재생 사진 팝업·메모 타자·전체 경로 줌 | 남은 일: 실기기 재생에서 사진 팝업·메모 타자 효과·줌 변화 확인. | |
| CHR1104A01 · 고양이 고르기·주간 명언 | 남은 일: 화면에서 걷는 캐릭터·이름·주간 명언과 지도에 고른 고양이 표시 확인(CHR1103A01 이어받음). | |
| WGP1103A01 · 홈 화면 위젯 새 자세 | 남은 일: 실기기 홈 화면 위젯에서 자세 그림 표시 확인. | |
| GOO1104A01 · 구글 로그인 앱 이름 | 2026-11-08 구글이 `calendar.readonly` 데이터 액세스 인증을 승인했다(대표가 받은 메일). 남은 일: 대표 기기에서 경고 없이 연결되는지 확인. | |
| ICN1104A01 · 지도 홈 아이콘 입체감 | 남은 일: 야간·계절 테마에서 날씨 칩·미확인·일정·메모 아이콘 화면 확인(THM1101A01 이어받음). | |
| ICN1104A01 · 지도 홈 아이콘 입체감 | 남은 일: 실기기 재생 체감 확인(대표). | |
| NLE1103A04 · 클립 편집 수동 기록 중복 저장 | 남은 일: 실기기에서 기존 중복이 지워지고 다시 저장해도 늘지 않는지 확인. | |
| NLE1104A02 · 클립 편집 장소 줄 등록 지점·이동 중심 | 남은 일: 실기기 실제 기록에서 미등록 장소 지도 이름과 「A → B」 이동 칸 확인. | |
| CAL1104A02 · 구글 캘린더 연결 후 일정 수신 | 남은 일: 대표 기기에서 구글 일정이 실제로 들어오는지 확인(시연 영상 촬영됨, 정상이면 삭제) (확인 필요) | |
| PRV1104A02 · 구글 인증 전 일정 데이터 처리 | 남은 일: 기기에서 구글 연결 해제·전체 삭제 시 일정 근거 삭제·연결 해제 확인. | |
| TFB1104B06 · 외부 베타 테스터 수신 확인 | 남은 일: 지인이 공개 링크로 최신 외부 빌드(282)를 실제 설치하는지 확인. 링크 주소는 저장소에 적지 않는다. (확인 필요) | |
| MLG1105A01 · 앱 언어 변경 시 오픈맵 글자 갱신 | 남은 일: 기기에서 메뉴로 언어를 바꿔 지도 글자가 바로 바뀌는지 확인. | |
| FRT1105A02 · 튜토리얼 설명 그림·권한 표시 | 남은 일: 실기기에서 설명 애니메이션·권한 표시·하루 카드 시각 단계 확인. | |
| RNG1105A01 · 등록 지점 반경 메뉴(오픈맵) | 남은 일: 식당 시트의 반경 편집기·오픈맵 범위 지도를 기기에서 확인. (같은 ID가 사진 링 항목에도 쓰임) | |
| MTG1105A01 · 회의 시간 고양이 동작과 빗금 무늬 | 남은 일: 회의 일정 중 고양이 회의 장면과 시간 막대 빗금을 화면에서 확인. | |
| REC1105A01 · 녹화 화면 기간·날짜·BGM 선택 | 남은 일: 녹화 옵션 화면의 기간·날짜·음악 선택과 실기기 렌더링 확인. | |
| CAT1105A01 · 행동 분류 상세 접기·펼치기 | 남은 일: 메뉴 행동 분류에서 화살표 펼침·기본 접힘 화면 확인. (확인 필요) | |
| NLE1105A01 · 클립 편집 상세 활동 칸 | 남은 일: 기기에서 상세 활동 고르기·옮기기·자르기·지우기 저장 결과 확인. | |
| MEM1105A01 · 메모 다듬기 강화·키보드 숨기기 | 남은 일: Apple Intelligence 켜진 기기에서 다듬기 결과와 키보드 숨기기 단추 확인. | |
| MEA1105A01 · 등록 식당 체류를 식사로 판정 | 남은 일: 다음 등록 식당 식사가 실기기에서 식사로 나오는지 확인. | |
| REC1105A02 · 화면 녹화에 고른 음악 넣기 | 남은 일: 실기기로 녹화해 저장된 영상에 고른 음악이 들어가는지 확인. | |
| WCH1105A01 · Watch 앱 개선과 TestFlight 포함 | 남은 일: 실제 Watch에서 화면·동기화·하루 착용 수집·배터리, 튜토리얼 설치 안내·메뉴 설치 버튼 확인. | |
| PHO1105A01 · 지도 사진 반달 넘겨 보기 | 남은 일: 지도 사진 핀 → 반달 넘기기 → 전체 화면을 실제 사진으로 확인. | |
| CLP1105A01 · 클립 편집 날짜와 장소 우선 대분류 | 남은 일: 실기기 클립 편집 화면 확인. | |
| PIN1105A01 · 등록 지점 위치 핀 지정 | 남은 일: 실기기에서 핀으로 위치를 옮겨 저장되는지, 메뉴 시트 화면 확인. | |
| TUT1105A01 · 새 기기 튜토리얼 멈춤 | 남은 일: Watch 페어링된 새 기기에서 튜토리얼을 끝까지 진행해 권한 요청이 막히지 않는지 확인. | |
| RFA1105A02 · 센서 갱신 계산을 주 스레드 밖으로 | 남은 일: 실기기 끊김 측정. | |
| BDG1105A01 · 사이드바 메모·일정 표식 위치 | 남은 일: 날씨 칩 끈 상태에서 표식이 막대를 가리지 않는지 화면 확인. | |
| PRM1105A01 · 실시간 현황 권한 목록 | 남은 일: 튜토리얼·메뉴 권한 목록 끝 실시간 현황 칸과 설정 열기 확인. (확인 필요) | |
| CAT1105A02 · 사용자 행동분류 수정·삭제 | 남은 일: 연필 단추 수정·삭제 화면 확인. | |
| VID1105A02 · Apple 지도 스타일 여러 날 영상, 저장 기간 표시 | 남은 일: Apple 지도 스타일에서 여러 날 영상이 시작·저장되는지, 저장 기간 안내 확인. | |
| MNU1105A02 · 권한 모두 허용, 안개 탐험 드롭다운, 센서 주기 배터리 | 남은 일: 모두 허용의 실제 요청 순서·거부 시 설정 열기, 안개 드롭다운·배터리 칸 화면 확인. | |
| SAL1105A01 · 연봉·시급·용돈 탭과 금액 연동 | 남은 일: 세 탭 입력·회색 환산 값·카운터 반영 화면 확인. | |
| CAL1105A02 · 달력 활동 칼로리, 몸무게 권한 | 남은 일: Watch 있는 기기·없는 기기에서 활동 칼로리 값과 몸무게 권한 창 확인. | |
| PNC1105A02 · 화랑이 주변 좌우 핀치 | 남은 일: 띠에서 시작한 지도 이동·손잡이 드래그·미확인 표시 탭 재확인. | |
| PNC1105A02 · 화랑이 주변 좌우 핀치 | 남은 일: 대표 기기에서 화랑이 주변 좌우 핀치 확인. | |
| GPS1105A01 · 머문 자리 30m 감시 구역 | 남은 일: 같은 동선에서 `sensor_stay_region_armed`·`sensor_location_resumed` 로그로 실제 깨어남 거리·시간 확인. | |
| GPS1105A01 · 머문 자리 30m 감시 구역 | 남은 일: 11-04 11:06–15:36 위치 표본 공백 원인 찾기 (확인 필요). | |
| TRN1105A01 · 지하철 탑승 중 표시 유지 | 남은 일: 실제 지하철 탑승에서 자동차로 바뀌지 않는지 확인. | |
| VID1105A04 · 일주일 영상 생성 시간 | 남은 일: 기기 로그 `playback_video_render`의 `avg_frame_ms`와 지도 빈 칸 확인(VID1105A01 이어받음). | |
| WCH1106A01 · Watch 반복 충돌, 시계 페이스 위젯 없음 | 남은 일: 284 이후 Watch 충돌 기록이 더 생기지 않는지 확인. | |
| WCH1106A01 · Watch 반복 충돌, 시계 페이스 위젯 없음 | 남은 일: Watch를 Mac에 연결해 `chronod`·WidgetKit 로그와 충돌·Jetsam 기록을 받아 위젯 갤러리 미등록 원인 찾기. | |
| HLT1106A01 · 새 설치는 설치 시각부터 건강 기록 | 남은 일: 새 설치 기기에서 설치 전 건강 기록이 안 들어오는지, 기존 기기 기록이 그대로인지 확인. | |
| MNU1119A01 | 메인 메뉴 › 행동 분류를 펼침 → activity·hobby·health·housework 네 분류에 직접 추가 항목(공연/영화 관람 등)이 모두 보이고 각 줄의 화랑이가 움직임 | 분류마다 8·7·5·5줄, 직접 추가 18개 포함 | |
| ANN1119A01 | R2에 공지 1건을 올린 뒤(R2PUB1119A01 업로드 선행) 앱 실행 → 홈 위쪽 배너 표시 → X로 닫기 → 앱 종료·재실행 | 배너가 뜨고, 닫으면 사라지고, 재실행해도 다시 안 뜸. 지금은 서버 업로드 전이라 확인 불가 | 배너 표시 ○(아이폰 18 Pro Max, 2026-11-19, 대표가 고른 확인, 354). X로 닫기 ○·앱 재실행 뒤 다시 안 뜸 ○(아이폰 18, 2026-11-19). 상세 시트(배너 누르기)만 미확인 |
| ENC1119A01 | 하루 요약 › 연봉 카드 아래 컨디션 에너지 곡선: 곡선·일정 띠·인사이트 1~2줄이 보이고, 기록 없는 날은 한 줄 빈 상태, 날짜를 바꿔도 이전 날 곡선이 남지 않음 | 카드가 보이고 곡선이 시간축에 맞으며 날짜를 바꿔도 이전 날 값이 안 남음. 시뮬레이터로는 눈으로 보지 않음(렌더링 연기 시험만) | |
| SEA1119A01 | ① 12/19 이전(기기 날짜를 건드리지 않고 DEBUG 인자 없이)에 집 아이콘이 평소와 같음 ② `-seasonPackPreview christmas`로 열어 트리 낮 그림→(`-seasonPackDate 2026-12-25T21:00`) 점등·깜빡임·별, 트리 눌러 빠른 점멸·캐럴·가사 말풍선, 산타 첫 시연·눌러 선물, 산타 모자·빨간 코·사슴뿔 머리띠·빨간 목도리·초록 꼬리 리본이 화랑이·춘향이·윤복이 모든 동작에서 맞는지, 트리 전구가 묶음별로 차례로(추격→홀짝→숨쉬기) 깜빡이는지, 트리가 보이는 동안 날씨와 무관하게 눈꽃송이가 사르르 내리는지, 설정 › 내 데이터의 「시즌 팩 업데이트」 줄(받는 중 진행률·중단 뒤 이어 받기), 비행기 모드로 받다 끊고 다시 켜면 이어 받는지, 하루 공유 카드의 트리 그림 ③ 기간을 지난 날짜(`-seasonPackDate 2027-01-02T12:00`)에서 원래 그림으로 돌아옴 ④ `-seasonPackPreview sample`로 표본 아이콘이 뜨고 눌러 메뉴가 열리며, 매니페스트에서 항목을 지우고 다시 빌드하면 사라짐 ⑤ 기기 시계를 미래로 돌려도 DEBUG 인자 없이는 이벤트가 안 뜸 ⑥ 설정 › 내 데이터 › 시즌 팩 음원 출처 | 각 단계가 지시서 12절 기준대로 보임. 특히 코·뿔·목도리·리본이 장면(자세)마다 어긋나지 않는지, 트리 터치가 집 탭(하루 요약)과 겹치지 않는지, 아이콘이 집 핀 옆에 보이는지(지금은 화면 오른쪽 가운데 기준) 확인 | |
| MSC1119B01 | (서버 배포·새 빌드 뒤, 아이폰 11 Pro) 설정 › 내 데이터 › 분류 개선 데이터 수집을 켜고 분류를 몇 번 고친 뒤 ① 「서버로 보내기」 → 시트의 건수·JSON에 좌표·이름·날짜가 없는지 ② 「N건 보내기」 → 「N건을 보냈어요」·기기에 0건 ③ 수집을 끄면 단추가 회색 ④ 비행기 모드에서 보내면 오류 문구와 건수 그대로 | 보낸 건수만큼 서버 `misclass_samples`에 쌓임(운영자가 `classifier-report.mjs`로 확인), 실패하면 표본이 남음 | |
| MSC1119A01 | 설정 › 내 데이터 › 분류 개선 데이터 수집: ① 꺼진 채 시간표에서 분류를 한 번 고쳐도 「0건」 ② 켜고 한 번 고치면 「1건」 ③ 「내보내기」 파일을 열어 좌표·장소 이름·연월일이 없고 「바꾸기 전 → 바꾼」 분류가 보이는지 ④ 「지우기」 뒤 「0건」 | 켜기 전 0건, 켠 뒤 고칠 때마다 1건씩, 내보낸 JSON에 개인 정보 없음, 지우면 0건. 시뮬레이터로는 화면을 눈으로 보지 않음(단위 시험만) | |

### Apple Watch

| ID | 할 일(손 순서) | 기대 결과 | 결과 |
| --- | --- | --- | --- |
| TGT1120A01 | 새 빌드에서 고속도로를 지나 출근한 다음 날 가계부 보기 | 지난 톨게이트 통행료가 「경인고속도로 통행료」처럼 노선 이름으로 들어가고 노선 표지(120)가 붙음, 「확인 필요」에 오르면 사유가 「통행료 금액 확인 필요」 | |
| TGT1120A02 | 새 빌드에서 등록 안 한 곳에 들렀다가 고속도로로 집에 온 다음 가계부 보기 | 지난 톨게이트 통행료가 들어오거나 「확인 필요」에 오름 | 대기 |
| TGT1120A03 | 새 빌드를 열고 가계부에서 11월 20일 「인천 영업소 통행료」 보기 | 「경인고속도로 통행료 (출근)」으로 바뀌고 120 표지가 붙음, 새 통행료도 같은 모양 | 대기 |
| BGN1120A01 | 새 빌드를 열고 닫아 둔 채 새 공지가 올라온 뒤 기다리기 | 앱을 열지 않아도 공지 알림이 오고, 누르면 공지 시트가 열림(iOS가 깨우는 때라 늦을 수 있음) | 대기 |
| SPL1120A01 | 크리스마스 기간(또는 시연 팩)에 계획을 시작해 다이나믹 아일랜드·잠금화면 보기 | 고양이 머리에 산타 모자, 펼친 아일랜드·잠금화면에 종 아이콘, 기간이 끝나면 사라짐 | 대기 |
| HSW1120A01 | 새 빌드로 하루 출근한 뒤(또는 앱을 열어 11/19를 다시 불러온 뒤) 시간표 편집기에서 11/19 09:30–10:20·12:20–12:30 보기 | 집을 나선 뒤(차·회사)와 회사 시간에 「집안일」이 없음, 집에 있던 아침·저녁의 집안일은 그대로 | |
| WSN1112A01~A03 | 아이폰·Watch를 최신 빌드로 올리고 하룻밤 잔 뒤 앱에서 로그 내보내기 | 파일이 `Diagnostics/Packages`에 생김, 수면 중 「집안일」이 새로 안 생기고 예전 잠긴 기록이 사라짐, 도착 지연 50분 수준 | |
| WUI1112A01 | 실제 Watch에서 「BOKKI 오늘」 모서리·원형, 「BOKKI 다음 일정」·「BOKKI 하루」, 스마트 스택, 앱 4쪽, 40mm | 글자 잘림 없음, 실시간 시간 글자 모양이 맞음 | |
| FUL1118A01 15 | 아이폰에서 상태 바꾸기 | Watch에 넘어감(페이스·백그라운드) | |
| WCH1105A01·WCH1106A01·WCH1106A02·WPC0920A01 | 하루 착용, Watch 앱 강제 종료 뒤 재전송, 운동 시작·정지 | 가속도가 끝까지 들어옴, 충돌 기록 없음, ACK 전환·HealthKit 삭제가 맞음 | |
| RIG1103A02·CAL1105A02 | 워치로 낮잠, Watch 있는 기기에서 달력 활동 칼로리 | 낮 수면이 낮잠으로, 칼로리 값이 보임 | |

### 실제 운전·이동이 필요한 것

| ID | 할 일(손 순서) | 기대 결과 | 결과 |
| --- | --- | --- | --- |
| TGT1118A01·KDR1118A01 (아이폰 18) | 도로공사 고속도로(요금소가 있는 평소 출퇴근길)로 퇴근 → 도착 10분쯤 뒤 앱 열기 → 가계부 | 「영업소 → 영업소 통행료」가 바로 들어감, 시간대 할인 450/720/900 | |
| KDR1118A01 (아이폰 18) | 민자 고속도로로 퇴근 → 앱 열기 → 가계부 「확인 필요」 | 평소 길 통행료가 들어가지 않고, 카카오 예상 통행료가 「확인 필요」로 올라옴(`routes[0].summary.fare.toll`과 비교, 할인이 들었는지 기록) | |
| TOL1118A01 (아이폰 18) | 새 판을 깐 뒤 첫 출퇴근 | 「확인 필요」 한 번(길 모양을 배우기 전), 그다음부터 바로 넣음 | |
| TOL1118A01 (아이폰 18) | 가계부에서 11-16·11-17·11-18 자동 통행료 보기 | 잘못된 금액(900·570)이 720·450으로 고쳐짐 | |
| NTR1119A02 (아이폰 18) | 서버 배포 뒤 「결제 알림 받기」에서 앱 하나의 「AI 알림 분석」을 켠 채 예매·예약 알림을 단축어로 넘김 → AI 탭 | 「알림 분석」 일이 생기고 AI가 일정(공연은 활동 › 공연/영화 관람)·메모로 정리, 결제 알림은 가계부로, 광고·인증번호·메신저 앱·문자는 안 올라감, 메신저 앱 토글은 잠김 | |
| ICN1119A06 (아이폰 18) | 기록 분류에서 활동 → 「공연/영화 관람」 고르기, 일정에 「○○ 내한공연」 넣고 지도·재생 보기 | 티켓 아이콘, 화랑·춘향·윤복 장면(박수→티켓), 일정 시간에 자동 분류 | |
| ICN1119A04 (아이폰 18) | 메뉴 → AI 연결 → AI가 한 일 → 기록 지우기 → 확인 | 목록이 비고, 이미 반영된 변경은 그대로, 취소하면 그대로 | |
| ICN1119A03 (아이폰 18) | 사진 있는 날 홈 아래 반달 보기 → 눌러 펼침 → 다시 눌러 접음 | 펼쳐도 반달이 있고 ﹀, 접으면 ︿(사진링·반달 겹침 없음) | |
| ICN1119A02 (아이폰 18) | 홈 메모 패널에서 확인·일정·메모·내역·AI 탭 보기 | 지출 합계 줄이 없고, 지출 탭에는 있음 | |
| ICN1119A01 (아이폰 18) | 가계부에서 주유소 결제·은행 입금 항목 보기 | 주유 항목은 주유기, 은행 항목은 은행 건물 아이콘 | |
| TGT1119A01 (아이폰 18) | 어제 퇴근 통행료 항목을 2,500원으로 고쳐 남김 → 공항고속도로로 퇴근 → 앱 열기 | 같은 길이 2,500원(출퇴근 할인 없음)으로 들어가고 900원이 되풀이되지 않음, 다른 길로 가면 카카오 예상 금액이 「확인 필요」로 올라옴 | |
| TGT1118A01 | 실제 고속도로 기록에서 영업소 판정 거리 보기 | 150m(지남)·80m(확실함) 기준이 맞는지, 어긋나면 기기 기록으로 다시 맞춤 | |
| TOL1112B01·TOL1112A01·TOL1111A01 | 통행료 길을 되돌아오기(회사 → 집) | 「…통행료 (퇴근)」이 한 번만 같은 금액으로 | |
| 지하철 출근 재생 | SUB1103A01·PLB1103A02·TRN1105A01·SUB1106A01·MAP1106A01·SUB1108A01·PLY1108A01·REV1107A01·STN1103A01·PLY1103A01·DIR1106A01·CAT1102A02 — 지하철로 출근한 날 재생 | 탑승 중 자동차로 안 바뀜, 선로 위 발자국, 환승 때 뒤로 안 튐, 역 이름이 앱 언어 | |
| 버스·자동차 | BRT1113A01·BST1113A01·BSV1113A01·BRV1114A01·BRF1113A01·MOV1110A01·PAW1102A03·BCF1114A01·HMM1101A01 — 버스 탄 날·내 차로 간 날 | 버스가 번호(예: 80번)와 버스 모양으로, 자기 차는 자동차로, 탑승 확인 질문이 뜸 | |
| 식사·머문 곳 | PAY1114A01·SPC1114A01·FBK1104B01·MEA1105A01·CAT1103A01 — 식당에 갔다 결제한 날 | 결제 시각으로 머문 곳·대분류가 확정되고 식사로 나옴 | |

### 두 기기·아이패드

| ID | 할 일(손 순서) | 기대 결과 | 결과 |
| --- | --- | --- | --- |
| BKL1104A01 | 아이폰 2대·아이패드에서 한쪽 백업을 다른 쪽에서 찾기 → 복원 | 목록에 뜨고 내려받아 복원됨 | |
| IPD1102A01 | 아이패드 실기기·분할 화면·듀오 펼침/접힘 | 넓은 화면 배치가 깨지지 않음 | |

### 출시 전 점검 (외부 시험·출시 전에 반드시)

| 항목 | 할 일 | 기대 결과 | 결과 |
| --- | --- | --- | --- |
| LOC1116S01 | `TripLiveLocationService.isAvailable`을 끄고 외부 그룹 빌드에서 확인 | 동행 위치 켜기가 보이지 않음(위치정보법 검토·신고 전, 대표 결정 2026-11-17) | |
| PCC1118A01 | PCC 스위치와 `PRIVACY.md` PCC 줄이 같은 상태인지 | 꺼져 있으면 문구 없음, 켜면 같은 커밋에 문구 | |
| PSH1114A12 | 푸시 권한 항목과 App ID 설정이 짝인지 | 아카이브 서명 성공 | |
| COM1016A01·IAP905G002 | 개인정보 라벨, IAP 보류 상태 | 대표 결정대로 | |

## 검증 기록

### 미니 채팅 「구글 캘린더에 넣어 줘」·「캘린더에 넣어 줘」 외부 캘린더 쓰기 (2026-11-23, CAL1123A01, 대표 지시)

- 명령: `addSchedule`에 `target`(plan|google_calendar|apple_calendar|calendar). 사용자가 캘린더에 넣어 달라고 분명히 말했을 때만 붙고(서버 프롬프트 규칙, `/ai/command`·`/assist` 공용), 없으면 앱 일정만. `calendar`는 구글이 연결돼 있으면 구글, 아니면 기기(애플) 캘린더. 앱 일정(`plans`)은 늘 먼저 만들고, 외부 일정을 넣으면 그 일정에 `externalCalendarID`·`externalEventID`를 묶어 오늘 일정에 두 번 보이지 않게 함(기존 「캘린더로 보내기」와 같은 방식).
- 구글: 스코프 `calendar.readonly` + `calendar.events`, `include_granted_scopes=true`. `createEvent(title:start:end:notes:calendarID:)` = `POST /calendar/v3/calendars/primary/events`(오프셋 든 RFC 3339 + 시간대 이름). 토큰 응답의 허락 범위를 기억해 읽기 전용 연결이면 부르지 않고, 403 `insufficientPermissions`면 「다시 연결해 쓰기를 허락해 주세요」. 일정 내용은 진단 기록에 남기지 않음.
- 애플: `canWriteEvents()`(전체·쓰기 전용 허락), `createEvent`는 고른 캘린더 → 기본 캘린더 → 쓸 수 있는 첫 캘린더(읽기 전용·구독 캘린더 제외), `EKEventStore.save(_:span:commit:)`. 권한을 아직 묻지 않았으면 묻고, 거절이면 설정 안내.
- 피드백: 반영 알림 끝에 「구글 캘린더에 넣었어요.」/「애플 캘린더에 넣었어요.」, 실패면 「…앱 일정에만 넣었어요.」와 이유(미연결·쓰기 권한 없음·권한 없음·쓸 캘린더 없음). 확인 화면 줄에 「구글 캘린더에도」. 넣은 뒤 오늘 일정 목록을 바로 다시 읽음(`ExternalCalendarWrites.version`을 다시 읽기 키에 넣음).
- 검증: 서버 `npm test` 406 통과(새 `calendar-target.test.mjs` 4건), 앱 전체 3326(건너뜀 26) 실패 0(새 `ExternalCalendarWriteTests` 6건), TaptionAssistant 25 통과, 번역 21문구×12언어 점검 실패 0, 구조 지표·import 경계 통과.
- 남은 것: 서버 미배포(배포해야 AI가 `target`을 냄). 실기기에서 구글·애플에 실제로 들어가는지 미확인. 「AI가 한 일」에서 되돌리면 앱 일정만 지워지고 외부 캘린더 일정은 남음. 367 이하 앱은 `target`을 무시하고 앱 일정만 만듦.
- 구글 콘솔 영향: `calendar.events`는 `calendar.readonly`와 같은 민감(sensitive) 범위. OAuth 동의 화면 「데이터 액세스」에 범위를 더해야 하고, 앱이 게시·검증된 상태라면 새 범위로 다시 검증을 받기 전까지 「확인되지 않은 앱」 경고·사용자 100명 상한이 걸림. 테스트 모드면 테스트 사용자만 쓸 수 있고 리프레시 토큰이 7일 뒤 만료됨. 기존 연결 사용자는 한 번 다시 연결해야 쓰기가 됨.
- 구글 콘솔(대표 지시, 2026-11-23): 「데이터 액세스」 민감한 범위에 `calendar.events`를 더해 저장, 새로고침 뒤에도 `calendar.readonly`와 함께 남는 것 확인. 게시 상태는 프로덕션·외부, 앱 인증(검증)은 아직 제출 전(「앱을 인증해야 합니다」), OAuth 사용자 한도 100명 중 2명 사용. 두 범위 모두 미검증이라 연결 때 「확인되지 않은 앱」 화면이 나오고 100명 한도가 그대로 적용됨. 범위 사용 이유·데모 동영상 칸은 비워 둠(검증 제출 때 필요).
- 서버 배포(대표 지시, 2026-11-23): 서버 시험 406 통과 뒤 trip-relay 배포(버전 91c5f216). 배포된 `/openapi.json`에 일정 `target`(`google_calendar` 등)이 들어 있는 것 확인. 빌드 368부터 미니 채팅의 「구글/애플 캘린더에 넣어 줘」가 실제로 켜짐. 기기에서 실제 등록은 아직 확인하지 않음.
- 구글 콘솔(대표 지시, 2026-11-23): 「데이터 액세스」 범위 사용 이유 칸에 대표가 준 영문 사유(399자, 만들기·고치기·기존 일정 보기)를 넣어 저장, 새로고침 뒤 남아 있음 확인. 데모 동영상(YouTube 미등록 링크)은 대표 몫으로 비어 있고, 인증 센터 제출은 하지 않음. 지금 앱은 일정 만들기만 하고 고치기는 아직 없음.

### 미니 채팅: 날씨·검색·연결 AI 고르기·외부 AI 맡기기, 일정 카드 지우기·시간 막대 계획 띠 (2026-11-23, 대표 지시)

- Nova 424(`ModelErrorException`) 원인: `bokki_reply` 도구 스키마의 명령 항목에 `action`만 있어 일정의 `title`·`start`를 낼 수 없었음 → 명령·여행 초안·검색 칸을 모두 적음(`/ai/command`와 `/assist` 공용, 빈 객체 스키마 금지 시험). Nova는 탐욕 디코딩(temperature 0·topK 1)·424 한 번 재시도, 실패 시 오류 종류 이름만 진단 한 줄. 366에서 「오늘 11시 회의」가 일정으로 들어가는 것 대표 확인.
- 날씨: 앱이 시간 막대에 그리는 오늘 날씨(`model.snapshot.weather`)를 요약(지금 기온·상태·최저/최고·지금부터 강수확률 최댓값·시간별 6칸, 좌표 없음)해 `context.weather`로 보냄. 서버는 칸·범위 검사 후 프롬프트에 넣고 「다른 날씨 앱을 쓰라」는 답 금지. 체감온도는 앱에 값이 없어 보내지 않음.
- 검색: `bokki_reply.search {scope: records|places|trip_pack, query, city?, category?}`. records는 서버가 결과 없이 돌려주고 앱이 미니 채팅을 닫은 뒤 상단 통합 검색(내 기록 칸)을 그 말로 엶. places·trip_pack은 서버가 Algolia(도시·분류 필터) → TourAPI → 카카오 순으로 찾아 장소 좌표를 붙여 앱에만 줌(AI에게는 좌표 없음). 앱은 장소 카드에 [지도](핀 띄우기)·[일정](다음 정시 1시간, 확인 뒤 반영), 결과가 없으면 [지도 검색에서 찾기]. 서버에 `ALGOLIA_APP_ID`·`ALGOLIA_SEARCH_KEY`가 없어 지금은 카카오로만 찾고 응답에 `notice: algolia_not_configured`(대표 몫: 키 등록). `TripPackSearch`는 화면에서 쓰는 곳이 없어 연결하지 않음.
- 연결 AI: 미니 채팅 보내기 단추 아래 AI 고르기(기본 AI / 연결한 AI(수정 가능·만료 전) / 없으면 「AI 연결하기」). 연결 AI를 고르면 `/ai/command`를 거치지 않고 작업 큐에 `mini_chat` 종류로 `target`(연결 id)을 붙여 보냄. 서버 AI 실패·한도 초과 때는 [메모로 저장] 옆에 [○○에게 맡기기](여러 개면 메뉴). 서버: `TASK_KINDS`에 `mini_chat`, `target`이 있는 일은 그 연결만 가져감, 미니 채팅이 우선순위 맨 앞, MCP `get_ai_tasks` 설명에 처리 방법(도구로 반영 후 result에 짧은 답). 채팅이 열려 있는 동안 10초마다(최대 5분) 결과를 받아 답을 보임.
- 일정 카드: 「일정」 칸의 앱 계획 카드를 누르면 「일정 지우기」 확인(여행 일정·정류장에 묶인 계획은 그 묶음째). 시간 막대 왼쪽 반에 그날 앱 일정 띠를 다시 그림(대표 결정 「계획 띠 다시 켜기」).
- 검증: 서버 `npm test` 400 통과, TaptionAssistant 패키지 25 통과, 서버 배포 `bb90a8b9`→`0fba1fa2`→`516afab4`→`0816b6d7`. 앱 전체 3320(건너뜀 26) 실패 0, 번역 점검 실패 0, 구조 지표·import 경계 통과.
- 실기기 미확인: 날씨 질문 답, 검색 카드·지도 핀, AI 고르기 메뉴, 연결 AI에게 맡긴 뒤 답 표시.
- 배포(TFB1123A03): TestFlight 367 처리 VALID·내부 그룹 연결 확인, 외부 그룹 「TP 지인 테스트」 연결·베타 심사 APPROVED(IN_BETA_TESTING). 서버에 `ALGOLIA_APP_ID`·`ALGOLIA_SEARCH_KEY`·`ALGOLIA_WRITE_KEY`는 대표가 등록함. 첫 색인은 못 함: R2 `taption-trip-public`에 `packs/trip/<도시>/<판>/items.json`이 하나도 없고(계절 팩만 있음), 저장소에는 가짜 시드(`seed/trip/_fixture`)뿐이며, `/search/packs/settings`·`/search/packs/index`는 앱 주인 키만 받는데 이 Mac에는 없음. 그때까지 places·trip_pack 검색은 빈 색인을 지나 TourAPI·카카오로 찾음.
- 첫 색인 준비(대표 선택 1): 실제 도시 시드 `seed/trip/tokyo`(18곳)·`seed/trip/osaka`(16곳)를 만듦. 공개 명소·공원·시장·상점가·역만 넣었고(식당은 폐업 위험으로 뺌), 좌표는 지도로 하나하나 대조하지 않은 근삿값이라 `checkedBy: 클로드`. 팩을 빌드해 R2 `packs/trip/{tokyo,osaka}/1/{items,index}.json`에 올림. 서버에 운영자 토큰 길 `POST /search/admin/settings`·`/search/admin/index`(CLASSIFIER_ADMIN_TOKEN, 앱 주인 키로는 못 엶) 추가, 운영 콘솔 `search-index.mjs`. 서버 `npm test` 401 통과, 콘솔 시험 53 통과. 서버 배포 `9f4de696`(대표 승인), 토큰 없이 부르면 두 길 모두 401 확인. 맥북에 기존 `CLASSIFIER_ADMIN_TOKEN`이 없어(환경 파일·키체인·콘솔 저장소) 대표 지시로 새 랜덤 토큰(32바이트)을 만들어 서버 시크릿과 콘솔 저장소에 같은 값으로 넣음(값은 출력하지 않음). `search-index.mjs tokyo:1 osaka:1`로 설정·동의어 적용 후 도쿄 18·오사카 16 색인. 검색 전용 키로 Secured Key를 받아 확인: 도시 필터가 걸려 오사카 키로는 센소지가 안 나옴, 「센소지」「신사→메이지 신궁」「스시→쓰키지 장외시장」(동의어)「skytree」「역」「야경」「오사카성」「시장」「신칸센」 맞음. 「전망대」는 처음에 두 도시 모두 0건이었음 → 원인: `queryLanguages`의 첫 언어가 검색어 분절을 정하는데 `ko`가 앞이면 색인 토큰과 어긋남(`ja`가 앞이면 맞음, 실측). `["ja","ko","en"]`으로 바꿔 서버 402 통과·배포 `5f24a96a`·설정 다시 적용 후 「전망대」(도쿄 타워·스카이트리 / 우메다 스카이 빌딩·쓰텐카쿠), 「전망」, 「덴진바시」 부분어까지 찾힘, 다른 검색어 결과는 그대로. 다시 색인한 직후 수 초~30초는 반영 전이라 0건이 나올 수 있음. 확인용으로 검색 전용 키 2개를 서버에 등록함(데이터 읽기 권한 없음).

### 리뷰 1~10번 수정·시험 격리·하루 저장소 v3 동시 열기 (2026-11-22~23, TFB1122A04·TFB1123A01)

- 리뷰 1~5번(`5611c566`): `/ai/command` 같은 작업 번호 재요청은 다른 사용자·끝난 작업이면 409, 실패한 작업만 다시 열어 처리(진행 중이면 앱이 60초 뒤 재시도), 오답 노트 칸을 AES-GCM으로 봉인(학습 키 없으면 저장 안 함, 운영 콘솔이 풀어 읽음·옛 평문 줄 호환), 오프라인 큐의 중복 응답을 버리지 않고 알림, [수정] 대상 캡처 경합 제거, 지출 1건 짝짓기는 같은 가게일 때만, 한 달 영상 표본 캐시 v4(이동 수단 입히기 전 원본 저장, 헬스킷 실패 날은 캐시 안 함, v2·v3 삭제).
- 리뷰 6~10번(`b914b9e4`): 쿼터 날짜·달 키는 앞으로만 움직여 시간대 왕복으로 하루 상한이 리셋되지 않음, 학습 내보내기 (때, 번호) 복합 커서로 같은 밀리초 줄 누락 없음(옛 `since` 호환)·야간 배치 목록별 커서, 규칙 적중 수를 야간 배치가 세어 `/ai/admin/rules`에 올림, 헬스킷 걸음은 분당 40걸음 이상만 걷기 구간, 겹친 이동 구간은 나중 시작이 이기도록 정리.
- 시험 격리(`3ae0dc0a`): `SensorTimelineRefreshTests`가 시뮬레이터에 남은 주변 장소 이름 캐시로 로컬에서만 실패하던 것을 `setUp`에서 `NLENearbyPlaceNames.removeStored()`로 비움.
- 하루 저장소 v3(`f4d14f0e`): 열기 전 점검(읽기 전용) 연결에도 `busy_timeout` 5초 — CI `testConcurrentColdOpensInitializeOneV3Schema` 간헐 실패 수정, 해당 시험 15회 반복 0 실패.
- 검증: 앱 전체 3315(건너뜀 26) 실패 0, 서버 `npm test` 390, 운영 콘솔 50, 패키지 90 통과, CI 통과. 서버 재배포 `dc3a8d5e`→`30465253`(`/ai/*` 인증 없으면 401 확인). TestFlight 364·365 처리 VALID·내부 그룹 연결.
- 실기기 미확인: 아이폰 11에서 미니 채팅 재시도·오답 노트·한 달 영상 걷기 동작.

### MVR1121A03 · 한 달 기록 영상 이동 동작을 앱 이동 구간 값으로 (2026-11-22, 대표 결정 「앱 이동 구간 값 사용」)

- 원인: 영상 캐릭터 동작이 센서 점 판정만 써서 차 안에서 걷기로 잡힌 점이 걷기 동작으로 나옴(실기기 원본 2일치에서 자동차 구간 27건이 걷기). 앞 세션의 구간 다수결 방식은 개선 없음.
- 해결: 앱이 저장한 `TravelSegment`의 이동 수단을 영상 표본과 표본 캐시에 입히고(캐시 표본에도 읽을 때마다 다시 입혀 사용자가 고친 값 반영), 오버레이는 구간 안이면 구간 값을 먼저 쓴다. 구간 밖은 예전처럼 센서 판정·속도.
- 검증: 같은 실데이터 시험(로컬 전용, 커밋 안 함) 자동차 734/불일치 0·걷기 81/불일치 0(이전 27건), 렌더 완료. 단위 시험 3건(`MapHomeRangePlaybackTests`) 통과. 앱 전체 3,336건 통과·StoreKit 1건은 시뮬레이터 앱 실행 실패로 단독 재실행 통과(이번 변경과 무관). 남은 것: 아이폰 11 Pro에서 한 달 기록 영상 확인.

### HWK1122A01 · 구간 영상 걷기는 헬스킷 걷기 인식만 씀 (2026-11-22, 맥·시뮬레이터 iPhone 17)

- 대표 결정 2026-11-22: 센서가 걷기여도 헬스킷이 같은 시각 걷기로 인식하지 않았으면 걷기로 쓰지 않는다. 구현은 평균 속도 대체(구간 수단 유지 아님).
- 단위 시험 `MapHomeRangePlaybackTests`·`TravelMapTests`·`MapHomeRangeRenderBenchTests`: 47 실행, 실패 0, 건너뜀 1 (`build/validation/HWK1122A01/unit.log`).
- 실데이터 재실행(원본 2일 export, 임시 시험 파일 사용 후 되돌림): 자동차 구간 734 일치·불일치 0, 걷기 구간 80 일치·불일치 1, 자동차→걷기 0건 (`build/validation/HWK1122A01/real2.log`).
- 한계: 원본 export에는 시각별 헬스킷 기록이 없어 travel 기록의 헬스킷·Watch 걸음 근거를 대체로 썼다. 실제 헬스킷 판정과 같은 수치가 아니다.
- 머지 뒤(7895103c) 같은 실데이터 시험 다시 실행(2026-11-22 메인): 자동차 734/불일치 0·걷기 81/불일치 0, 렌더 완료. 머지 코드는 앱 이동 구간 값(MVR1121A03)과 헬스킷 걷기 조건을 함께 쓴다(구간 안은 구간 수단, 구간 밖 걷기는 헬스킷 인식 때만). 집 아이콘은 「집·직장 주변 가리기」가 켜지면 숨기는 지금 방식 유지(대표 결정 2026-11-22). 남은 것: 아이폰 11 Pro에서 실제 헬스킷 기록으로 확인.

### AIR1114A01 · 동시 완료 보고가 덮어쓰던 문제 닫음 (2026-11-22)

- 2026-11-14 `bc53f9b3`(AIX1114A01 P2)에서 일 목록을 기기별 Durable Object(`taskFinish`·`taskClaim`, 차례로 처리)로 옮겨 이미 해결되어 있었다. 서버 시험 `tasks: five results sent at once all land (AIR1114A01)` 통과(2026-11-22 다시 실행), 오늘 서버 배포(버전 `9b8ba6b6`)에 포함. 남은 작업 색인과 상세에서 뺌.

### AI1121A01 · 앱 안 AI 대화(AWS Bedrock) (2026-11-21, 맥·시뮬레이터 iPhone 17)
- 서버: `node --test test/*.test.mjs` 349개 실패 0(새 `test/bedrock.test.mjs` 14개: SigV4 AWS 공개 시험 벡터 get-vanilla·post-vanilla 일치, 모델 ID `:` 이중 인코딩, 비밀 키가 요청·응답에 없음, 좌표·카드번호·일기 칸이 Bedrock 본문에 없음, 하루 호출·토큰·서버 전체 한도 429 + Retry-After, maxTokens 상한, 상류 오류 본문 숨김, 큐에 넣지 않음). 키는 모두 가짜, 상류는 부르지 않음.
- 패키지: `swift test --filter "AssistantConverseTests|AppleModelRouterTests"` 7 + 15개 실패 0.
- 앱: Debug 빌드 `** BUILD SUCCEEDED **`(시뮬레이터 99AC6F35, 로그 `build/validation/AI1121A01/app-build.log`). 새 파일 경고 0. 화면은 다른 세션이 시뮬레이터를 쓰는 중이라 열어 보지 못함. 실기기·실제 Bedrock 호출 없음(키·배포 전).

### CRV1120A01 · 코드 검토 P0 15건 수정 (2026-11-20, 대표 요청 「P0 16건 전부」, 시뮬레이터 iPhone 17)
- 서버(`server/trip-relay`, 53bb8157): S1 `set_rule_enabled`·`ruleOps` 켜기·끄기에 `onlyAI` 검사(AI는 사용자 규칙을 켜고 끌 수 없음), S2 카카오 키워드·이미지·사진 출처·구글 fetch 예외를 502 `upstream_failed`로, S4 일이 상한(100)을 넘고 끝난 것이 없으면 열린 일을 지우지 않고 `failed`+`reason: "overflow"`로 표시(다음 추가 때 정리), S5 명령 결과(`saveResults`)·활동 추가 칸(`saveExtras`) KV 읽기-수정-쓰기를 주인 DO 잠금(`claim`/`release`)으로 직렬화(잡지 못하면 503 `busy`+`Retry-After`). S3은 코드 대신 README에 Cloudflare 속도 제한 규칙 안내(이어받기가 조각마다 Worker 한도에 걸리지 않게). `npm test` 313건 통과(새 `test/review-p0.test.mjs` 5건).
- 앱·패키지: D1 키체인 교체를 `SecItemUpdate` 먼저·없을 때만 `SecItemAdd`(실패해도 옛 키 유지), D2 `rawDigest` 스캔을 읽기 트랜잭션 안에서, D3 복원 `recover`가 메모 합치기 표시를 읽지 못하면 아무것도 지우지 않음, D4 백업 엔진 대기자가 취소됐으면 차례가 와도 시작하지 않고 자리를 넘김(시험 추가), D5 `PRAGMA journal_mode=WAL` 결과를 읽어 WAL이 아니면 재시도 후 오류, D6 공유 세션 `deinit`(고리 취소·스트림 닫기)과 ping 고리 `[weak self]`(시험 추가), D9 설정 백업 앞 취소 확인, T-03 시즌 팩 날짜 파싱 월·일 검증(「2026-13-40」은 nil, 시험 추가).
- CI: 패키지 6개 추가(Assistant·ClassifierEngine·PlanStore·TripShare·WatchSync·SeasonPackKit), relay 작업에 trip-relay·운영 페이지 시험, 앱 단위 시험 작업(`app-tests`, main 푸시·매일 밤만) 추가. 같은 패키지를 이 맥에서 `swift test`로 돌려 모두 통과함(Core 90·Assistant 25·Classifier 38·Store 27+37·TripShare 83·WatchSync 59·SeasonPackKit 111). 새 워크플로는 GitHub에서 아직 돌려 보지 않았다.
- 한계: D1 키체인과 D3 meta 실패, D5 다른 연결이 열린 때의 WAL은 단위 시험으로 만들기 어려워 코드 검토로만 확인했다(실기기·실제 재현 전). D4는 대기 중 취소 시 대기 자체가 앞 작업이 끝날 때까지 이어질 수 있다(그 뒤 시작하지는 않음).

### FLT1119A01 마무리 · 화랑이 말풍선·지구본 환승 점 (2026-11-20, 대표 요청, 시뮬레이터 iPhone 17)
- 출발 4시간 전부터 출발까지 화랑이 말풍선(「곧 출발! 공항에 06:05까지 가요 ✈」, 지연이면 「AB123 65분 지연, 새 출발 10:10」)을 기존 말풍선 저장소(event)로 넣는다(`FlightBubble`). 사용자가 숨긴 말풍선은 다시 켜지 않고 같은 일정은 같은 id로 갱신한다. 지구본에서 36시간 안에 같은 공항에서 이어 타는 환승 공항은 번호 없는 작은 점으로 그린다(`FlightLayoverMarks`, 지도 핀은 그대로).
- 앱 전체 `-only-testing:TaptionPlanTests` 3,246건 중 통과 3,220·실패 0·건너뜀 26(`build/validation/FLT1119A01/full4.xcresult`). 번역·구조·경계 통과.
- TestFlight 355는 올리지 못했다: 아카이브가 서명에서 실패(「No Accounts」, 새 확장 앱 ID `com.taption.plan.share`의 App Groups 프로필 없음). 번호는 되돌려 354 그대로. 대표가 개발자 포털에서 앱 ID 등록(App Groups `group.com.taption.plan`) 뒤 다시 올린다.
- 눈으로 못 본 것: 말풍선 실제 표시, 지구본 환승 점 모양.

### FLT1119A01 6단계 · 공유 확장 「BOKKI Plan에 넣기」 (2026-11-20, 대표 「진행」, 시뮬레이터 iPhone 17)
- 새 타깃 `TaptionPlanShare`(번들 `com.taption.plan.share`, App Group `group.com.taption.plan`)를 앱에 포함. 글·링크·`.pkpass`를 기기 안 보관함(`FlightShareStore`)에만 두고 앱이 `FlightShareIntake`로 읽어 반영한다. 탑승권은 `FlightPassReader`가 `pass.json`에서 편명·공항·날짜·시각만 읽는다.
- 앱 전체 `-only-testing:TaptionPlanTests` 3,241건 중 통과 3,215·실패 0·건너뜀 26(`build/validation/FLT1119A01/full3.xcresult`), 공유 시험 21건 포함. 빌드 산출물에 `PlugIns/TaptionPlanShare.appex`와 Info.plist(`com.apple.share-services`, 번들 버전 354) 확인. 구조 점검·경계·`check.py` 통과. 시즌 팩 추가분 머지(`d65603dc`)도 같은 시험에 들어 있다.
- 확인 안 한 것: 실제 공유 시트에서 확장이 뜨는지, `.pkpass` 공유, 서명(앱 ID `com.taption.plan.share` 등록 필요). 확장 문구는 한국어·영어만이다.

### FLT1119A01 · 여행 모드 항공편 조회·다구간 환승·알림 파서·준비물 카드 (2026-11-20, 시뮬레이터 iPhone 17, 맥 Node·SwiftPM, 비야 지시서 20261119-2330)
- 단계별 커밋(메인 세션, 푸시 전): ① 공항 카탈로그 236곳·구간·환승·도착 역산 `e2184a2d` ② 서버 `/flights` `a5698f9b` ③ 앱 조회·고르기 화면·저장 필드 `578f2bd4` ④ 알림 파서 8유형·병합 엔진 `b75d16bd` ⑤ 앱 연결·준비물·브리핑 `da4b5bf1` ⑥ 당일 배너 `5d524ee2`.
- `TaptionRouteEngine` 163건·`TaptionPlanStore` 37건 통과(저장 호환: 항공·준비물 선택 필드가 nil이면 예전 바이트 그대로). 서버 `npm test` 308건 통과(기존 292 + `flights` 13 + 연결 3). 앱 전체 `-only-testing:TaptionPlanTests` 3,233건 중 통과 3,207·실패 0·건너뜀 26(`build/validation/FLT1119A01/full.xcresult`). 구조 점검·앱/엔진 import 경계 통과, `check.py` 실패 0(새 문구 12개 언어 번역을 메인 세션이 채움).
- 시험 중에 잡은 결함: 긴 한글 글에서 화살표 정규식이 제곱 시간으로 느려짐(5,900자 파싱 7초 → 0.02초, 입력 길이 상한·이름 길이 제한), 같은 예약번호의 귀국편이 출국 카드에 합쳐지던 병합 결함(편명·날짜가 다르면 후보에서 뺌), 비행 시간을 적어도 「어림」으로 표시되던 값.
- 상류 공공데이터 응답 칸 이름은 상세 페이지에 없어 확인하지 못했다(요청 변수·일 500회·오류 코드만 확인). `FIELD` 후보 이름으로 읽고 출발 조회·운항현황·한국공항공사 주소는 추정이다. 서버 키가 없어 상류를 실제로 부르지 않았다.
- 눈으로 못 본 것: 항공편 고르기 시트·당일 배너·준비물 목록·확인창 화면, 알림 실제 도착, 단축어 자동화 동작, 알림톡이 「알림 › 앱 푸시」로 잡히는지. 6단계 공유 확장은 이어서 만들었다(아래 FLT1119A01 6단계 절). 화랑이 말풍선·지구본 환승 점은 만들지 않았다.

### MSC1119B01 · 오분류 표본 「서버로 보내기」와 맥 집계 스크립트 (2026-11-19, 시뮬레이터 iPhone 17 + 맥 Node, 작업 폴더 `/Volumes/TaptionPlanBuild/src-MSC1119B01`, 브랜치 `msc1119b01-upload`)

- 서버 `npm test`: 292건 통과·실패 0(기존 286 + `classifier-report.test.mjs` 6). 서버 코드는 바꾸지 않음(읽기 길 `GET /classifier-samples/admin`과 주인 키 업로드가 이미 있음).
- 앱 단위 시험: 표적 `MisclassificationUploaderTests`(8)·`MisclassificationCollectorTests` 22건 통과. 전체 `TaptionPlanTests` 3,184건 실행·통과 3,158·실패 0·건너뜀 26(`build/validation/MSC1119B01/unit-1.xcresult`). 앞의 두 번은 「test runner hung before establishing connection」로 0건이라 `hung-unit.log`·`hung-unit-1.log`로 남기고, 시뮬레이터를 껐다 켠 세 번째에 통과.
- 시험이 확인한 것: 450건 → 200·200·50건으로 나눠 주인 키(Bearer)로 `POST /classifier-samples`, 201 받은 묶음만 기기에서 비움 / 옵트인 꺼짐이면 요청 0건 / 두 번째 묶음에서 429면 더 보내지 않고 250건 남김 / 500이면 전부 남김 / 서버 주소 없으면 `notReady` / 0건이면 아무것도 안 보냄 / 미리보기 JSON 열쇠가 표본 형식과 같고 연도·좌표 없음 / `remove(ids:)`는 순서를 지키고 남의 줄은 안 건드림.
- 구조 점검 `architecture-metrics.py --check docs/architecture-baseline.json` 통과. l10n `extract.py`→`check.py`(실패 0)→`generate.py`: 새 문구 16개 × 12개 언어(직접 번역, 별도 AI 검수 없음) 덧붙임, `generate.py`는 이 작업 폴더에서 돌림(병합 때 `source.json`·`unread-report.json` 충돌은 ours 후 재생성). pbxproj 파일당 4곳 수동 등록(빌드로 확인).
- 확인 안 함: 화면 눈 확인(시뮬레이터·실기기 모두), 실제 서버에 보내기(서버 미배포라 대표 몫).

### BRG1119A01 · 공용 공지 올리기 도우미와 비야 공지 게시 요청 절차 (2026-11-19, 맥 Node `node --test`, 서버 코드만)
- 배경: 공지는 R2에 쓸 수 있는 Cloudflare 로그인 맥(대표·대표가 시킨 클로드 코드)만 올릴 수 있다. 대표 선택(「비야도 올릴 수 있게 하기」)에 따라 비야는 문서로 요청하고 클로드 코드가 대표 승인 뒤 올리는 절차를 `pickle-bridge/README.md` 10절·`AGENTS.md` 12절에 적었다. 비야가 R2에 직접 쓰는 길·서버 쓰기 엔드포인트는 만들지 않았다.
- `server/trip-relay/scripts/announce.mjs`: 지금 올라간 공지에 합치기(같은 id는 바꿈·새 것은 앞·`--remove`·`--clear`·`version`+1), 스키마 검사(id·길이·HTML 금지·kind·ISO 8601 오프셋·빌드·https 링크·언어 표), 미리보기(추가·바뀜·그대로·내림), `--upload`가 있을 때만 `wrangler r2 object put … --remote`.
- 시험 `test/announce-script.test.mjs` 5건 추가, `npm test` 286건 통과·실패 0. 실제 서버를 읽는 미리보기(업로드 없음)로 추가·내림·거부 동작을 확인했다.
- 하지 않은 것: 새 공지의 실제 업로드(대표가 올릴 내용을 정하면 한다), 비야 공지 게시 요청 실제 처리(아직 요청 없음).


### ANN1119A01 · 공지 닫기·재실행 실기기 확인 (2026-11-19, 아이폰 18 Pro Max, 대표가 고른 확인, 354)
- 배너의 X로 닫으면 사라지고, 앱을 다시 실행해도 같은 공지(`test-notice-1119`)가 다시 뜨지 않는다(대표 확인). 닫은 id를 기기에 기억하는 동작이 실기기에서 확인됐다.
- 남은 미확인: 배너를 눌러 상세 시트가 열리는지, 새 공지(다른 id)가 올라오면 다시 뜨는지, 30분 쿨다운·304.


### ANN1119A01 · 공지 배너 실기기 확인 일부 (2026-11-19, 아이폰 18 Pro Max, 대표가 고른 확인)
- R2에 첫 공지(`test-notice-1119`, 「공지 테스트」, `info`)를 올린 뒤(`curl`로 서버 응답 200·ETag 확인) 앱을 확인. 처음엔 안 떴는데 기기에 설치된 앱이 353이어서였다(`devicectl device info apps`로 확인, 설정 파일에 `announcement.*` 없음). TestFlight로 354로 업데이트한 뒤 **홈 위쪽에 공지 배너가 뜬다**(대표 확인).
- 미확인: 배너의 X로 닫기, 앱 종료·재실행 뒤 다시 안 뜸, 배너를 눌러 상세 시트, 30분 쿨다운·304 동작. 이 항목은 `## 실기기 확인 목록`의 ANN1119A01 줄에 남겨 둔다.
- 참고: 이번 확인으로 R2 공지 배급(R2PUB1119A01 서버·ANN1119A01 앱)이 실제 서버와 기기에서 끝까지 이어짐을 확인했다.


### SRV1119A04 · 서버 재배포(R2 공지·오분류 표본·통행료 고정표) (2026-11-19, 대표가 터미널에서 실행, 확인은 맥에서 curl)
- 대표가 순서대로 실행: R2 버킷 `taption-trip-public` 생성 → `wrangler.local.toml`에 `PUBLIC_BUCKET` 바인딩 → D1 마이그레이션 `0002_misclass_samples.sql` 원격 적용(성공) → `CLASSIFIER_ADMIN_TOKEN` 비밀값 등록(성공) → `npm test` 281건 통과 → `npx wrangler deploy`. 새 버전 `b5342cff-8ca6-4e18-80d6-5d01e05b9148`, 바인딩에 R2가 붙음. 이후 재배포로 현재 운영 버전은 `2a763268-3f80-416e-844f-cd1afa93b331`.
- 배포 뒤 읽기 전용 확인: `GET /public/announcements` 200 `{"version":0,"items":[]}`+`no-store`, `POST /classifier-samples`(키 없음) 401, `GET /classifier-samples/admin`(토큰 없음) 401, `/public/assets/packs/none.json`·허용 밖 접두어 404.
- 하지 않은 것: 첫 공지 `r2 object put … --remote` 업로드(올릴 내용 미정), 앱의 「보내기」 업로드, 실제 표본 저장·운영자 읽기(토큰 있는 호출), 아이폰에서 공지 표시 확인.
- 알아 둔 점: 실행한 터미널 두 곳에 포털·카카오 키가 화면에 그대로 찍혔다. 코드·문서·커밋에는 쓰지 않았고, 대표가 필요하면 재발급을 판단한다.


### TGT1119A03 · 영업소 위치 고정표 채움 (2026-11-19, 대표가 로컬에서 `scripts/ex-units-fill.mjs` 실행)
- 대표가 도로공사·카카오 키로 스크립트를 한 번 돌려 `server/trip-relay/src/ex-unit-prefix.js`에 영업소 126개(포털 목록 398개 중 포털에 위치가 없던 것을 카카오 장소 검색으로 찾음, `geo: "kakao"`)가 들어갔다. 126개 모두 한국 좌표 범위 안(위도 33~39·경도 124~132)이다.
- 카카오에서도 못 찾은 66개는 휴게소·분기점(JC)·본선·「(테스트)」·「(개)」 이름 등 일반 영업소가 아닌 것이 대부분이라 위치 없이 남는다(서버는 이들을 다시 찾으려 하지만 결과가 없으면 30일 동안 다시 묻지 않는다).
- 서버 시험 `npm test`: 280건 통과·실패 0. 실제 배포는 대표 몫이며 이 파일은 배포해야 서버에 반영된다.
- 한계: 카카오가 찾은 좌표는 영업소 부스가 아니라 IC·톨게이트의 대표점이라 앱의 「확실함」 기준(80m)보다 오차가 클 수 있어 「확인 필요」로 올라올 가능성이 있다. 앱은 영업소 목록을 7일 캐시한다.

### SEA1119A01 · 시즌 이벤트 팩 프레임워크와 크리스마스 팩 (2026-11-19, 시뮬레이터 iPhone 17, 비야 브리지 `20261119-2212-season-pack-framework`)

- `swift test --package-path Packages/SeasonPackKit`: 77건 통과·0 실패. 앱 Debug 빌드 성공. `-only-testing:TaptionPlanTests`(`-parallel-testing-enabled NO`): xcresult 통과 3,150·실패 0·건너뜀 26(새로 깨진 시험 없음).
- `architecture-metrics.py --check` 통과, `check-app-engine-import-boundary.sh` 통과. Release 오브젝트에 `-seasonPackDate`·`-seasonPackPreview` 문자열 없음(DEBUG 전용 확인).
- 시뮬레이터에서 눈으로 보지 않은 것: 트리·산타·의상 렌더, 아이콘 위치, 캐럴·가사 시각. 아이폰 11 Pro 확인은 `## 실기기 확인 목록`의 SEA1119A01 줄. 로그 `build/validation/SEA1119A01/`.
- SEA1119A01 추가(2026-11-20, 대표 요청): 크리스마스 복장을 앱 코드 리그가 모든 동작에 같게 그림 — 산타 모자(그림 파일)·빨간 코·사슴뿔 머리띠(금 방울·호랑가시)·빨간 목도리·초록 꼬리 리본, 세 고양이 동일(`slots.costume`, `HwarangSeasonLook.swift`). 겉옷·목도리·뿔 그림 레이어는 쓰지 않음. 트리 전구는 꺼진 그림 + 매니페스트 `bulbs`로 런타임 시퀀스(추격 6초→홀짝 3초→숨쉬기 2초, 11초 주기), 트리가 나오는 동안 날씨와 무관한 눈꽃송이(`effects.snow`, 동작 줄이기는 정지, 저전력은 절반·12fps). 시뮬레이터 렌더로 3마리×6동작 머리·코·뿔·목도리·리본 확인, 트리 전구 3시점 확인. 패키지 시험 80개 통과.
- SEA1119A01 추가(2026-11-20, 대표 요청 「크리스마스 팩을 파일 하나로 서버에 올리고, 앱 실행 시 확인·내려받기·이어받기」): 요청 기록 — 팩 하나 = `.bpack` 파일 하나(압축 없는 컨테이너 `SeasonPackArchive`), 카탈로그 `packs/season/index.json`에 `archive{key,bytes,sha256}`·`windows`, 서버는 기존 Worker `/public/assets/`(Range·ETag·304 이미 지원, 서버 코드 무변경), 받기는 백그라운드 `URLSession`(`SeasonPackBackgroundEngine`)·`resumeData`·부분 파일 디스크 보관·Range/ETag 불일치 시 처음부터·셀룰러 2MB·디스크 여유 확인·진행률 `SeasonPackCenter.downloadStatus`(설정 「시즌 팩 업데이트」 줄), 설치는 크기·SHA-256 → 임시 폴더 → 원자적 교체·실패 시 이전 팩 유지·`discard` 롤백, 만들기 `scripts/season-pack/build_bpack.py`. 시험 `ArchiveAndDownloadTests`(재개·앱 재시작 뒤 이어받기·쿨다운 우회·해시 불일치·카탈로그 변경·경로 탈출·크기 부풀림·롤백·실제 시드 라운드트립), 파이썬으로 만든 `.bpack`을 Swift가 풀어 설치하는 것도 확인. 올리기·버킷은 대표 몫(`docs/SEASON_PACK_PLAN.md` 9절).

### MRG1119B01 · 시즌 팩(SEA1119A01)·표본 보내기(MSC1119B01) 머지 검증 (2026-11-19, 메인 세션, 시뮬레이터 iPhone 17)
- 시즌 팩만 합친 main: `SeasonPackKit` 패키지 77건 통과, import 경계·구조 점검 통과, 앱 전체 단위 시험 3,176건 중 실패 0·건너뜀 26(`build/validation/SEA1119V01/unit2.xcresult`). 첫 실행은 시험 실행기가 연결 전에 멈춰 코드 실패가 아니었고, 시뮬레이터를 껐다 켜서 다시 돌려 통과.
- 표본 보내기까지 합친 main: 서버 `npm test` 292건 통과, 구조 점검 통과, `check.py` 실패 0(시즌 팩의 「시즌 팩 음원 출처」 12개 언어 번역을 메인 세션이 채움). 앱 전체 단위 시험 3,184건 중 3,157 통과·실패 1·건너뜀 26(`build/validation/SEA1119V02/unit3.xcresult`).
- 실패 1건은 `MapHomeVectorRouteRenderingTests.testRoutesRemainVisibleAcrossZoomAndOffscreenRoundTrip`(위 PRF1117A02 기록에도 있는 `UIWindowScene` 없음 간헐 실패). 이 시험만 2회 다시 돌려 1회 통과·1회 실패라 이번 머지와 무관한 간헐 실패로 본다.
- 눈으로 못 본 것: 시즌 팩 트리·산타·의상·캐럴 화면, 표본 「서버로 보내기」 시트. 아이폰 11 Pro 확인은 대표 몫.

### TFB1119A04 · TestFlight 354 (2026-11-19, 대표 선택 「지금 354 빌드 올리기」)
- `scripts/testflight/release.sh --yes --request-id TFB1119A04`를 빌드 잠금 안에서 실행해 종료 코드 0. 빌드 번호 353 → 354, 산출물의 앱·위젯·Watch·Watch 위젯 네 번들이 모두 354(`pbxproj`의 `CURRENT_PROJECT_VERSION`과 네 `Info.plist` 일치).
- 처리 `VALID`, 내부 그룹 「TP Taption Plan 내부 테스트」 연결, 그룹 화면의 빌드 354 노출, 테스터 1명 노출(`build/validation/TFB1119A04/testflight-report.json`, git 무시 대상).
- 담긴 것: 공지 배너(ANN1119A01)·에너지 곡선 카드(ENC1119A01)·분류 개선 데이터 설정 행(MSC1119A01)·12개 언어 번역(TRN1119A01)·`ask_user` 시험 수정(TIM1119A01). 서버 변경(CLS1119A01·R2PUB1119A01)은 앱 빌드와 무관하며 배포 전.
- 한계: 설치·실행·화면 확인은 하지 않았다(업로드·처리·그룹 연결까지). 외부 테스터 그룹(TP 지인 테스트)에는 연결하지 않았다. 공지는 R2 업로드 전이라 보이는 것이 없다.


### CLS1119A01 · 오분류 교정 표본 서버 엔드포인트 (2026-11-19, 맥 Node `node --test`, 서버 코드만, 앱·Xcode 시험 없음)
- `cd server/trip-relay && npm test`: 280건 실행, 통과 280, 실패 0, 건너뜀 0(기존 271건 + 새 `test/classifier.test.mjs` 9건, 가짜 D1 `FakeD1`은 `0002` 마이그레이션도 실행·`batch` 추가). 새 의존성 없음.
- 확인한 것: 정상 업로드와 `accepted/duplicates/rejected`·같은 id 무시, 허용 목록 검사(모르는 열쇠·한글·긴 글·범위 밖·좌표 열쇠·사용자 지정은 `custom`만), 형식·버전·건수(200)·1MB(413), 주인 키 필요(401)·표에 주인 키 원문 없음·주인 키로 읽기 405, 하루 2,000건(429·`retry-after: 3600`)·다른 주인 영향 없음·25시간 뒤 재개, 1년 지난 표본 삭제, `DELETE`는 내 표본만, 운영자 읽기(토큰·`since`/`limit`·owner·받은 시각 미노출·토큰 없으면 503), D1 바인딩 없으면 503.
- 하지 않은 것: 배포·`wrangler d1 migrations apply`·비밀값 등록(대표 몫), 실제 D1 호출, 앱의 「보내기」 업로드 코드·맥 학습 스크립트(후속).


### TRN1119A01 · 새 문구 20개 12개 언어 번역 채우기 (2026-11-19, 대표 선택 「제가 번역해 채우기」)
- 대상: 공지(ANN1119A01)·에너지 곡선(ENC1119A01)·분류 개선 데이터(MSC1119A01)의 새 문구 20개 × 12개 언어(ja·zh-Hans·zh-Hant·de·fr·it·es·pt-BR·vi·id·th·hi) = 240건을 `scripts/l10n/translations/*.json`에 한 줄씩 덧붙임(기존 줄 형식 유지). 「지우기」·「내보내기」를 가리키는 안내문은 각 언어의 단추 글자(기존 「삭제」 번역 등)와 맞춤.
- `extract.py` → `check.py` 실패 0(긴 문구 3건은 이전부터 있던 경고: fr·vi 고유 이름) → `generate.py`(`TaptionPlan/UIText.xcstrings` 갱신). 읽지 못한 호출 155건 그대로.
- 한계: 기계 번역 수준이며 원어민 검수는 안 함(사람 검수가 없는 대신 `check.py` 조건, 대표 결정). 어색한 표현은 이후 검수 요청에서 고친다. 화면에서 언어를 바꿔 눈으로 본 것은 아니다.


### MSC1119A01 · 오분류 교정 표본 수집·옵트인·내보내기 (2026-11-19, 시뮬레이터 iPhone 17, 비야 브리지 `20261119-2104-misclassification-samples`)
- 새 `MisclassificationCollectorTests` 14건 통과·실패 0(`msc-tests-4.xcresult`): 기본 꺼짐은 폴더조차 안 만듦, 켜면 한 건, 개인정보·좌표 미포함(좌표·가짜 와이파이 이름·날짜 연도 문자열 없음)·JSON 열쇠 집합이 15개/9개로 고정, 사용자 지정 분류는 이름 없이 `custom`, 원본 0건이면 특징값 전부 nil, 반올림·최빈 동수 규칙, 깨진 줄 건너뜀, 상한(오래된 것부터 삭제), 초기화, 요약(종류별·상위 5개), 내보내기 형식(연월일 없음), 자정·다른 시간대, 같은 분류 재선택은 표본 아님, 이동 표본.
- 시험이 잡은 것: 값이 없는 선택 칸이 JSON에서 빠져 열쇠 집합이 흔들렸다 → 없으면 `null`로 쓰도록 `encode(to:)`를 직접 두었다(읽기는 그대로).
- 전체 `-only-testing:TaptionPlanTests`(`app-tests.xcresult`): 3,124건 실행, 건너뜀 26, 실패 0(xcresult 통과 3,150). 첫 시도는 「test runner hung before establishing connection」(시험 0건)이라 `hung-app-tests.*`로 보관하고 시뮬레이터를 껐다 켜 다시 돌렸다. 앞선 TIM1119A01 수정으로 `ask_user` 시험도 통과했다.
- 구조 점검 통과(처음에 주석의 `Task.detached` 글자를 지표가 세어 35>34로 실패 → 주석 문구를 바꿔 해결), 동결 파일·`server/trip-relay` 무변경, 새 파일 217·145·111·251줄.
- 다국어: 새 문구는 모두 `language.text` 리터럴, 번역 대기 8문구(분류 개선 데이터 수집·안내문·끄면 더 모으지 않아요·기기에 N건 모음·내보내기·모은 데이터를 지울까요·되돌릴 수 없어요·내보낼 파일을 만들지 못했습니다). `check.py`는 de·ja·zh-Hans·zh-Hant에서 누락을 보고한다(ANN·ENC 문구 포함 20문구). 읽지 못한 호출 155건 그대로. 생성물은 되돌려 두었다.
- 하지 않은 것: 서버 전송·`server/trip-relay`·네트워크 코드, 분류 파이프라인 판정, 실기기·화면 눈 확인. 호출부 중 시간표 구간 편집은 「원래 분류와 다른 조각이 하나일 때」만 담고 자동으로 메운 「미확인」 조각은 세지 않는다.


### TIM1119A01 · `ask_user` 시험의 시간 의존 고침 (2026-11-19, 시뮬레이터 iPhone 17)
- 원인: `AssistantAppControlTests.testAskUserStoresTheQuestionAnswersUploadAndUndoWithdrawsOnlyUnanswered`가 질문을 `at(11, 12, 9)`(11월 9일 11:12, 인자 순서가 시·분·일)로 만드는데, 운영 코드 `AITaskQueue.add`는 실제 현재 시각으로 7일 지난 질문을 정리(`prune`)해, 11월 16일 이후 질문이 바로 사라져 「duplicate」가 나오지 않고 `Index out of range`로 끝났다(ANN1119A01·ENC1119A01 전체 시험의 실패 1건).
- 수정: 질문 시각만 `Date.now` 기준으로 만든다(시험 파일 `AssistantPhase3Tests.swift` 한 곳). 운영 코드·다른 시각 인자는 그대로.
- 검증: `AssistantAppControlTests` 27건 통과·실패 0·건너뜀 0(xcresult, `build/validation/TIM1119A01/askuser.xcresult`). 전체 `TaptionPlanTests`는 이 수정 뒤 다시 돌리지 않았다(직전 전체 실행의 실패는 이 한 건뿐).


### ENC1119A01 · 컨디션×일정 에너지 곡선 (2026-11-19, 시뮬레이터 iPhone 17, 비야 브리지 `20261119-1943-energy-curve-visualizer`)
- 새 `EnergyCurveTests` 16건 통과·실패 0(`enc-tests-3.xcresult`): 96칸·범위, 빈 데이터, 기상 뒤 단조 감소·시작값 범위, 수면 없음 기본값, 업무가 휴식보다 낮음, 낮잠 상승·1.0 상한, 자정 걸침, DST(25시간 날 100칸·23시간 날 92칸), 일정 쌓임 인사이트(2건 이상일 때만), 짧은 잠, 극단 입력(무한대·NaN·빈 구간), 오늘 예측 칸, 걸음 소모, 분류 매핑, 결정성, 그림 렌더링 연기(ImageRenderer로 픽셀 확인).
- Debug 빌드: 시험 빌드가 앱 Debug 빌드를 포함해 성공(첫 시도는 `UInt64`·`TimeSpan` 형 불일치 컴파일 오류 2건을 고침).
- 전체 `-only-testing:TaptionPlanTests`(`app-tests.xcresult`): 2,963건 실행, 건너뜀 26, 실패 1(xcresult 통과 3,135). 실패 1은 이번과 무관한 `AssistantAppControlTests.testAskUserStoresTheQuestionAnswersUploadAndUndoWithdrawsOnlyUnanswered`(ANN1119A01에 적은 시간 의존: 질문이 11-12 시각이라 7일 보관 기간이 지남). 첫 시도는 「test runner hung before establishing connection」(시험 0건)이라 `hung-app-tests.*`로 보관하고 시뮬레이터를 껐다 켜 다시 돌렸다.
- 구조 점검 `architecture-metrics.py --check` 통과, 동결 파일 무변경, 새 파일 255·249·196줄.
- 다국어: 새 문구는 모두 `language.text`/`runtimeText` 리터럴. 번역 대기 8문구(컨디션 에너지 곡선·이 날은 그릴 기록이 없어요·일정 {0}건·{0} 무렵 가장 낮아요·가장 낮은 때·그 무렵 일정·어젯밤 밤잠이라·어젯밤 수면 기록이 없어요). 정적 함수 이름 `text`가 번역 호출로 오인돼 「읽지 못한 호출」이 3건 늘어 `insightLine`으로 바꿨다. 생성물은 되돌려 두었다.
- 하지 않은 것: 15분 칸 걸음 수는 엔진만 받고 카드는 넘기지 않음(하루 표본을 칸마다 다시 훑는 비용), 달력 일정은 분류가 없어 「미확인」(영향 0, 쌓임 인사이트에만 셈), 다른 날은 달력 일정을 읽지 않음, 실기기·화면 눈 확인.


### ANN1119A01 · R2 공용 공지 iOS 수신·표시 (2026-11-19, 시뮬레이터 iPhone 17, 비야 브리지 `20261119-1828-announcements-ios`)
- 새 `AnnouncementTests` 14건 통과·실패 0(`ann-tests-2.xcresult`). 첫 실행에서 1건이 실제 결함을 잡았다: 서버 스키마 예 `2026-11-25T09:00+09:00`(초 없음)를 앱이 못 읽어 시작·끝 시각 조건이 무시되던 것을 초 없는 형식도 읽게 고침.
- Debug 빌드: 시험 빌드가 앱 Debug 빌드를 포함해 성공(`generic/platform=iOS` 빌드는 따로 안 함).
- 전체 `-only-testing:TaptionPlanTests`(`app-tests.xcresult`): 2,947건 실행, 통과 3,118(xcresult 기준, 같은 시험 중복 집계 포함), 실패 2, 건너뜀 26. 첫 시도는 「test runner hung before establishing connection」(시험 0건)으로 `hung-app-tests.*`로 보관하고 시뮬레이터를 껐다 켠 뒤 다시 돌렸다.
  - 실패 1 `MapHomeStartupCameraTests.testUserAddedDetailsLeaveTheDefaultListButCalendarStillSetsThem`: ICN1119A06으로 직접 추가가 18개가 됐는데 기대값이 17이던 오래된 값 → 18로 고쳐 단독 실행 통과(`two-tests.xcresult`).
  - 실패 2 `AssistantAppControlTests.testAskUserStoresTheQuestionAnswersUploadAndUndoWithdrawsOnlyUnanswered`: 이번 변경과 무관한 시간 의존. 시험이 질문을 11-12 시각으로 만드는데 `AITaskQueue.lifetime`(7일)이라 오늘(11-19)부터 만료돼 「duplicate」가 나오지 않는다. 고치지 않았다(범위 밖, 단독 실행도 실패, 이어 `Index out of range` 종료).
  - 단독 재실행 두 번도 「hung」·「Simulator device failed to launch」(`hung-two-tests*.log`)로 0건이었고 시뮬레이터 완전 재시작 뒤 실행됨.
- 구조 점검 `scripts/architecture-metrics.py --check docs/architecture-baseline.json` 통과, 동결 파일 무변경.
- 다국어: 새 문구는 모두 `language.text` 리터럴. `extract.py` 뒤 `check.py`는 번역 대기 4문구 × 12개 언어 = 48건(공지·새 공지가 없습니다·이 공지 닫기·자세히). 생성물(`source.json`·`unread-report.json`)은 되돌려 두었다.
- 하지 않은 것: 실기기·실제 서버 호출(R2 공지 업로드 전), 서버·빌드 번호·TestFlight 변경 없음. `-announcementPreview`(Debug)로 가짜 공지 3건을 서버 없이 띄우게 넣었으나 화면은 눈으로 보지 않았다.


### R2PUB1119A01 · 공용 공지·정적 데이터 R2 읽기 엔드포인트 (2026-11-19, 맥 Node `node --test`, 서버 코드만, 앱·Xcode 시험 없음)
- `cd server/trip-relay && npm test`: 271건 실행, 통과 271, 실패 0, 건너뜀 0(기존 257건 + 새 `test/public.test.mjs` 14건, 가짜 R2 `MemoryBucket`은 `test/fakes.mjs`). 새 의존성 없음.
- 확인한 것: 공지 200(본문 그대로·`etag`·`max-age=300`)·빈 버킷/바인딩 없음/DO 없음/깨진 JSON의 200 빈 목록(`no-store`)·`If-None-Match` 304·에셋 200/206/416/404·키 모양 위반 400(`%`·`//`·`.`시작·9칸·200자 초과)·`..`/`%2e%2e`는 URL 해석기가 걷어내 404이고 R2는 읽지 않음·허용 외 접두어 404·POST/PUT/DELETE/PATCH/HEAD 405 + `allow: GET`·시험 중 R2 쓰기 0·`/plan` 인증 규칙 그대로.
- 지시서 모순 한 곳: 시험 9번은 `/public/assets/packs/`를 400으로, 2-4절은 404로 적었다. 2-4절대로 404(파일 이름 없음)로 두었다.
- 하지 않은 것: 배포·`wrangler deploy --dry-run`·버킷 생성·업로드·`wrangler.local.toml` 수정, 실제 R2 호출, 엣지 캐시(`caches.default`) 시험(Node에 없음). 앱(iOS) 변경 없음.


### MNU1119A01 · 메인 메뉴 「행동 분류」에 직접 추가 상세 18개 표시 (2026-11-19, 시뮬레이터 iPhone 17, 비야 브리지 `20261119-1609-menu-activity-useradded-details`)
- 원인: `MapHomeCategoryDetailRows.details(for:)`가 `userAdded` 상세를 빼서, 메인 메뉴 펼침에 직접 추가 18개(activity 6·hobby 5·health 3·housework 4)가 안 보였다.
- 수정: 메뉴 전용 `menuDetails(for:)`(분류표 순서 그대로, 구역 머리 없음)를 더하고 펼침 화살표 조건과 본문 `ForEach`만 바꿨다. `details(for:)`·`userAddedDetails(for:)`, 기록 수정 화면, JSON 플래그는 그대로.
- 시험: `testCategoryMenuListsUserAddedDetailsToo`(분류별 8·7·5·5, 중복 없음, 대표 항목 포함, 기본 목록은 직접 추가 계속 제외, unconfirmed 빈 목록), `testUserAddedDetailsHaveTheirOwnActionsAndScenes`(18개 전수 동작·장면, 지시서 표와 빌드 결과가 모두 같아 정정 없음) 추가.
- 검증: `MapHomeStickmanTests`·`TimeScaleTests` 254건 중 통과 249·실패 0·건너뜀 5(xcresult, `build/validation/MNU1119A01/menu.xcresult`). `TimeScaleTests`의 기본/직접 추가 나눔 확인 줄 통과. 시험 빌드가 앱을 Debug로 빌드했다. 전체 `TaptionPlanTests`는 돌리지 않았다(대표가 전체 단위 시험을 나중으로 미룸). 기기 화면은 보지 않았다 — `## 실기기 확인 목록`의 MNU1119A01 줄.

### MEL1119A01 · 식당을 벗어난 뒤까지 식사로 잡히던 것 (2026-11-19, 시뮬레이터 iPhone 17)
- 원인(11-19 아이폰 18 원본): 식당 안 마지막 표본 12:12:06 뒤 10분 넘게 비었다가 12:22:39에 78m 밖 표본이 처음 잡히자, `PlaceZoneStayTracker`가 그 시각을 벗어난 때로 잡아 빈 시간이 식사(11:51~12:22)에 들어갔다. 걷기 감지는 12:15부터였다.
- 수정: 빈 구간(5분 초과) 뒤 처음 밖에서 잡히면 마지막 안쪽 표본에서 끝내고 `notObserved`로 둔다. 시험 `testExitAfterSilenceEndsAtLastInsideSample` 추가.
- 검증: PlaceZoneStayTrackerTests·UnobservedStayEngineTests·FeatureEngineTests·MapHomeCounterTimelinePolicyTests 697건 통과·실패 0(`build/validation/MEL1119A01/stay.log`). 전체 단위 시험과 실기기 확인 안 함. 아이폰에서 같은 날 식사가 12:12 전후로 끝나는지는 다음 로그로 봐야 한다.

### TGT1119A03 · 포털에 위치가 없는 영업소를 카카오 장소 검색으로 채우기 (2026-11-19, 서버 시험, 배포 전)

- 대표 지시: 「도로공사 API에서 위치가 없는 것은 카카오지도로 찾아서 넣어」, 「없는 것을 찾아서 pre fix로 반영해, 나보고 몇 개만 입력하라고 하지 말고」. `GET /ex/units`(`src/expressway.js`)가 포털 목록에서 코드·이름은 있고 좌표가 비었거나 0인 영업소를 모아 카카오 장소 검색(`KAKAO_REST_API_KEY`, 기존 비밀값)으로 채움: 이름이 영업소·IC·톨게이트·요금소·JC·나들목이면 그 이름, 아니면 「이름톨게이트」→「이름IC」 순서로 묻고, 결과에 이름이 들고 영업소·IC·고속도로·교통 장소이며 한국 안 좌표인 것만 씀(`pickPlace`). 영업소 이름만 카카오에 보내고 사용자 좌표는 보내지 않음. 찾은 값(1년)·못 찾음(30일)은 저장소(D1, `geo:<코드>`)에 둬 다시 묻지 않음. 한 번에 묻는 수는 24(서브리퀘스트 한도 보호), 다 못 물으면 응답에 `pending`을 주고 목록을 1시간만 캐시해 다음 요청이 이어서 채움. 고정표 `src/ex-unit-prefix.js`(`PREFIX_UNITS`)를 먼저 쓰고 포털 값이 있는 코드는 포털이 앞섬.
- `scripts/ex-units-fill.mjs`: `EX_API_KEY`·`KAKAO_REST_API_KEY`만 환경 변수로 주면 위치 없는 영업소를 전부 찾아 고정표 파일을 다시 씀(영업소를 하나씩 입력하지 않음, 출력은 건수와 이름뿐, 못 찾은 이름은 따로 알림).
- 시험: 서버 `npm test` 257건 통과·실패 0(새 `test/ex-geocode.test.mjs` 7건: 채우기·엉뚱한 장소 거절 후 「없음」 기억·저장된 값 재사용·검색 한도와 짧은 캐시·카카오 키 없음·못 찾음 보고·`pickPlace` 안전 모양). 실제 포털·카카오 호출은 하지 않음(키가 서버 비밀값뿐이라 이 맥에 없음): 포털에 위치 없는 영업소가 실제로 몇 개인지, 카카오가 맞게 찾는지는 배포 뒤·스크립트 실행 뒤에 확인.
- 한계: 카카오 장소 좌표는 영업소 시설이 아니라 IC·톨게이트 장소의 대표점이라 오차가 클 수 있어(앱 판정 확실함 기준 80m보다 클 수 있음), 이런 영업소는 「확인 필요」로 올라올 가능성이 큼. 앱은 기기에 영업소 목록을 7일 캐시하므로 서버 배포 뒤 앱이 새 목록을 받을 때까지 최대 7일 걸림(앱 캐시를 지우면 즉시).

### TGT1119A02 · 12:22 로그·원본으로 통행료 다시 시험 (2026-11-19, 시뮬레이터·맥, 실기기 확인 전)

- 받은 자료: 아이클라우드 `TaptionLogs`의 11-19 12:22 로그(빌드 350·351·353 세션)와 원본 2일(11-18·11-19, `build/validation/TGT1119A02/`, git 무시). 이른 08:13 자료는 USB로 받았던 것과 바이트까지 같음.
- 로그: 빌드 353 세션(11:54)에 `ledger_toll_repeat_added` 900원 한 건 = 오늘 출근(09:31~10:08, 20.2km). 오늘 출근의 길 모양이 어제 출근과 완전히 같고(겹침 1.0) 퇴근길과는 다름(0.21)이라 출근 규칙 900원이 맞게 적용됨. 영업소·카카오 로그는 없음(오늘 퇴근 전). 오류는 `cloud_upload_failed`(CKError 20, 취소)·Watch 7007(연결 안 됨)뿐.
- 다시 시험: `TollRealRouteReplayTests`(새, `TAPTION_TOLL_REPLAY=<원본 JSON>`일 때만 돎, 좌표는 저장소에 없음)가 실제 길 모양으로 실제 Swift 코드를 돌림 — 출근길·퇴근길이 다른 길로 구분됨, 오늘 출근은 900원, 대표가 어제 퇴근 항목을 2,500원으로 고치면 그 길 규칙이 2,500원·정액(출근 규칙은 그대로, 규칙 2개 유지), 같은 길로 퇴근하는 저녁(18~20시)은 할인 없이 2,500원·확인 필요 없음, 출근길로 돌아가면 2,500원을 되풀이하지 않고 카카오 길찾기 후보로 남음. `TollRealRouteReplayTests`·`LedgerTollRepeatTests` 16건 실패 0·건너뜀 0. 로그 `build/validation/TGT1119A02/replay.log`.
- 한계: 이것은 코드 재현이고 기기 규칙 저장값(아이폰 18이 연결 끊김)은 읽지 못함. 대표의 11-18 수정이 기기에서 실제로 규칙을 2,500원으로 바꿨는지, 오늘 저녁 공항고속도로 퇴근이 2,500원으로 들어가는지는 실기기에서 확인.

### ICN1119A08 · 「기록 지우기」 단추 모양 통일 (2026-11-19, 시뮬레이터·맥, 실기기 확인 전)

- 대표 지시: 「AI가 한 일」의 「기록 지우기」를 앱 스타일과 통일. 상단 막대(툴바)의 기본 글자 단추를 없애고, AI 탭의 「끝난 일 지우기」와 같은 모양(쓰레기통 아이콘 + `caption` 굵은 보조색 글자, 일반 단추 스타일)으로 목록 맨 위 오른쪽에 둠. 기록이 없으면 안 보임, 확인 창·동작은 그대로(`assistant-log-clear`). 문구 변경 없음(번역 그대로).
- 앱 Debug 빌드 성공(`build/validation/ICN1119A08/build.log`). 시험은 돌리지 않음(보이는 모양만 바뀜), 화면은 보지 못함 → 실기기에서 AI 탭의 「끝난 일 지우기」와 나란히 비교 확인.

### 푸시 (2026-11-19, 대표 승인)

- `origin/main`에 `43123ee9..56bb8623` 푸시(커밋 21개). 푸시 전 diff에서 계정·키·기기 번호·도메인·좌표를 grep해 걸리는 것 없음을 확인. 에이전트 워크트리 16개(모두 `main`에 합쳐져 있고 변경 없음)와 그 브랜치를 지움. 남은 워크트리: `mode-transition-style-a1b5ac`·`perf-iphone11-bench-d2e0c6`·`refactor-top20-2ae8cb`·`/Volumes/TaptionPlanBuild/src-KDR1118A01`(대표 확인 뒤).

### 정리 묶음 (2026-11-19, 대표 승인: 푸시·에이전트 워크트리·옛 KV 바인딩·번역 검수·자세 그림·통행료 거리·카카오)

- **D1R1119A02 · 옛 KV 바인딩 제거**: `scripts/kv-to-d1.mjs`로 옛 KV(PLANS)의 남은 키 133개(만료 0)를 읽기만 해 SQL로 만들고(최대 문장 56KB) D1에 `INSERT OR IGNORE`로 적용(129건 새로 들어감, 4건은 이미 있어 그대로, 값은 출력하지 않음). 확인: KV 133개 모두 D1에 있음(D1 146행). 그 뒤 `wrangler.toml`·`wrangler.local.toml`에서 `[[kv_namespaces]]` 블록을 지우고 README에 적음. 서버 `npm test` 250건 통과, `wrangler deploy --dry-run` 바인딩에 `PLANS` 없음·`RELAY_DB` 있음. **서버 재배포(대표, 터미널)가 한 번 남음**: 지금 떠 있는 버전은 아직 KV가 붙어 있고, 재배포해야 KV가 떨어짐. 되돌리려면 같은 스크립트와 KV id로 블록을 다시 넣음.
- **번역 검수**: 에이전트(읽기 전용)가 12개 언어 새 문구 10개를 검수. 고친 것(높음·보통): ja·zh-Hant 예약 용어, de `Aufführung / Kino`·`Memos`, fr `mémos`, it `memo`, id `pemberitahuan`·`jadwal`·`catatan keuangan`, th `ตารางเวลา`·`โน้ต`, hi `शेड्यूल`·`खर्च खाते`. 안 고친 것(확신 낮음): it·es·pt-BR의 「가계부」 용어, th 9번, 아포스트로피 모양 통일. zh-Hans·vi는 이상 없음. 사람 검수는 아님. `extract`·`check` 실패 0·`generate`.
- **ICN1119A07 · 공연/영화 관람 잠금화면·위젯·Watch 자세 그림**: `TaptionHwarangPose.performanceMovie`를 맨 끝에 더하고(줄 번호 유지) 위젯 아틀라스 3종(화랑이·춘향이·윤복이)을 다시 뽑아 교체, Watch 스프라이트 `WatchCat-<털색>-performanceMovie` 3개를 더함. 시험: `WidgetPoseAtlasTests`(모든 자세 줄·기존 줄이 현재 장면과 같음)·`MapHomeStickmanTests` 86건 중 81 통과·건너뜀 5(시트 쓰기용)·실패 0. 첫 두 시도는 시뮬레이터 멈춤·부팅 직후 실행 실패(`hung-tests.log`·`launchfail-tests.log`)라 다시 돌려 통과. 로그 `build/validation/ICN1119A07/`.
- **TGT1118A01 · 영업소 판정 거리(150m·80m)**: 실제 영업소 좌표가 있는 `toll-units.json`을 가져오지 못해(아이폰 18 연결 끊김, 서버의 영업소 목록은 Cloudflare 엣지 캐시라 읽을 수 없음) 영업소와 견주는 확인은 못 함. 대신 11-18 실제 이동 두 건(출근 20.6km·퇴근 23.5km)의 위치 품질을 `scripts/toll-gate-replay.py`로 잼: 위치 간격 중앙값 1.0초, 연속 위치 사이 최대 66.5m, 정확도 p90 10m·최대 26m, 이음 한도(120초·3km) 넘는 공백 이동당 1~2번(최대 150초), 3km 넘게 뛴 곳 0. 따라서 정확도 50m 기준·보간 방식은 이 기록에서 충분하고, 150m(지남)·80m(확실함)이 맞는지는 영업소 좌표가 있어야 알 수 있음. 폰 연결 뒤 `devicectl`로 `Library/Caches/toll-units.json`을 받아 `python3 -I scripts/toll-gate-replay.py raw.json toll-units.json`으로 확인(도로공사 노선을 지나는 이동 필요; 공항고속도로는 민자라 목록에 없을 수 있음).
- **KDR1118A01 · 카카오 길찾기**: 카카오 문서(영문 개발자 문서·포럼 검색)에서 `fare.toll`은 원 단위 정수이고 택시 요금(`taxi`)과 따로이며 통행료가 없으면 0임을 확인. 할인(하이패스·출퇴근) 포함 여부는 문서에 없어 확인 못 함. 서버는 `car_type=1`(승용차)로만 부르고 할인은 적용하지 않으며 카카오로 넣은 규칙은 정액(`flat`)이라 앱도 할인하지 않음(TGT1119A01). 실제 응답은 서버 비밀값 키가 필요해 내가 부르지 못함: 대표가 `KAKAO_REST_API_KEY=… node scripts/kakao-toll-check.mjs --origin 위도,경도 --dest 위도,경도 [--via …]`로 알려진 요금(공항고속도로 2,500원 등)과 견주면 됨(`server/trip-relay/scripts/kakao-toll-check.mjs`, 서버 `parseDirections`를 그대로 사용).
- **동행 실시간 위치**: 코드는 그대로 두고 스위치만 꺼 둠(`isAvailable = false`, 대표 결정 2026-11-17·2026-11-19 「남겨놔」). 같은 빌드가 내부 그룹에도 가므로 내부에서도 꺼져 있음.

### TFB1119A03 외부 · 빌드 353 베타 테스터 릴리즈 (2026-11-19)

- 대표 지시 「베타테스터 릴리즈」: `python3 scripts/testflight/external.py --build 353 --group <TP 지인 테스트> --notes "…"`(테스트할 내용 한국어 5항목: 통행료 길별 규칙·아이콘·지출 줄, 하단 반달, AI 기록 지우기·한 달 보관, 공연/영화 관람, AI 알림 분석). 외부 그룹 「TP 지인 테스트」 연결, 베타 앱 심사 제출. 읽은 상태: `betaReviewState` `APPROVED`·`externalBuildState` `IN_BETA_TESTING`·`internalBuildState` `IN_BETA_TESTING`·그룹 연결 참.
- 출시 전 점검: 동행 위치 끔(LOC1119A01), PCC 꺼짐·`PRIVACY.md` 짝 맞음(PCC1118A01), IAP 보류 그대로. 푸시·IAP는 건드리지 않음. 지인이 최신 빌드를 실제로 받는지는 TFB1104B06 방식으로 따로 확인.

### TFB1119A03 · TestFlight 353 (2026-11-19)

- `bash scripts/testflight/release.sh --yes`(빌드 잠금 안, 대표 지시 「베타테스터 릴리즈」): 빌드 번호 352 → 353(pbxproj·앱·위젯·Watch·Watch 위젯 `CFBundleVersion`). 352 대비 동행 실시간 위치 끔(LOC1119A01)·`.gitignore` 정리만 다름. 처리 `VALID`, 내부 그룹 연결 확인, 종료 코드 0. 보고서 `build/validation/TFB1119A04/testflight-report.json`(`TFB1119A03`은 `--preflight`).

### LOC1119A01 · 외부 시험 전 동행 위치 끄기 (2026-11-19, 시뮬레이터·맥)

- 대표 지시 「베타테스터 릴리즈」 + 대표 결정(2026-11-17): 외부 시험·출시 전 `TripLiveLocationService.isAvailable`을 끈다. `static let isAvailable = false`(시험이 켤 수 있게 `static var`). `TripLiveLocationTests`는 시험 안에서만 켜고 끝나면 되돌리며(`@MainActor`), 배포 값이 꺼져 있는지 지키는 `testShippedBuildKeepsLiveLocationOff`를 더함. PCC는 `isPrivateCloudComputeEnabled = false`·`PRIVACY.md`에 PCC 줄 없음(짝 맞음, PCC1118A01).
- 시험: `TripLiveLocationTests`·`TripShareFoundationTests` 32건 실패 0·건너뜀 0. 앞선 실행은 스위치를 끈 채라 2건 실패(켜 있다고 가정)해 시험을 고침, 이어서 시뮬레이터 멈춤(「test runner hung」, 0건)으로 `hung-tests.log`, 사용자 중단 `stopped-tests.log`를 남기고 시뮬레이터를 껐다 켠 뒤 통과. 로그 `build/validation/LOC1119A01/`.
- 서버(D1·`notification_review`·`detailId`) 배포(대표, 터미널, 2026-11-19): `d1 migrations apply --remote` 성공(`0001_kv_entries.sql`), `wrangler deploy` 성공(현재 버전 `c2b0e4ef`, `RELAY_DB`·`PLANS`·`KV_DAILY_WRITE_BUDGET=80000` 바인딩 확인). 이 배포에서 옛 KV는 이관용 읽기 전용으로 붙어 있음.

### TFB1119A02 · TestFlight 352 (2026-11-19)

- `bash scripts/testflight/release.sh --yes`(빌드 잠금 안, 대표 지시 「커밋·병합 뒤 TestFlight 빌드업」): 빌드 번호 351 → 352(pbxproj·앱·위젯·Watch·Watch 위젯 `CFBundleVersion` 갱신). 포함: TGT1119A01·ICN1119A01~A06·NTR1119A02·NTR1119A03(앱 쪽)과 서버 브랜치 병합분. 처리 `VALID`, 내부 그룹 연결 확인, 테스터 노출 1명, 종료 코드 0. 보고서 `build/validation/TFB1119A02/testflight-report.json`(첫 점검 `TFB1119A01`은 `--preflight`만). 시험은 `--with-tests` 없이 관련 단위 시험(각 요청 기록)만 돌림, 전체 단위 시험은 이번에 돌리지 않음.
- 서버(D1·`notification_review`·`detailId`)는 아직 배포 전이라 이 빌드의 알림 분석은 서버 배포 뒤에 동작한다. 푸시는 하지 않음.

### NTR1119A03 · 알림 분석 선택식·메신저 잠금·일정 detailId (2026-11-19, 시뮬레이터·맥, 실기기·서버 배포 전)

- 대표 결정(2026-11-19 객관식): 문자는 결제 문자만, 앱은 사용자가 고른 앱만(앱 안에서 고르기), 메신저 앱은 선택 불가로 하드코딩. `addSchedule`에 `detailId` 추가. 요청별 커밋 7개 + 서버 브랜치 2개(D1R1119A01·NTR1119A01) `--no-ff` 병합(충돌은 `test.md`뿐, 양쪽 모두 남김).
- 앱 시험: 시뮬레이터 iPhone 17에서 `NotificationReviewDelegationTests`·`AssistantMoreActionTests`(새: `detailId`가 대분류·중분류 이름을 정하고 대분류 불일치·없는 상세는 `unknown_category`, 고칠 때는 받지 않음)·`AssistantCommandEditTests` 48건 실패 0·건너뜀 0. 앱 Debug 빌드 포함. 번역 2문구 추가(`extract`·`check` 실패 0·`generate`). 로그 `build/validation/NTR1119A03/tests.log`.
- 서버 시험: 병합 뒤 `npm test` 250건 통과·실패 0(새: `addSchedule` `detailId` 받기·거절 5건 + 정리). `server/trip-relay`의 `validate.js`·`mcp.js`·`openapi.js`가 `detailId`를 알고, 알림 분석 지침이 `add_schedule`의 `detailId activity.performanceMovie`를 쓰게 바뀜. 서버 배포는 대표 몫.

### NTR1119A02 · 알림을 AI 태스크로 위임(앱) (2026-11-19, 시뮬레이터·맥, 실기기·서버 배포 전)

- 시험: 시뮬레이터 iPhone 17에서 `NotificationReviewDelegationTests`(새 5건)·`LedgerReviewTests`·`LedgerTests` 52건 실패 0·건너뜀 0. 새 시험: 결제 글은 가계부 후보이고 AI 후보가 아님·예매 글은 `notification_review`(context `sourceApp`·`receivedAt`·날짜)로 큐에 들어감, 광고·인증번호·수신거부·짧은 글 제외, AI 연결 없음·앱 스위치 끔·문자 기본 끔, 예전 저장값 읽기, `process`가 비결제 알림을 가계부에 넣지 않음. 앱 Debug 빌드 포함. 번역 `extract`·`check` 실패 0·`generate`. 로그 `build/validation/NTR1119A02/tests.log`.
- 서버는 NTR1119A01 별도(검증 기록은 그 브랜치의 `test.md`).

### ICN1119A06 · 공연/영화 관람 분류 (2026-11-19, 시뮬레이터·맥, 실기기 확인 전)

- 시험: 시뮬레이터 iPhone 17에서 `MapHomeStickmanTests`·`AlgorithmUpgradeTests`·`AssistantMoreActionTests`·`LedgerEntrySymbolTests`·`LedgerTollRepeatTests` 136건 중 135 통과·건너뜀 5(`TAPTION_RIG_SHEET` 등 환경 변수가 있을 때만 도는 시트 쓰기)·실패 1(행동 수 55 → 56, 시험 기대값을 56으로 고침). 고친 시험과 시트 쓰기는 `tests-2`에서 통과, 일상 장면 시트 `daily-scenes`에서 새 장면(박수·티켓 프레임)을 눈으로 확인. 새 시험: 가짜 이름 「공연」 제목이 `activity.performanceMovie`로(집에서는 아님), 영어·한국어 낱말, 앞선 규칙 우선. 번역 `extract`·`check` 실패 0·`generate`. 로그 `build/validation/ICN1119A06/`(첫 빌드 실패 로그는 `failed-build-tests.log`).
- 첫 시도는 `performanceApplause`를 그리는 객체의 메서드로 두어 컴파일 오류(자유 함수로 옮김).
- 기존 시험 `testCalendarTitleVerdictOrder`의 「Classic concert는 규칙 없음」을 「Concerto practice」로 바꾸고 「Classic concert는 공연」을 더함(요청한 규칙에 따른 계약 변경).

### ICN1119A04 · AI가 한 일 기록 지우기 (2026-11-19, 시뮬레이터·맥, 실기기 확인 전)

- 시험: `AssistantMoreActionTests` 9건 실패 0·건너뜀 0(기존 알림 시험에 `clear` 검증 추가: 파일이 비고 변경 알림이 한 번 더). 앱 Debug 빌드 포함. 번역: `extract.py` → `check.py` 실패 0(긴 문구 3은 기존) → `generate.py`(메인) → `check.py` 실패 0. 로그 `build/validation/ICN1119A04/log-tests.log`. 화면은 보지 못함.

### ICN1119A03 · 하단 반달 유지·접기 화살표 (2026-11-19, 시뮬레이터·맥, 실기기 확인 전)

- 앱 Debug 빌드 성공(`build/validation/ICN1119A03/build.log`). 단위·UI 시험은 돌리지 않음, 화면 확인 전. 새 문구 없음(「사진 접기」는 기존 번역).

### ICN1119A02 · 지출 줄을 지출 탭에서만 (2026-11-19, 시뮬레이터·맥, 실기기 확인 전)

- 앱 Debug 빌드 성공(`build/validation/ICN1119A02/build.log`). 단위·UI 시험은 돌리지 않음(보이는 줄의 조건만 바꿈). 기기 화면 확인 전.

### ICN1119A01 · 가계부 주유·은행 아이콘 (2026-11-19, 시뮬레이터·맥, 실기기 확인 전)

- 시험: `LedgerEntrySymbolTests` 1건 통과(실패 0·건너뜀 0, 가짜 이름만 사용: 주유소·뱅크가 든 주유소·S-OIL·은행·Bank·일반 교통·쇼핑 유지). 앱 Debug 빌드 포함. 첫 실행은 시뮬레이터가 앱을 못 띄워(`Simulator device failed to launch`) 0건이라 `hung-icon-tests.log`로 남기고, 시뮬레이터를 껐다 켠 뒤 다시 돌려 통과. 로그 `build/validation/ICN1119A01/icon-tests.log`.
- 제한: 기기 화면 확인 전. 번역 점검은 돌리지 않음(문구 변경 없음).

### TGT1119A01 · 길별 통행료 규칙 (2026-11-19, 시뮬레이터·맥, 실기기 확인 전)

- 원인 조사: 대표가 아이클라우드로 보낸 자료가 맥에 동기화되지 않아(마지막 11-16) 아이폰 18 Pro Max를 USB로 연결해 11-19 08:13 로그·원본(2일)·`com.taption.plan.plist`를 `devicectl`로 받음(`build/validation/TGT1118A01-1/device/`, git 무시 대상). 11-18 19:47 빌드 350에서 `ledger_toll_repeat_added`(900원) 한 건, 영업소 판정 로그 없음(판정은 351부터). 통행료 규칙은 두 개(출근·퇴근), 정가 모두 900원, 길 모양 칸이 11-18 이동과 100% 일치.
- 코드: `LedgerTollRepeat.swift`(`candidates`·`choose`·`ownAmounts`·`store`·`Rule.flat`, `learn(unitsKnown:)`, `entries`·`adjusted` 길별 선택).
- 시험: 시뮬레이터 iPhone 17(`99AC6F35-…`)에서 `LedgerTollRepeatTests`·`LedgerTollGateTests` 27건 실패 0·건너뜀 0(새 4건: 길별 규칙·모르는 길 규칙 되풀이 금지·정액 도로 할인 없음·고친 금액/카카오 금액 학습, 바뀐 계약 1건: 길 모양 모르는 규칙은 위치가 충분하면 되풀이하지 않음). 앱 Debug 빌드 포함. 로그 `build/validation/TGT1119A01/toll-tests.log`, 결과 `toll-tests.xcresult`. 전체 단위 시험은 돌리지 않음.
- 제한: 실기기·실제 카카오 응답 확인 전, 번역 `extract.py`·`check.py`는 돌리지 않음(사용자 문구 변경 없음).
### D1R1119A01 · 중계 서버 저장소 KV → D1 (2026-11-19, 맥 Node `node --test`, 서버 코드만, 앱 시험·빌드 없음)

- `cd server/trip-relay && npm test`: 247건 실행, 통과 247, 실패 0, 건너뜀 0(새 `test/d1kv.test.mjs` 10건 포함). 로그 `build/validation/D1R1119A01/npm-test-1.log`(첫 실행 `npm-test.log`는 시험 코드의 키 이름 오타 1건 실패, 고친 뒤 재실행).
- 새 시험이 확인한 것: TTL(ms 저장·만료 get null·list 제외·행 삭제), 옛 KV에서 읽으면 D1로 복사·남은 TTL 유지·다음엔 D1에서 읽힘, 옛 KV 없는 환경, 삭제 표식으로 옛 키 비부활(영구·TTL·덮어쓴 뒤 만료), list의 prefix·limit·cursor·list_complete와 양쪽 합치기·중복 제거, 서버 요청 전체에서 옛 KV 쓰기 0건.
- 확인하지 못한 것: 실제 Cloudflare D1(시험 D1은 `node:sqlite` 위의 가짜), 배포·마이그레이션 적용(대표 몫).
### NTR1119A01 · 서버 notification_review (2026-11-19, 서버 단위 시험만, 앱·실기기 없음)

- `cd server/trip-relay && npm test`: 240건 통과·실패 0·건너뜀 0(새 `test/notification-review.test.mjs` 3건 포함). 로그 `build/validation/NTR1119A01/npm-test.log`.
- 확인한 것: `isTaskUpload`가 context 있음/없음을 받고 모르는 kind를 거절, `POST /tasks`로 올린 일이 `GET /tasks`와 `get_ai_tasks`에 kind·context 그대로 나옴(MCP에서 `sourceApp`은 `untrusted_user_text`로 감싸임), 결제 글이 먼저, INSTRUCTIONS·도구 설명에 `notification_review`·`activity.performanceMovie`.
- 한계: 서버 배포·실제 AI 왕복은 하지 않음(대표 몫).

### TFB1118A02 · TestFlight 351 (2026-11-18)

- `bash scripts/testflight/release.sh --yes`(빌드 잠금 안, 대표 트리거 「테스트플라이트 연결해서 빌드업해」): 빌드 번호 350 → 351(pbxproj·앱·위젯·Watch·Watch 위젯 `CFBundleVersion`, 최종 아카이브 4개 번들 모두 351), 아카이브·익스포트·업로드, 처리 `VALID`, 「TP Taption Plan 내부 테스트」 그룹 연결·테스터 1명 노출 확인(`ok: true`). 판: main `eddf41d7`(PCC 끔, CRV·TOL·TGT·KDR 포함). 보고서 `build/validation/TFB1118A02/testflight-report.json`. 실기기 기능 확인은 아님.

### DOC1118A01 · 개발 문서 정리와 temp.md 합치기 (2026-11-18, 문서 전용, 앱 시험·빌드 없음)

- 대표 지시(2026-11-18): 모든 개발 문서 업데이트, 남은 작업과 실기기 확인 항목을 `test.md`에 모으기, 규칙 문서 다듬기.
- 옮기기: `temp.md`의 ID(`rg '[A-Z]{3}[0-9]{4}[A-Z][0-9]{2}'`) 401개가 새 `test.md`에 모두 있음(빠진 것 0). 넓은 패턴(`CALA090601`·`TP0913A001` 등 포함) 404개도 모두 있음. `temp.md`의 내용 줄이 빠짐없이 `### 요청 상세`나 실기기 표에 있음을 스크립트로 대조. 옛 `test.md`의 모든 줄이 새 `test.md`나 `test_ARCHIVE.md`에 있음(바꾼 줄은 머리말 한 줄). 2026-11-14 이전에 닫힌 요청의 기록 162절을 `test_ARCHIVE.md` 끝으로 옮김(보관본 앞부분은 그대로).
- 색인: `temp.md`의 요청 줄·예전 요청 절 364개 ID가 모두 `## 남은 작업` 색인이나 `## 실기기 확인 목록`에 있음.
- 문서 안 경로: 고친 문서와 `test.md` 앞부분의 `docs/`·`TaptionPlan/`·`Packages/`·`server/`·`scripts/`·`design/` 경로와 상대 링크가 있는지 확인(없는 것은 원래 있던 `AppSecrets.local.xcconfig`(git 무시)·`TaptionPlan/UX/AssistantHost`(AI_RELAY_PLAN 계획 표기)뿐).
- 하지 않음: 앱·서버 코드, `project.pbxproj`, `Info.plist`, 번역 파일, 앱 시험·빌드(문서 전용).

### KDR1118A01 · 도로공사로 모를 때만 카카오 길찾기로 통행료 묻기 (2026-11-18, 시뮬레이터·맥, 실기기·서버 배포 없음)

- 대표 결정(2026-11-18 객관식): 「도로공사 먼저, 모를 때만 카카오」. 좌표 예외는 `AGENTS.md`(TGT1118A01)에 적음. 키는 기존 `KAKAO_REST_API_KEY`(새 비밀값 없음, 대표 확인).
- 서버: `src/directions.js` 새 파일, `POST /kakao/directions`(본문 좌표만, GET은 405, 경유지 최대 5개, 좌표 범위 검사, `no-store`, 상류 원문·좌표를 돌려주지 않음). 카카오에는 「경도,위도」, `car_type=1`. 답은 `{found, toll, distance, duration, roads}`(길 좌표 vertexes는 넘기지 않음). 하루 한도는 카카오 검색과 같은 칸.
- 앱(`LedgerTollGate.swift`에 `LedgerTollKakao`·`LedgerTollKakaoRunner`): 지난 톨게이트·같은 길로 처리하지 못한 이동 중 정착·그 무렵 통행료 없음·약 8km 넘게 달림·아직 안 물은 것만, 이동의 정확한 위치에서 처음·끝과 사이 5개를 골라 묻는다(점은 메모리에만, 한 번에 3개). 통행료가 있으면 「○○고속도로 통행료」(메모 「카카오 길찾기로 자동 추가 · 출발 → 도착 · 카카오 예상 통행료」)로 늘 「확인 필요」에 올림(다시 그린 길의 예상이라). 0원이면 넣지 않고, 실패(키 없음·한도·네트워크)면 1시간 쉼. 확인해 남긴 카카오·지난 톨게이트 통행료로는 같은 길 규칙의 길 모양을 배우지 않음.
- 서버 `npm test`: 237건 실패 0(새 3건). 단위 `LedgerTollKakaoTests`(새 4)·`LedgerTollGateTests`·`LedgerTollRepeatTests` 27건 실패 0(`build/validation/KDR1118A01/toll-unit-0.log`). 전체 `-only-testing:TaptionPlanTests` 3,064건 실행·26 건너뜀·실패 0(`full-unit-1.log`, Debug 빌드 포함). 번역 새 3줄 12개 언어 `check.py` 실패 0·`generate.py`. 구조 지표·import 경계 통과. `PRIVACY.md`에 통행료 한 줄(도로공사엔 코드·차종만, 모를 때만 카카오에 좌표).
- 서버 배포(대표가 터미널에서, 2026-11-18 22:06): `EX_API_KEY` 비밀값 올림(Secret Change `3622893a`) 뒤 배포 `81e89e3e`(main `6f003bcb` 작업 트리). 확인: 인증 없이 `/ex/units`·`/kakao/directions` 401(경로 있음, 인증 필요), 없는 경로 404. 앱에서의 실제 응답(영업소 목록·요금·카카오)은 아직 확인 안 함.
- 푸시·설치(기능 확인 아님): `223dd017`까지 원격 main 푸시. 같은 커밋 Debug(PCC 끔)를 아이폰 18 Pro Max에 `devicectl`로 설치, 빌드·설치 종료 코드 0(대표 요청 2026-11-18, `build/validation/KDR1118A01/install.log`).
- 제한: 실제 카카오 응답은 확인하지 않음(대표 확인 문서의 `routes[0].summary.fare.toll` 기준). 카카오 통행료에 출퇴근 할인이 들어 있는지 몰라 그대로 「예상」으로 적고 앱 할인을 다시 적용하지 않음. 민자 도로로 매일 다니면 매번 「확인 필요」에 올라옴(길별 규칙 여러 개는 아직 없음).

### TGT1118A01 · 지난 톨게이트로 통행료 알아내기 (2026-11-18, 시뮬레이터·맥, 실기기·서버 배포 없음)

- 명세 확인(공식): 공공데이터포털 `15111644`(영업소간 통행요금)의 링크(`/tcs/dss/selectApiLinkUrl.do?publicDataPk=15111644`)가 `data.ex.co.kr/openapi/basicinfo/openApiInfoM?apiId=0620`을 가리킴. 그 페이지를 브라우저로 그려 요청 주소 `https://data.ex.co.kr/openapi/toll/bhoinstIntoTollList`(HTTPS GET)·요청 변수(`key`·`type` 필수, `dprtrTolofCd`·`arrvTolofCd`·`hoinstCd`·`pageNo`·`numOfRows`·이름 둘)·출력 변수(`nrmlKnd1~8Amt`·`odn1/odn2` 할인·`crgw2/4/6SumDstne` 등)를 읽음. 영업소 위치는 `apiId=0123`(`locationinfoUnit`). 응답 바깥 모양(`list`·`count`·`code: "SUCCESS"`)은 포털 예제의 공개 견본 키 `test`로 한 줄씩 확인(대표 키는 쓰지 않음). 메인이 전달한 대표 실측 명세(쪽당 99줄, User-Agent 차단, 좌표 빈 영업소 192곳, 0건 요금)와 같음.
- 서버(덧붙이기만, `src/expressway.js`·`index.js` 경로 두 줄): `GET /ex/units`(모든 쪽 99줄씩 모아 정리·코드 trim·좌표 빈 것·같은 코드 거름, 한 쪽이라도 실패하면 502·캐시 안 함, 7일 캐시), `GET /ex/fare?from&to&car`(코드로만 조회, 정상요금 `nrmlKnd<car>Amt`·거리 합, 다른 영업소 줄 버림, 0건은 빈 목록, 1일 캐시). 키 `EX_API_KEY` 없으면 503 `ex_key_missing`. 좌표는 받지 않음. 상류 실패·예외 원문은 돌려주지 않음. 검색 범위·카카오 하루 한도. `npm test` 3회: 234건 실행, 실패 0, 건너뜀 0(새 6건). 로그 `build/validation/TGT1118A01/server-npm-test-{1,2,3}.log`.
- 앱(`TaptionPlan/Core/LedgerTollGate.swift` 361줄, `LedgerTollRepeat.swift` 연결): 영업소 목록 기기 캐시(`Caches/toll-units.json`, 3,000곳·1MB 한도, 7일, 실패 1시간 뒤 다시, 자동차 이동이 있을 때만 받음), 지남 판정 순수 함수(150m, 2분·3km 안 두 위치는 선으로), 폐쇄식(처음=입구·끝=출구)/본선 하나 구분, 요금 30일(0건 1일) 기기 캐시, 1종 정상요금에 `LedgerTollDiscount` 한 번(경차는 1종에 50%, 포털 시간대 할인 칸 안 씀, 출퇴근 할인은 20km 이상이면 뺌, 출구 지난 시각).
- 확실함 기준(바로 넣음): 입구·출구(본선은 그 하나)가 모두 80m 안·위치 오차 50m 이하, 사이에 80m 안으로 지난 영업소 없음, 요금 한 값(0원 초과), 입구·출구 시각 할인 같음. 아니면 「확인 필요」(`toll`). 요금 0건이면 같은 길 배운 금액을 늘 「확인 필요」로. 영업소 못 찾음·서버에 못 물음은 같은 길 방식 그대로. 한 이동 한 번·지운 것 안 넣음은 같은 `handled`.
- 표시: 제목 「가 영업소 → 나 영업소 통행료」, 메모 「지난 톨게이트로 자동 추가 · 가 영업소 → 나 영업소 · 정상요금 900원 · 출퇴근 할인 20%」(금액 720원). 새 문구 5개 12개 언어, `extract.py`→`check.py` 실패 0(`generate.py`는 메인 몫). 로그 `l10n-*.log`.
- 단위(시뮬레이터 99AC6F35): `LedgerTollGateTests` 11건·`LedgerTollRepeatTests` 12건 실패 0(`unit-toll-3.log`). 전체 `-only-testing:TaptionPlanTests`: 3,060건 실행, 26건 건너뜀, 실패 0(`unit-all-2.log`; 첫 실행은 시험 실행기가 연결 전에 멈춰 시험 0건 — `unit-all.log`). Debug 빌드 성공(`debug-build.log`). 구조 지표 `--check`·import 경계 통과.
- 제한: 실기기·실제 고속도로 기록으로 확인하지 않음(150·80m는 영업소 좌표가 요금소 가운데라는 가정, 기기 기록으로 다시 맞춰야 함). 영어·한국어 밖 언어로 넣은 제목은 통행료 낱말 판별(`isToll`)에 안 걸려, 겹침은 `handled`로만 막음. 서버 배포·키 넣기 전에는 503이라 지금의 같은 길 방식만 돎.
- main 합침(메인 세션): 충돌 없음. `generate.py` 실행, 번역 `check.py` 실패 0, 서버 `npm test` 234건 실패 0, 구조 지표·import 경계 통과, 합친 main에서 `LedgerTollGateTests`+`LedgerTollRepeatTests` 23건 실패 0(Debug 빌드 포함, `build/validation/TGT1118A01/main-merge-toll.log`). 서버 배포·키 넣기·카카오 길찾기 대비(대표 결정 2026-11-18, `AGENTS.md`)는 아직.

### TOL1118A01 · 같은 길 통행료 할인 금액·다른 길 오인 (2026-11-18, 시뮬레이터, 실기기 없음)

- 원인 확정: 정가를 배운 시각(`learnedAt`)의 출퇴근 할인으로 되돌려, 20% 시간대에 손으로 넣은 900원이 정가 1,130원이 됨(→ 20% 900원·50% 570원). 이미 넣은 것을 다시 맞출 때는 도착 시각, 새로 넣을 때는 이동 가운데 시각으로 할인을 봐 서로 어긋남. 길은 출발·도착 이름 쌍만 봄.
- 고친 것: 규칙에 정가(`base`)·길 모양(`route`) 선택 칸. 손·AI 입력은 정가 그대로, 결제 문자·영수증만 그 시각 할인(차종 포함)으로 되돌림. 예전 규칙은 배운 기록의 출처로 정가를 채우고 없으면 금액=정가(저장 형식은 칸 추가만, 예전 JSON 그대로 읽힘 — 시험). 최근 14일 자동 통행료는 예전 계산 금액(900·570·1,130 등)도 알아보고 새 정가·이동 가운데 시각 할인으로 고침(이동을 아는 오늘·어제만 가운데, 그 전은 넣은 시각).
- 길 판별: 앱에는 요금소 위치 자료가 없어 특정 고속도로를 지났는지는 직접 알 수 없음. 대신 이동 중 정확한 위치(대략 위치·오차 100m 초과 제외)를 약 1km 칸으로 바꿔 규칙에 저장(기기 `UserDefaults`에만, 서버·AI로 안 보냄)하고, 이웃 칸까지 겹친 비율 70% 이상 같은 길 → 넣음, 40% 미만 다른 길 → 안 넣음, 그 사이·위치 부족·예전 규칙 → 「확인 필요」. 확인해 남긴 자동 통행료에서 길 모양을 배움.
- 단위 `LedgerTollRepeatTests`: 12건 실패 0(새 7건: 시간대별 450/720/900, 결제 문자 정가, 예전 규칙 채우기·예전 JSON 읽기, 900·570·1,130 고침, 같은 길/다른 길/판별 불가, 확인한 자동 통행료로 길 배우기, 칸 채우기). 로그 `build/validation/TOL1118A01/toll-unit-0.log`.
- 전체 단위(`-only-testing:TaptionPlanTests`, 시뮬레이터 99AC6F35, Debug 빌드 포함): 3,049건 실행, 26건 건너뜀, 실패 0. 로그 `build/validation/TOL1118A01/full-unit-0.log`. 구조 지표 `--check`·import 경계 통과.
- 설치(기능 확인 아님): `69315e20` Debug(PCC 끔)를 아이폰 18 Pro Max에 `devicectl`로 설치, 빌드·설치 종료 코드 0(대표 요청 2026-11-18, `build/validation/TOL1118A01/install.log`).
- 제한: 실기기·실제 출퇴근 위치 기록으로는 확인하지 않음. 예전 규칙은 다음 한 번(길 모양을 배우기 전)은 「확인 필요」로 올라감. 이틀 넘게 지난 50% 시간대 자동 통행료는 이동 가운데 시각을 몰라 도착 시각으로 맞춤.

### CRV1118A01 · PCC1118A01 코드 리뷰 9건 고침 (2026-11-18, 시뮬레이터·맥, 실기기 없음)

- 고친 것: ① 좌표가 든 글은 기기 모델이 못 하면 「아무 길도 없음」(`.notAvailable`·안내 「위치 좌표가 든 글은 기기 밖으로 보내지 않아요」)으로, 연결된 AI에게 저절로 넘기지 않음 ② 컨트롤러 상한을 PCC 한도(12,000자)로 두고 길은 라우터가 고름 ③ 다듬어 넣은 글로 바뀐 것은 한도 안내를 지우지 않음(`textDidChange`) ④ 기기 모델 `.failed`는 기기 없음으로 다시 골라 중계로 ⑤ 넘길 곳이 없으면 「지금은 이 기기에서 다듬을 수 없어요」 ⑥ PCC 모델 하나를 재사용(`AppleCloudModel.Shared`) ⑦ PCC 오류는 가드레일만 안내, 길이·언어 등은 다음 길로 ⑧ 좌표 감지에 소수 3자리·도분·지도 링크(`?q=`·`@`·`%2C`) ⑨ `handOffCount`+화면 onChange를 `polish(handOff:)` 콜백으로 바꿈.
- Assistant 패키지 `swift test`: 실패 0(`AppleModelRouterTests` 15건, 새 2건 포함). 로그 `build/validation/CRV1118A01/assistant-swift-test.log`.
- 앱 `MemoTextPolishTests`(시뮬레이터 99AC6F35, Debug 빌드 포함): 34건 실행, 1건 건너뜀(요청 때만 도는 PCC 탐침), 실패 0. 로그 `build/validation/CRV1118A01/memo-polish.log`.
- 번역: 새 문구 2개 12개 언어, `extract.py`→`check.py`(실패 0)→`generate.py`. 구조 지표 `--check`·import 경계 통과.
- 전체 단위(`-only-testing:TaptionPlanTests`, 시뮬레이터 99AC6F35, 고정 작업 공간 `2895c2bb`): 3,042건 실행, 26건 건너뜀, 실패 0. 첫 실행은 시험 실행기가 연결 전에 멈춰(시험 0건) 시뮬레이터를 다시 켠 뒤 재실행. 로그 `build/validation/CRV1118A01/full-unit-2895c2bb.log`(멈춘 것은 `hung-…`).
- 하지 않음: 실기기 확인(PCC 스위치 꺼짐, entitlement 승인 전).

### PCC1118A01 · Apple Foundation Models 3단계 길 (2026-11-18, 시뮬레이터·맥, 실기기 없음)

- 범위: 판단 `AppleModelRouter`(패키지 `TaptionAssistantKit`), 조건 읽기·PCC 호출 `AppleModelEnvironment.swift`(앱), 연결은 메모 다듬기 하나(3순위면 「연결된 AI에게 맡기기」를 켬). 지출·일정 초안·하루 요약은 작업 종류만 있고 연결 안 함. 설계 `docs/APPLE_FOUNDATION_MODELS.md`.
- 패키지 `swift test`(TaptionAssistant): 40개 실패 0(Rules 6·Protocol 11·Kit 23, 새 `AppleModelRouterTests` 13: PCC 가용→PCC, 한도 임박→PCC+안내, 한도 도달→기기+안내, 한도 도달+길이 초과→큐, 오프라인→기기, 기기 한도 경계→기기/큐, 하루 요약은 기기 안 씀, 미지원·iOS 26 미만→큐, entitlement 없음→기기, PCC 실패 뒤 다시 고름, 공유 끔→기기, 빈 입력, 좌표 알아보기). 로그 `build/validation/PCC1118A01/package-swift-test.log`.
- 앱 Debug 빌드(시뮬레이터 `99AC6F35…` iOS 27.0, 시험 빌드로) 성공. `MemoTextPolishTests` 29개 실패 0, 1개는 요청할 때만(`unit-memo-3`, 탐침 포함 `unit-memo-probe`). 첫 회차는 맥 부하(74~260)로 시험 실행기가 연결 전에 멈춤·앱 실행 실패(`unit-memo`, `unit-memo-2`) — 시뮬레이터를 다시 켠 뒤 통과.
- 시뮬레이터 실제 값(entitlement 없음): `PrivateCloudComputeLanguageModel().availability`는 `.available`, `quotaUsage`는 한도 아래로 읽힘(멈추지 않음). 실제 호출(`TAPTION_PCC_PROBE=1`, 고정 시험 글 하나)은 거절되어 `Failure(.service)`로 분류 → 기기 모델로 넘어감. 시뮬레이터에는 기기 모델 자산이 없어 그것도 실패(`.failed`). 즉 「entitlement 없음 → unavailable」이 아니라 「available인데 호출 거절 → 다음 길」로 동작함을 확인. 실기기 값은 모름.
- 구조 지표 `--check` 통과, import 경계 통과, 번역 `extract.py` → 12개 언어 2문구 → `check.py` 실패 0(`l10n-check.log`). `generate.py`는 돌리지 않음(메인 몫).
- 못 한 것: `-only-testing:TaptionPlanTests` 전체(맥 부하 260), 실기기, iOS 18 기기 실행(약한 연결은 기존 AIM 기록대로), PCC 실제 성공 응답(entitlement 승인 전).
- 덧붙임(대표 결정 2026-11-18 객관식 4가지 반영): ① 스위치 `AppleModelEnvironment.isPrivateCloudComputeEnabled = false` — 꺼지면 PCC를 묻지도 부르지도 않고 「쓸 수 없음」으로 넣어 기기 모델 → 중계 큐(호출 코드와 요청할 때만 도는 탐침은 그대로) ② `PRIVACY.md`는 고치지 않음, 스위치 켜는 커밋에 함께(문서 「승인 뒤 할 일」) ③ AI 공유 「끔」을 PCC 건너뛰는 조건에서 뺌, 좌표가 든 글만 건너뜀(중계 큐 쪽은 그대로) ④ 하루 요약은 기기 모델 안 씀 그대로. 결과: 패키지 `swift test` 40개 실패 0(`package-swift-test-2.log`), 앱 Debug 빌드 성공, `MemoTextPolishTests` 30개 실패 0·건너뜀 1(탐침, 새 시험 `testDisabledSwitchNeverPicksCloud`·`testCloudSkipsOnlyCoordinates`, `unit-memo-switch`), 구조 지표·import 경계 통과. 전체 단위 시험은 메인이 합친 뒤.
- 메인 합친 뒤(`ab5f8692`, 시뮬레이터 `99AC6F35…`): 번역 generate·check 실패 0, 구조 점검 둘 통과, 전체 단위 `TaptionPlanTests` 3,038건·건너뜀 26·실패 0(`build/validation/PCC1118A01/main-unit-ab5f8692.log`). 실기기·실제 PCC 성공 응답 없음.

### TFB1118A01 · TestFlight 350 (2026-11-18)

- `scripts/testflight/release.sh --yes`(main `0ef100cb` 뒤 판, 빌드 잠금 안에서) 종료 코드 0. 빌드 350 처리 `VALID`, 「TP Taption Plan 내부 테스트」 그룹 연결·테스터 1명 노출 확인. 보고서 `build/validation/TFB1118A01/testflight-report.json`. 기기 확인은 대표가 아이폰 18에서(점검표 `build/validation/FUL1118A01/checklist.md`) — 결과 전.

### DEP1118A01 · AIF1118A01 서버 변경 배포 (2026-11-18)

- 대표가 터미널에서 `npx wrangler deploy --config wrangler.local.toml` 실행. `wrangler deployments list`로 확인: 2026-11-18 12:43(KST) 새 버전 `6b3ff5b8` 100%(이전 `65de4279`). 배포 전 서버 `npm test` 228/228 통과(FUL1118A01).

### FUL1118A02 · 첫 실행 튜토리얼 대신 홈이 뜸 (2026-11-18, 시뮬레이터 `99AC6F35…`, 실기기 없음)

- 판: main `1b94ed70`. Debug, `-parallel-testing-enabled NO`, 빌드 잠금 안. 로그 `build/validation/FUL1118A02/`.
- 원인(앱 결함): 튜토리얼 판단 코드에 임시 `NSLog`를 넣고 `testStartNow`를 돌림(`probe2.log`·`probe-stream2.log`). 순서는 ① 장면이 active가 됨(그때는 시작 화면이 떠 있어 `handleScenePhaseChange`가 건너뜀) ② 시작 화면이 걷히고 `scheduleDeferredPermissionPreparation`이 `refreshPermissions()` 뒤 `scenePhase`를 `inactive`로 읽고 멈춤 ③ 그 뒤 장면 변화가 없어 다시 부를 곳이 없음. 시작 준비 Task가 잡아 둔 뷰 사본의 `scenePhase`가 실행 직후 값에 머문 것. 시험의 다시 띄우기에서도 똑같이 되풀이됨. 튜토리얼 코드는 그대로였고 시작 게이트가 열리는 순서가 바뀌어(그 사이 합친 시작 경로 변경) 마지막 게이트가 이 Task 안에서 열리게 되며 드러난 것으로 봄 — 어느 커밋인지 이분 탐색은 하지 않음. 실제 첫 설치에서도 튜토리얼·권한 안내가 그 실행에서 빠질 수 있어 시험 가정이 아니라 앱 결함.
- 고침: `TaptionPlan/UI/AppShellView.swift:553` 지연 권한 준비의 확인을 `UIApplication.shared.applicationState == .active`로(지금 앱 상태). 동작·문구·홈 배치 변화 없음, 새 문구 없음.
- 결과: UI `TaptionPlanFirstRunTutorialUITests` 5건 통과·실패 0(`ui-firstrun.log`, 고치기 전 `probe2.log`는 `testStartNow` 실패), 단위 `FirstRunTutorialTests` 27건 실패 0(`unit-firstrun.log`), `architecture-metrics.py --check` 통과, `check-app-engine-import-boundary.sh` 통과. 앱 Debug 빌드는 build-for-testing으로 성공(`build-fixed.log`). 전체 단위·UI 시험은 돌리지 않음.

### FUL1118A01 · 아이폰 11 프로 실기기 풀 테스트 (2026-11-18, 실기기 — 시뮬레이터 결과와 구분)

- 판: main `b92e0dbb`(MNU1118A01·TVM1117A02까지 합친 판)을 고정 작업 공간 `/Volumes/TaptionPlanBuild/src-FUL1118A01`에서 Debug로. 기기 잠금·빌드 잠금 안에서. 로그 `build/validation/FUL1118A01/`.
- **실기기 단위** `-only-testing:TaptionPlanTests`(`device-unit.log`): 3,029건, 건너뜀 26, **실패 1** — `AssistantCommandEditTests.testOperationTableMatchesTheServerRegistry`. 원인: Mac 소스의 `server/trip-relay/test/fixtures/actions.json`을 `#filePath`로 읽는 시험이라 기기에서는 파일이 없음(앱 결함 아님). 고침 `1b94ed70`: 실기기에서만 `XCTSkip`, 시뮬레이터에서는 그대로 돎. 고친 판의 실기기 재실행은 하지 않음.
- **실기기 UI** `-only-testing:TaptionPlanUITests`(`device-ui.log`)와 재시도 `TaptionPlanSmokeUITests`(`device-ui-smoke.log`): 둘 다 실행 0건 — 「The test runner failed to initialize for UI testing (Timed out while enabling automation mode)」. 기기의 UI 자동화 설정은 켜져 있음(대표 확인). 대표 결정(2026-11-18 객관식): 실기기 UI는 건너뛰고 시뮬레이터 결과로만 남김.
- 서버 `npm test` 228/228 통과. 패키지 `swift test`: Assistant 10·ClassifierEngine 38·TripShare 82·WatchSync 59·ActivityEngine 47·PlanCore 11·PlanStore 32·RouteEngine 105 통과(LedgerCore·PlanEngine은 시험 없음).
- 설치: 시험 실행으로 기기에 BOKKI Plan 빌드 349(Debug)가 깔림. 눈 확인 점검표 17개는 `build/validation/FUL1118A01/checklist.md`, 결과는 대표 확인 뒤 적음.
- **시뮬레이터** `99AC6F35…`, 판 `1b94ed70`:
  - 단위 `TaptionPlanTests`(`sim-Tests.log`): 3,029건, 건너뜀 25, 실패 0.
  - UI `TaptionPlanUITests`(`sim-UITests.log`): 56건, 건너뜀 8, **실패 12**. 전부 `TaptionPlanFirstRunTutorialUITests` 5개와 그 재시도. 튜토리얼 대신 홈이 바로 뜸. 단독 재실행에서도 재현(`probe-firstrun.log`). 원인 조사는 FUL1118A02.
  - 고친 판 `c762fd37` UI 다시 실행(`sim2-UITests.log`): 56건, 건너뜀 8, **실패 0**.
  - 중간에 멈춘 첫 실행 로그는 `stopped-sim-*`.

### MNU1118A01 · 메뉴 단추 누르는 자리 전수 점검 (2026-11-18, 시뮬레이터 `99AC6F35…`, 실기기 없음)

- 원인: SwiftUI `Menu`는 라벨의 배치 틀만 누르는 자리로 쓰고, 그림 밖 `contentShape`(`taptionTouchTarget`)로 넓힌 자리는 쓰지 않는다. 공용 도구 `taptionMenuHitFrame`(라벨 틀을 44pt로)·`taptionMenuHitLayout`(바깥 배치는 보이는 크기로)을 `Theme.swift`에 두었다.
- 점검 범위: 앱 `TaptionPlan`의 `Menu {}`·`Menu(...)` 25곳, 기본·`.menu` 스타일 `Picker`(세그먼트 20곳 제외), UIKit `showsMenuAsPrimaryAction` 1곳. Watch·위젯·Watch 위젯에는 메뉴 단추가 없다. `contextMenu`와 메뉴 안 하위 메뉴(`TravelDayBoard` 다른 날로, 오늘 일정 대분류, 구간 편집 이동 수단)는 화면 단추가 아니라 뺐다.
- 고친 것(파일:줄은 고친 뒤, 보이는 크기 → 누르는 자리):
  - `TravelQuickEntrySheet.swift:253` 일정 속성 ⋯: 40×32 → 44×44(시험에서 틀 44×44 확인)
  - `TravelMapTripEditorSheet.swift:87` 이동 수단: 32×32 → 44×44
  - `MapHomeView+Menu.swift` 표시의 시간 표시(:577)·지도 스타일(:1073)·안개 탐험(:1090) 줄: 폭×34 → 폭×44(시험에서 안개 탐험 44, 지도 스타일은 앞 줄과 틈 5pt를 나눠 42.3)
  - `MapHomeTodayCalendar.swift:87` 일정 상세활동 글자 메뉴: 글자 폭×약13 → 글자 폭×44
  - `MapHomePlaybackMusic.swift:408` 음악·`MapHomePlaybackVideoSheet.swift:419` 기간: 폭×40 → 폭×44
  - `MapHomeScreenRecording.swift:591` 녹화 지도 줄: 폭×약18 → 폭×44
  - `MapHomeSectionEditSheet.swift` 대분류 메뉴: 44pt 캡슐 안 글자 높이(약17)·좌우 10pt 빈 곳 → 캡슐 전체(폭×44). 보이는 모양 같음.
- 이미 44pt 이상(그대로): `MapHomeNLEDetailLane` 상세(44), `MapHomeNLEClipEditor` 분류(52×44), `MapHomeNLERawDetail` 알약 분류(46×44), `MapHomeSettingsSheets` 고양이(폭×44), 구간 편집 시각(70×44), `TravelModeView` 여행 카드 ⋯(44×44, TVM1117A02), `TravelModeSupport` 추가(44×44), `MapHomeCalendarSheet` 지표 추가(폭×44), `MapHomeStickerEditor` AI 다듬기(글자 폭×44), `HwarangCoat` 고양이 바꾸기(58), `TaptionFont` 글꼴·`MapHomeLanguageMenuItem` 언어 줄(32pt 칩+위아래 18, 좁은 화면 12 → 44 이상).
- 못 고친 것·보고:
  - 가계부 「…」 `LedgerMoreMenuButton`(UIKit): 시험에서 45×36(도구 막대). 지시대로 건드리지 않음. 같은 막대의 닫기 58×36·기록 더하기 42×36도 시스템 도구 막대 단추.
  - `LedgerSheet.swift:247` `swiftUIMoreMenu`: 성능 비교용(`-benchBefore=lmenu`), PRF1117A02가 지우는 중이라 건드리지 않음.
  - 시스템 `Picker`(메뉴 스타일): 가계부 기록 더하기 목록 칸의 화폐 66×35·분류 338×35(시험에서 잼), 홈 메뉴 Apple Watch 「건강 데이터 보내기」, 시급 설정 `.pickerStyle(.menu)`, 스티커 「추가 위치」, 목록(Form) 칸의 고르기들. 시스템이 그리는 단추라 라벨 틀을 바꿀 수 없고, 바꾸려면 `Menu`로 다시 그려야 해서 모양이 달라진다. 이번에는 두고 보고만 함.
  - 메뉴가 아닌 펼침 단추(홈 메뉴 「카운터 메뉴 열기」 254×34, 「사이드바」·「지도」 머리 줄 254×33)는 범위 밖이라 두었다.
  - 녹화 지도 줄·상세활동 메뉴·음악·기간·이동 수단·구간 편집은 화면 시험으로 누르지 않음(코드로 잰 크기). 실기기 확인 없음.
- 화면 시험 `TaptionPlanMenuHitUITests` 3건 통과(`build/validation/MNU1118A01/ui3.log`): 홈 지도 스타일·안개 탐험 줄 3pt 위 누름 → 메뉴 뜸, 여행 일정 ⋯ 그림 4pt 아래 누름 → 메뉴 뜸, 가계부 단추 틀 기록. 고치기 전 판(`ui1-before.log`)에서는 여행 ⋯만 고친 상태로 통과했고 홈 시험은 화면 이동 문제로 실패해 고치기 전 실패는 못 남김(TVM1117A02에서 메뉴가 넓힌 contentShape를 안 씀은 확인됨).
- 구조 점검: `architecture-metrics.py --check` 통과(구간 편집 1,200줄 예산 안), `check-app-engine-import-boundary.sh` 통과.
- 단위 전체 `-only-testing:TaptionPlanTests`: 3,027건 실패 0·건너뜀 25(`unit2.log`). 첫 시도(`unit.log`)는 시험 실행기가 연결 전에 멈춤(「test runner hung」)으로 실행 0건이라 다시 돌렸다.

### LOG1118A01 · 중계 서버 Workers Logs 끔 (2026-11-18)

- 대표 결정: Workers Logs는 꺼짐 고정. `server/trip-relay/wrangler.toml`·`wrangler.local.toml`에 `[observability] enabled = false`(`56be8257`), PRIVACY.md에 버스 정류장 좌표 한 줄.
- 모의 배포(`--dry-run`) 종료 0. 실제 배포는 에이전트 명령이 안전 검사에 막혀 대표가 터미널에서 실행: 업로드·트리거 배포 성공, 버전 ID `65de4279`. 코드는 버전 `1153a89e`와 같고 로그 설정만 바뀜.
- 대시보드 화면은 확인하지 않음(설정 파일이 배포마다 끔을 적용).

### AIF1118A01 · REV1117A02 남은 AI 연결 결함 (2026-11-18, 시뮬레이터 `99AC6F35…`, 실기기 없음)

- 판: main `4aa16489`→`207a63ce`→`d9fa0fa3`(TSA1117A02 합침) 위 브랜치 `worktree-agent-a03b0aebc9a4d8bf7`. Debug, `-parallel-testing-enabled NO`, 빌드 잠금 안, derived data `/Volumes/TaptionPlanBuild/dd/AIF1118A01`. 로그 `build/validation/AIF1118A01/`. 서버는 배포하지 않음.
- 고치기 전 실패 확인: `r01-prefix.log`(오래된 확인 묶음이 다시 반영·`declined`로 덮음, 공유 장부를 거치지 않음 — 잠겨도 고침·`shared_trip_move` 없음), `r06b-memo-prefix.log`(메모 지우기 되돌린 뒤 가계부 기록 0건), 가리기 `swift test`(띄어 쓴 번호·메일 새어 나감), 서버 새 시험은 고치기 전 각각 실패를 본 뒤 고침. 주 키 바꾸기 정리·0시대 카드는 시험을 먼저 고쳐 썼으나 잠금 대기로 고치기 전 실행은 남기지 못함.
- 고친 것(앱): ① 명령 실행기 `apply`/`decline`이 처리한 것·잡힌 것을 뺀 묶음만 씀 ② AI 가계부 고치기·지우기·되돌리기를 공유 여행 방(`TripShareLedger`)으로, 실패는 `shared_locked`·`shared_closed`·`shared_offline`·`shared_conflict`·`shared_unknown_person`·`shared_trip_move` ③ 메모 지우기 되돌리기가 새 id로 가계부를 맞춤 ④ 가리기(띄어 쓴 전화·`+82`·Amex 4-6-5·메일, 모호한 모양은 되돌리지 않음) ⑤ 주 키 바꾸기가 `/app`·`/polish`·`/answers`·`/tasks?all=1`·`/push/token`도 지우고 푸시 토큰 표시를 지움(`/rules`는 남김) ⑥ 0시대 하루 카드 창을 0시부터 ⑦ PIN 맞추기가 `ensureReady()` ⑧ AI가 몫을 말한 지출만 `shareChosen`(대표 결정 2026-11-18).
- 고친 것(서버): `toBase64` 조각, 끝난 AI 일 다시 끝내기 409 `already_finished`, MCP 사유 코드 감싸지 않음, `get_ai_tasks` 읽기 전용 표시를 연결 범위로, 설명 「30-edit」→100, OpenAPI 칸 넓히기, 동행에 `@me` 거절, 사진 주소 대문자 scheme·포트 거절, note만 비운 `updateSchedule` 거절, `addExpense` `shareNames: []` 받음.
- 결과: 관련 묶음 `r05.log` 159건 중 실패 1(메모 시험 준비 잘못 — `addMemo`는 가계부를 맞추지 않아 손 편집처럼 `updateMemo`로 고침, 이후 `r07-full`에서 확인), 서버 `npm test` 228건 실패 0, `Packages/TaptionAssistant` `swift test` 실패 0, `architecture-metrics.py --check` 통과, `check-app-engine-import-boundary.sh` 통과, 번역 extract·check 실패 0(새 문구 없음, 줄 위치만 바뀌어 되돌림). 전체 `-only-testing:TaptionPlanTests`(`r07-full.log`, 앱 Debug 빌드 포함): 3,010건 실패 0, 건너뜀 25(기존 조건부 시험).
- 남은 것: `setTripItemPhoto` tripId, 하루 카드 요청 시간 창·정적 DateFormatter 시간대·말풍선 파일 크기·넣을 때마다 올리기 Task, 설계 항목(같은 때 사용자 편집 섞임·되돌리기 두 번·다시 쓴 id·`receivedAt`은 쓰이고 있음), `/rules` 처리는 대표 결정 대기. 공유 여행에 AI가 *새로* 넣는 지출은 여전히 이 기기에만(방에 올리지 않음).

- 이어서(대표 결정 2026-11-18 셋, main `a65c4b58` 위): ① 주 키 바꾸기가 예전 자리 규칙(`GET /rules`, 못 올린 내 편집 얹음)을 새 키로 `/rules/ops` 올린 뒤에만 `DELETE /rules?ids=`로 지움, 올리기 실패면 아무것도 지우지 않고 다음에 다시(서버 변경 없음) ② AI가 몫을 말한 새 지출은 손 편집과 같은 `TripShareLedger.save(.shared)`로 방에 올림, 몫을 말하지 않은 지출은 기기에만, 되돌리면 방에서도 지움, 올리지 못하면 `shared_offline` 등 ③ 오프라인: 방 사본이 있으면 그 범위로(비공개는 기기에서 고침, 공유는 `shared_offline`), 방을 못 열면 곁 파일(방에서 옴·방에 올림·「다 같이」 기록)에 없을 때만 비공개로 봄. MCP `add_expense`·앱 안내에 「공유 여행이면 동행에게 감」 덧붙임.
- 결과: `r09.log` 관련 묶음 160건 중 실패 1(방을 다시 열면 오프라인이어도 방 사본이 있어 범위를 그 사본으로 읽음 — 시험을 곁 파일 판단 함수로 고침), `r10-full.log` `-only-testing:TaptionPlanTests` 3,027건 실패 0(건너뜀 25), 서버 `npm test` 228건 실패 0, `Packages/TaptionAssistant` `swift test` 실패 0, 구조 점검 둘 통과. 새 시험은 새 API(`moveRules`·`AssistantSharedLedger.add`)를 써서 고치기 전에는 컴파일되지 않아 고치기 전 실행은 없음. 결함 ②·③은 같은 파일이라 커밋 하나.
### REV1117A03 · 서울도 TAGO로 (2026-11-18, 시뮬레이터 `99AC6F35…`)

- 대표 결정(2026-11-17): 정류장 찾기를 https인 `/tago/stops`로 먼저, TAGO가 응답했는데 가까운 정류장이 없을 때만 평문 `/seoul/stops`(좌표는 POST 본문). 동작 변경: TAGO가 응답하지 않으면 서울시로 넘어가지 않고 nil(다음 판정 때 다시).
- 곁 세션 결과(브랜치 `claude/rev-data-b8acb4`, `2362dc65`): `StorageReviewFixTests` 17건 실패 0(순서 시험 추가), 구조 점검 둘 통과, diff 공개 정보 grep 걸린 것 없음. 로그 `build/validation/REV1117A03/seoul.log`.
- 메인 합침(2026-11-18). 곁 세션이 대기열에 넣은 `TaptionPlanTests` 전체는 세션 보관으로 돌지 않음 — 남은 합침 뒤 main 전체 실행(FUL1118A01 앞)으로 대신함. 서버 POST 정류장(`5393714a`)은 2026-11-17 밤 배포(버전 `1153a89e`)에 포함. Cloudflare Workers Logs: 저장소 wrangler 설정에 `observability` 없음(기본 꺼짐), 대시보드는 확인 안 함.

### FRT1117A02 · 한 번도 돌지 않던 Watch 단계 시험 (2026-11-18, 시뮬레이터 `99AC6F35…`)

- 원인: `testWatchStageFollowsAnswerAndRealInstallState`가 `FirstRunTutorialTests`가 아니라 `private final class InMemoryCredentialStore` 안에 있어 XCTest가 찾지 않음(FRT1117A01 보고).
- 고침: 시험 클래스 extension으로 옮김(시험 내용 그대로).
- 결과: `-only-testing:TaptionPlanTests/FirstRunTutorialTests` 27건 실패 0(26 → 27), 옮긴 시험 통과. 로그 `build/validation/FRT1117A02/unit.log`.

### UIT1117A01 · main 전체 UI 시험 (2026-11-18, 시뮬레이터 `99AC6F35…`, 실기기 없음)

- 판: main `6a84c788`(REV1117A01~04·LGC1117A01·PRF1117A02·WSY1117A01 합친 뒤)을 고정 작업 폴더로 꺼내 실행. Debug, `-parallel-testing-enabled NO`, 빌드 잠금 안. 로그 `build/validation/UIT1117A01/r2/`.
- 첫 실행(`build/validation/UIT1117A01/ui.log`)은 빌드 도중 main에 WSY1117A01을 합쳐 판이 섞여 시험 대상 컴파일 실패(`forEachWindow` 없음) — 시험 결과 아님. r2 첫 시도는 스크립트 경로 따옴표 빠짐으로 실행 안 됨.
- 결과: `-only-testing:TaptionPlanUITests` 51건 실행, 통과 42, 건너뜀 9, 실패 0(`** TEST SUCCEEDED **`, 1,880초). 여행 UI(`TaptionPlanTravelPlanUITests` 1·`TaptionPlanTravelScreensUITests` 3) 모두 통과.
- 건너뜀 9: 넓은 화면 6(`TaptionPlanWideLayoutUITests`, 아이폰 시뮬레이터라 조건 미충족), 언어 팩 걷기 1(언어 지정 환경값 없음), 수당 입력 1, 재생 HUD 1 — 통과로 치지 않음.
- 이 판 뒤에 합친 FRT1117A01·TSR1117A01·TSA1117A01은 이 결과에 들어 있지 않음.

### HOF1118A01 · 영역 리뷰가 넘긴 결함 여섯 (2026-11-18, 시뮬레이터 `99AC6F35…`, 실기기 없음)

- 범위: REV1117A01·A02가 넘긴 항목. `moveTripItem` 부분 저장은 TVM1117A02 몫이라 하지 않음. `PRIVACY.md`·`LedgerEntry` 구조·위젯·Live Activity·여행 공유·AI 명령 실행기는 손대지 않음.
- 고침(커밋 하나씩): (1) PIN 옮기기 — 승인 시트의 예전 칸 글자로 `AssistantPINDerivation.pin` 값을 먼저, 틀리면 예전 PIN 그대로 한 번 더(`AssistantPINSheet.align`). (2) 결제 문자 — `PaymentTextCapture.ruleVerdict`로 내 규칙(낱말·안내 글·내 이체·내 정규식) 다음 공통 규칙. (3) 제안 id는 좌표 해시(AI로 나가던 값과 같음), 이름 없는 등록은 종류 이름, `launchPromptsHandedToAI`의 옛 좌표 id는 읽을 때 안정 id로 바꿔 다시 적음, 같은 순위 제안은 자리로 정함. (4) `DailyCardBubblePrompt.run`이 넣었으면 `AITaskQueue.upload()`를 기다림(백그라운드 작업 안). (5) `AppModel.deleteMemo`·초안 버리기에서 다듬기 대기열·AI 표시 지움. (6) `LedgerEntry.newestFirst`(시각→만든 때→id) 정렬, `LedgerNumber.parse`는 유한한 값만.
- 저장 호환: 바뀐 저장 값은 기기 UserDefaults의 「오늘 AI에게 넘긴 질문」 목록뿐이며 옛 좌표 id를 읽어 같은 질문으로 맞춤을 시험으로 확인. SQLite·백업 형식은 그대로, 이미 좌표 이름으로 등록된 장소 이름은 사용자 자료라 바꾸지 않음(AI로는 이미 가려 보냄). 6자리 PIN·키 유도·서버 계약 불변, 좌표 새 전송·새 권한·홈 배치 변경 없음.
- 새 시험: `AssistantReviewFixTests.testOldPINFieldSendsTheValueDerivedFromThePreviousAppPassword`, `SharedRuleStoreTests.testMyPaymentRegexComesBeforeASharedTextIgnore`, `AssistantAppControlTests.testSuggestionIDAndUnnamedPlaceKeepNoCoordinatesAndOldIDsStillMatch`, `DailyCardBubblePromptTests.testRunWaitsForTheUploadAfterEnqueueing`, `AssistantPhase3Tests.testDeletingAMemoTakesItOutOfThePolishQueue`, `LedgerTests.testSameTimeEntriesKeepOneOrderAndAmountsAreFinite`. 새 시험은 고친 뒤의 시험 길(주입 인자·새 함수)을 써서 고치기 전 코드에서는 컴파일되지 않음 — 고치기 전 실패 실행은 따로 하지 않았다.
- 관련 시험(`targeted.log`): 58개 중 1 실패 — 제안 id를 해시로 바꾸자 같은 순위 제안을 id로 고르던 `testUnregisteredPlaceSuggestionTieUsesStableIDRegardlessOfInputOrder`가 다른 자리를 골랐다. 자리(위도·경도)로 고르게 고침.
- `-only-testing:TaptionPlanTests` 전체 1회(`full.log`, 고친 뒤): XCTest 3000개 실패 0·건너뜀 25(환경 변수로 켜는 재생·그림 시험), Swift Testing 52개 통과, `TEST SUCCEEDED`(Debug 빌드 포함). 그 뒤 새 결제 시험 견본의 가게 이름만 가짜 이름으로 바꿈(동작 무관).
- 패키지: 바꾼 패키지 없음(앱 target만) — `swift test` 해당 없음.
- 구조 점검: `architecture-metrics.py --check` 통과, `check-app-engine-import-boundary.sh` 통과.
- 번역: 새 문구 넷(PIN 셋·「자주 가는 곳」) 12개 언어, `extract.py` 뒤 `check.py` 실패 0(긴 문구 3은 예전 그대로). `generate.py`는 메인 몫.
- 로그 `build/validation/HOF1118A01/`. 실기기·UI 시험은 하지 않음.
- 덧붙임(2026-11-18, 대표 결정: PIN 옮기기는 바꾸기 전 비밀번호에서 만든 값만 1번): `AssistantPINSheet.align`에서 입력한 숫자를 그대로 다시 보내던 두 번째 시도를 없앰. 틀려도 서버 잠금 횟수가 1번만 오름. 시트 문구 넷에서 「예전 AI PIN」을 뺌(12개 언어 번역 바꿈, `extract.py`·`check.py` 실패 0, 쓰지 않게 된 앞 번역 셋은 지움, `generate.py`는 메인 몫). 시험 `testOldPINFieldSendsTheValueDerivedFromThePreviousAppPassword`를 먼저 고침(맞으면 1번, 틀려도 1번만 보내고 `wrongPIN`) — 고치기 전 코드로 따로 돌리지는 않음. 관련 시험(`targeted-2.log`, `AssistantReviewFixTests` 전체+PIN TLS 시험) 32개 실패 0. `-only-testing:TaptionPlanTests` 전체 1회(`full-2.log`): XCTest 3007개 실패 0·건너뜀 25, Swift Testing 52개 통과, `TEST SUCCEEDED`. 구조 점검 둘 통과(`architecture-metrics-2.log`·`import-boundary-2.log`). 커밋 `f7297156`.


### TSA1117A01 · 앱 여행 공유 결함 아홉 (2026-11-17~18, 시뮬레이터 `99AC6F35…`, 실기기 없음)

- 판: main `460635a6` 위 브랜치 `worktree-agent-a7e31a9a986039563`, 도중에 main `b3c520ea`(TSR1117A01 합침)를 합침. Debug, `-parallel-testing-enabled NO`, 빌드 잠금 안, derived data `/Volumes/TaptionPlanBuild/dd/TSA1117A01`(끝나고 지움). 로그 `build/validation/TSA1117A01/`.
- 고친 것(결함마다 커밋):
  1. 곁 파일을 한 덩어리로 풀어 방 사본 한 칸이 깨지면 연결까지 잃고 다음 사본 쓰기가 덮음 → 칸마다 따로 풀고, 사본 쓰기는 연결이 적힌 파일에만(`8244b6be`). 형식 번호 1·파일 이름 그대로, 예전 파일(새 칸 없음)도 읽음을 시험으로 확인.
  2. 키체인 저장이 지우고 더함 → 고쳐 쓰기 먼저, 없을 때만 더함(`0d884881`). 서비스·계정 이름·접근 등급 그대로.
  3. 나간 사람 카드를 서버가 지워 `m2`로 보이고 그 사람이 낀 지출 고치기가 `unknownPerson` → 본 닉네임을 곁 파일 `names` 칸에 적고 이름표가 찾음, 고를 사람에는 안 넣음, 번호(`m3`)로 적힌 이름도 읽음(`d3dc5992`).
  4. `open`/`close`/`forget`이 기다림 사이에 끼어 닫은 세션이 다시 이어지고 잊은 곁 파일이 되살아남 → 방마다 차례로(`2038c5e1`).
  5. `ensureCard`가 연결 전 창구 값을 보고 늘 돌아감 → 연결·따라잡기 뒤 세션 값으로(`f472cf1d`).
  6. 지구본에서 연 공유 판이 방을 닫지 않음 → 판이 닫히면 보고 있지 않은 여행의 방을 닫음(`24e7c4b3`, 순수 함수 시험만, 화면 시험 없음).
  7. 세부 일정 20개 넘게 한 번에 고치면 `too_many_locks` → 한도를 넘으면 날 묶음 잠금으로(`747c7c68`).
  8. 이모지 메모 500자가 4KB를 넘어 일정이 늘 못 올라감(TSR1117A01이 넘김) → 방에 싣는 메모를 UTF-8 2,000바이트 안으로 문자소 단위로 줄임(`b00190f8`, 시험 고침 `31fb5af2`).
  9. 대표 결정(2026-11-17): 공유 시작 전 「다 같이」 지출을 나만으로 바꾸던 것 → 올리기 끝에 직접 넣은 「다 같이」 지출을 공동 지출로 올리고, 주인 기기가 들어온 동행을 몫에 더함(곁 파일 `allTogether` 칸, `8a0f7488`, 시험 고침 `263ddba3`). 자동 기록은 올리지 않음.
- 시험: 새 단위 시험 9건(곁 파일 1·키체인 1·순서 1·판 닫기 1·메모 1·카드 1·나간 사람 1·「다 같이」 1·잠금 한도 1, 기존 파일에 추가) 모두 통과. 시험은 구현 전에 썼으나 빌드 잠금이 몇 시간 붐벼 **고치기 전 실패 확인은 돌리지 못함**. `-only-testing:TaptionPlanTests` 전체: r3 2,994건 중 실패 1(「다 같이」 시험이 자동 기록 고정을 너무 일찍 봄 → 시험 순서 고침), 끝 판 r4 **2,994 통과·실패 0·건너뜀 25**(`unit-all-r4.xcresult`). `TripShareLedgerTests` 14건과 `TaptionPlanTravelPlanUITests` 3·`TaptionPlanTravelScreensUITests` 4건 통과(`ledger-and-travel-ui.xcresult`). 구조 점검 `architecture-metrics.py --check`·`check-app-engine-import-boundary.sh` 통과.
- 덧붙임(2026-11-18, 대표 결정): 자동으로 들어온 기록(문자·영수증·AI)도 사용자가 폼에서 몫(다 같이·나만·골라서)을 직접 고른 것은 공유 시작 때 올린다. 손대지 않은 자동 기록은 그대로 안 올린다. 가를 근거가 없어 `LedgerEntry`에 없어도 되는 칸 `shareChosen: Bool?`을 더하고, 지출 폼의 「누구 몫」 바인딩이 고를 때 표지를 적는다. 비어 있으면 키가 생기지 않아 예전 모양 그대로이고, 모양이 이상하면 표지만 버린다. 예전 기록 되돌리기 코드는 넣지 않음(출시 전). main `5f2d3dbb` 위.
  - 시험: `LedgerDecodeSafetyTests` 빌드 316 모양 읽기에 표지 없음 확인·새 시험(키 없음·true 읽기·이상한 값)·모든 칸 왕복에 표지 추가, 새 `LedgerShareChosenStorageTests`(SQLite 정본 다시 읽기 + TAPTBK02·03 백업·복원에서 표지 보존, 표지 없는 예전 행은 바이트 그대로), `TripShareLedgerTests` 「다 같이」 시험에 표지 있는 자동 「택시」는 올라가고 손대지 않은 자동 기록은 안 올라감을 더함. `-only-testing:TaptionPlanTests` 전체 **2,996 통과·실패 0·건너뜀 25**(`unit-all-r6.xcresult`). `TaptionLedgerCore`는 시험 대상이 없어 `swift build`만 통과(`swift test`는 「no tests found」). 구조 점검 둘 통과(`arch-r2.log`·`boundary-r2.log`).
  - 제한: 폼은 처음부터 「다 같이」로 보이므로, 자동 기록을 「다 같이」로 두려면 다른 칸을 눌렀다 다시 골라야 표지가 생긴다(이미 고른 칸을 다시 누르면 바뀜이 없어 표지가 안 생긴다). 화면 시험 없음.
- 덧붙임 2(2026-11-18, 대표 결정 「자동 기록은 처음 값을 나만으로」): 공유하지 않는 여행의 정산(`LedgerTripMath.sheet`)이 표지 없는 자동 기록의 nil을 「다 같이」로 세고 있어 화면만 바꾸면 어긋났다. 저장 형식은 바꾸지 않고 계산 값 `LedgerEntry.effectiveShareNames`(표지 없는 자동 기록의 nil → 나만)를 두어 정산·목록 표시(`LedgerTripView`·`LedgerSummary`)·폼의 「누구 몫」·방 올리기(`TripShareMapping.sharedExpense`)가 모두 같은 값을 쓴다. 손으로 넣은 지출과 표지 있는 지출은 그대로. main `72b9cbd5` 위.
  - 시험: `LedgerTests.testAutomaticEntriesCountAsMineUntilTheUserPicksTheSplit`(정산에서 자동 4천 원은 나만, 표지 있는 3만 원은 나눔)·`TripShareFoundationTests.testSharedExpenseUsesTheSplitTheFormShows` 새로 통과. `-only-testing:TaptionPlanTests` 전체 **2,998 통과·실패 0·건너뜀 25**(`unit-all-r7.xcresult`). `TaptionPlanTravelPlanUITests` 3·`TaptionPlanTravelScreensUITests` 4 통과(`travel-ui-r2.xcresult`, 가계부 전용 화면 시험은 없음). `TaptionLedgerCore` `swift build` 통과, 구조 점검 둘 통과(`arch-r3.log`·`boundary-r3.log`).
  - 제한: 이미 들어 있는 표지 없는 자동 기록은 공유하지 않는 여행 정산에서도 「나만」으로 다시 계산된다(출시 전, 되돌리기 없음). AI 명령 설명(`AssistantRelay`)은 「shareNames를 빼거나 []면 다 같이」라고 하지만 AI가 넣은 기록(assistant)도 표지가 없으면 나만으로 센다.
- 제한: 실기기·실서버 확인 없음. 새 사용자 문구 없음(번역 팩 손대지 않음). 공유 판을 지구본에서 열고 바로 공유를 만들면 올리기가 끝난 뒤 그 방은 열린 채 남음(다음 장면 전환·뒤로 가기에 닫힘).

### TSR1117A01 · 여행 공유 패키지·서버 방 결함 아홉 (2026-11-17, 시뮬레이터 `99AC6F35…`, 실기기 없음)

- 판: main `460635a6` 위 브랜치 `worktree-agent-a15e6707b6aa4c993`. Debug, `-parallel-testing-enabled NO`, 빌드 잠금 안, derived data `/Volumes/TaptionPlanBuild/dd/TSR1117A01`. 로그 `build/validation/TSR1117A01/`. 설계는 `docs/reviews/REV1117A01.md` 「TSR1117A01 설계」.
- 메인 합침(`413a3a0d`, 2026-11-17 밤): 합친 main에서 서버 `npm test` 218건 통과·실패 0, `TaptionTripShare` `swift test` 82건 실패 0. 대표 결정(TSR까지 합친 뒤 한 번에)대로 서버 배포 — `wrangler deploy` 종료 0, 버전 ID `1153a89e`. REV1117A02·REV1117A03(정류장 본문·502)·REV1117A01 2차 Q2(모이는 곳 묘비)·TSR(묶음 이름·`locWindow`·위치 알람)이 함께 나감. 운영에서 알람 발화·실제 방 확인은 아직.
- 고친 것(결함마다 시험 먼저·커밋 하나):
  1. 키 교체 직후 따라잡기가 끊기면 `rotate`·`confirmRotation`이 오류를 던져 앱이 새 뿌리 키·세대를 적지 못함 → 서버가 받아 준 것을 성공으로 보고 따라잡기는 연결 고리에 맡김(`58cdf2cd`). 키체인·스냅샷 형식과 적는 값은 그대로.
  2. `confirmRotation`이 `needsRekey`로 멈춘 연결 고리를 다시 시작하지 않음 → 다시 붙임(`17480dc6`).
  3. 키 교체 뒤 날 묶음 이름이 옛 키 HMAC에 남아 새 이름의 묶음 잠금이 `lock_required` → `rotate` 항목에 선택 칸 `group`, 서버는 있으면 바꾸고 없으면 그대로(`b70e36b7`).
  4. 키 교체 뒤 주인에게 가는 `room`에 `locWindow` 없음 → 서버·가짜 서버가 싣고, 세션은 창이 빠진 교체 알림(예전 서버)에 창을 지우지 않음(`577285f7`).
  5. 위치 행을 읽을 때만 지움 → 위치 기한에 맞춘 알람으로 지움(`b07d2462`).
  6. 도움 요청 메모가 40자여도 이모지면 잠근 뒤 1,181바이트(한도 512) → 메모 끝을 덜어 맞춤(`c576631e`).
  7. `ShareErrorCode`에 `loc_closed`·`loc_rate` 없음 → 더함(`7f0d1fa6`).
  8. 잠금 연장이 상태가 잠깐 흔들리면 끝남 + 소켓이 안 되는 망에서 열지도 못한 재연결 시도마다 HTTP 잠금을 지움 + 소켓이 살아도 offline이 안 풀림 → 연장은 차례만 건너뛰고, pong 등 소켓 소식이 오면 live, 연 적 있는 소켓만 끊김으로 봄(`60d5607b`).
  9. 가짜 서버가 실제와 다름(모이는 곳 창 검사·재생성·거두기, 위치 크기·간격·보관, 내보내기·교체·창 변경 때 지움, 창 검사) → `share.js`와 같게(`f7ffe130`).
- 시험(앞선 실패 확인): 새 시험은 고치기 전 실패를 먼저 봄(`swift-c*-before.log`, 서버는 새 시험 실패 후 통과).
- 패키지 `TaptionTripShare` `swift test`: 82건 실패 0, 세 번 연속(`swift-test-all-1..3.log`).
- 서버 `npm test`: 218건 실패 0(`npm-test.log`).
- 앱 `-only-testing:TaptionPlanTests` 전체: 2,982건, 건너뜀 25, **실패 0**(`unit-r1.log`). 그 안의 관련 묶음 `TripShareRoomTests` 13(새 `testPasswordChangeKeepsTheNewKeyWhenTheNetworkDropsRightAfter` 포함)·`TripSharePlanTests` 7·`TripShareLedgerTests` 12·`TripShareFoundationTests` 16·`TripLiveLocationTests` 9 통과. 관련 묶음만 따로 돌린 첫 실행(`related-r1.log`)은 「test runner hung before establishing connection」으로 시험 전에 멈춤(시뮬레이터 연결 문제, 결과 없음) — 같은 시험을 전체 실행이 통과시킴.
- 구조 지표 기준선 통과, import 경계 통과.
- 제한: 서버는 **배포하지 않음**(대표 지시 대기). 운영 Workers 런타임의 알람·`getAlarm` 없는 `setAlarm` 덮어쓰기는 가짜 저장소로만 봄. 예전 서버에서는 3(묶음 이름 옮김)이 무시되어 이름이 옛 키에 남음 — 배포 뒤에야 고쳐짐. 실기기·실제 `URLSessionWebSocketTask` 확인 없음. 일정 메모(500자)가 이모지로 4KB를 넘는 경우는 앱 변환(`TripShareMapping`) 쪽이라 손대지 않음.

### TVM1117A02 · 여행 모드 화면·모델 결함 일곱 (2026-11-17~18, 시뮬레이터 `99AC6F35…`, 실기기 없음)

- 판: main `460635a6` 위 브랜치 `worktree-agent-ae2c731be04ee94ae`, 끝 커밋 `d3e28be5`(이 기록 커밋 제외). Debug, `-parallel-testing-enabled NO`, 빌드 잠금 안, derived data `/Volumes/TaptionPlanBuild/dd/TVM1117A02`. 로그 `build/validation/TVM1117A02/`. 원천: `docs/reviews/REV1117A01.md` 여행 모드 후보.
- 고친 것(결함마다 시험 먼저·커밋 하나):
  1. 오늘 카드가 어젯밤부터 이어진 숙소·잠(그날 0시부터 걸친 칸)을 「지금」으로 띄움 → 계획표 칸에 `carriesOver`(그날 0시 전 시작)를 붙이고 이어진 숙소·잠은 지금 후보에서 뺌. 밤샘 비행·오늘 밤 잠은 그대로(`524606ec`, `TravelTodayTests.testLodgingAndSleepCarriedFromYesterdayAreNotNow`).
  2. 칸·재생 헤드의 「지출 넣기」 시각이 여행 시간대의 지금 시차(`secondsFromGMT()`) → `TravelPlanSpend.date`: 일정 칸은 그 일정 시차(0시 전부터 이어진 칸은 끝 쪽), 시각만 있으면 `TravelTimeZones.offset`(출국 전 출발지·도착 뒤 여행지·서머타임은 그날 값). 돈 줄 「여기까지」도 같음(`494900d3`, `TravelTimeZonesTests.testExpenseTimeUsesThatCellsZone`).
  3. 여행 화면 본문 한 번에 계획표 모델을 20번 새로 만듦(계획표를 올린 상태: 지구본 그림 6·지도 9·돈 줄 1·계획표 3·날짜 보드 1, 코드로 셈) → `TravelPlanTableCache`: 열쇠 = 여행·날·`snapshotContentRevision`·`LedgerBook.revision`·열·지금 분·기기 시간대. 날짜 보드는 여행 화면이 만든 칸을 받음(`20a2b998`, `TravelTodayTests.testPlanTableCacheBuildsOncePerBodyAndRebuildsOnChange`).
  4. 열 편집 시트가 줄을 자리 번호로 만들어 옮기기·지우기 뒤 이름 칸이 다른 열을 가리킴 → `TravelColumnRows`(열마다 고정 번호). 저장 형식 그대로(`4e2dc9ae`, `TravelTripUnitTests.testColumnEditorRowsFollowTheirColumnAfterMoveAndDelete`).
  5. 동선 정리가 겹친 일정의 음수 틈을 0으로 펴 뒤 고정 일정을 넘음 → 앞 일정과 겹치는 일정이 있는 구간은 바꿀 자리에서 뺌(정리 단추도 그 구간만으로는 안 뜸)(`1af582a1`, `TravelDayBoardTests.testSortLeavesASegmentWithOverlappingPlansAlone`).
  6. 작은 단추 누르는 영역 → 카드 ⋯(틀 자체 44×44, 그림 위치 그대로), 계획표 확대·축소(바깥쪽으로만), 지도 접기, 손잡이 막대, 되돌리기·다시 하기, 재생 헤드 시각, 붙여넣기 배너 닫기(오른쪽으로만)(`669e8816`, `d3e28be5`). 시뮬레이터에서 알게 된 것: **SwiftUI `Menu`는 그림 밖 `contentShape`(`taptionTouchTarget`)를 누르는 자리로 쓰지 않는다** — ⋯ 그림 7pt 아래 누름이 안 됐고(`ui-touch-4`), 틀을 넓힌 뒤 됨(`ui-touch-6`). 단추(`Button`)는 넓힌 자리가 접근성 틀(46×44)에 잡히고 그림 7pt 위 누름이 됨.
  7. `moveTripItem`이 곳을 저장한 뒤 세부를 하나씩 따로 저장해, 세부 하나가 캘린더 고정이면 곳만 옮겨지고 성공 → 곳·세부(그 아래까지)를 먼저 검사·계산해 한 번에 저장, 하나라도 고정이면 아무것도 안 바뀜(`1e6d2104`, `TravelTripUnitTests.testMovingAStopWithDetailsIsAllOrNothing`).
- 단위 시험: 관련 6클래스 63건 통과·실패 0·건너뜀 0(`related-2.xcresult`), 같은 파일 다른 4클래스 46건 통과·실패 0(`related-3.xcresult`, 새 시험 2건 포함). 첫 실행(`related-1`)은 새 캐시 시험의 긴 식이 형 검사 시간 초과로 컴파일 실패 → 식을 나눔(`dcd8b298`).
- `-only-testing:TaptionPlanTests` 전체: 3,039건 중 통과 3,014·실패 0·건너뜀 25(`unit-all.xcresult`, 커밋 `dcd8b298`). 그 뒤 바뀐 것은 ⋯ 메뉴 틀과 화면 시험뿐.
- 화면 시험 `TaptionPlanTravelPlanUITests`·`TaptionPlanTravelScreensUITests`: 5건 통과·실패 0·건너뜀 0(`ui-travel-2.xcresult`, 끝 커밋 `d3e28be5`). 새 `testSmallTravelButtonsAnswerOutsideTheirPicture`는 재생 헤드 시각(단추)과 카드 ⋯(메뉴)를 그림 밖 7pt에서 눌러 봄. 중간 실패(`ui-travel`, `ui-touch-2~5`)는 시험의 누를 자리 잘못(지도 접은 상태에서 머리말을 누름, 단추 틀이 이미 넓힌 자리)과 메뉴 결함 발견이었음.
- 성능 전후(시뮬레이터 단위 시험, 일정 40·실제 기록 1,500·지출 600, 본문 한 번 = 묻기 20): 전 20번 만들기 44.6 ms → 후 1번 만들기 + 19번 캐시 2.7 ms(약 16배). 만들기 횟수 20 → 1. 로그 `related-2.log`의 `TVM1117A02 perf`. 실제 화면 그리기 시간·아이폰 11 측정은 하지 않음.
- 구조 점검: `architecture-metrics.py --check` 통과, `check-app-engine-import-boundary.sh` 통과. 번역: 새 사용자 문구 없음, `extract.py`(줄 위치만 바뀜)·`check.py` 실패 0(긴 문구 3, 이전과 같음). `generate.py`는 돌리지 않음(메인 세션).
- 남음·제한: 아이폰 11 측정·눈 확인 안 함. 지도 접기 단추·손잡이 막대의 넓힌 자리는 판 밖(위쪽 지도·머리말)이라 화면 시험으로 재지 못함(눈 확인 필요), 계획표 확대·축소·되돌리기·배너 닫기도 눌러 보지 않음. 코스 세부 줄(32pt, 위아래로 붙은 목록 줄)은 배치를 바꿔야 해서 그대로. 동선 정리는 겹친 구간을 정리하지 않을 뿐 안내 문구는 없음(정리할 곳이 다른 구간에 없으면 단추가 안 보임). `moveTripItem`은 세부 하나가 고정이면 곳도 옮기지 않음(전에는 곳만 옮겨짐). 같은 `taptionTouchTarget`을 메뉴 라벨에 쓴 다른 곳이 있으면 같은 결함일 수 있음(이 요청 범위 밖, 찾아보지 않음).
- 이어서(2026-11-18, 대표 결정 둘, main `50eb1889` 위, 끝 커밋 `406c1d2d`):
  1. 곳 옮기기에 캘린더 고정 세부가 있으면 「캘린더 일정 n개도 함께 옮길까요? 캘린더 앱의 일정은 그대로예요」를 묻고 [옮기기]면 곳·세부 모두 앱 안에서 한 번에, [취소]면 그대로(`ce84c26d`, 격리 고침 `29e3d7d2`). 일차 칩 끌기·「다른 날로…」·「전날로/다음 날로」에 붙임. 계획표 안에서 시각만 끌어 옮기기는 전처럼 고정이 있으면 옮기지 않음(묻지 않음). 공유 여행은 방이 정하므로 묻지 않음. 되돌리기 걸음도 함께 옮김(`Step.includesFixed`). 앱의 계획 기록(`PlanRecord.span`)만 바뀌고 고정 표시·`calendarEvents`·캘린더 권한은 그대로. **다시 읽어도 되돌아가지 않음**: 캘린더 새로고침(`AppModel+ExternalData.refreshCalendarEvents`)은 `snapshot.calendarEvents`만 다시 쓰고 `plans`를 건드리지 않으며, `externalEventID`로 계획을 캘린더 쪽에 맞추는 코드가 없음(코드 판독). 시험은 옮긴 뒤 `calendarEvents`가 그대로이고 고정 표시가 남는지까지 봄. 저장 형식 변경 없음. 시험 `TravelDayBoardTests.testMovingAStopWithACalendarFixedDetailAsksThenMovesEverythingInTheApp`.
  2. 겹친 일정이 있는 구간은 그대로 두고 「겹친 일정이 있어 그 구간은 그대로 둡니다」를 거리 안내 아래(다른 구간을 정리할 때) 또는 혼자(겹친 구간만 있을 때, 단추도 보임) 보임(`b360f863`). 새 시험이 기존 결함을 잡음: 다른 구간을 정리하면 `moves`가 순서가 그대로인 겹친 구간까지 다시 잡아 뒤로 밂 → 순서가 그대로인 구간은 건드리지 않음(`406c1d2d`). 시험 `testSortTellsWhenAnOverlappingSegmentIsLeftAlone`.
  - 번역: 새 문구 넷 extract → 12개 언어 번역 → check 실패 0(`6c036b80`). generate는 메인.
  - 시험: 관련 4클래스 70건 통과·실패 0(`d-related-5`; 1차는 격리 컴파일 오류, 2차는 위 결함 2건 실패, 3·4차는 시험 실행기가 연결 전에 멈춤 → 시뮬레이터를 껐다 켜고 통과). `-only-testing:TaptionPlanTests` 전체 3,081건 중 통과 3,056·실패 0·건너뜀 25(`d-unit-all`). 여행 화면 시험 5건 통과·실패 0·건너뜀 0(`d-ui-travel`). 구조 점검 둘 통과. 묻는 창은 화면 시험으로 띄워 보지 않음(눈 확인 남음).

### WSY1117A01 · Watch 동기화 결함 넷 (2026-11-17, 시뮬레이터 `99AC6F35…`, 실기기 없음)

- 판: main `0551fecb` 위 브랜치 `worktree-agent-a433e19835cbb9b8d`, 끝 커밋 `b1ad953b`. Debug, `-parallel-testing-enabled NO`, 빌드 잠금 안, derived data `/Volumes/TaptionPlanBuild/dd/WSY1117A01`. 로그 `build/validation/WSY1117A01/`.
- 고친 것(결함마다 커밋, 보완 커밋 2개 포함):
  1. 운동 요약·운동 가속도 묶음이 `transferUserInfo` 한 번 뒤 대기열에서 지워져 다시 보낼 길이 없음 → Watch DB가 있으면 원본과 함께 outbox(`summary:<세션>:<순번>`·`chunk:<UUID>`)에 넣고 주변 기록과 같은 ack·재시도를 탄다(`40ca2876`, 항목 만들기는 `TaptionWatchWorkoutOutbox`로 옮김 `d183245f`). 키·JSON·원본 행은 그대로, 지금 iPhone은 이 접두어면 저장 뒤 ack(접두어 검사만 함). outbox에 못 넣으면 예전 직접 전송으로.
  2. 주변 outbox가 ack·연결·새 기록 때마다, 전송은 끝났지만 ack 전인 항목을 바로 다시 보냄 → `TaptionWatchOutboxResendGate`: 재시도 타이머가 부른 항목이나 ack 대기(5초부터 지수, 최대 5분)가 지난 항목만 다시 보냄(`6cd3a06e`).
  3. 원본 재생성이 창마다 전체 표본을 걸러 O(창×표본) → 정렬된 표본에 두 포인터(`ab43cba8`). 예전 거르기와 창별 표본이 같음을 시험으로 비교.
  4. 백그라운드 새로고침이 25초 뒤에도 작업이 끝날 때까지 기다리고(주변 비우기는 따로 띄운 Task라 취소도 안 닿음), 30분 창 6개를 읽고, 연결 대기 20초 → 10초 예산을 넘기면 취소를 먼저 알리고 기다리지 않고 완료 보고, 비우기 Task에 취소 전달, 백그라운드는 창 1개, 연결 대기 10초(`aa6c791e`, `b1ad953b`).
- 시험: `TaptionWatchSync` `swift test` 59건 실패 0(`swift-test-all-4.log`; 새 시험 `WatchOutboxResendGateTests` 5·`WatchBackgroundBudgetTests` 3·`WatchWorkoutOutboxTests` 2). 새 시험 셋은 고치기 전 컴파일 실패로 먼저 확인(`swift-test-gate-before.log`·`swift-test-budget-before.log`), 예산 시험 5회 반복 통과. `-only-testing:TaptionPlanTests` 전체 **3,000 통과·실패 0·건너뜀 25**(`unit-all-r2.xcresult`, 흔들리는 `testSameVersionWatchRedeliveryCompletesUnappliedSnapshotBeforeAck`도 이번엔 통과). 새 앱 시험 `WatchSyncDeliveryTests`(창 동일성 0.006초, 2시간 운동 3만 6천 표본 재생성 0.24초) 통과. 같은 판 단독 실행(`unit-WatchSyncDeliveryTests-r2`)은 시뮬레이터가 앱을 띄우지 못해(「No such process」) 0건 — 전체 실행 결과로 갈음.
- 빌드: `TaptionPlanWatch`(watchOS 시뮬레이터)·`TaptionPlanWatchWidget`(iOS 시뮬레이터) 성공. 구조 지표 기준선 통과(처음 `@unchecked Sendable` 하나 늘어 `Mutex`로 바꿈), import 경계 통과.
- 앞선 시도: r1 단위 시험은 `WatchDayDatabase`가 앱 시험 대상에 없어 컴파일 실패 → 시험을 패키지로 옮김.
- 제한: 실기기·실제 WatchConnectivity 전달·watchOS 백그라운드 예산(10초, 창 1개가 그 안에 끝나는지)은 확인 못 함. 옛 판 재생성 시간은 재지 않음(2시간이면 창 5,625 × 표본 36,000 비교). 하루에 누적 요약이 많으면 요약마다 표본 정렬 O(N log N)은 남음. ack를 안 주는 iPhone이면 운동 항목도 주변 기록처럼 outbox(4,096건 상한)에 쌓이고 넘치면 예전 직접 전송으로 돌아감.

### FRT1117A01 · 첫 실행 안내 결함 둘: 장소 검색 경쟁·「내 차」 재탭 영구 제외 (2026-11-17, 시뮬레이터 `99AC6F35…`, 실기기 없음)

- 출발: REV1117A04 「안 고친 것」 Medium(첫 실행), main `0551fecb`. Debug, `-parallel-testing-enabled NO`, 빌드 잠금 안, derived data는 외장 볼륨. 로그 `build/validation/FRT1117A01/`.
- ① 장소 검색: `FirstRunPlacePicker`가 검색 결과를 누르면 `MKLocalSearch`를 기다린 뒤 무조건 저장해, 그 사이 고른 다른 결과·다녀온 곳·지도 핀·현재 위치를 늦게 온 옛 결과가 덮음. 고침: `FirstRunPlaceSelection`(고르기마다 차례를 올리고, 검색은 끝났을 때 자기 차례가 마지막일 때만 저장·실패 표시). 커밋 `17283d65`.
- ② 「내 차」: 튜토리얼 줄은 체크 토글인데 다시 누르면 `setCarAudio(isMyCar: false)`로 거절 목록에 넣고 최근 목록에서도 빼서, 지금 연결 중이 아니면 줄이 사라지고 CarPlay 자동 등록·묻기도 막힘. 「아니요」·「삭제」의 영구 제외는 의도(`setCarAudio` 주석, `testCarPlayRegistersEveryCarAndRemembersNo`)라 그대로 두고, 튜토리얼 끄기만 `toggleTutorialCarAudio`로 등록만 풀고 최근 목록 앞에 돌려 둠. 커밋 `dae56005`.
- 먼저 실패: 새 시험 3개를 고치기 전 동작(차례 확인 없음, 끄기 = `setCarAudio(false)`)에 돌려 `testLateSearchDoesNotOverwriteLaterChoice`·`testCarRowSecondTapUndoesInsteadOfDismissing` 실패 6건(`red-2.log`) → 고친 뒤 `FirstRunTutorialTests` 26·`CarAudioTravelConfirmationTests` 12 통과(`green-1.log`).
- 단위 `-only-testing:TaptionPlanTests`: 2,974건 **실패 0**, 건너뜀 25(`unit-all-2.log`, 시험 빌드 = 앱 Debug 빌드). 첫 실행(`unit-all.log`)은 시뮬레이터가 앱을 띄우지 못해(`launchApplicationWithID … No such process`) 시험 없이 끝나 다시 돌림.
- UI `TaptionPlanFirstRunTutorialUITests` 5건 통과(`ui-firstrun.log`). 튜토리얼을 지나는 `TaptionPlanLanguagePackUITests.testWalkMainScreens`는 언어 지정 환경값이 없어 건너뜀(`ui-langpack.log`) — 통과로 치지 않음.
- 구조 지표 기준선 통과, import 경계 통과(`arch-metrics-final.log`·`import-boundary-final.log`). 새 문구 없음 → 번역 작업 없음.
- 지킨 것: 기본 앱 비밀번호 등록 흐름·권한 창·홈 배치·저장 형식 그대로, 위젯·Live Activity·Watch 파일 안 건드림.
- 하지 않은 것: 실기기 확인(이번 범위 밖), 지도 위 실제 MapKit 검색 지연 재현은 단위 시험의 기다리는 검색으로 대신함.

### WLA1117A01 · 위젯·Live Activity 보류 결함 넷 (2026-11-17~18, 시뮬레이터 `99AC6F35…`, 실기기 없음)

- 판: `0551fecb` 위 커밋 넷(결함마다 하나). Debug, `-parallel-testing-enabled NO`, 빌드 잠금 안, derived data는 외장 볼륨. 로그 `build/validation/WLA1117A01/`.
- 고침: ① 개인정보 잠금 중 센서 수집 Live Activity에 연봉 카운터를 싣지 않음(`SalaryLiveSnapshot.forLiveActivity`), 잠글 때 그 활동을 바로 다시 맞춤, 위젯 줄 `privacySensitive`. ② 「종료」를 앱·위젯 두 대상의 `TaptionLiveActivityStopIntent: LiveActivityIntent`로(떠 있는 앱 모델이면 `performQuickAction`, 아니면 공유 저장소 길). ③ 위젯 payload 항목에 선택 값 `isOpenEnded`(옛 payload 그대로 읽힘)를 두고 타임라인 칸마다 끝을 그 시각 +1초로 늘림. ④ 사용자 편집 저장 성공 뒤 실행 중 계획의 제목·분류·시간이 바뀌면 `update(plan:)`.
- 단위(관련): 17건 통과(`focused-4.log`). 새 시험 5건 — 잠금 중 연봉 빈 값, 「종료」가 `LiveActivityIntent`·앱 안 열림, 떠 있는 모델에서 의도가 계획을 끝냄, 열린 기록 막대가 자람(③은 원본에서 열림을 고르기 전 실패를 `focused-2.log`에서 확인), 고친 실행 계획만 갱신 대상. `focused-1·3`은 시뮬레이터 연결 오류(코드 무관)로 다시 돌림.
- 단위 `-only-testing:TaptionPlanTests`: 1차 2,976건 중 실패 1(`TaptionStoreColumnCodingTests.testColumnCodecIsFasterThanTheLegacyJSONPath`, 시간 비교 0.90×, `unit-1.log`) — 혼자 3회 통과(`single-codec1~3.log`). 2차 2,976건 **실패 0**, 건너뜀 25(`unit-2.log`).
- 빌드: `TaptionPlanWidget`·`TaptionPlanWatchWidget` 모두 `generic/platform=iOS Simulator`로 성공(`widget-1.log`·`watchwidget-1.log`).
- 구조 지표 기준선 통과, import 경계 통과. 번역: 새 `text()` 문구 없음(의도 제목은 `isDiscoverable = false`로 사용자에게 안 보임), extract 후 check 실패 0 — 줄 위치만 바뀌어 `source.json`은 되돌림(생성은 메인).
- 못 한 것: 실기기에서 잠금 화면 「종료」·막대 흐름·잠금 가림 확인 없음. UI 시험 없음.

### MRG1117A02 · 리뷰 4개·옛 화면 정리·성능 고침을 합친 main 전체 확인 (2026-11-17, 시뮬레이터 `99AC6F35…`, 실기기 없음)

- 판: `d72ac89e`(REV1117A01~04, LGC1117A01, PRF1117A02 합침 + 번역 재생성). Debug, `-parallel-testing-enabled NO`, 빌드 잠금 안, derived data는 외장 볼륨. 로그 `build/validation/MRG1117A02/`.
- 합치기 고침: 측정 표본기(`MapHomeBenchSampler.capture`)가 범용 시뮬레이터 빌드의 x86_64 조각에서 `arm_thread_state64_t`를 찾지 못해 위젯 빌드 실패 → arm64에서만 짜도록 가드. `FeatureEngineTests+Planning.swift` 충돌은 LGC1117A01이 지운 시험을 빼고 REV1117A03 새 시험 2개만 살림.
- 단위 `-only-testing:TaptionPlanTests`: 2,971건 중 **실패 1**, 건너뜀 25(`unit-2.log`). 실패는 `SensorDayStoreTests.testSameVersionWatchRedeliveryCompletesUnappliedSnapshotBeforeAck`(1678·1683·1690행). 혼자 3회와 `SensorDayStoreTests` 52건은 모두 통과 → 전체 실행에서만 흔들림, REV1117A03에 원인 조사를 넘김. 전체 실패 0은 아직 아님.
- 빌드: 위젯·Watch 성공. Watch 위젯 스킴은 iPhone 앱에 담겨 빌드되므로 `generic/platform=iOS Simulator`로 성공(watchOS 대상으로는 「대상 기기 없음」 70).
- 서버 `npm test` 213/213 통과. 패키지 `swift test`: 시험이 있는 패키지 모두 통과(`TaptionLedgerCore`는 시험 대상 없음). 구조 지표 기준선 통과, 번역 check 실패 0.
- UI 시험·실기기 확인은 이번 확인에 없음.

### PRF1117A02 · 남은 성능 네 항목: 대기 CPU·날짜 바꾸기·재생·가계부 (2026-11-17, 아이폰 11 Pro 실기기)

- 판: `569048e4` + 측정 도구 + 고침 5~7, Release + BENCH, 개발 서명, `devicectl` 설치·실행, 기기 공유 잠금은 설치·측정 동안만. 로그 `build/validation/PRF1117A02/`(숫자와 시스템 기호 이름만, 회차별 `load.txt`에 맥 부하).
- 원인 가르기: 메인 스레드 표본기(`-benchSample`, 1ms) 두 번과 숨김 측정 1회(`hide1`). 대기 CPU는 집 하늘·날씨·집 화랑이를 하나씩 빼도 그대로, 셋 다 빼면 157~242ms(기준 2.4~2.9초). 날짜 140ms 덩어리는 `ReviewCoverageEngine` 정렬, 재생 100ms 멈춤은 사진 핀의 `PHAsset` 찾기.
- 같은 판 번갈아 3회씩(`fix1split`, 맥 부하 7~213), 가운데 값(범위):
  - 고침 5 집 그림 따로 그리기 — 대기 10초 메인 CPU 2,957 (2,825~3,007) → **2,001ms** (1,768~2,161), 전체 CPU 4,154 → 2,939ms.
  - 고침 6 범위 정렬 — 날짜 바꾼 뒤 3초 최대 간격 148 (136~212) → **65ms** (53~99), 프레임 148 → 156. 40ms 넘는 끊김 6 → 7(범위 안).
  - 고침 7 사진 찾기 — 재생 최대 간격 100(모든 회차) → **54ms** (50~65), 20ms 넘는 틱 5% → 4%.
  - 묶어서 전·후(`fix1`, 3회씩, 맥 부하 8~40): 날짜 4초 메인 CPU 1,798 → 1,242ms, 가계부 다시 열기 최대 간격 147 → 146ms(그대로), 메모리 최고치 350 → 362MB(범위 324~408, 오차 안으로 봄).
- 되돌림: 날씨 다시 풀기(프레임 150 → 156, 범위 겹침, `weather-reverted.patch`). 재지 못한 것: 언어 설정 묶음 한 번만 열기(`lang-unmeasured.patch`).
- 재생 기준 주의: 오늘의 「어제」는 재생 12초·690틱으로 짧아 기준값(1,910틱 중 17%)과 같은 날이 아니다. 고치기 전 판도 5%.
- 이어서(대표 결정: 외장 볼륨 빌드·가계부 더 재기, main `a0c0a176` 합침 뒤, 맥 부하 4~122):
  - 가계부 다시 열기: 홈 덮기를 빼면 150 → 185ms(나빠짐), 홈 위 조각을 모두 빼도 151 → 139ms. 140ms 덩어리는 시트 전환 블록 안의 SwiftUI 루트 갱신이라 아래 화면 모양을 건드리지 않고는 못 줄여 고치지 않음(대표 결정 필요).
  - 언어 설정 묶음 한 번만 열기: `-benchBefore=lang`과 번갈아 3회, 날짜 프레임 152 대 150·4초 메인 CPU 1,333 대 1,293ms — 오차 안이라 넣지 않음.
  - 고침 5 화면 같음: 시뮬레이터 견본에 집이 없어 홈 사진으로는 못 봄. 화소 비교 단위 시험 `testIsolatedHomeArtDrawsLikeInlineArt`(원으로 자른 하늘·칸 밖 화랑이, 따로 담음 대 그대로) 통과.
  - 시뮬레이터(`99AC6F35…`, Debug, `-parallel-testing-enabled NO`, 빌드 잠금 안): 관련 시험(FeatureEngine·HomeSky·Stickman·LiveMap·PlaybackStaticLayers·Ledger) 939건 실패 0, **`TaptionPlanTests` 전체 3,012건(건너뜀 25) 실패 0**(15:21~15:29, 부하 3~4). 15:11에 시작한 첫 전체 시험은 다른 작업과 겹쳐 멈추고 다시 돌림.
- 가계부 흐려짐 막기(대표 결정 (가), main `11797d6b`에서): 측정 전용 탐침으로 시트를 띄우면 홈 뷰 틴트가 `.dimmed`가 되는 것을 확인(다른 모양 값은 그대로, 여행 전체 화면은 안 바뀜). `LedgerTintKeeper`로 `.normal` 유지 대 `-benchBefore=tint` 같은 판 번갈아 3회(맥 부하 10~126): 최대 간격 147 (143~198) 대 145ms (142~151) — 효과 없음, 되돌림(`tint-reverted.patch`). 시뮬레이터 연 동안·닫는 중 사진 `shots/`. 기기 화면 비교는 홈만 찍어 숫자로 견주려 했으나 그림 크기가 맞지 않은 회차가 있어 판단에 쓰지 않음(되돌렸으므로 화면 영향 없음).
  - 되돌린 뒤 코드 = main `11797d6b`. 시뮬레이터 `TaptionPlanTests` 전체 3,012건(건너뜀 25) 실패 0(17:18~17:30, 빌드 잠금 안, 맥 부하 14~153).
- 가계부 시트 내용 가볍게 하기(대표 결정 (가), main `6a9be57a` 합친 뒤): 조각 빼기 측정(2회씩) 그대로 146 · 빈 시트 38 · 요약 128 · 여행 장부 135 · 영수증·문자 134 · 목록 143 · 도구 막대 128ms. **고침 8**(첫 화면 아래 칸을 다음 프레임에 붙임) 대 `-benchBefore=ldefer` 같은 판 번갈아 3회(맥 부하 49~103): 다시 열기 최대 간격 146 (143~147) → **124ms** (122~127). 시뮬레이터에서 두 판 모두 연 뒤 내려 보아 같은 칸·모양 확인(`shots-ldefer/manual-*.png`). `TaptionPlanTests` 전체 2,954건(건너뜀 25, LedgerTests 포함) 실패 0(19:11~19:21, 빌드 잠금 안, 부하 37~64).
- 가계부 요약·도구 막대 더 시험(대표 결정 (가), main `b44ab79e` 합친 뒤): 요약 캐시(`LedgerMonthSummaryCache`) 대 `-benchBefore=lsum` 같은 판 번갈아 3회(맥 부하 35~762): 125 (123~137) 대 128ms (123~170) — 오차 안, 되돌림(`lsum-reverted.patch`). 측정 전용으로 메뉴 내용을 빼면 119ms(내보내기 두 줄만)·114ms(메뉴 전부) — 메뉴 몫 약 11ms. 눌렀을 때만 만들려면 UIKit 메뉴로 바꿔야 해 모양 위험으로 하지 않음. 코드 변경 없음(= main). `TaptionPlanTests` 전체 2,971건 중 실패 1: `TaptionStoreColumnCodingTests.testColumnCodecIsFasterThanTheLegacyJSONPath`(시간 비교, 42.4 → 47.1ms, 시작 때 맥 부하 145). 같은 시험 묶음 단독 재실행 11건 실패 0(21:25). `SensorDayStoreTests` 흔들림은 이번엔 나오지 않음.
- 고침 9 가계부 메뉴 UIKit으로(대표 결정 2026-11-17 밤, main `283708f9` 위, 로그 `build/validation/PRF1117A02/menu/`):
  - 아이폰 11 Pro 실기기 Release+BENCH, `-benchOnly=open` 대 `-benchOnly=open -benchBefore=lmenu` 같은 판 번갈아. 1차(4회, 맥 부하 7~20, `lmenu/`): 다시 열기 최대 간격 109 (107~128) 대 122ms (117~166). 모양 맞춘 최종 판(3회, 맥 부하 2~6, `lmenu2/`): **112 (111~117) 대 123ms (115~124)**, 회차별 가운데 값 111~114 대 121~123. 20ms 넘는 프레임 2 대 2.
  - 시뮬레이터(`99AC6F35…`, Debug, `-parallel-testing-enabled NO`, 빌드 잠금 안) UI 시험 `testLedgerMoreMenuKeepsItemsAndShares` 후·전 × 밝은·어두운 화면 4건 통과(r13). 사진 `menu/final/`: 단추 화소 차이 평균 0.28·0.19/255, 단추 자리·크기 같음(280, 82, 45×36pt), 접근성 이름 「더 보기」·식별자 없음, 메뉴 여섯 항목 순서·글자·그림 같음(어두운 화면 차이 0, 밝은 화면 1pt 옆으로), 공유 창 제목·파일 이름 같음. 모양을 맞추기 전 판(r4·r5·r9)은 단추 칸이 넓거나 그림이 작거나 어두운 화면에서 색이 달랐다 — 칸 고정·기호 크기·그림 색으로 고침. 어두운 화면은 시뮬레이터 외양 dark + `-taptionUITheme navy`로 띄웠고 한 번에 안 잡히는 회차가 있어 다시 돌림(r8·r10·r11).
  - UI 시험 흔들림: 실행 직후 막 연 가계부 시트가 닫히는 때가 전후 판 모두 있어(r12) 세 번까지 다시 열게 함.
  - 단위: `LedgerMoreMenuTests`(새 3건)·`LedgerTests` 39건 실패 0. **`TaptionPlanTests` 전체 2,984건(건너뜀 25) 실패 0**(04:39~04:46, 맥 부하 3). 구조 점검 `architecture-metrics.py --check docs/architecture-baseline.json`·import 경계 통과. 번역 `check.py` 실패 0(문구는 그대로 옮김, 새 문구 없음). 시뮬레이터 Debug 빌드 성공.
  - 하지 않은 것: 아이폰 11에서 메뉴·공유를 눈으로 확인(측정만), iPad 공유 창 위치.
  - 비교 코드 걷기(대표 결정 2026-11-18, main `50eb1889` 위): `-benchBefore=lmenu`·`swiftUIMoreMenu` 지움. Debug 빌드 성공, `LedgerMoreMenuTests`+`LedgerTests` 41건 실패 0, 가계부 메뉴 UI 시험 1건 통과(`menu/rm1*`, 08:22~08:29, 맥 부하 28~78), 구조 점검 둘 통과. 위 측정 숫자는 걷기 전 판의 것.
- 남은 것: 아이폰 11 집 그림 눈 확인, 가계부 다시 열기 약 112ms(합격선 50ms, 남은 몫은 내비게이션·목록 틀·요약 머리), 날짜 40ms 넘는 끊김 3 이하, 긴 날로 재생 다시 재기.

### LGC1117A01 · 꺼진 옛 화면 걷기 (2026-11-17, 시뮬레이터, 실기기 없음)

- 판: 브랜치 `worktree-agent-aec7227c3e3bd694e`(main `a0c0a176`을 합친 `bea389c5` 뒤). 살림·제거 표와 전후 줄 수는 `docs/reviews/LGC1117A01.md`(앱 Swift 206,315 → 178,293줄, 단위 시험 87,108 → 84,659줄, 파일 67개 지움).
- 빌드(Debug, 산출물 `/Volumes/TaptionPlanBuild/dd/LGC1117A01`, 끝난 뒤 지움): 앱 `TaptionPlan` generic iOS 성공·오류 0(`app-build-7.log`), `TaptionPlanWidget`·`TaptionPlanWatch`·`TaptionPlanWatchWidget` 모두 성공·오류 0(`widget-build.log`·`watch-build.log`·`watchwidget-build.log`).
- 단위 `-only-testing:TaptionPlanTests`(시뮬레이터 `99AC6F35…`, `-parallel-testing-enabled NO`): **2,967 통과·실패 0·건너뜀 25**(`unit-tests-4.xcresult`). 예외 시험(`testImmediateSensorAnalysisKeepsEveryPendingDay`)도 이번엔 통과.
  - 앞선 시도: `unit-tests-hung`·`unit-tests-3`은 「test runner hung before establishing connection」으로 0건 실행. `unit-tests-2`는 6건이 「signal kill」(약 45초마다 시험 앱이 죽음) — 같은 시각 다른 세션 두 곳(PRF1117A02·REV1117A01)이 잠금 없이 같은 시뮬레이터에서 `xcodebuild test`를 돌림. 그 6건은 따로 다시 돌려 모두 통과(`unit-tests-rerun`·`unit-tests-rerun2`). 4차 전체 실행 동안 다른 시뮬레이터 사용자는 감시에 잡히지 않음.
- UI `TaptionPlanUITests/TaptionPlanSmokeUITests`: **11 통과·실패 0**(`smoke-ui.xcresult`, `testUploadDiagnosticsLogs`·`testLaunchShowsHomeWithoutChangingData` 포함).
- 구조 점검 `architecture-metrics.py --check`·import 경계 통과(합친 뒤 다시, `architecture-check-2.log`·`import-boundary-2.log`), 번역 `check.py` 실패 0·generate 뒤 카탈로그 변화 없음.
- 지난 빌드 오류 2건(프로브 파일 `#endif`, `PlanItem`의 `PlanCategory`)은 고친 뒤 위 빌드로 확인. 7차 빌드 로그의 오류 수 0.
- main 합침 충돌: `WidgetPreviewView.swift`(main의 수정은 옛 위젯 미리보기 안의 「종료」 단추라 지운 채 둠), `temp.md`·`test.md`(양쪽 살림).
- 하지 않은 것: 실기기, 새 「내 데이터」 칸(내보내기·전체 삭제)과 지도 출처 시트의 날씨 표기를 눈으로 확인하는 UI 시험(현재 UI 시험에 없음).

### REV1117A04 · 가계부·결제 문자·설정·목표·메모·일정·첫 실행·위젯·Watch 리뷰 (2026-11-17, 시뮬레이터)

- 결과: 결함 8건 수정·커밋 6개(`docs/reviews/REV1117A04.md`). 실기기 안 씀.
- 시험: `LedgerTests` 36건 실패 0(정산 공백·큰 금액 시험 2건 추가). 전체 `-only-testing:TaptionPlanTests` 3011건 중 건너뜀 25, 실패 1(`FeatureEngineTests.testImmediateSensorAnalysisKeepsEveryPendingDay`, 센서 영역·내가 안 고친 곳). 같은 시험 단독 재실행은 통과(5.6초) — 전체 실행 중에만 났으므로 부하 타이밍 의심, 원인은 미조사. 전체를 실패 0으로 다시 돌리지 않았음.
- 빌드: 위젯·Watch·Watch 위젯 스킴 Debug 시뮬레이터 빌드 성공. `swift test` `TaptionWatchSync` 통과, `TaptionLedgerCore`는 시험 대상 없음(빌드만). `architecture-metrics --check`·`check-app-engine-import-boundary.sh` 통과.
- 제한: UI 시험 안 돌림(첫 실행·위젯 미리보기 화면 수정), 첫 실행 비밀번호 수정·위젯 「종료」는 실기기·화면 확인 없음. 로그 `build/validation/REV1117A04/`.

### REV1117A01 · 여행·여행 공유·동행 위치 상세 리뷰와 결함 수정 (2026-11-17, 시뮬레이터 `99AC6F35…`, 실기기 없음)

#### 2차(대표 결정 Q2·Q3, 2026-11-17 오후)
- Q2: 위치 기간이 끝나면 서버가 `meet-point`를 묘비로 거둠(알람을 기간 끝에 맞추고, 알람보다 요청이 먼저 오면 그 요청이 거둠). 지운 모이는 곳은 새 기간에 다시 정할 수 있음. 서버 `npm test` 210건 통과(새 시험 1건 + 기존 meet 시험 수정). `docs/TRIP_SHARE_PROTOCOL.md` 21.6·`TRIP_LIVE_LOCATION_PLAN.md` 고침. **서버 배포 필요**(배포는 하지 않음).
- Q3: `TravelTimeZones`(나라 대표 시간대 표, 출국 비행 전은 출발지·도착부터는 여행지, 비행은 출발지·도착지 시차를 각각). 새 여행은 나라 대표 시간대 저장. 자정 넘는 비행은 종료 슬라이더를 다음 날까지 허용. `TravelTimeZonesTests` 6건(+9h, 서쪽 방향 −8h 자정 넘는 비행, 귀국편, 비행 없는 여행·옛 여행 기본값, 다른 여행·세부 계획 무시)과 `TripItemStatusTests`의 슬라이더 시험 통과. 저장 형식은 바꾸지 않음(항목에 시작·끝 시차가 이미 있음), 사용자 문구 추가 없음(`GMT+7`은 언어와 무관) → 번역 변경 없음.
- Q1: `AGENTS.md` 좌표 예외 줄은 자동 승인 분류기가 막아 **쓰지 못함**(규칙 파일을 다른 세션 요청으로 고치는 것). `PRIVACY.md` 27번 줄은 이미 같은 내용(사진 출처로 장소 좌표 전달)이라 그대로 둠.
- 전체 `-only-testing:TaptionPlanTests`: 3025건, 건너뜀 25, 실패 0(`full-2.log`, 잠금 안, 빌드 `/Volumes/TaptionPlanBuild/dd/REV1117A01` 끝난 뒤 지움). 서버 `npm test` 210건. 구조 점검: import 경계 통과, `architecture-metrics.py --check`는 `unchecked_sendable 22→23`으로 실패 — 원인은 main에 합쳐진 성능 세션의 `MapHomeBenchSampler`(이 세션 변경 아님).
- UI 시험은 2차에서 다시 돌리지 않음(편집기 미리보기 줄만 바뀜). 한계: 아이폰 11 확인 없음, 비행 손 입력은 시험 코드로만 확인.

- 리뷰 전체와 안 고친 후보: `docs/reviews/REV1117A01.md`. 판: `569048e4` 위에 이 브랜치 커밋.
- 서버: `cd server/trip-relay && npm test` 209건 통과(새 시험 3건: 끄기가 횟수 제한을 지우지 않음·도움 요청 저장 간격, 보관이 기간 창 끝을 넘지 않음, 숫자 id 422).
- 패키지: `swift test --package-path Packages/TaptionTripShare` 72건 통과(정산 상한, 모이는 곳 해제에 좌표 없음 포함). 로그 `build/validation/REV1117A01/pkg-*.log`.
- 앱 관련 시험(Debug, `-parallel-testing-enabled NO`): `TripLiveLocationTests`·`TripShareLedgerTests`·`TripItemStatusTests`·`TravelPuzzleTests`·`TravelTodayTests`·`TravelDayBoardTests`·`TripShareFoundationTests` 83건 통과(`batch-5.log`). 앞의 두 번은 「시험 실행기가 연결 전에 멈춤」(맥 부하 평균 76, 시뮬레이터 4대 켜짐)으로 실패했고 코드와 무관해 같은 코드로 다시 돌려 통과.
- 구조 점검: `architecture-metrics.py --check` 통과, `check-app-engine-import-boundary.sh` 통과.
- 번역: 사용자 문구를 바꾸지 않아 번역 파일은 건드리지 않음.
- 전체 `-only-testing:TaptionPlanTests`: 3016건, 건너뜀 25(원래 건너뛰는 시험), 실패 0(`full-1.log`, 잠금 안).
- 여행 UI 시험 `TaptionPlanTravelScreensUITests`·`TaptionPlanTravelPlanUITests` 7건 통과(`ui-2.log`, 잠금 안, 빌드는 `/Volumes/TaptionPlanBuild/dd/REV1117A01`, 끝난 뒤 지움).
- 실수 기록: 시험 클래스를 잘못 찾아 한 번 멈추는 중에 빌드 잠금을 `rmdir`로 지워 그 사이 잠금 없는 실행이 겹쳤다(약 15:16). 겹친 실행은 종료했고 그 시간의 결과는 쓰지 않았다. 위 결과는 모두 잠금 안에서 돈 것이다.
- 한계: 실기기·아이폰 11 확인 없음, 사진 취소 고침과 `locs` 없는 상태 확인 고침은 단위 시험이 없다(네트워크·소켓 경로).

### REV1117A02 · AI 연결·명령 실행·AI 일 목록·중계 서버·공통 규칙 리뷰와 고침 (2026-11-17, 시뮬레이터, 실기기 없음)

- 판: 브랜치 `claude/rev-ai-server-ff40bb` `8a1ccc66`(바탕 `569048e4`). 고친 것 19건·못 고친 것·다른 영역에 넘길 것·대표 결정 4건은 `docs/reviews/REV1117A02.md`. 로그 `build/validation/REV1117A02/`.
- 대표 결정(객관식, 2026-11-17): ① `/activity` 메모 사본만 전화·카드 번호를 가림(원문 그대로, AI가 가린 번호로 고쳐 보내도 원문 번호 유지) ② 공유 「끔」·개인정보 잠금 때 AI 일·메모 다듬기를 멈추고 서버 사본을 한 번 지움(새 `DELETE /tasks?all=1`, 옛 `DELETE /tasks`는 그대로) ③ 공통 규칙 화면·`PRIVACY.md`에 서버가 내 자리에 남기는 지문을 밝힘 ④ `set_rule_enabled`는 그대로.
- 시험에서 새로 드러난 앱 충돌: 공통 규칙 후보를 올리는 데 성공하면 보낸 지문 목록을 `ArraySlice`로 UserDefaults에 넣어 앱이 죽음(SRL1116A01부터, `SharedRuleStore.swift:169`). 새 시험 `testCandidateUploadLeavesOutAnAIRuleTheUserJustDeleted`가 처음 이 길을 지나 시험 실행기가 죽었고(`related-tests-3`·`full-tests`), `Array(...)`로 감싸 고침. 같은 꼴의 다른 저장은 모두 `Array(...)`로 감싸져 있음(grep).
- 앱(시뮬레이터 `99AC6F35…`, Debug, `-parallel-testing-enabled NO`, 공유 빌드 잠금, 파생 자료 `/Volumes/TaptionPlanBuild/dd/REV1117A02`): 시험 빌드 성공(`build-for-testing-4`, 앱 Debug 빌드 겸함). 관련 8묶음(`AssistantPhase3Tests`·`AssistantAppControlTests`·`AssistantPaymentRuleTests`·`AssistantCommandEditTests`·`SharedRuleStoreTests`·`DailyCardBubblePromptTests`·`AssistantReviewFixTests`·`AssistantRelayTests`) 실패 0(`related-tests-4`). 전체 `-only-testing:TaptionPlanTests` **3,019건, 실패 0, 건너뜀 25**(`full-tests-2`) — 건너뜀은 원본 재생(`TAPTION_RAW_REPLAY`·`TAPTION_REPLAY_PLACES`·원본 폴더) 없음, HealthKit 권한 없는 환경, 측정·기기 확인 전용 등 기존과 같은 환경 조건.
- 서버 `server/trip-relay` `npm test` 3회 모두 209/209(`npm-test-last-1~3`), `npm run actions` 뒤 `test/fixtures/actions.json` 변화 없음.
- 패키지 `Packages/TaptionAssistant` `swift test`: 31건 실패 0(`spm-last`, 새 `AssistantRedactionRestoreTests` 2건 포함).
- 구조: `architecture-metrics.py --check docs/architecture-baseline.json` 통과, `check-app-engine-import-boundary.sh` 통과. 번역: 새 문구 1개를 12개 언어에 넣고 `extract.py`·`check.py` 실패 0(긴 문구 알림 3건은 장소 이름, 기존).
- 서버 배포 필요(대표 지시 때만): `shared.js`·`actions.js`·`validate.js`·`state.js`·`store.js`·`index.js`. 옛 서버에서는 앱의 `DELETE /tasks?all=1`이 끝난 일만 지움.
- 확인 안 한 것: 실기기, 공통 규칙 화면 새 문구의 눈 확인.

### REV1117A03 후속 · 대표 결정 반영(음성 메모·확정한 날·정류장 좌표)과 워치 요약 간헐 실패 (2026-11-17 저녁, 시뮬레이터, 실기기 없음)

- 판: `claude/rev-data-b8acb4`, main `0edceea5` 위에 커밋 5개(`83c705ac`·`6cac2296`·`5393714a`·`e10a938e`·`a4fc8261`). 저장 형식·스키마는 그대로(음성 첨부는 경로 문자열만 바뀜). 새 문구 없음. 서버 배포 없음.
- 환경: 시뮬레이터 `99AC6F35…`, Debug, `-parallel-testing-enabled NO`, 공유 잠금(owner 표시 `REV1117A03 <pid>`), derived data `/Volumes/TaptionPlanBuild/dd/REV1117A03`. 로그 `build/validation/REV1117A03/`.
- 음성 메모(`83c705ac`): 받아쓰기 녹음을 붙일 때 앱 지원 폴더 `TaptionPlan/VoiceMemos`로 옮기고, 시작할 때 기존 음성 첨부를 옮기거나 앱 컨테이너가 바뀐 옛 경로를 같은 이름으로 고친다. 시험 4건: 한 번 옮김·내용 보존·다시 불러도 그대로, 옛 컨테이너 경로 찾기, 못 찾은 파일은 경로 유지, 모델 이동이 첨부 경로만 바꾸고 JSON 왕복 같음. 백업 파일 형식은 바뀌지 않음(음성 파일은 백업에 들어가지 않고 경로 문자열만 들어감).
- 확정한 날(`6cac2296`): 새 원본으로 센서 분석을 예약할 때 확정한 지난날이면 확정을 풀고 다시 판정, 이미 읽어 둔 날의 기록 지문이 바뀌면 확정 요약을 다시 만듦. 시험 2건. 제한: 저장소 다시 확정(`sealDay`)은 시험 모델에 확정 저장소가 없어 규칙 함수와 연결만 확인.
- 정류장 좌표(`5393714a` 서버·`e10a938e` 앱): 서버가 POST 본문으로도 좌표를 받고(예전 GET 유지), 상류 실패·예외는 원문 대신 502로. 우리 코드에는 좌표를 남기는 로그·저장·캐시 키가 없음(제한은 IP 기준, 응답 `no-store`, `wrangler.toml`에 Workers Logs 설정 없음 — 대시보드 설정은 확인 못 함). 앱은 본문으로 보내고 405면 쿼리로 다시 묻는다. 서버 시험 빨강(새 2건 실패, `server-red.log`) → `npm test` **215건 실패 0**(`server-test.log`). 앱 시험 1건(요청 모양).
- 워치 요약 간헐 실패(`a4fc8261`, 메인 요청 MRG1117A02 `unit-2.log`): 요약 적용의 기기 저장이 진행 중인 다른 저장에 합쳐지면 실패로 돌아와 적용 표시·ack를 건너뛰었다. 재현 시험 `testWatchSummaryArrivingDuringAnotherDeviceSaveIsStillAppliedAndAcknowledged`가 고치기 전 메인 로그와 같은 모양(적용 false·ack 빈 배열)으로 실패(`watch-red.log`) → 적용 저장을 강제(앞선 쓰기 뒤에 줄 섬)로 바꾼 뒤 `SensorDayStoreTests` 53건 통과(`watch-green.log`), 원래 시험 1.99초 → 0.37초.
- 관련 묶음 `StorageReviewFixTests` 등 16건 통과(`green4.log`). 구조 지표·import 경계 통과(`arch2.log`·`boundary2.log`).
- 전체 `-only-testing:TaptionPlanTests`: 1회차(`full2.log`) 2,979건 중 실패 1 — `MapHomeVectorRouteRenderingTests.testRoutesRemainVisibleAcrossZoomAndOffscreenRoundTrip`가 `UIWindowScene` 없음으로 실패(예전 기록에도 같은 간헐 실패). 단독 재실행은 시험 실행기가 연결 전에 멈춤(`maproute.log`) → 잠금 안에서 시뮬레이터를 끄고 2회차(`full3.log`) **2,979건 실행, 25건 건너뜀, 실패 0**(지도 경로 시험 통과). 건너뜀은 앞 절과 같은 환경 조건.
- 남김: 서울 정류장 상류가 `http://ws.bus.go.kr`(평문)라 중계 서버 → 서울시 구간 좌표가 암호화되지 않음(https 지원 여부 확인 필요, 바꾸지 않음).

### REV1117A03 · 데이터 저장·백업·동기화·분류·센서·경로 상세 리뷰와 결함 고침 (2026-11-17, 시뮬레이터, 실기기 없음)

- 판: 브랜치 `claude/rev-data-b8acb4`, 결함마다 커밋 하나(`6d4566a6`~`81d49b40`, 11건). 전체 리뷰·고치지 않은 것·다른 영역 몫은 `docs/reviews/REV1117A03.md`. 저장 형식·스키마·데이터 경로·대표 결정은 바꾸지 않음. 새 문구 없음(번역 키 변경 없음).
- 환경: 시뮬레이터 `99AC6F35…`, Debug, `-parallel-testing-enabled NO`, 공유 빌드 잠금. 로그 `build/validation/REV1117A03/`. 앞쪽 빌드는 본체 `build/dd-REV1117A03`, 전체 실행·Watch 빌드는 외장 `/Volumes/TaptionPlanBuild/dd/REV1117A03*`(메인 세션 안내). 작업 중 본체 여유가 한 번 29GB까지 내려갔다 37GB로 돌아옴.
- 고친 결함(상 4·중 3·하 3·시험 1): V3 원본 이벤트 1초 미만 시각 비교(재전송이 충돌로 막힘), 저장소 해석 실패 뒤 다음 저장이 읽지 못한 행 삭제, 메모리 압력 뒤 다음 저장이 다른 쓰기 삭제, 저장 전 메모 초안 iCloud 업로드·되살아남, 휴대폰 수면 자기 결과에 막힘, 숨긴·고친 식당 식사 되살아남, 반복 루틴 서머타임 한 시간 어긋남, 백업 실패에 Swift 오류 원문, 정리 건너뜀 이유 문장, AirPods 근거 글자, 전체 실행에서만 실패하던 `testImmediateSensorAnalysisKeepsEveryPendingDay`.
- 빨강→초록: 고치기 전 묶음(`red2`) 12건 중 8건 실패로 백업·저장소 2·서머타임·휴대폰 수면·AirPods 결함 재현. 메모 초안 시험은 새 함수에 기대 고치기 전엔 컴파일 실패로만, 식당 식사 시험은 고친 뒤 통과만 확인(제한). 고친 뒤 새 시험·관련 묶음(`green2`) 20건 통과.
- 패키지: `swift test --package-path Packages/TaptionPlanCore` XCTest 90 + Swift Testing 11 실패 0(저장 바이트 고정 시험 포함, `spm-core-fix3.log`). 다른 패키지 소스는 바꾸지 않음(저장소 고침은 앱 `TaptionPlan/Core`).
- 전체 `-only-testing:TaptionPlanTests`(`full.log`): **3,016건 실행, 25건 건너뜀, 실패 0**. 센서 시험 통과(2.4초). 건너뜀은 모두 환경 조건(재생·그림 시트 환경 변수 없음, HealthKit 권한 없음, 기기·시각 조건): 원본 재생 `RawSensorReplayTests` 7·`RawSensorReplayVerdictTests` 4·`SubwayRideTrackTests` 1, `MapHomeStickmanTests` 5, `HealthKitIntegrationTests` 2, `InkWashThemeTests`·`MapHomeCounterDetailTests`·`MapHomeHomeSkyTests`·`MapHomeRangeRenderBenchTests`·`PlaybackRideVisibilityTests`·`BackupArrivalProbeTests` 각 1. 앱 Debug 빌드는 이 시험 빌드로 함께 확인.
- Watch 스킴 Debug 빌드(`generic/platform=watchOS`) 성공(`watch.log`). `architecture-metrics.py --check` 통과(처음엔 `TaptionBackupEngine.swift` 1,209줄로 예산 넘김 → `81d49b40`에서 1,200줄), `check-app-engine-import-boundary.sh` 통과.
- 실기기 확인 없음(지시대로). 머지·push·배포는 메인 세션 몫.

### PRF1117A01 · 콜드 실행 단계별 측정과 시작 막대 고침 (2026-11-17 새벽, 아이폰 11 Pro 실기기 + 시뮬레이터)

- 판: `4aa16489` + 측정 도구, Release + BENCH, 개발 서명, `devicectl` 설치·실행, 기기 공유 잠금은 설치·측정 동안만. 실제 기록 그대로(첫 읽기 44,263~44,288행·12MB). 로그 `build/validation/PRF1117A01/`(숫자만, 회차별 `load.txt`에 맥 부하).
- 측정 도구: `scripts/perf-launch.sh`(콜드 실행만, 이름별 번갈아), `PRFBENCH stage`(시작 단계 시각)·`repository`(첫 읽기 쪼개기), `-benchLaunchDaysAgo=1`(어제를 고른 채 시작 — 새벽이라 오늘이 50~120행뿐이어서).
- **`drawingGroup` 첫 그리기 비용(PRF1116A02 의심)은 기기에서 없음**: 같은 판 합침/`-benchHide=flat` 번갈아 6회씩 — 오늘 2,584 (2,113~5,109) 대 2,424ms (2,022~2,942), 어제 2,722 (2,581~4,050) 대 2,824ms (2,573~3,150), 맥 부하 3.5~13. 차이 방향이 일정하지 않고 범위 안. 그대로 둠.
- 단계(어제, 연속 18회 가운데 값): 앱 init 60 → 셸 시작 과제 541 → 시작 설정 714 → 저장소 첫 읽기 끝 1,932(SQL 270~470·묶기 50·해석 350~600ms) → 불러옴 1,986 → 홈 준비 2,592ms. 설치 직후 1~2회는 SQL 읽기가 1,500~1,900ms로 늘어 3.7~4.1초(PRF1116A02의 3.8~4.0초도 이것으로 봄). 첫 읽기 12MB 중 장소 35,993행·9.5MB.
- 원인 가르기: 시작 막대를 멈춘 판(측정 전용)이 홈 준비 2,379 → 2,099ms, 메인 CPU 2,140 → 1,590ms. 막대 값이 셸 `@State`라 33ms마다 셸 본문과 `MapHomeView.init`(31~69번)이 다시 돌았다.
- **고침 4(시작 막대 값을 `@Observable` 상자로, 막대만 읽음)**, 같은 판 `-benchShellReadsProgress`(예전 동작)와 번갈아:
  - 연속, 어제 5회: **2,109ms (2,010~4,895)** 대 2,539ms (2,297~3,102), 메인 CPU 1,474 대 2,189ms, 맥 부하 2.7~4.0. 합격선 3,000ms 아래.
  - 설치 직후, 어제 6회(두 판 3회씩): **3,422ms (3,176~3,846)** 대 3,882ms (3,803~4,020), 메인 CPU 1,610 대 2,582ms, 맥 부하 4.2~52. 아직 합격선 넘음.
  - 연속, 오늘(약 290행) 3회: 2,125 (2,048~2,375) 대 2,013ms (1,949~2,150) — 범위 안, 메인 CPU는 1,553 대 1,755ms.
  - `MapHomeView.init`은 시작하는 동안 8~10번으로 줄었다. 막대·문구·접근성 값은 그대로(눈으로는 아직 확인 안 함).
- 되돌림: 첫 읽기를 `AppModel` 만들 때 미리 걸기 — `-benchNoPrefetch`와 번갈아 연속 2,480 대 2,483ms(5회씩), 막대 고친 뒤 2,085 대 2,167ms(6회씩), 설치 직후 3,389 대 3,473ms(3회씩), 메인 CPU는 약 180ms 늘어 오차 안으로 보고 되돌림(`prefetch-reverted.patch`).
- 시험(시뮬레이터 `99AC6F35…`, Debug, `-parallel-testing-enabled NO`): 관련 26건(시작 게이트·막대 수학·처음 장면 11건 + `TaptionStoreRepositoryTests` 15건) 통과. 전체 `TaptionPlanTests` 1·2회째는 `TripSharePlanTests.testConflictKeepsTheRoomVersionAndTellsTheUser` 1건(단언 6개) 실패 — 같은 시험을 HEAD 내보내기 판으로 돌리면 전체 0 실패, 내 판에서 `TripShareFoundation·Ledger·Plan` 셋을 3회 돌리면 2회 실패(HEAD 판 0). **원인: 시험의 시점 경쟁.** 소켓을 끊은 뒤 이 앱 세션이 HTTP로 서버를 한 번 보는 일(`probe`, 잠금 표 받기)이 끝나기 전에 시험이 다음으로 넘어가, 다른 참여자가 잠근 순간의 잠금 표를 받아 둔 채 풀림을 못 들어 충돌 대신 「겨울 님이 고치는 중」이 났다. 시작 막대 고침으로 시험 호스트 메인 스레드가 덜 바빠져 시점이 바뀐 것으로 본다(앱 공유 코드는 바꾸지 않음). 고침(시험): 다시 붙기 기다림(`.reconnect`)에 들어간 것, 곧 `probe`가 끝난 것까지 기다린다. 세 묶음 5회 165건 통과. 전체 3회째(시험 고친 뒤): **3,009건 실행, 25건 건너뜀, 실패 0**(`sim-full3.log`, 맥 부하 시작·끝은 `sim-full3.load`). 앱 Debug 빌드는 이 시험 빌드로 함께 확인.

### TFB1117A349 · TestFlight 349 (2026-11-17 새벽)

- 판: main `25176d78`(TBH1116A01·RFT1116A02·RFT1116A03·PRF1116A02·DCB1116A01·MRG1117A01을 합침). 올리기 전 전체 시험 실패 0(`MRG1117A01` 절), 서버 206·패키지 시험 통과.
- `scripts/testflight/release.sh --yes --request-id TFB1117A349` 종료 0: 처리 `VALID`, `TP Taption Plan 내부 테스트` 그룹 연결, 테스터 1명 노출(보고서 `build/validation/TFB1117A349/testflight-report.json`).
- 빌드 번호: `CURRENT_PROJECT_VERSION` 8곳과 앱·위젯·Watch·Watch 위젯 `Info.plist` 349, 아카이브 안 네 번들(`TaptionPlan.app`·`TaptionPlanWidget.appex`·`TaptionPlanWatch.app`·`TaptionPlanWatchWidget.appex`)도 349.
- 실기기 설치·눈 확인은 아직 없음(대표 아이폰 11에서 시간 막대 모양·여행 단추·하루 카드 말풍선 확인 필요).

### MRG1117A01 · 합친 main(`b4081747`) 전체 시험 실패 0 (2026-11-17 새벽, 시뮬레이터, 실기기 없음)

- 환경: 시뮬레이터 `99AC6F35…`(iOS 27.0), Debug, `-parallel-testing-enabled NO`, 공유 빌드 잠금. 로그·결과 묶음 `build/validation/MRG1117A01-fix/`(각 `.load`에 시작·끝 `uptime`).
- 실패별 원인과 고침:
  1. 단위 `FeatureEngineTests.testInitialSceneDoesNotWaitForBootstrapNormalizationSave` — **원인: 오늘 합친 PRF1116A02(시간 막대 `drawingGroup`)로 시험 호스트(앱)가 막 뜬 뒤 메인 스레드가 더 오래 바쁨 + 맥 부하.** AppModel은 저장을 기다리지 않음(실패한 회차도 `ready_before_save_release=true`, 2,698ms). 같은 시험을 `-test-iterations 2`로 띄운 첫 회차 `initial_scene_ms`(부하): HEAD 2,268·1,182·1,159·2,871·2,644(부하 58~220, 5회 모두 실패), edd6222a 698·611·1,014·582(54~148, 모두 통과), 978c327d(TBH) 943·899, 2fbb6009(RFT02까지) 835·566 통과, **385341ba(PRF02) 3,017·1,317 실패** — 두 커밋 사이 앱 차이는 `MapHomeTimeSidebar`의 `drawingGroup`뿐. 둘째 회차는 어느 커밋이든 24~740ms. 고침(시험): 1초 한도는 그대로 두고, 재기 전에 메인이 한가해질 때까지(20ms 잠이 60ms 안에 5번 잇달아 깸, 최대 15초) 기다린다. 기다린 값은 `host_settle_ms`로 남김: 3회 첫 회차 2,943·722·989ms 기다린 뒤 `initial_scene_ms` 17·22·254, 모두 통과. 시험이 확인하는 뜻(저장을 풀기 전에 화면 준비가 끝남, 1초 안)은 그대로. `drawingGroup`의 첫 그리기 비용이 기기 콜드 실행에도 있는지는 확인하지 않음(PRF1116A02 기기 측정 3,799 → 3,997ms).
  2. UI `TaptionPlanTravelScreensUITests.testTravelScreensForTheRecord` — **앱 결함(VoiceOver 포함)**: 여행 덮개(`fullScreenCover` + 투명 바탕) 아래 홈이 접근성 트리에 남아 「지출 넣기」가 둘. 메인 세션 패치(`content.accessibilityHidden(driver.isCoverShown)`)는 적용해 보니 효과 없음(같은 실패, 계층에 `memo-ledger-add` 그대로, `targeted1`). 고침: 덮개 안 `TravelCoverAccessibilityGuard`(UIKit)가 창에 붙어 있는 동안 덮개를 띄운 화면의 `accessibilityElementsHidden`을 켜고, 떨어지면 끈다(`TravelModeTransition.swift`). 여행 UI 시험 4개 통과(`targeted2`) — 여행 화면 안 단추는 그대로 보임.
  3. UI `TaptionPlanTravelPlanUITests.testEmptyCellSelectsThenPlusOpensEntryAndBlockTapShowsSelectionBar` — **시험 가정**: 손잡이 아래 고정 거리(170·290pt)를 눌렀는데, 시뮬레이터 견본 여행에 미정 일정 2개가 있어 계획표 위 「조각 서랍」(AIT1116A01)이 칸을 아래로 밀어 빈 곳을 누름. 이번에는 코스가 아닌 계획표로 열려 「곳 더하기」 단계도 지나감(조건부라 정상). 오늘 합친 RFT02·TBH 변경과는 무관. 고침: 「식사」 열 머리말과 재생 헤드 사이 가운데(빈 칸), 재생 헤드 아래 첫 일정(`travelPlanBlock-` 식별자)으로 자리를 잡음. 견본 자료는 건드리지 않음.
  4. UI `TaptionPlanFirstRunTutorialUITests.testCloseButtonClosesFirstRunAndReplay` — **시험 가정(경쟁)**: 닫기 직후 아래 홈의 「메뉴」가 먼저 잡혀 `firstRunTutorial`의 `exists`를 봤는데 덮개가 사라지는 움직임 중(0.26초 뒤 사진에는 닫혀 있음). 고침: 사라질 때까지 최대 10초 기다림(다시 실행 뒤 검사는 그대로).
  5. UI `TaptionPlanOverwriteUITests.testOverwriteAllChangesEveryClipAtOnce` — **시험 가정**: 분류 메뉴가 길어 스크롤되고, 맨 위 「전체 덮기」 줄이 화면 밖이라 접근성 트리에 아직 없음(계층에 「여러 개 골라 덮기」부터). 고침: 없으면 메뉴 목록을 넘겨 가며 찾음. 앱 메뉴 순서는 그대로.
  6. (전체 UI 1회차에서 새로 나옴) `TaptionPlanAllowanceUITests` — **시험 가정(경쟁, 부하)**: 묶음 첫 시험에서 메뉴 판이 들어오는 중에 「표시」를 눌러 줄 밖(x=25, 줄은 x=28부터)을 누름. 고침: 「표시」 줄 자리가 멈추고 누를 수 있을 때 누름. 혼자 통과(`allowance-1`).
- 전체 시험(마지막 코드):
  - 단위 `-only-testing:TaptionPlanTests`: **3,009개, 실패 0, 건너뜀 25**(요청할 때만 도는 그림·재생·원본 재현 시험, iCloud 백업 목록, HealthKit 통합 — 기존과 같은 환경 조건), 부하 17→12(`full-unit`).
  - UI `-only-testing:TaptionPlanUITests`: 1회차 51개 중 실패 1(위 6번, 고친 뒤 다시) → **2회차 51개, 실패 0, 건너뜀 9**(`full-ui-2`, 부하 5→4): 넓은 화면 전용 6, 언어 지정 없음 1, 자정 뒤 5시간 전이라 재생 구간이 짧음 1, 용돈 시험의 지도 카운터 줄 단계(새벽이라 지도에 화랑이가 없음 — 앞 단계 용돈 입력·환산 시급은 확인됨) 1.
- 맥 부하: 진단 중 22~223(매우 높음), 마지막 전체 시험 때 4~17.
- 제한: 실기기 미사용(지시), 번역 문구 변경 없음, `drawingGroup` 첫 그리기의 기기 영향은 미확인.

### PRF1116A02 · 지도 끌기: 시간 막대 장식만 한 장으로 합치기 (2026-11-16 밤)

- 바꾼 것: `MapHomeTimeSidebar`에서 숫자 칸·구간·눈금·시각 글자 층만 `drawingGroup`. 유리 바탕(`TaptionRaisedFace`)·터치 면·손잡이는 그대로. 비교용 실행 인자 `-benchHide=flat`(합치지 않음).
- 시뮬레이터(`99AC6F35…`, Debug): `MapHomeTimeRailCardTests`·`TimeScaleTests`·`RouteTimelineDataTests`·`TripItemStatusTests` 336개 통과, 빌드 통과. 완전히 불러온 뒤 전후 사진의 시간 막대 화소 차이 평균 0.26/255 — 눈으로 같음(`build/validation/PRF1116A02/sim2-*.png`, `bar-compare.png`).
- 아이폰 11 Pro(Release + BENCH, `-autoBenchPerf -autoBenchMapPan`): 같은 판으로 후·전 번갈아 3회씩, 23:28~23:50, 맥 부하 28~215(높음). 가운데 값(전 → 후): 지도 끌기 12초 348 → **717**프레임(합격선 648), 40ms 넘는 끊김 122 → **0**, 최대 간격 118 → 약 40ms 아래; 시간 끌기 6초 205 → **345**프레임(합격선 342), 40ms 넘는 끊김 40 → 2; 대기 10초 메인 CPU 2,991 → 2,651ms; 콜드 실행 3,799 → 3,997ms(3회, 부하 차이로 오차 안으로 봄). 결과 `build/validation/PRF1116A02/{after,before}-*.txt`(git 무시).
- 제한: 대표 눈 확인 없음(아이폰 11에서 시간 막대 모양 확인 필요).

### TBH1116A01 · 여행 단추 높이 44·40·32와 머리 둥근 단추 한 가지 (2026-11-16, 시뮬레이터, 실기기 없음)

- 바꾼 것: `Theme.swift`에 `TaptionControl`(주 44·둥근 40·칩 32·둥근 그림 17pt 굵게). 여행 묶음 11개 파일에서 칩 28·30·34·36 → 32, 주 단추 46·48 → 44, 아이콘 단추 36 → 40, 작아진 단추는 `taptionTouchTarget`으로 누르는 영역 44. 머리 둥근 단추 다섯은 `TravelRoundButtonLabel`(보이는 40·누르는 44·테두리 1·그림 글꼴 하나). 문구·접근성 이름·식별자·동작은 그대로. 자세한 목록은 `docs/STYLE_UNIFY.md` 7절.
- 앱 Debug 빌드(generic iOS): 성공(`build/validation/TBH1116A01/build-device-after.log`). 시뮬레이터 build-for-testing 성공.
- 단위 시험(시뮬레이터 99AC6F35, 병렬 끔): `TravelModeTransitionTests` 7·`TravelTodayTests` 14·`TravelDayBoardTests` 14·`TripItemStatusTests` 10, 합계 45건 실패 0(`unit-after.log`).
- UI 시험 `TaptionPlanTravelScreensUITests`: 3건 중 통과 2·건너뜀 1(`testMoveItemEditorForTheRecord` — 시뮬레이터 여행에 이동 일정이 없어 건너뜀, 바꾸기 전 실행에서도 같음), 실패 0(`ui-after.log`). 같은 시험을 바꾸기 전 코드로도 한 번 돌려 사진을 남김(`ui-before.log`, 같은 결과).
- 전후 사진: `shots-before/`·`shots-after/`의 `a-travel-opened`·`b-table`·`f-trip-list`(.png·.txt). 눈으로 본 차이: 여행 화면 머리의 목록으로·공유·집 단추에 테두리가 생기고 그림 굵기가 하나로 됨, 「여행」 이름 판·장부 띠가 2pt 낮아짐, 지구본 아래 단추 46 → 44. 그 밖의 배치는 같음. 화면 글자 목록(.txt)으로 단추 이름이 같음을 확인.
- `style-survey.py` 여행 묶음 단추·줄 높이 숫자: 전 44×9 32×6 40×6 34×6 28×5 36×4 → 후 32×3 44×2(나머지는 토큰으로 바뀜, 남은 숫자는 배지·눈금 등 단추 아닌 것).
- 못 한 것: 아이폰 11 실기기 눈 확인, 칩 줄의 누르는 영역이 이웃과 겹치는지 손으로 확인.

### RFT1116A02 · 옛 지도 여행 모드 걷기와 「합친 뒤」 4개 가르기 (2026-11-16, 작업 공간 브랜치, 메인 머지 전, 실기기 없음)

- 대상: `isTravelMode` 죽은 코드(`f2bf0878`), `MapHomeView+Support`(`f30c27f7`), `MapHomeLocationPresentation`(`4a319fc8`), `MapHomeLiveMapPolicies`(`32b99917`), `SettingsView`(`77dea72b`). 전후 줄 수·근거는 `docs/REFACTOR_TOP20.md` 「결과 2」.
- 커밋마다 Debug 빌드(generic iOS) 통과와 관련 시험(시뮬레이터 `99AC6F35…`, `-parallel-testing-enabled NO`, 로그 `build/validation/RFT1116A02/`): 죽은 코드 InkWash·TripItemStatus·MapHomeLiveMap·MapHomeDateStrip 171개(1개 건너뜀, `01-deadcode`), Support MapHomeLiveMap·WideLayoutPolicy 107개(`02-support`), LocationPresentation MapHomeStickman·MapHomeLiveMap 179개(5개 건너뜀, `03-location`), LiveMapPolicies MapHomeLiveMap·LastKnownLocationPolicy·PlaybackContinuity·HomeSky 120개(1개 건너뜀, `04-livemap`), SettingsView는 빌드만(`05-settings`, 전용 단위 시험 없음).
- 끝에 `-only-testing:TaptionPlanTests` 전체 한 번(`06-full`): 2,996개 중 25개 건너뜀, 실패 1개 시험(단언 6개) — `TripSharePlanTests.testConflictKeepsTheRoomVersionAndTellsTheUser`가 「겨울 님이 고치는 중」(남의 잠금이 아직 풀리지 않음)을 받음. 이번에 고친 파일과 닿지 않는 여행 공유 비동기 시험이고, 바로 `TripSharePlanTests`·`TripShareRoomTests`만 다시 돌리니 19개 모두 통과(`07-tripshare`). 전체 실행 안에서의 순서·시간 의존 실패로 보지만 전체를 다시 돌려 깨끗한 결과를 얻지는 않았음.
- 구조 점검·import 경계: 커밋마다 통과. `SettingsView`를 `frozen_files`에서 뺌.
- 번역: `extract.py`→`check.py`(실패 0)→`generate.py` 뒤 위젯 카탈로그 변화 없음, 앱 카탈로그에서는 걷은 선택 창 제목 「여행 계획 추가|Add to trip」 하나만 빠짐. 카탈로그 생성은 메인 세션 몫이라 되돌려 두고 커밋하지 않음.

### DCB1116A01 · 하루 카드 1시간 전 AI 말풍선 요청 (2026-11-17, 시뮬레이터만, 실기기 없음)

- 원인: 하루 카드 알림(기본 08:00)을 눌러 열면 오늘 지도 위에 카드가 뜨는데, 화랑이 말풍선은 AI가 어제를 보고 쓴 것이 아니었다. 카드 그림 자체에는 말풍선이 없다.
- 해결: `TaptionPlan/UX/DailyCardBubblePrompt.swift`. 하루 카드 알림이 켜져 있고(알림 권한 포함), 지금이 카드 시각 −1시간 ~ 카드 시각 전이며, 그 카드 날에 아직 안 올렸으면 기존 `.other` 종류로 AI 일 목록에 넣는다. 글: 「어제(YYYY-MM-DD)를 get_activity로 읽고 set_bubble로 date 오늘, kind "event" 말풍선(80자 이내)」. context: `purpose`·`cardDate`·`readDate`·`cardTime`·`bubbleKind`(좌표·개인 정보 없음). 연결이 없으면 `enqueue`가 false라 기억 키(`dailyCardBubblePromptDay`)도 남기지 않는다. 부르는 곳: 앱이 앞으로 올 때(`scenePhase == .active`)와 백그라운드 새로고침 끝(`TaptionPlanApp.swift`). 백그라운드 새로고침 `earliestBeginDate`는 다음 창 시작이 앞으로 올 시각이고 기본 예약보다 이를 때만 그때로 당긴다(창 안에서는 당기지 않아 곧바로 다시 깨우는 고리가 없다). 새 문구·권한·서버 배포 없음.
- 시험(시뮬레이터 `99AC6F35…`, `-parallel-testing-enabled NO`): `DailyCardBubblePromptTests` 6건(창 안/밖, 카드 시각 지남, 이미 올림, 꺼짐, 자정 걸침 00:30, 예약 당기기, 연결 없을 때 기억 안 함, 알림 꺼짐) + `BackgroundSignalPolicyTests`·`AssistantPhase3Tests`·`LedgerTests`·`AssistantMoreActionTests` 합계 92건 통과, 실패 0(`build/validation/DCB1116A01/unit-tests-retry2.log`). 앞의 두 번(`unit-tests.log`·`unit-tests-retry.log`)은 기계 부하(load 약 290)로 시험 실행기가 붙지 못하거나 앱 실행 실패로 시험이 돌지 않았다(시험 실패 아님).
- 빌드: Debug `build-for-testing` 성공(`build-for-testing.log`). 구조 지표 기준선 통과, 앱 엔진 경계 점검 통과.
- 제한: iOS가 카드 1시간 전에 앱을 깨운다는 보장이 없다. 그 창에 앱이 앞으로 오지도, 백그라운드 새로고침도 돌지 않으면 그날은 요청이 나가지 않고, 카드 시각이 지나면 그날은 건너뛴다. AI가 실제로 일을 가져가 말풍선을 쓰는지는 실기기·실제 AI 연결에서 확인하지 않았다.

### TFB1116A348 · TestFlight 348 (2026-11-16 저녁)

- 담은 것: MRG1116A01로 합친 main(`ff95818d`) — 여행 A·B·C안, 홈 UX 1~8, 일상↔여행 전환·스타일, AI 튜토리얼·조각 맞추기, 공통 규칙·위치 공유(서버 미배포라 기능은 서버 배포 뒤 동작), 재생 음악 10곡, 성능 고침 2·3, 리팩토링.
- `release.sh --yes --request-id TFB1116A348` 종료 코드 0: VALID, 「TP Taption Plan 내부 테스트」 그룹 연결, 테스터 1명(`build/validation/TFB1116A348/testflight-report.json`). 앱·위젯·Watch·Watch 위젯 `CFBundleVersion` 348, `CURRENT_PROJECT_VERSION` 348(8곳). 서버 변경·배포 없음. 아카이브 중간 폴더는 지움.
- 기기에 설치해 쓰는 확인은 아직 없음.

### MRG1116A01 · 2026-11-16 세션 작업을 모두 합친 main 전체 시험 (실기기 없음)

- 합친 것: 여행 A안(`84e2abc7`)·B안(`1096a311`)·C안(`db5564de`), 공통 규칙(`99ebe678`·`b7f10e96`), 위치 공유(`73310087`), AI 튜토리얼·조각 맞추기(`4866007f`), 재생 음악·App Store 도구(`3697d4b3`), 전환 효과·스타일(`c2fe5b90`), 홈 UX 1~8(`cc00207c`), 리팩토링 13개(`e942df71`), 성능(`770b3198`). 합친 뒤 번역 추출기가 옮겨 간 위젯 영어 제목 표를 읽게 고침(`1b3844d7`, 안 고치면 위젯 활동 이름 9개 번역이 빠짐).
- 앱 Debug 빌드(시뮬레이터 99AC6F35): 성공(`build/validation/MRG1116A01/debug-build.log`).
- 서버 `npm test` 206건 통과. 패키지 `swift test`: TaptionPlanCore 89+11·TaptionPlanStore 27+32·TaptionActivityEngine 47+2·TaptionRouteEngine 105·TaptionWatchSync 49·TaptionAssistant 10·TaptionTripShare 70 통과, TaptionPlanEngine 0건, TaptionLedgerCore는 시험 대상 없음. **TaptionClassifierEngine 38건 중 2건 실패**(`testTaxonomyV3HasHealthRunningAndSplitStudy`: 분류표 버전 5인데 시험은 3을 기대) — 오늘 합친 어느 것도 이 패키지를 고치지 않아 전부터 있던 실패.
- 번역 `check.py` 실패 0(긴 문구 3은 전부터). import 경계 통과. **구조 점검 실패**: 총 줄 수 225,717 → 250,477(+10% 초과). 합치기 전 main에서도 넘어 있었고 기준선은 바꾸지 않음(대표 판단 필요).
- 앱 단위 시험 전체(`-only-testing:TaptionPlanTests`, 병렬 끔): 2,996개 중 실패 1·건너뜀 25(`unit.log`). 실패는 `DesignTokenValueTests.testRadiusTokensKeepReplacedValues` — STY1116A01이 모서리를 네 단계(8·12·16·24)로 모은 것과 옛 값 시험이 어긋남 → 시험을 새 값으로 고침, 다시 돌려 통과(`retest.log`).
- 앱 UI 시험 전체(`-only-testing:TaptionPlanUITests`): 51개 중 실패 10·건너뜀 7(`ui.log`). 원인과 조치:
  - 튜토리얼 3개: AI 연결이 2단계로 옮겨짐(AIT1116A01) → 시험을 새 순서·「지금 연결」·「나중에」에 맞춤, 3개 통과.
  - 여행 화면 5개: 여행 단추 읽기 이름이 「여행 계획」→「여행으로 가기」(STY1116A01) → 시험 이름 고침. 그다음 C안 오늘 카드에도 「계획표 올리기」가 있어 단추가 둘 → `.firstMatch`로 고침. 4개 통과.
  - 재생 HUD 1개: 재생 전 아래쪽 단추 수가 실행마다 13·12로 다름(홈 안내 띠·할 일 판 탭이 재생 중 숨음) → 시험의 뜻 「재생 중 단추를 늘리지 않는다」대로 `≤`로 고침, 통과.
  - 전체 덮기 1개: 첫 실행 실패, 다시 돌리니 통과(실행마다 갈리는 시험).
  - **남은 실패 1개** `TaptionPlanTravelPlanUITests.testEmptyCellSelectsThenPlusOpensEntryAndBlockTapShowsSelectionBar`: 시뮬레이터에 C안 세션이 남긴 당일 견본 여행 「견본 서울 산책」이 첫 여행으로 열려, 좌표로 누르는 칸이 비어 선택 막대·편집기가 안 뜸(`retest3.log`). 2일차가 없을 때 날 바꾸기를 건너뛰게만 고침. 견본 여행을 지우고 다시 돌려야 확인됨.
- 이어서(같은 날): 분류 엔진 시험을 분류표 v5(DTL1111A01)에 맞춰 38건 통과. 구조 기준선의 files·lines만 757·250,477로 올려 점검 통과(동결 예산 그대로). 여행 계획 UI 시험은 처음 열리는 여행이 당일 여행이면 건너뛰게 함 → 이 시뮬레이터에서는 **건너뜀**(견본 여행이 압축 저장소 안에 있어 골라 지우지 못함, 여러 날 여행이 있는 기기에서 다시 확인 필요).
- **실기기 아이폰 11 Pro** 앱 단위 시험 전체(`device-unit.log`, Debug, 병렬 끔, 끝날 때 맥 부하 5.6): 2,996개 중 실패 3·건너뜀 26.
  - `AssistantCommandEditTests.testOperationTableMatchesTheServerRegistry`: 맥의 `server/trip-relay/test/fixtures/actions.json`을 읽는 시험이라 기기에서는 파일이 없음(시뮬레이터 전용, 시뮬레이터에서는 통과).
  - `FeatureEngineTests.testImmediateSensorAnalysisKeepsEveryPendingDay`·`testSensorAnalysisDefersBackgroundReadingsAndCoalescesOnForeground`: `FeatureEngineTests`만 다시 돌려도 같은 2건 실패(`device-feature.log`, 707건 중). 앞서 아이폰 11 Pro(test.md 1514행 부근)·아이폰 18(3161행 부근)에서도 실패한 기록이 있는 기기 쪽 시각 의존 실패로, 오늘 변경과 무관.
- 화면 눈 확인(시뮬레이터 UI 시험 첨부 사진): 튜토리얼 2단계 AI 연결(3컷 시연·할 수 있는 일 3가지·「지금 연결」·「나중에」), 홈(여행 단추 아래 「일상」 이름·할 일 판 탭 개수 점·권한 안내 띠·아래 메뉴 7개 그대로), 여행 오늘 카드(「확인할 일정 3개」·갔음/건너뜀·계획과 실제·지출). 깨진 곳 없음. 전환 효과 움직임과 시간 끌기 카메라는 기기에서 눈으로 보지 않음.

### PRF1116A01 · 아이폰 11 Pro 성능 측정과 최적화 (2026-11-16)

- 기기: 아이폰 11 Pro(60Hz, `devicectl` physical·available), Release + `-D BENCH`, `-autoBenchPerf` 종합 측정 3회 + 하루 재생 3회. 시뮬레이터 수치는 없다. 실제 기록 데이터로만 쟀고 로그에는 숫자만 남겼다. 결과 `build/validation/PRF1116A01/`(git 무시).
- 기준(`baseline2`, 맥 부하 62~101): 콜드 실행 3,631ms, 대기 10초 메인 CPU 3,556ms, 시간 끌기 6초 154프레임, 지도 끌기 12초 367프레임, 날짜 바꾼 뒤 3초 118프레임·최대 154ms, 가계부 다시 열기 최대 148ms, 하루 재생 20ms 넘는 틱 17.4%, 메모리 최고 325MB. 전체 표 `docs/PERFORMANCE_PLAN.md`.
- 고침 1(시간 레일 구간 기억): 기기 3회에서 오차 안 → 되돌림.
- 고침 2 `c03801ba`(지도 위 화랑이·집 고양이 Canvas 비동기): 대기 메인 CPU 3,556 → 2,923ms(2,832~3,003), 전체 CPU·프레임 그대로. `MapHomeStickmanTests` 기기 83개 통과(5개 건너뜀, 0 실패), Debug 빌드 통과.
- 고침 3 `cf063cf2`(시간 끌기 카메라를 홈 상태 없이 벡터 지도에 직접): 시간 끌기 154 → 207프레임(199~221), 메인 CPU 4,934 → 3,025ms, 40ms 넘는 끊김 56 → 42, 다른 항목 오차 안(맥 부하 8~47). `RuntimeEfficiencyTests` 기기 12개 통과(새 시험 `testVectorCameraChannelDeliversOnlyToLiveSink` 포함). 첫 시도는 시험 실행기가 연결 전에 멈춤(기기 쪽 오류), 다시 돌려 통과.
- main 합친 뒤(`e15cae0c`, main `1b3844d7`까지): 앱 Debug build-for-testing 통과, 기기에서 `MapHomeStickmanTests`·`MapHomeTimeRailCardTests`·`RuntimeEfficiencyTests` 99개 통과(5개 건너뜀, 0 실패, 맥 부하 23). 합친 뒤 성능은 다시 재지 않았다.
- 인수인계: 2026-11-16 메인 세션에 머지 요청을 보냄(끝 커밋 `d5dbf912`). 기기 잠금 해제, 작업 볼륨 `PRF1116Work`는 꺼냈고 이미지 셋(약 42GB) 삭제는 안전 검사에 막혀 대표·메인 세션 몫으로 넘김.
- 못 잰 것: Time Profiler(`xctrace`가 기기를 오프라인으로 봄), 손가락 핀치 확대, 120Hz(기기 60Hz), 실제 GPS 이동 중 수치, 손으로 끄는 실제 손짓(측정은 같은 경로를 코드로 흉내). 고침 3의 화면 모습(끄는 동안 지도가 화랑이를 따라가는지)은 눈으로 보지 않았다 — 카메라 값은 `focusMap`과 같은 식이다.

### STY1116A01 · 일상↔여행 전환 효과·전환 아이콘·스타일 통일 1차 (2026-11-16)

- 전환 방식 비교: (가) `fullScreenCover`는 두고 시스템 올림 움직임만 끈 뒤 덮개 안에서 원형 가림으로 드러냄 — 모달·`dismiss()`·안쪽 시트가 그대로라 고른 것. (나) 홈 위 겹침(overlay)으로 여행 화면을 띄움 — 움직임은 완전히 다룰 수 있지만 `TravelModeView`의 `dismiss()`와 시트 표시가 달라져 여행 세션 셋이 고치는 파일까지 바꿔야 함. (다) UIKit 사용자 전환 — 가장 매끄럽지만 SwiftUI 바깥 코드가 커지고 시트 겹침에서 깨지기 쉬움.
- 단위 시험: `TravelModeTransitionTests` 7건 통과(0 실패), 지정 시뮬레이터 `99AC6F35…`, `-parallel-testing-enabled NO`. 단계 상태 기계(두 번 누름·여는 중 닫기·닫는 중 다시 열기·늦게 온 끝남 신호)와 원 반지름·시작점. 로그 `build/validation/STY1116A01/unit-tests-1.log`.
- 첫 구현은 녹화해 보니 원이 아니라 아래에서 올라옴(덮개를 올리는 「애니메이션 끔」 거래 안에서 퍼짐이 시작돼 바로 끝남). 고침: 올릴 때 `UIView.setAnimationsEnabled(false)`를 한 틱만, 퍼짐은 40ms 뒤 시작.
- 고친 뒤 시뮬레이터 Debug 빌드(외장 볼륨 파생 데이터) 통과(`build-sim-2.log`), 지정 시뮬레이터에서 녹화: 비행기 단추를 누르면 그 자리에서 원이 퍼지며 여행 화면이 드러나고(`transition-open-frames.png`, 앞·중간·뒤 `transition-1-before.png`·`transition-2-mid.png`·`transition-3-after.png`), 여행 화면의 집 단추를 누르면 원이 오므라들어 일상의 비행기 단추 자리로 들어감(`transition-close-frames.png`). 끝나면 일상 단추는 다시 비행기.
- 하단 메뉴: 스타일 변경 전(`home-after.png`)과 모든 변경 뒤(`home-style-after.png`) 사진의 하단 막대 영역(아래 8.5%)이 화소 단위로 같음(차이 0화소, `bottom-bar-before-after.png`). 홈 배치·고양이 크기도 같음(`home-before-after.png`, 다른 곳은 시각·고양이 동작 차이).
- 스타일: 값이 같은 모서리 41곳 → `TaptionCorner`. 대표 결정(객관식 세 물음 모두 추천안)에 따라 사이 값 모서리 111곳을 네 단계로, 옛 `TaptionRadius` 값을 네 단계에 연결, 모양 바로 뒤 테두리 19곳을 1pt(강조 1.5)로. 표와 결정은 `docs/STYLE_UNIFY.md`, 다시 세는 도구 `scripts/style-survey.py`.
- 동작 줄이기: 처음에는 켜면 크로스페이드가 아니라 아래에서 올라오는 것을 녹화로 찾음(시스템 움직임을 한 틱 뒤에 되돌려 덮개가 뜨기 전에 다시 켜짐). 고침: 덮개 안 화면이 나타난 뒤(40ms)에 되돌리고, 0.5초 예비. 다시 빌드(`build-sim-3.log`) 후 녹화: 닫기는 크로스페이드로 바뀜(`transition-reduce-motion-frames.png`), 열기는 올라오는 움직임이 없음(녹화가 늦게 시작돼 페이드 중간 프레임은 못 잡음, `transition-reduce-motion-open-frames.png`). 동작 줄이기를 끈 기본 원형 퍼짐도 그대로 동작(`transition-open-frames-2.png`). 공용 시뮬레이터의 동작 줄이기 설정은 끝난 뒤 다시 끔(0 확인).
- main(4866007f)을 합침: `MapHomeView+Support.swift`의 여행 덮개 호출이 A안의 `importText:` 형태로 바뀐 것과 충돌 → A안 호출에 `.travelModeCover`를 씌워 풂. 합친 코드로 `TravelModeTransitionTests` 7건 통과(앱 Debug 빌드 포함, 지정 시뮬레이터, `unit-tests-2.log`). 외장 볼륨이 가득 차(0바이트) 이 실행은 맥북 작업 공간 파생 데이터로 했고 끝난 뒤 지움(2.8GB). 구조 점검은 「총 줄 수 +10% 초과」만 남음(main 쪽 증가, 이 브랜치는 약 400줄).
- 못 한 것: 공유 초대로 저절로 열릴 때(단추 자리에서 퍼짐) 확인, 동작 줄이기 열기 페이드의 중간 프레임, 시트가 떠 있을 때 누름, 여행 단추 높이 44·40·32 맞춤(여행 세션 변경이 합쳐진 뒤), 실기기(아이폰 11) 확인. 시트 안 화면의 모서리 변경 전후 사진은 홈 첫 화면만 찍음.
- main 머지(`c2fe5b90`, 충돌 없음) 뒤 그 세션이 지정 시뮬레이터에서 `TravelModeTransitionTests` 7건·`MapHomePlaybackMusicTests` 13건 통과, Debug 빌드 성공(세션 보고, 메인 세션은 다시 돌리지 않음). 새 문구 「여행으로 가기」 12개 언어 번역 후 `check.py` 실패 0.

### TVZ1116C01 · 여행 C안 「여행 중 오늘 중심」 (2026-11-16, 작업 공간 브랜치 `claude/travel-c-today-card-094cff`, 아직 main·빌드에 없음)

- 저장: 새 칸·형식 변경 없음. 일정 상태 칸(`TravelTripItem.status`)에 `visited`·`skipped` 값을 더하고 예약·미정은 `visited/booked`처럼 뒤에 지킴(대표 객관식 답 「기존 상태 칸에 값 추가」). `TripItemStatus(raw:)`는 `/` 뒤를 읽어 예약·미정을 그대로 보이고, 공유 방에서 받은 상태 값은 허용 목록으로 거름, 다시 가져오기에서도 확정 유지.
- 단위 시험(지정 시뮬레이터 BOKKI-STL, 병렬 끔): `TravelTodayTests` 14건 + `PlanRealityGapTests` 15건 = 29건 통과·실패 0(이때 앱 Debug 시뮬레이터 빌드 포함). 구조 지표 기준선 통과.
- main(4866007f 이후) 합친 뒤 c50154f5에서 다시(낡은 모듈 캐시를 지우고 깨끗이 빌드): `TravelTodayTests` 14 · `PlanRealityGapTests` 15 · `TripItemStatusTests` 10 · `TripShareFoundationTests` 15 · `TripShareLedgerTests` 11 · `TripSharePlanTests` 7 · `TripShareRoomTests` 12 = 84건 통과·실패 0·건너뜀 0(앱 Debug 시뮬레이터 빌드 포함). 번역 `check.py` 실패 0. 구조 지표의 전체 줄 수 초과(248,597 > 기준 225,717)는 main 자체에서도 나는 것이며 이 변경은 약 500줄. 번역 `check.py` 실패 0(긴 문구 3은 전부터). `source.json`·카탈로그 생성은 메인 몫으로 남김.
- 시뮬레이터 화면(지어낸 견본 여행 「견본 서울 산책」, 오늘이 여행 기간, 임시 불러오기 코드는 커밋 전 제거): 내린 판에 오늘 카드(지금 일정·남은 분, 다음 11:05, 「확인할 일정 2개」, 끝난 일정의 갔음/건너뜀 줄, 「계획과 실제」·「지출」) → 「확인할 일정」 창에서 하나씩 묻기 → 갔음·건너뜀 확정 뒤 「오늘 일정을 모두 확인했어요」 → 「되돌리기」로 다시 물음 → 카드 숫자 2→1 갱신. 사진 `build/validation/TVZ1116C01/1~5-*.png`.
- 하지 않은 것: 카드에서 연 「계획과 실제」 화면 사진(다른 세션이 같은 시뮬레이터에 자기 빌드를 깔아 중단), 자동 기록이 맞아 「갔음」을 미리 고른 모습(견본에 머문 기록 없음 — 단위 시험으로만 확인), 일정 없는 날·남은 돈 줄 화면(견본에 여행 장부 없음), 공유 여행 경로 실제 시험, 실기기(아이폰 11) 확인.
- 제한: 옛 빌드(이 변경 전)는 `visited` 값을 모르는 값으로 보고 계획으로 읽음(예약 표시는 사라짐). 공유 여행에서 옛 빌드 동행이 그 일정을 고치면 확정이 지워질 수 있음. 오늘 카드가 보이는 동안(판 내림)은 발판 「+」 메뉴가 숨고, 판을 올리면 보임(대표 객관식 답 「카드만 보이기」).

### RFT1116A03 · `performSensorTimelineRefresh` 534줄 쪼개기 (2026-11-16~17, 작업 공간 브랜치, 메인 머지 전)

- 먼저 고정 시험(`12ba302c`): `SensorTimelineRefreshTests` 7개 — 가상의 시골 좌표로 만든 하루(집에서 잠 → 걸어서 출근 → 점심 → 복귀 → 귀가)를 주입한 `archivedReadingsLoader`로 넣고 분류 기록·이동·장소 요약 21줄을 고정(`testFullRefreshPinsClassificationTravelAndPlaces`), 같은 입력 두 번이 같은 결과, 지문이 같으면 이동을 다시 만들지 않고 원본이 늘면 다시 만듦, 근거 없는 날은 기록 유지·지문 저장, 읽기 실패는 갱신이 바꾼 것(숨긴 기록 걸러 내기)을 되돌리고 오류 표시, 밤 구간 읽기 중 취소는 snapshot·revision·앞선 지문까지 그대로 되돌림, 갱신 밖 편집 뒤 취소는 편집을 남기고 지문을 지우고 정리 표시를 켬. 지금 코드에서 7개 통과(`07-pin-new`).
- 리팩토링(`f964d2a3`): 되돌리기 값 `SensorRefreshRollbackPoint`, 근거 `SensorRefreshEvidence`·`SensorRouteEvidence`, 계산 결과 `SensorDayDerivation`. 파일 6개(갱신 진입·되돌리기 160줄 / 근거 읽기 223 / 지문 같은 날·다시 만드는 날 491 / 하루 자동 분류 377 / 수면 149 / 기록 이름 47). 가장 긴 함수 534 → 109줄(옮기기만 한 수면 판정), 갱신 경로는 74줄. 진단 기록 이름·필드 키는 전후 같음(문자열 집계 비교).
- 시험(시뮬레이터 `99AC6F35…`, 로그 `build/validation/RFT1116A03/`): 관련 묶음(새 시험·`FeatureEngineTests`·`ClassificationBackfillTests`·`ClassifierMigrationTests`·`ClassifierGoldenReplayTests`·`UserEditRollbackTests` XCTest 751개 + `TaptionActivityEngineAdapterTests` Swift Testing 28개) 0 실패(`11-after-related`), Debug 빌드(generic iOS) 성공(`12-debug-build`), 앱 단위 시험 전체 XCTest 3,003개(25개 건너뜀 — 원본 재생·HealthKit 등 자료 없으면 건너뛰는 시험) + Swift Testing 52개 0 실패(`13-app-unit-all`). 구조 점검·import 경계 통과.
- 시험 환경: 시뮬레이터가 「test runner hung」·「failed to launch」로 앱을 못 띄운 적이 여러 번 있어 잠금 안에서 시뮬레이터를 껐다 켜고 다시 돌림(`*.launchfail*.log`). 코드 실패 아님.
- 못 한 것: Core Motion 동작 기록·HealthKit 경로·Watch 요약·다시 계산(`recomputing`) 분기는 시뮬레이터에서 원본을 넣을 길이 없어 새 시험이 붙잡지 못함(코드는 옮기기만 함). 실기기 확인 없음.

### RFT1116A01 · 리팩토링 상위 20개 중 겹치지 않는 14개 (2026-11-16, 메인 머지 전)

- 결과: 완료 13개(파일마다 커밋 하나), 보류 1개(`AppModel+Classification`), 합친 뒤 6개. 원본 14개 24,706줄 → 10,383줄, 새 파일 40개. 표와 이유는 `docs/REFACTOR_TOP20.md`.
- 동작·저장 형식: 줄 범위를 그대로 옮기고 `extension`으로 감쌌으며, 컴파일러가 알려 준 `private` 이름만 internal로 풀었습니다. 저장 바이트를 고정하는 `TaptionPlanCore` 시험(`DomainRecordCompatibilityTests` 등)이 통과했습니다.
- 시험(시뮬레이터 `99AC6F35…`, 로그 `build/validation/RFT1116A01/`): 합친 14개 묶음 상태에서 앱 시험 890개(7개 건너뜀, `35-app-try1`)+103개(`36-app-extra`), 패키지 XCTest 89개·Swift Testing 11개(`21-core-test`), Watch 스킴 빌드(`37-watch-build`). `main`(`3697d4b3`)을 합친 뒤 다시: 앱 시험 993개(7개 건너뜀 — `RawSensorReplayTests` 원본 기록 재생용, 0 실패, `40-merge-app`), Watch 빌드(`41-merge-watch`), 패키지 89+11개(`42-merge-core-test`) 모두 통과.
- 구조 점검: 합치기 전 브랜치는 `architecture-metrics.py --check`와 import 경계 검사 모두 통과. 합친 뒤에는 「총 줄 수 +10% 초과」(225,717 → 248,757)로 실패하는데, `main`만으로도 248,597이라 실패합니다(이 브랜치 몫은 +160줄). 기준선의 `lines`는 건드리지 않았습니다.
- 제한: 중간 커밋을 하나씩 따로 빌드하지는 않았습니다. 실기기 확인은 없습니다.

### AIT1116A01 · 튜토리얼 AI 연결을 앞으로 + 「조각 맞추기」 1차 (2026-11-16, 메인 머지 전)

- 바꾼 것: 튜토리얼 순서 `welcome → aiConnect → …`(전에는 「연결과 보호」 장 안쪽). AI 연결 장면은 3컷 시연(대화 → AI가 올림 → 일정표·지도·가계부)·할 수 있는 일 3가지·주 단추 「지금 연결」(AI 고르기 창)·작은 「나중에」. 건너뛴 사람에게 AI로 만들기 창에서 한 번만 안내(`AIConnectNudge.swift`, 키 `aiConnectNudgeShown`). 연결 키·PIN 보안은 그대로.
- 조각 맞추기 1차(대표 객관식 답 「가+다 조합」): 여행 계획 시트의 「조각」 서랍(미정 일정 → 끼우기/되돌리기, 시간 겹침 경고, 새 조각 딸깍 효과), 프롬프트 한 줄. 저장 형식 변경 없음.
- `add_trip_item` 선택 칸 `status`(대표 답 「더한다, 배포는 따로 지시」): 서버 `actions.js`·시험·기준표, 앱 패키지 명세·적용. **서버 배포 안 함.**
- 서버: `node --test test/actions.test.mjs` 17건 통과. `npm run actions`로 기준표 다시 만듦. 서버 전체 `npm test`는 다시 돌리지 않았다.
- 앱 시뮬레이터 단위 시험(지정 시뮬레이터, 외장 볼륨 DerivedData): `FirstRunTutorialTests` 23건·`TravelPuzzleTests` 5건 통과(`build/validation/AIT1116A01/test2.log`). `AssistantCommandEditTests` 31건 중 지문 시험은 새 `addTripItem` 지문·안내문 지문으로 고친 뒤 통과. 다만 `testBoardingCandidatesAreSharedWithoutCoordinatesAndResolved`가 2차 실행에서 실패(1차에서는 통과, 이 작업은 해당 코드를 안 건드림; 지도 화면이 공유 정적 `AssistantBoardingCandidates.current`를 덮어쓰는 경쟁으로 추정, **미확인**). 재실행은 세션 종료로 못 함.
- 앱 Debug 빌드(시뮬레이터): 성공(`build-debug.log`).
- 번역: 12개 언어에 새 문구 30개, `check.py` 실패 0(긴 문구 3은 전부터). `generate.py`는 돌리지 않음(메인 세션 몫).
- 하지 않은 것: 튜토리얼 새 순서·AI 연결 장면 시뮬레이터 사진, 실기기, 실제 AI 왕복, 서버 배포. `project.pbxproj`는 손으로 4개 파일을 등록.
- 시안: `docs/AI_PUZZLE_PLAN.md`(세 안 견주기·권고·설계만 항목), `design/AIT1116A01/preview.html`(브라우저에서 렌더 확인).

### LOC1116S01 · 여행 중 동행 실시간 위치 공유 (2026-11-16, 서버 배포·실기기 확인 전)

- 대표 객관식 답: 기본 꺼짐(본인이 여행마다 켬), 서버는 암호화된 마지막 위치 사람당 1건 10분(도와주세요 24시간), 도와주세요·끊김 표시 1차 포함, 기간은 시작일 0시~종료일 24시(여행지 시간대)이고 주인이 바꿀 수 있음(최대 40일).
- 서버 `npm test` 206건 통과(`build/validation/LOC1116S01/server-test.log`). 위치 기간 창·전달·보관·도와주세요 보관·끄기/내보내기 때 지우기·잘못된 입력·모이는 곳 6건과 Swift 암호문을 Node에서 푸는 교차 벡터 포함.
- 패키지 `TaptionTripShare` `swift test` 70건 통과(`package-test.log`). 처음 두 번은 종류 목록을 확인하는 기존 시험 2건(`ShareWireTests`·`ShareContentTests`)이 새 `meet`를 몰라 실패해 기대값을 고침.
- 앱 Debug 빌드(generic iOS) 성공(`app-build.log`). 시뮬레이터 `TripLiveLocationTests` 7건 통과(`app-test.log`). 그 전에 이 시험 파일이 `sending 'suite' risks causing data races`로 컴파일되지 않아 다른 세션 시험을 막았음 → 해당 시험을 `@MainActor`로 고침.
- 하지 않은 것: 서버 배포, 실기기 두 대 확인(갱신 주기·숨기기/끄기 즉시 반영·마지막 날 자정 자동 종료·도움 요청 수신·배터리) — 기기 미확인. 푸시(APNs 키 없음), 지도 길게 눌러 모이는 곳 정하기, 12개 언어 번역(한국어·영어만), 화면을 눈으로 보기. 위치정보법 검토·신고 전에는 배포하지 않음(`AGENTS.md`).

### TVX1116A01 · 여행 모드 A안 「한 화면으로 정리」 (2026-11-16, 아직 빌드에 없음)

- 바꾼 것: 카드·깃발 한 번 탭으로 날아가 바로 열림(`TravelModeView.select`·`finishFlight`), 카드 ⋯ 메뉴(`cardMenu`, 길게 누르기와 같은 내용), 여행 화면 + 메뉴와 지구본 아래 「AI로 만들기」(`MapHomeTripImportSheet`를 여행 화면에서 엶), 붙여넣기 배너·중계로 받은 계획은 `TravelModeView(importText:)`로 열림(`MapHomeView+Support`·`TripClipboardBanner`·`TripRelay`), 「지도에서 일정 보기」 없앰, 코스 「순서 편집」 단추(`TravelCourseView`, 손잡이·지우기), 「지출 넣기」가 여행 장부를 만들고 바로 폼, 여행 없음 안내와 핀 없음 「곳 더하기」 단추. 새 문구 4개를 12개 언어에 더함.
- 시뮬레이터 단위 시험: `TripItemStatusTests`·`TravelMapTests`·`TripSharePlanTests` 33건 통과(`build/validation/TVX1116A01/test2.log`). 첫 실행은 빌드는 됐으나 「Simulator device failed to launch」로 시험이 돌지 않았고(`test.log`) 다시 돌려 통과.
- 번역 점검: `check.py` 실패 0(긴 문구 3은 전부터 있던 것), `generate.py`로 카탈로그 다시 씀.
- 하지 않은 것: 바뀐 화면을 시뮬레이터·기기에서 눈으로 보지 않았다(다른 세션들과 시뮬레이터를 나눠 쓰는 중). 새 동작만 보는 단위 시험은 더하지 않았다(화면 연결뿐). 전체 단위·UI 시험 미실행. 예전 지도 여행 모드(`isTravelMode`)의 코드는 들어가는 길만 끊겼고 남아 있다.

### SRL1116A01 · 공통 규칙 — 서버에서 받아 쓰기와 후보 수집·검토·배포 (2026-11-16)

- 설계: `docs/SHARED_RULES_PLAN.md`. 대표 객관식 답: 동의 = AI 연결 화면의 기본 꺼짐 스위치 하나(확인창 없음), 수집 범위 = 가게→분류 포함(기기 2대 이상일 때만 검토 목록), 알림 규칙 = 앱별 기본값 포함(대표가 직접 작성), 받기 = 기본 켜짐, 약관 문구 = 앱 안 「공통 규칙」 화면에도 요약(초안 표시).
- 서버 `npm test`: 199건 통과·실패 0(새 `test/shared.test.mjs` 5건: 개인 정보 거르기 견본, 서명 묶음 받기·304, 관리 토큰·서명·판 번호·개인 정보 거절·거두기, 관리 길 닫힘, 후보 2대 이상·익명·하루 한도·만료).
- `TaptionRules` 패키지 `swift test`: 6건 통과(새 `SharedRuleFilterTests`가 서버와 같은 `shared-rules.json`을 읽음).
- 앱 시험(`build/validation/SRL1116A01/test-4.log`, 지정 시뮬레이터 BOKKI-STL, `-parallel-testing-enabled NO`, 외장 볼륨 DerivedData): `SharedRuleStoreTests` 4건·`LedgerTests` 34건·`AssistantRelayTests` 21건 등 59건 통과·실패 0, `TEST SUCCEEDED`(앱 Debug 빌드 포함). 첫 실행은 내부 구조체 `Bundle`이 Foundation `Bundle`을 가려 컴파일 실패해 `SignedBundle`로 고쳤고(`test-2.log`), 다음 실행은 다른 세션의 미커밋 `TripLiveLocationTests.swift` 오류로 막혀 HEAD에 이 수정만 얹은 깨끗한 사본(외장 볼륨 worktree)에서 돌렸다. 이 작업 폴더 전체의 앱 시험은 그 파일이 고쳐진 뒤 다시 필요하다.
- 못 한 것: 실기기·아이폰 11 확인 없음(시뮬레이터 결과만).
- 서버 미배포, 서명 키 미생성(`admin.mjs keygen` 미실행), 앱 공개 키 비어 있음(공통 규칙을 받지 않음), 실기기 미확인. 새 화면 문구는 12개 언어 번역 전(영어로 보임). 약관·방침은 초안이며 확정은 대표.

### APS1115A01·BGM1115A01 · 일레븐랩스로 App Store 자료와 재생 음악 (2026-11-15~16)

- 일레븐랩스(대표 Chrome 로그인)로 만든 것: 배경 그림 24장(Seedream 5.5, 9:16 2K, 장당 73) 중 6장 선택 → `design/APS1115A01/source/backgrounds/`(JPEG 88). 미리보기용 음악 2곡(30초, 900). 재생 음악 20곡(1분, 곡당 2가지 1,800×10) 중 10곡 선택. 홍보 장면 3편(Gemini Omni Flash 1.2, 5초 9:16 720p, 편당 2,153; 생성 전 「사용 금지 정책」 동의는 대표 객관식 답 「동의하고 3편 생성」). Seedance 2.5는 5초에 14,004라 쓰지 않음.
- 크레딧: 사용 142,438 → 175,453(+33,015, 남음 41,337/216,790, 12월 11일 다운그레이드 예정). 이 작업 추정 약 27,100, 나머지는 같은 시간에 같은 계정을 쓴 다른 세션 생성분으로 보임(확인 못 함).
- 스크린샷: 빌드 347 코드 Debug를 BOKKI-STL 시뮬레이터에서 지어낸 자료로 캡처(위치 서울시청 앞 공공 좌표, 지도 스타일 「계절」). iPhone 1290×2796 5장·iPad 2064×2752 5장 `design/APS1115A01/output/`(가계부 03은 아직). 개인 정보: 화면에 실제 기록·계정 없음을 눈으로 확인. 결제 문자 미리보기는 실제 상호가 보여 쓰지 않음. iPad 판은 iPhone 화면을 얹은 초안(iPad 화면 캡처로 바꿔야 함). AI 연결 화면에 다른 회사 AI 이름이 보임.
- 가계부 캡처용으로 Debug 전용 `-ledgerPreview` 견본을 「이번 달 일반 기록이 없으면 지어낸 7건(월급 포함)」으로 고침(`MapHomeLaunchPrompts.swift`, `#if DEBUG` 안). Debug 빌드 3회 `BUILD SUCCEEDED`(`build/validation/APS1115A01/captures/build-debug*.log`). 고친 견본으로 찍기는 BOKKI Editor 세션이 같은 시뮬레이터에서 UI 시험을 돌려 앱이 밀려나 못 함.
- 홍보 영상(App Store 밖): `output/promo/bokki-plan-promo.mp4` 1080×1920 30fps H.264 25.0초, AAC, -14.0 LUFS, 프레임 눈 확인.
- 앱 미리보기 영상(886×1920, 앱 화면 녹화만): 만들지 못함. 스크립트 `preview.sh`만 있음. 녹화는 시뮬레이터가 빌 때.
- BGM1115A01: `TaptionPlan/Audio/PlaybackMusic/*.m4a` 10개를 같은 이름으로 교체(AAC 44.1kHz 스테레오 192k, 57~60초, -13.7~-14.4 LUFS; 끝이 줄어드는 2곡은 57초로 자름). 고른 기준은 시작·중간·끝 음량(반복 이음새)으로, 귀로 듣지 않음 — 가사가 섞였는지 확인 못 함. build-for-testing 성공(`build/validation/BGM1115A01/build-for-testing.log`). `MapHomePlaybackMusicTests` 1차는 「test runner hung before establishing connection」(`music-tests-1-hung.log`), 2차는 시뮬레이터가 꺼지고 맥 프로세스 한도·디스크 부족(여유 1.9GB) 때문에 멈춰 중단. **음악 단위 시험 통과는 아직 근거 없음.**
- 디스크 공지에 따라 스크래치 DerivedData 등 약 3.6GB 지움 → 다음 빌드·시험은 처음부터 다시 빌드해야 함.
- **2026-11-16 이어서**
  - 대표 객관식 답: ASC에는 iPhone·Duo·iPad 모두 올리고 미리보기도 넣음, 「헤더·검색 결과」는 앞 3장을 이어지는 한 장면으로, AI 장은 그대로.
  - 넓은 배경 1장 추가 생성(Seedream 5.5 16:9 2K 4장, 장당 73) → `source/backgrounds/bg-pano.jpg`. `compose.py`가 1~3번을 이 배경과 점선 길로 이어 그림.
  - ASC 칸 확인(API 오류 메시지의 허용값 읽기, 아무것도 만들지 않음): `APP_IPHONE_DUO`·미리보기 `IPHONE_DUO` 있음. Duo 크기는 시뮬레이터 프로필의 펼친 화면 2007×2853로 만듦(ASC가 받는지는 올릴 때 확인).
  - 가계부 캡처: 빌드 347 Debug `-ledgerPreview` 견본 7건으로 찍음(`captures/03-ledger.png`). 기록 시각이 지금 시각 기준이라 「아침 라떼 오전 3:01」처럼 보임.
  - 스크린샷 18장 `output/{iphone,duo,ipad}/01~06`(1290×2796·2007×2853·2064×2752). Duo·iPad는 iPhone 화면을 얹은 것.
  - 앱 미리보기 `output/preview/app-preview-iphone.mp4`: 886×1920, 30fps, H.264 High, AAC 44.1k 스테레오, 25.2초, -15.5 LUFS, 프레임 756개 확인. 홈·다시보기·가계부는 시뮬레이터 화면 녹화. 여행·도장은 시뮬레이터 조작 도구가 계속 「hook did not respond」로 막혀 앱 화면 캡처를 천천히 확대한 장면으로 넣음(앱 화면 그대로, 앱 밖 그림 없음).
  - 홍보 영상 다시 만듦(가계부 장 포함, 27.0초).
  - 5번 AI 장 캡처에 시작 화면 로고가 희미하게 겹쳐 있던 것을 다시 찍어(`captures/raw-ai-r3.png`) 18장·홍보 영상(27.0초)을 다시 만듦.
- BGM1115A01 시험(2026-11-16):
  - `music-tests-3.log`: 12건 중 11건 통과, `testLoopLengthDropsTrailingSilence` 실패. 원인은 새 곡이 끝까지 소리가 있어 반복 길이 = 파일 길이(시험이 옛 합성곡의 무음 꼬리를 전제). 꼬리 2.5초 미만·반복 지점 소리 있음은 10곡 모두 통과.
  - 시험을 「같거나 짧다」로 고치고, 무음 꼬리 자르기를 합성 파일(소리 1초+무음 1초)로 따로 확인하는 `testAudibleLengthCutsSyntheticSilentTail` 추가.
  - 다시 빌드 실패 두 번: ① 옮긴 DerivedData 경로 문제(MapLibre xcframework 못 찾음) ② 새 경로 전체 빌드에서 다른 세션 소관 `TripLiveLocationTests.swift:64` 「sending 'suite' risks causing data races」(`build-for-testing-5.log`).
  - 그 세션이 고친 뒤 시험용 빌드 성공(`build-for-testing-6.log`). `music-tests-6.log`: 13건 중 12건 통과, 새 합성 파일 시험만 실패 — 기대 44,100프레임인데 44,032(1024의 배수)로, 시험 파일 쓰기·읽기가 끝을 블록 단위로 다루는 것으로 보임(확인 못 함). 같은 원인이면 실제 곡의 반복 지점이 최대 한 블록(약 23ms) 일찍 끝날 수 있음.
  - 합성 신호를 0을 지나지 않는 사각파로, 허용 범위를 「소리 끝 − 2,048프레임 초과 ~ 소리 끝 이하」로 바꿈. `music-tests-7.log`: **`MapHomePlaybackMusicTests` 13건 통과·실패 0**(BOKKI-STL 시뮬레이터, 병렬 끔, 빌드 `TEST BUILD SUCCEEDED`). 실기기 재생·대표 청취는 아직.
- ASC 올리기(대표 객관식 답 「아이폰, 듀오, 패드, 애플 커넥티드에 헤더 및 검색결과 부분 이미지 추가해줘」, `design/APS1115A01/asc_upload.py`): 1.0 한국어에 `APP_IPHONE_67` 6장·`APP_IPHONE_DUO` 6장(2007×2853 받아짐)·`APP_IPAD_PRO_3GEN_129` 6장 모두 `COMPLETE`, 미리보기 `IPHONE_67` 1편 업로드 `COMPLETE`(영상 처리는 읽을 때 `PROCESSING`). 옛 iPhone 2장(`03-home.jpg`·`04-menu.jpg`)은 대표 객관식 답 「옛 2장 지우기」로 지움 → iPhone 칸은 새 6장만. 미리보기 영상 처리 `COMPLETE`. 다시 읽은 결과 `build/validation/APS1115A01/asc-readback.txt`·`asc-upload.json`. 심사 제출은 하지 않음.
- 디스크: 스크래치 DerivedData 2.7GB를 맥북에서 지우고 외장 HFS+ 볼륨(`/Volumes/외장형HDD/APS1115A01-work/work-hfs.sparsebundle` → `/Volumes/APSWork`)으로 옮김. 처음 시도한 APFS 번들 둘(`/Volumes/외장형HDD/APSWork.sparsebundle`, `APS1115A01-work/work.sparsebundle`)은 마운트 실패한 빈 번들로, 안전 검사 때문에 지우지 못함. 작업이 끝나 `/Volumes/APSWork`를 분리하고 `work-hfs.sparsebundle`(빌드 산출물·녹화·시험 결과 약 5.4GB)과 `work.sparsebundle`을 지움. 남은 것: 드라이브 맨 위의 빈 번들 `APSWork.sparsebundle`(36MB)과 빈 폴더 `APS1115A01-work` — 대표가 지워야 함.
### CLM1114A01 · 337 뒤에 넣은 것 (2026-11-14 낮)

- CLM1114A01(하루 편집 한도 30 → 100): 서버 `npm test` 116건 통과(옛 숫자에 기대던 시험 5건을 새 한도에 맞게 고침), `wrangler deploy` 완료. 대기열 상한은 50 그대로다(100으로 올리면 다른 시험·읽기 상한까지 바뀌어 이번에는 두었다).
- OCF1114A01(큰 사진에도 「OCR」 표시)·안내문 숫자: `AssistantCommandEditTests`·`AssistantRelayTests`·`LedgerTests` 62건 통과·실패 0(`build/validation/OCB1114A01/sim-16.xcresult`), 구조 점검 통과. 아직 빌드에 없고 화면 확인도 없다.

### TFB1114A343 · 서버 배포와 TestFlight 343 (2026-11-14 밤)

- 대표 객관식 답 「묻지 말고 바로 올리기」. 서버를 먼저 배포(승인 항목의 바로 실행 동작 6개, `since` 343)한 뒤 343 실행.
- `release.sh` 종료 코드 0(첫 시도, 패키지 구조가 바뀐 뒤 첫 기기용 아카이브). 처리 상태 VALID, 내부 그룹 「TP Taption Plan 내부 테스트」 연결 확인, 테스터 1명 노출(`build/validation/TFB1114A343/testflight-report.json`). 네 번들 빌드 번호 343 일치는 스크립트가 확인.
- 343에 든 것(342 뒤): APV1114A16·ARN1114A17·PLB1114A18·LDN1114A20·PKG1114A19. 푸시 권한 항목은 계속 빠져 있음(PSH1114A12).
- 하지 않은 것: 실기기 설치·확인 전부.

### PKG1114A19 · AI 코드 패키지 이동 4단계 (2026-11-14 밤, 아직 빌드에 없음)

- 따로 만든 작업 공간에서 구조 변경과 옮기기를 나눠 8개 커밋으로 구현해 메인에 합침(충돌 없음). 작업 공간에서: 지정 11개 클래스 단계마다 213건 통과(6회), 패키지 `swift test` 11건, Release 구성 빌드 성공.
- 합친 뒤 메인에서(시뮬레이터 BOKKI-STL, 병렬 끔): AI·가계부·여행·도착·계획과 실제·저장소/백업·이동 분류(`FeatureEngineTests`) 시험 묶음 1,119건 통과·실패 0(`build/validation/PKG1114A19/sim-main-1.xcresult`, 첫 실행). 키체인 서비스·계정, 기기 설정 키, 서버 요청 모양을 글자 그대로 고정한 시험 3건 포함.
- 서버 `npm test` 161건 통과(세 번 연속). 번역 실패 0, 구조 점검·import 경계 통과.
- 하지 않은 것: 실기기에서 기존 AI 연결 유지 확인, 기기용 아카이브(TestFlight 343에서 확인), 적용·되돌리기·로그·화면 이동(설계안만: 값 타입 → 동작 읽기형 분리 → 명령·파서 → 좁은 호스트 → 묶음별 호스트).

### APV1114A16·ARN1114A17·PLB1114A18·LDN1114A20 · 승인 바로 실행, 꺼진 앱 도착 알림, 일반 일정 장소·예상 지출, 가계부 최신순 (2026-11-14 밤, 아직 빌드·서버에 없음)

- 세 작업은 따로 만든 작업 공간에서 구현해 메인에 합침(충돌: PLB의 `project.pbxproj` 2곳 → 양쪽 다 살림). 가계부 최신순은 메인에서 고침. 번역 다시 생성(실패 0), 구조 점검·import 경계 통과.
- 합친 뒤 메인에서(시뮬레이터 BOKKI-STL, 병렬 끔, 실기기 확인 없음): `PlanSpotTests`·`ArrivalAlertPlanTests`·`AssistantDirectActionTests`·`PlanRealityGapTests`·`ArrivalDetectorTests`·`AssistantDigestTests`·`AITaskQueueTests`·`LedgerTests`·`LedgerDayGroupingTests`·AI 시험 4묶음·`LedgerMessageAccuracyTests`·`LedgerReviewTests`·`MapHomeKakaoProjectionTests`·`TripItemStatusTests`·`TravelMapTests`·저장소/백업 시험 7묶음(`TaptionStoreV2Tests`·`TaptionStoreRepositoryTests`·`TaptionBackupV2Tests`·`StorageReviewFixTests`·`AppModelBackupConnectionTests`·`UserEditRollbackTests`·`CloudKitSnapshotAssetTests`) 408건 통과·실패 0(`build/validation/APV1114A16/sim-main-1.xcresult`, 첫 실행).
- 서버 `npm test` 161건 통과(세 번 연속). `Packages/TaptionPlanCore` `swift test` 통과(XCTest 89건 + Swift Testing 11건).
- `Packages/TaptionPlanStore` `swift test`: `TaptionDataSnapshotCompatibilityTests` 2건이 이번 작업 전부터 실패하고 있었음. 원인: 지도 기본값을 계절 지도로 바꾼 뒤(MDF1114A01) 시험 견본이 기본값을 그대로 써서 기대 JSON(`mapLibreRPG`)과 어긋남 — 차이는 `settings.mapDisplayStyle` 한 칸뿐. 견본에 그 값을 고정해 32건 통과. 저장 형식 문제 아님.
- PLB 호환 입증(작업 공간·메인 시험): 옛 payload 디코딩·재인코딩 바이트 동일, 예전 행이 든 DB 다시 열기·저장 뒤 바이트 동일, TAPTBK02·03 백업 왕복, iCloud 병합에서 같은 시각 사본의 값 유지. 옛 빌드(342 이하)가 일정을 고치면 그 일정의 새 칸이 사라지는 것은 코드 읽기로 판단했고 실제 옛 빌드로 시험하지 않음.
- 하지 않은 것: 서버 배포, TestFlight, 실기기 전부(위치 알림 실제 전달, 일정 편집 화면 모양, 승인 동작의 서버 왕복 포함).

### TFB1114A342 · 서버 배포와 TestFlight 342 (2026-11-14 밤)

- 대표 객관식 답 「배포하고 342 올리기」. 서버를 먼저 배포(새 AI 일 종류 `replan` 수용)한 뒤 342 실행.
- `release.sh` 종료 코드 0(첫 시도). 처리 상태 VALID, 내부 그룹 「TP Taption Plan 내부 테스트」 연결 확인, 테스터 1명 노출(`build/validation/TFB1114A342/testflight-report.json`). 네 번들 빌드 번호 342 일치는 스크립트가 확인.
- 342에 든 것(341 뒤): PVR1114A13·ARC1114A14·ABA1114A15. 푸시 권한 항목은 계속 빠져 있음(PSH1114A12).
- 하지 않은 것: 실기기 설치·확인 전부.

### PVR1114A13·ARC1114A14·ABA1114A15 · 계획과 실제, 도착 카드, AI 전·후 보기 (2026-11-14 밤, 아직 빌드·서버에 없음)

- 세 기능을 따로 만든 작업 공간에서 구현해 메인에 합침. 충돌: 번역 파일 12개(같은 자리에 덧붙임)와 `project.pbxproj` 4곳 → 양쪽 다 살림. 합치며 겹친 번역 키 `휴식|Rest` 하나를 정리. 번역 실패 0, 구조 점검·import 경계 통과.
- 합친 뒤 메인에서(시뮬레이터 BOKKI-STL, 실기기 확인 없음):
  - 1차(`build/validation/PVR1114A13/sim-main-1.log`, 시뮬레이터 복제본에서 병렬 실행): 251건 통과, **1건 실패** — `AssistantReviewFixTests.testLoweringTheShareLevelDeletesServerDataBeforeUploadingAgain`(「DELETE /activity」가 먼저 가야 하는데 요청이 없었음).
  - 2차(`sim-main-2`, 병렬 끔, 예산 기준 한 줄 추가 뒤): `PlanRealityGapTests`·`ArrivalDetectorTests`·`AssistantDigestTests`·`AITaskQueueTests`·`LedgerTests`·`AssistantPhase3Tests`·`AssistantReviewFixTests`·`AssistantRelayTests`·`AssistantCommandEditTests`·`LedgerMessageAccuracyTests`·`LedgerReviewTests`·`MapHomeKakaoProjectionTests`·`TripItemStatusTests`·`TravelMapTests` 268건 통과·실패 0.
  - 3차(`sim-main-3`): `AssistantReviewFixTests`만 세 번 반복 93건 통과·실패 0. 1차 실패는 다시 나오지 않았고 원인은 확인하지 못함(병렬 실행에서만 한 번 나옴, 이전 실행들은 병렬이 아니었음).
- 서버 `npm test` 160건 통과(세 번 연속, 새 일 종류 `replan` 시험 포함).
- 작업 공간에서: PVR 32건·서버 160건×3, 지어낸 하루로 화면 스크린샷(`build/validation/PVR1114A13/plan-reality-top.png`: 뱃지·점선/실선 막대·지도 확인, 「나란히 보기」·재조정 버튼 영역·실제 자료로 여는 경로는 못 봄). ARC 21건(판정·카드 내용·체크 저장만, 매니저·알림 경로와 화면은 시험 없음). ABA 161건(화면은 띄워 보지 않음).
- 하지 않은 것: 서버 배포(`replan`을 모르는 지금 서버는 그 일이 든 묶음을 422로 거절하므로 다음 빌드보다 **먼저** 배포해야 함), TestFlight, 실기기 전부.

### TFB1114A341 · 서버 배포와 TestFlight 341 (2026-11-14 밤)

- 서버 배포 한 번(대표 선택 「다 끝난 뒤 한 번에」): AI 동작 등록부 전체, 일 처리 강화(쓰기 권한·`queue_full`), 사진 중계(`/photo/search`, 구글 포함), 푸시(APNs, 비밀값 없으면 건너뜀). 배포 뒤 운영 서버의 `list_actions`가 동작 79개를 돌려주고 `classifyInboxItem`·`setTripItemPhoto`·`moveCategory`·`restoreFromBackup`이 들어 있음을 읽어 확인.
- 341 첫 시도 실패: 아카이브 서명에서 「프로비저닝 프로파일에 Push Notifications·aps-environment가 없다」(`build/validation/TFB1114A341-try1/archive.log`). `aps-environment`를 두 권한 파일에서 뺀 뒤(PSH1114A12) 다시 실행.
- 341 두 번째: `release.sh` 종료 코드 0. 처리 상태 VALID, 내부 그룹 「TP Taption Plan 내부 테스트」 연결 확인, 테스터 1명 노출(`build/validation/TFB1114A341/testflight-report.json`). 네 번들 빌드 번호 341 일치는 스크립트가 확인.
- 341에 든 것: AIP1114A05·KMP1114A04·PHS1114A01·PSH1114A06(권한 항목 제외)·ACT1114A07·AIP1114A08·ACT1114A09·GPH1114A11·PKG1114A10.
- 하지 않은 것: 실기기 설치·확인 전부(업로드·그룹 연결만으로 기기 기능을 통과로 보지 않음), 푸시 실제 전달, 구글·Mapillary·관광공사·Unsplash·Pexels 실제 호출(키 없음).

### PKG1114A10·GPH1114A11 · 패키지 이동 1~3단계와 구글 장소 사진 (2026-11-14 밤, 아직 빌드에 없음)

- 패키지 이동은 따로 만든 작업 공간에서 단계마다 커밋해 메인에 합침(충돌 없음). 작업 공간에서: 지정 9개 클래스 197건 통과(단계마다 3회), `swift test`(TaptionAssistant) 5건, `swift build`(TaptionLedgerCore) 성공, Release 구성 빌드 성공(`build/validation/PKG1114A10/` 로그는 그 작업 공간에).
- 합친 뒤 메인에서(구글 사진 앱 쪽 변경 포함, 시뮬레이터 BOKKI-STL): `AITaskQueueTests`·`LedgerTests`·`AssistantPhase3Tests`·`AssistantReviewFixTests`·`AssistantRelayTests`·`AssistantCommandEditTests`·`LedgerMessageAccuracyTests`·`LedgerReviewTests`·`MapHomeKakaoProjectionTests`·`TripItemStatusTests`·`TravelMapTests`·`FeatureEngineTests` 929건 통과·실패 0(`build/validation/PKG1114A10/sim-main-1.xcresult`).
- 서버 `npm test` 158건 통과(세 번 연속, 구글 사진 중계 시험 포함). 번역 실패 0, 구조 점검·import 경계 통과.
- 하지 않은 것: 구글 실제 호출(키 없음), 실기기에서 기존 AI 연결(키체인) 유지 확인, 4단계 이후 이동.

### ACT1114A09 · AI 동작 묶음 5·6, 장소 쌍 규칙, 규칙 기록 (2026-11-14 밤, 아직 빌드에 없음)

- 따로 만든 작업 공간에서 구현해 메인에 합침(충돌 없음). 번역 다시 생성(실패 0), 구조 점검·import 경계 통과.
- 합친 뒤 메인에서(시뮬레이터 BOKKI-STL, 실기기 확인 없음): `AITaskQueueTests`·`LedgerTests`·`AssistantPhase3Tests`·`AssistantReviewFixTests`·`AssistantRelayTests`·`AssistantCommandEditTests`·`LedgerMessageAccuracyTests`·`LedgerReviewTests`·`MapHomeKakaoProjectionTests`·`TripItemStatusTests`·`TravelMapTests`·`FeatureEngineTests` 929건 통과·실패 0(`build/validation/ACT1114A09/sim-main-1.xcresult`). 로그 끝에 시뮬레이터 종료 경고(Invalid device state) 한 줄이 있으나 시험 결과와 무관.
- 서버 `npm test` 157건 통과(세 번 연속).
- 작업 공간에서: 지정 5개 클래스 134건 통과(첫 실행은 4건 실패 → 단언·예약 칸 고친 뒤 통과).
- 시험하지 못한 경로: 위치·사진·Watch 수집의 되돌리기(켜는 쪽), Watch 보내기 설정 적용, 구글 캘린더 끊기, 새로고침의 실제 실행. 하지 않은 것: 서버 배포, 실기기 전부.

### ACT1114A07·AIP1114A08 · AI 동작 등록부·묶음 1~4와 사진 주소 넣기 (2026-11-14 저녁, 아직 빌드에 없음)

- 동작 묶음은 따로 만든 작업 공간에서 구현해 메인에 합침. `AssistantCommandRunner.swift` 끝에서 충돌 1곳(푸시 코드와 등록부가 같은 자리에 덧붙음) → 양쪽 다 살림. 사진 주소 동작(`setTripItemPhoto`)은 메인에서 더함.
- 합친 뒤 메인에서(시뮬레이터 BOKKI-STL, 실기기 확인 없음): `AITaskQueueTests`·`LedgerTests`·`AssistantPhase3Tests`·`AssistantReviewFixTests`·`AssistantRelayTests`·`AssistantCommandEditTests`·`LedgerMessageAccuracyTests`·`LedgerReviewTests`·`MapHomeKakaoProjectionTests`·`TripItemStatusTests`·`TravelMapTests` 215건 통과·실패 0(`build/validation/ACT1114A07/sim-main-1.xcresult`, 첫 실행에 통과).
- 서버 `npm test` 155건 통과(세 번 연속). 구조 점검·import 경계 통과, 번역 점검 실패 0(긴 문구 3은 기존 것).
- 작업 공간에서의 묶음별 로그는 그 작업 공간의 `build/validation/ACT1114A07/sim-1`~`sim-11.log`(마지막 155건 통과). 디스크가 차서 서명 오류 2회·로그 쓰기 실패 1회가 있었고 재실행으로 통과. 끝난 작업 공간 4곳의 빌드 캐시(`dd`)를 지워 9GB 확보.
- 하지 않은 것: 서버 배포, 실기기에서의 모든 동작(화면 열기 새 대상, 표시 옵션 즉시 반영, 카카오 전환, 탑승 후보, 사진 주소로 받은 사진이 카드에 보이는지).

### PSH1114A06 · 푸시 알림 합침 (2026-11-14 오후, 아직 빌드에 없음)

- 따로 만든 작업 공간에서 구현해 메인에 합침(충돌 없음). 합친 뒤 메인에서: 서버 `npm test` 148건 통과(세 번 연속), 앱 `AssistantRelayTests`·`AssistantPhase3Tests`·`AITaskQueueTests`·`LedgerTests`·`MapHomeKakaoProjectionTests`·`TripItemStatusTests` 116건 통과·실패 0(`build/validation/AIX1114A01/sim-merge-5.xcresult`). 앞선 `sim-merge-4`는 서명 단계의 일시 오류(internal error in Code Signing subsystem)로 빌드 실패 → 같은 명령 재실행으로 통과. 구조 점검 통과, 번역 실패 0.
- 하지 않은 것: 실제 APNs 전달 전부, 실기기 토큰 등록, 푸시 권한 항목이 든 TestFlight 아카이브의 서명.

### AIP1114A05·KMP1114A04·PHS1114A01 · 340 뒤에 합친 것 (2026-11-14 오후, 아직 빌드에 없음)

두 작업은 따로 만든 작업 공간에서 구현해 메인에 합쳤다(충돌 없음). 아래는 합친 뒤 메인에서 다시 돌린 결과다. 시뮬레이터(BOKKI-STL), 실기기 확인 없음.

| 검증 | 결과 |
|---|---|
| 합친 코드 전체 빌드 + `AITaskQueueTests`·`LedgerTests`·`AssistantPhase3Tests`·`AssistantReviewFixTests`·`AssistantRelayTests`·`AssistantCommandEditTests`·`LedgerMessageAccuracyTests`·`MapHomeKakaoProjectionTests`·`MapHomePlaybackContinuityTests`·`MapHomeLiveMapTests`·`TripItemStatusTests`·`TravelMapTests`(`build/validation/AIX1114A01/sim-merge-3.xcresult`) | 293건 통과·실패 0. 앞선 `sim-merge-1`·`-2`는 시험 실행기가 연결 전에 멈춤(시뮬레이터 다시 켠 뒤 통과) |
| PHS1114A01 앱 쪽(`sim-phs-3.xcresult`, `TripItemStatusTests`) | 10건 통과. `sim-phs`·`-2`는 타입 이름을 잘못 써서 빌드 실패 → 고침 |
| 서버 `npm test` | 135건 통과(세 번 연속 확인, 사진 중계 네 출처 시험 포함) |
| 구조 점검·경계 검사·번역 | 통과, 번역 실패 0(AIP의 새 문구 19개 포함해 `generate.py` 실행) |

하지 않은 것: 카카오 지도의 실제 화면(키가 든 기기에서만), 알림·일 줄 화면, 사진 출처의 실제 호출(관광공사 주소·응답 모양 포함), 서버 배포(AIP의 쓰기 권한·대기열, PHS의 사진 중계).

### STV1114A01 · 저장소 시험 실패 원인 (2026-11-14 오후)

- `TaptionStoreV2Tests.testRawEventTableIsPlainSQLAndSurvivesReopen`가 시뮬레이터(BOKKI-STL)에서 계속 죽던 원인: 시험이 쓰는 SQLite에 `json_extract` 함수가 없음(`no such function: json_extract`). 값이 nil인데 강제로 풀어 시험 실행기가 죽었다. 앱 코드는 `json_extract`를 쓰지 않는다(주석에만 있음).
- 고침: 본문 글을 그대로 꺼내 시험에서 JSON으로 풀고, 값이 없어도 죽지 않고 실패로 남게 함. `TaptionStoreV2Tests` 15건 통과·실패 0(`build/validation/AIX1114A01/sim-store-3.xcresult`).

### TFB1114A340 · TestFlight 340 (2026-11-14 오후)

- `bash scripts/testflight/release.sh --yes --request-id TFB1114A340` 종료 코드 0. 기준 커밋 `95780f36`.
- 보고서 `build/validation/TFB1114A340/testflight-report.json`: 빌드 340 처리 상태 `VALID`, `TP Taption Plan 내부 테스트` 그룹 연결 확인, 테스터 노출.
- 처음 들어간 것: KMP1114A03(카카오 지도의 화랑이·말풍선·집), PSN1114A01(여행 계획 판 손잡이), PHX1114A01(여행 카드 사진: 위키 공용 주변 사진·웹 이미지 검색·지도 그림). 서버 `/kakao/image`는 같은 날 배포.
- 업로드·처리·그룹 연결만 확인했다. 설치와 실기기 기능 확인은 하지 않았다.

### PHX1114A01 · 여행 카드 사진 출처 늘리기 (2026-11-14 오후, 340에 들어감)

- 앱 `TripItemStatusTests` 10건 통과·실패 0(`build/validation/AIX1114A01/sim-phx.xcresult`, 공용·웹 사진 고르기 시험 포함), 구조 점검 통과.
- 서버 `npm test` 133건 통과(`/kakao/image`가 https 사진 주소와 출처만 돌려주는지 포함). 서버는 아직 배포하지 않았다.
- 하지 않은 것: 실제 사진이 받아지는지(위키미디어 공용·웹 검색·지도 그림 모두 네트워크가 필요하고 시뮬레이터에서 돌려 보지 않음), 카드에 그려진 모습. 「AI가 사진 주소 넣기」는 아직 구현 전이다.

### PSN1114A01 · 여행 계획 판 손잡이 (2026-11-14 오후, 340에 들어감)

- `TripItemStatusTests`·`TravelMapTests` 26건 통과·실패 0(`build/validation/AIX1114A01/sim-psn.xcresult`), 구조 점검 통과.
- 끌었을 때 떨림이 없어졌는지는 기기에서 봐야 한다(시뮬레이터에서 끌어 보지 않음).

### KMP1114A03 · 카카오 지도의 화랑이·말풍선·집 (2026-11-14 오후, 340에 들어감)

- 앱 Debug 시험 빌드 성공(`build/validation/AIX1114A01/sim-kakao-1.log`), 구조 점검 통과.
- 화면 확인은 하지 않았다: 한 장 그림을 만들어 지도에 얹는 방식이라 그림이 실제로 그려지는지(빈 그림이 아닌지), 자리(발·집 아래쪽)가 맞는지는 대표 기기의 카카오 지도에서 봐야 한다.

### TFB1114A339 · TestFlight 339 (2026-11-14 오후)

- `bash scripts/testflight/release.sh --yes --request-id TFB1114A339` 종료 코드 0. 기준 커밋 `07248431`.
- 보고서 `build/validation/TFB1114A339/testflight-report.json`: 빌드 339 처리 상태 `VALID`, `TP Taption Plan 내부 테스트` 그룹 연결 확인, 테스터 노출.
- 처음 들어간 것: AIX1114A01 P0 일부·P3 앱(규칙 받아 1차 적용, 「AI 규칙」 화면, 맡긴 일 상태 갱신). 새 패키지 `TaptionAssistant`가 든 첫 아카이브다.
- 업로드·처리·그룹 연결만 확인했다. 설치와 실기기 기능 확인은 하지 않았다.

### AIX1114A01 · P0 일부·P3 앱 (2026-11-14 오후, 339에 들어감)

로그는 `build/validation/AIX1114A01/`. 시뮬레이터(BOKKI-STL) 결과이고 실기기 확인은 없다.

| 검증 | 결과 |
|---|---|
| `swift test`(`Packages/TaptionAssistant`) | 5건 통과. 서버와 같은 견본(`server/trip-relay/test/fixtures/rules.json`)으로 규칙 모양 검사가 서버와 일치함을 확인 |
| 앱 Debug 시험 빌드 | `sim-1`은 격리 선언 누락으로 실패 → 고쳐 `sim-2` 성공 |
| `LedgerTests`·`AITaskQueueTests`·`LedgerMessageAccuracyTests`·`LedgerReviewTests`·`AssistantPhase3Tests`·`AssistantRelayTests`·`AssistantReviewFixTests`·`AlgorithmUpgradeTests`(병렬 끔, `sim-3.xcresult`) | 173건 통과·실패 0 |
| 구조 점검·경계 검사·`extract.py`·`check.py`·`generate.py` | 기준선 통과, 경계 통과, 번역 실패 0(새 문구 18개를 12개 언어에 넣음) |

하지 않은 것: 「AI 규칙」 화면을 눈으로 보기, 서버와의 실제 동기화 왕복(기기에서만 됨: 주인 키가 기기 키체인에 있음), AI가 넣은 규칙이 실제 결제 문자·영수증에 적용되는지.

### TFB1114A338 · TestFlight 338 (2026-11-14 오후)

- `bash scripts/testflight/release.sh --yes --request-id TFB1114A338` 종료 코드 0. 기준 커밋 `f932eaee`(계획서 커밋) 직후.
- 보고서 `build/validation/TFB1114A338/testflight-report.json`: 빌드 338 처리 상태 `VALID`, `TP Taption Plan 내부 테스트` 그룹 연결 확인, 테스터 노출.
- 처음 들어간 것: OCF·AIB·RDF·RDX·HSW1114A01, AIC의 한도 문구.
- 업로드·처리·그룹 연결만 확인했다. 설치와 실기기 기능 확인은 하지 않았다.

### AIX1114A01 · 서버 P1~P3 (2026-11-14 오후)

- P1 동작 등록부(`src/actions.js`)·P2 일 목록 DO 이전·P3 규칙 저장소(서버): `npm test` 132건 통과. 규칙 목록 순서가 같은 시각에 넣은 규칙끼리 흔들려 1건이 가끔 실패 → 넣은 순서를 적어 고정하고 여섯 번 연속 통과 확인.
- 배포: 대표 지시 뒤 `wrangler deploy` 두 번(첫 배포는 흔들리는 시험 1건이 실패한 채 나갔고, 고친 뒤 다시 배포). RDX1114A01도 함께 나감.
- 배포된 서버 확인(이 세션의 연결): `get_ai_tasks`가 예전 KV 목록에서 옮겨진 일을 돌려줌. 앞서 하나씩 실패로 끝냈던 지난달 노선 확인 6건이 「처리중」으로 되살아나 있었음(옛 저장 방식의 덮어쓰기) → 6건을 **동시에** 완료 보고해 모두 반영된 것을 다시 읽어 확인.
- 하지 않은 것: 앱이 새 서버에서 일 목록·명령을 평소처럼 받는지 기기 확인, 규칙 도구의 배포 후 왕복(이 세션의 도구 목록이 옛것이라 `put_rules`를 부르지 못함), 미룬 두 가지(가져가기·완료의 쓰기 권한, 대기열 넘침 거절).

### HSW1114A01 · 집안일 기준 높임 (2026-11-14 낮, 338에 들어감)

- `AlgorithmUpgradeTests`·`FeatureEngineTests` 737건 통과·실패 0(`build/validation/OCB1114A01/sim-22.xcresult`), 구조 점검 통과. 앞선 `sim-21`은 옛 기준(표본 서너 개로 집안일)을 확인하던 시험 2개가 실패 → 새 기준에 맞게 고치고, 표본 네 개로는 집안일이 아니라는 단언을 더함.
- 숫자는 대표의 실제 기록으로 맞춘 것이 아니다. 기기에서 어느 시간이 잘못 잡혔는지는 확인하지 못했다.

### RDX1114A01 · 337의 결함과 영수증 처리 (2026-11-14 낮)

- 대표 신고 「영수증 OCR됐는데 가계부에 안 들어감」: AI 목록을 읽어 보니 영수증 5건이 올라와 기다리고 있었고(337의 자동 확인이 올림) 가져간 AI가 없었다. 이 세션이 연결로 처리: 식당 영수증 67,700원을 11월 13일 18:43 식비로 넣음(`add_expense` 접수, 앱 적용은 확인 못 함), 같은 영수증의 다른 사진·이미 문자로 들어간 진료비·약국 건은 새로 넣지 않음, 단축어 화면 그림은 결제 아님으로 끝냄.
- 같은 목록에서 337의 결함 확인: 10월 15일~11월 2일 지하철 구간의 노선 확인 20건이 한꺼번에 올라와 있었음. 20건을 실패로 정리.
- 고침(RDX1114A01): 앱 `LedgerTests` 32건 통과·실패 0(`build/validation/OCB1114A01/sim-20.xcresult`, 앞선 `sim-19`는 격리 선언 누락으로 빌드 실패), 서버 `npm test` 117건 통과. 서버는 아직 배포하지 않았고 앱은 빌드에 없다.

### AIB1114A01 · 337 뒤에 넣은 것 2 (2026-11-14 낮, 338에 들어감)

- AIB1114A01(AI가 검토를 끝낸 영수증 사진에 「AI」 표시)·RDF1114A01(이름표가 근거·교통 지출의 버스 번호를 씀): `LedgerTests`·`AITaskQueueTests`·`AssistantPhase3Tests` 72건 통과·실패 0(`build/validation/OCB1114A01/sim-18.xcresult`), 구조 점검 통과. 앞선 `sim-17`은 같은 일 id가 두 번 오면 사진이 두 번 적히는 결함으로 1건 실패 → 고쳐 통과.
- 화면·기기 확인은 없다. 대표 기기에서 어제 버스가 「?」였던 원인은 코드로 본 것이다(이름표는 구간별 노선 조회 결과만 보고, AI가 고친 것은 가계부 제목).

### TFB1114A337 · TestFlight 337 (2026-11-14 낮)

- `bash scripts/testflight/release.sh --yes --request-id TFB1114A337` 종료 코드 0. 기준 커밋 `41f53ca5`.
- 보고서 `build/validation/TFB1114A337/testflight-report.json`: 빌드 337 처리 상태 `VALID`, `TP Taption Plan 내부 테스트` 그룹 연결 확인, 테스터 노출.
- 처음 들어간 것: RDQ1114A01(노선 「?」·고르기·AI 검토), RPO1114A01(앨범 영수증 자동 확인 늘 켜짐). 서버(`line` 받기)는 같은 날 배포.
- 업로드·처리·그룹 연결만 확인했다. 설치와 실기기 기능 확인은 하지 않았다.

### RDQ1114A01 · 336 뒤에 넣은 것 (2026-11-14 낮, 337에 들어감)

RDQ1114A01(노선 「?」·고르기·AI 검토)·RPO1114A01(앨범 영수증 자동 확인 스위치 없앰). 로그는 `build/validation/OCB1114A01/sim-15.*`. 시뮬레이터(BOKKI-STL) 결과이고 실기기 확인은 없다.

| 검증 | 결과 |
|---|---|
| `LedgerTests`·`AssistantPhase3Tests`·`AssistantCommandEditTests`·`AssistantRelayTests`·`TodoPanelTests`(병렬 끔, `sim-15.xcresult`, 앱 Debug 시험 빌드 포함) | 101건 통과·실패 0. 앞선 `sim-14`는 타입 이름 오타로 빌드 실패 → 고쳐 통과 |
| 구조 점검·`extract.py`·`check.py`·`generate.py` | 기준선 통과, 번역 실패 0(새 문구 1개를 12개 언어에 넣음) |
| 서버 `npm test` | 116건 통과(`setTravelMode`의 `line` 받기·21자 거절 포함) |
| 서버 배포 | 대표 지시 뒤 `wrangler deploy` 완료 |

하지 않은 것: 「?」 이름표와 고르기 창의 화면 확인, AI가 실제로 물어보는지, 스위치 없이 영수증 사진이 올라오는지(기기).

### TFB1114A336 · TestFlight 336 (2026-11-14 오전)

- `bash scripts/testflight/release.sh --yes --request-id TFB1114A336` 종료 코드 0. 기준 커밋은 언어 팩 재생성 커밋(5f0f4c63 다음).
- 보고서 `build/validation/TFB1114A336/testflight-report.json`: 빌드 336 처리 상태 `VALID`, `TP Taption Plan 내부 테스트` 그룹 연결 확인, 테스터 노출.
- 처음 들어간 것: OCB·KRT·AIC·AIK·AID·INY·RDL·AIW·TFM·AIU·GPV·AIH1114A01.
- 서버(AIS·AIM·AIU·AIH)는 같은 날 `wrangler deploy` 완료.
- 업로드·처리·그룹 연결만 확인했다. 설치와 실기기 기능 확인은 하지 않았다. 「앨범 영수증 자동 확인」 스위치는 336에 그대로 있다(꺼짐 기본).

### OCB1114A01 · 335 뒤에 넣은 것 (2026-11-14 오전, 336에 들어감)

OCB1114A01·KRT1114A01·AIC1114A01·AIK1114A01·AID1114A01·AIS1114A01. 로그는 `build/validation/OCB1114A01/`. 시뮬레이터(BOKKI-STL) 결과이고 실기기 확인은 없다.

| 검증 | 결과 |
|---|---|
| `LedgerTests`·`TodoPanelTests`·`AssistantRelayTests`·`AssistantReviewFixTests`·`AssistantPhase3Tests`·`AssistantCommandEditTests`(병렬 끔, `sim-5.xcresult`, 앱 Debug 시험 빌드 포함) | 129건 통과·실패 0 |
| 앞선 실행 | `sim-1`은 빌드 뒤 시험 실행기가 멈춰 끝냄(시뮬레이터 다시 켬). `sim-3`·`sim-4`는 `testScopedSetupTextNeverCarriesTheMasterKey` 1건 실패 — 맡긴 일 규칙의 `POST /command`가 읽기 전용 키 안내에도 들어감 → 쓰기 키 안내에만 넣도록 고친 뒤 통과 |
| 구조 점검·`extract.py`·`check.py` | 기준선 통과, 번역 실패 0(긴 문구 3, 새 문구 없음) |
| 서버 `npm test` | 114건 통과 |
| 서버 배포(AIS1114A01) | `wrangler deploy` 완료. 배포된 연결 안내문을 읽는 확인은 인증이 필요해 하지 않음(401) |

INY1114A01(「넣지 않음」 글 거르기): `LedgerTests`·`LedgerMessageAccuracyTests`·`LedgerReviewTests`·`AssistantPhase3Tests` 91건 통과·실패 0(`sim-6.xcresult`), 구조 점검 통과. 대표 기기에서 남아 있던 원인은 재현하지 못했고 추정(예전 빌드에서 정한 글)으로 고쳤다.

RDL1114A01·AIW1114A01·AIM1114A01: `LedgerTests`·`TodoPanelTests`·`AssistantRelayTests`·`AssistantPhase3Tests`·`AssistantCommandEditTests` 101건 통과·실패 0(`sim-8.xcresult`), 구조 점검 통과(이름표 코드를 작은 파일로 옮긴 뒤), 번역 실패 0. 서버 `npm test` 115건 통과(두 연결이 같은 일을 받지 않음·30분 뒤 넘겨받기 포함), `wrangler deploy` 완료. 이름표·연결 뒤 대화 열기는 화면·기기 확인 없음(시뮬레이터에 버스·지하철 기록이 없음).

TFM1114A01(여행 카드 누르면 아래 단추 바로 바뀜): 앱 Debug 시험 빌드 성공, `TravelMapTests` 16건 통과·실패 0(`sim-10.xcresult`), 구조 점검 통과. 누르는 동작은 화면·기기에서 확인하지 않았다.

AIU1114A01(끝난 일 재업로드 방지): `AITaskQueueTests`·`LedgerTests`·`AssistantPhase3Tests` 72건 통과·실패 0(`sim-11.xcresult`), 서버 `npm test` 116건 통과(지운 끝난 일의 id를 다시 올려도 되살아나지 않음). 서버 배포는 하지 않았다(권한 검사에 막힘, 대표 지시 대기). 대표 기기에서 실제로 이 경로였는지는 확인하지 못했다.

GPV1114A01·AIH1114A01: `GPXTrackExportTests`·`LedgerTests`·`AssistantCommandEditTests`·`AssistantRelayTests` 68건 통과·실패 0(`sim-13.xcresult`, 미리보기·기간 계산 시험 포함), 구조 점검 통과, 번역 실패 0(새 문구 없음). 서버 `npm test` 116건 통과(안내문 문구를 고친 직후 1건 실패 → 문장 부호를 바로잡아 통과). 서버는 배포하지 않았다. GPS 미리보기 화면은 시뮬레이터·기기에서 보지 않았다.

하지 않은 것: 화면 확인(「OCR」 표시, 스위치와 「연결 끊기」 간격, AI 탭 단추), 기기에서 Claude 앱이 채워진 대화로 열리는지, AI가 실제로 10분 예약을 만드는지.

### TFB1114A335 · TestFlight 335 (2026-11-14 아침)

- `bash scripts/testflight/release.sh --yes --request-id TFB1114A335` 종료 코드 0. 기준 커밋 `808995f5`.
- 보고서 `build/validation/TFB1114A335/testflight-report.json`: 빌드 335 처리 상태 `VALID`, `TP Taption Plan 내부 테스트` 그룹 연결 확인, 테스터 1명 노출.
- 334 뒤 변경(INB1114A01·DUP1114A01·AIG1114A01, 12개 언어 팩 재생성)이 들어간 첫 빌드다.
- 업로드·처리·그룹 연결만 확인했다. 설치와 실기기 기능 확인은 하지 않았다.

### INB1114A01 · 334 뒤에 넣은 것 (2026-11-14 새벽, 335에 들어감)

로그는 `build/validation/TFB1114A334/sim-next-*.log`. 시뮬레이터(BOKKI-STL) 결과이고 실기기 확인은 없다.

| 검증 | 결과 |
|---|---|
| `LedgerTests`·`TodoPanelTests`·`AssistantPhase3Tests`(병렬 끔, `sim-next-2.xcresult`, 앱 Debug 시험 빌드는 `sim-next-1.log`) | 67건 통과·실패 0. 첫 실행(`sim-next-1`)은 빌드는 됐으나 시험 실행기가 연결 전에 멈춰 0건 → 시뮬레이터를 다시 켜고 같은 빌드로 다시 실행 |
| `python3 scripts/l10n/check.py`, `generate.py` | 실패 0(긴 문구 3), 언어 팩 다시 생성(334 때 빠졌던 문구 포함) |
| 구조 지표 기준선 | 통과 |
| 시뮬레이터 화면(`widget-2.png`) | 탭 「지출·확인·일정·메모·내역·AI」가 잘리지 않고 한 줄에 들어감. 「내역」·「AI」 탭 안은 눌러 보지 않음 |

- INB1114A01: 「내역」(받은 결제 문자·알림, 받은 날 = 고른 날)과 「AI」(그날 맡긴 일 + 그날 AI가 한 일) 나눔. 날짜 거르기 단위 시험 통과.
- DUP1114A01: 앨범 영수증이 가계부의 같은 결제(금액·시각 10분·가게 이름)와 맞으면 그 기록 번호를 AI에게 넘김. 맞추기 단위 시험 통과, 실제 사진으로는 확인하지 않음.
- AIG1114A01: 「AI에게 요청하기」. 여는 AI 고르기 단위 시험 통과. 334 실행 파일에는 없음을 확인(문자열 검색). Claude 앱이 실제로 열리는지는 기기에서만 확인 가능.

### TFB1114A334 · 334에 넣은 것 (2026-11-14 새벽)

로그·결과는 `build/validation/TFB1114A334/`. 모두 시뮬레이터(BOKKI-STL) 결과이고 실기기 확인은 없다(아이폰 11 Pro 잠금은 다른 세션이 쥐고 있음).

| 검증 | 결과 |
|---|---|
| 전체 단위 시험(`sim-all.xcresult`, 아래 변경 전 코드) | 2,788건: 통과 2,761·건너뜀 25·**실패 2**(`TaptionStoreV2Tests`의 `testRawEventsAreImmutable…`·`testRawEventTableIsPlainSQLAndSurvivesReopen`, 실행 중 죽음) |
| 변경 뒤 `LedgerTests`·`TodoPanelTests`·`AssistantPhase3Tests`·`TaptionStoreV2Tests`(병렬 끔, `sim-fix-3.xcresult`, 앱 Debug 시험 빌드 포함) | 새 시험 포함 통과, **실패 1**: `testRawEventTableIsPlainSQLAndSurvivesReopen`이 세 번 모두 `SQLitePlanRepositoryTests.swift:176`에서 nil로 죽음(읽기 전용으로 다시 연 연결에서 행을 못 읽음). 저장소 코드는 11/11 뒤로 바뀌지 않았고 오늘 변경과 겹치는 파일 없음. 원인 미확인, 고치지 않음 |
| `python3 scripts/l10n/check.py` | 실패 0(긴 문구 3) |
| 구조 지표 기준선 | 통과 |
| 시뮬레이터 화면(`widget-1.png`) | 할 일 판이 왼쪽 맨 위, 탭 「지출·확인·일정·메모·AI」, 첫 탭은 지출 한 줄, 찾기·여행 단추는 오른쪽 세로, 날짜 배지와 겹치지 않음 |

- TDW1114A01·TDC1114A01: 판을 늘 위에, 첫 탭 「지출」(한 줄), 예전 「전체」·「지출」 탭과 왼쪽 아래 단추 없앰, 판 밖을 누르면 「지출」로 접힘. 밖 누르기·탭 바꾸기는 손으로 눌러 보지 않음.
- AIN1114A01: 「보낸 연결」에 OAuth 대신 AI 앱 이름. 단위 시험 통과, 화면은 보지 않음(시뮬레이터에 연결 없음).
- RPA1114A01: 앨범 영수증 자동 확인. 판정·켜기·영수증 날짜(어제 결제·오늘 촬영 → 어제) 단위 시험 통과. 사진 접근·글자 읽기·AI 목록 도착은 기기에서만 확인 가능, 하지 않음.
- SGI1114A01: 자동화 안내 그림 2장을 낱말 8줄이 보이게 합성(실제 캡처 아님). 안내 화면에서 보지 않음.
- AIT1114A01: 서버 안내문에 10분 규칙이 이미 있어 바꾸지 않음. AIR1114A01(동시 완료 보고가 덮어씀)은 원인만 확인, 서버는 그대로.
- TestFlight 334(`testflight-report.json`): 처리 상태 VALID, 내부 그룹 연결 확인, 테스터 1명 노출. 대표 기기 설치·화면 확인은 아직 없음. 새 문구의 12개 언어 번역은 생성 단계를 돌리지 않아 334에서는 영어로 보임.
- AI 일 10건 처리: 의원 2건 분류 고침, 약국 1건 그대로, 지역카드 충전 삭제 명령은 `no_record`(이미 지워짐), 결제 실패 3,500원 삭제 명령은 권한 검사에 막혀 못 보냄, 규칙 요청 5건은 판단만 남김.

### WSN1112A03 · 잠든 손목을 집안일로 보던 묶음 판정 (2026-11-12)

원인: 아이폰 18 실기(2026-11-11 02:29)에서 수면 중 「집안일」 8분. 묶음 해석기가 창 판정의 걸음·손동작 비율이 25% 이상이면 묶음 전체 가속도 변동이 0.001g여도 움직인 것으로 봄. 고친 것: 변동 값이 있고 `stillStandardDeviationG`(0.01g) 미만이면 「움직임 적음」(`WatchAmbientChunkInterpreter.swift`). 변동 값이 없는 묶음은 예전대로. 로그: `build/validation/WSN1112A03/`.

| 검증 | 결과 |
|---|---|
| `Packages/TaptionWatchSync` `swift test` | 49건 통과(`pkg-watchsync.log`). 새 2건: 변동 0.001g+걸음 창 65% → still, 변동 값 없으면 창 판정 따름 |
| 아이폰 11 Pro `FeatureEngineTests`·`SensorDayStoreTests`·`WatchSensorQueryPlanTests`·`AppleWatchNapPolicyTests`(앱 Debug 시험 빌드 포함) | 825건 중 통과 824·실패 1(`iphone11-r1.log`). 실패는 `testImmediateSensorAnalysisKeepsEveryPendingDay`(이 파일에 이미 적힌 아이폰 11 시간 의존 실패, 이번 변경과 무관한 파일) |

한계: 0.01g는 실기 사례 하나(0.001g)와 예전 기준(가만히 앉아도 0.018g 초과)으로 정한 값. Watch 앱 단독 빌드는 따로 돌리지 않음(바뀐 패키지는 iPhone·Watch 공용, iPhone 시험 빌드로만 컴파일 확인). 이미 저장된 02:29 기록이 다시 계산돼 사라지는지는 실기에서 미확인.

### WSN1112A01 · Apple Watch 센서 기록 점검과 행동 구분 고도화 (2026-11-12)

로그·사본: `build/validation/WSN1112A01/`. 커밋 전.

**센서별 수집 현황(코드 확인)**

| 센서 | 평상시(운동 세션 밖) | 운동 세션 중 | iPhone까지 가는 것 | 판정에 쓰는 곳 |
| --- | --- | --- | --- | --- |
| Watch 가속도 | `CMSensorRecorder` 50Hz → 12.5Hz, 2.56초 창(1.28초 간격), 10분 요약 | deviceMotion 25Hz, 30초 요약 | 요약 + 보관 표본(평상시 5초에 1개, 운동 5Hz). 50Hz 원본은 안 감 | 집 안 활동·정지 문맥·식사 근거·확인 질문. 평상시 라벨은 `ActivityClassifier` 입력이 아님 |
| Watch 자이로·중력·자세 | 없음 | 25Hz | 요약의 평균·최댓값·마지막 값 | Watch 창 판정(양치·타이핑·자전거). iPhone은 최댓값만 |
| Watch 기압·상대고도 | 없음 | 있음(주기는 시스템) | 요약의 마지막 값 | 계단·엘리베이터 |
| Watch 걸음·거리·층수 | 없음 | `CMPedometer` 누적(케이던스는 안 읽음) | 요약 | 걷기·달리기, 하루 걸음 합 |
| Watch GPS | 없음 | 5m마다 | 요약 경로점 | 속도 판정·경로 |
| Watch 심박 | 직접 안 읽음(HealthKit 동기화로만 옴, iPhone이 1시간 묶음으로 받음) | builder 값, 30초 요약 | 최신·평균·최대 | Watch 「운동」 규칙(평균 105 이상)뿐. 최대 심박은 안 씀 |
| Watch HealthKit 스냅샷(수면 단계·에너지·서 있는 시간) | 1·5·15분(앱이 살아 있을 때만) | 같음 | 스냅샷 | 수면만. 에너지·서 있는 시간은 저장만 |
| iPhone 위치·Core Motion·deviceMotion·기압·걸음(케이던스)·Wi-Fi·화면·배터리 | 수집함 | — | `readings` 표 | 행동·이동·수면 판정 전반 |

- 빠진 것: 평상시 Watch 자이로·기압·걸음·심박 직접 수집, 소음(dB)·손목 온도·SpO2·HRV·수중 깊이, Watch 걸음 케이던스. 수집만 하고 안 쓰는 것: 중력·자세 마지막 값, 자이로 평균, 최대 심박, 활동 에너지, Watch 기압.
- 끊길 수 있는 조건: 가속도 기록은 12시간마다 다시 걸어야 하고(앱이 12시간 넘게 안 돌면 끊김), 3일 안에 읽지 못하면 사라짐, 한 번에 3시간 분량만 읽음(이어 읽기는 화면이 켜져 있을 때만), 백그라운드 새로 고침은 30분 요청이지만 보장 없음·25초 예산, 표본 사이 5초 넘는 틈은 묶음을 끊음, 보낼 것 4,096개·64MB.
- 원본·출처 보존: `raw_events`(`watch-summary`·`watch-acceleration`, `source-device:appleWatch`, `transport:WatchConnectivity`, `derived:downsampled-accelerometer-v1`)로 남음. Watch 창 특징값 자체는 Watch 밖으로 나오지 않음.

**실제 기기 자료**

- 아이폰 11 Pro(읽기만, `iphone11/`): **Watch 자료 없음.** 앱 컨테이너에 `taption-store.sqlite` 없음(시험이 남긴 잠금 파일만), 앱 그룹에도 없음. 진단 묶음 6개는 모두 2026-11-01 것이고 Watch 요약·가속도 수신 0건. 원본 내보내기 폴더 없음.
- 대신 2026-11-10 아이폰 18 사본(`build/validation/MOV1110A01/device`, 빌드 305·306)을 다시 읽음(`watch-log-stats-iphone18-1110.txt`): 요약 수신 259건(모두 `transferUserInfo`), 요약당 표본 중앙 7,505개(10분 × 12.5Hz = 7,500), 꽉 찬 묶음 88%·절반 미만 8%. 하루를 덮은 비율 11-05 40%·11-06 55%·11-07 60%·11-08 8%·11-09 41%·11-10 26%(22:40까지). 측정 뒤 도착까지 중앙 76시간·최대 85시간(96건) — WCH1106A02(묶음 번호 넘침으로 요약이 멈춤)를 고친 뒤 밀린 것을 한꺼번에 받은 구간이라 평소 값으로 볼 수 없음. 실시간 응답 실패 106건.
- 같은 사본의 기록에서 확인한 결함: Watch 「집안일」 기록 하나가 103.8시간(11-06~11-10)을 덮고 근거에 「저진동」·「달리기 범위」·「가속도 변동 0.00g」이 함께 있음. 그 기록이 잠긴 채로 HealthKit 수면 기록(4.7시간)의 분류를 「집안일」로 바꿔 놓음.

**고친 것**

1. `AppleWatchSensorActivityEngine`: 평상시 묶음마다 판정(`WatchAmbientChunkInterpreter`: 걸음 창·손동작 창 비율과 가속도 변동 0.04g, 예전 0.018g·저크 기준은 앉아 있어도 넘음). 걷기 위주·조용한 묶음은 기록을 만들지 않음. 같은 행동이 90초 안에 이어질 때만 앞 기록을 늘림. 기록 ID는 묶음마다(세션 ID는 `sensorChunkID`). 예전 세션 통짜 기록은 손으로 고친 것이 아니면 다음 요약 때 지움. 근거에 값(「가속도 변동 0.080g」「걸음 창 20%」「손동작 창 50%」)을 남기고 묶음끼리 합치지 않음.
2. `ActivityClassificationLockEngine`: HealthKit 수면 기록은 사용자가 고친 것이 아닌 잠긴 분류를 물려받지 않음(이미 「집안일」이 된 수면도 다음 갱신에 돌아옴).
3. `WatchBehaviorClassifier` watch-har-v3: 창 특징에 주기 세기(`periodicityStrength`, 선택 필드라 옛 기록도 읽힘). 손목 진동만으로 걷기·달리기라 하려면 주기 세기 0.45 이상, 달리기는 몸 가속 0.15g 이상. 주기 없는 손 움직임은 「불규칙 손목 움직임」 근거로 남김(행동은 정하지 않음).
4. `WatchBehaviorStabilizer`: 「새 점수가 지금 + 0.08보다 낮으면 유지」만 있어 걷기(0.79)가 한 번 나오면 정지(0.55)로 못 돌아가던 것을, 같은 새 행동이 두 창 이어지면 바꾸게 함. 평상시 누적기와 운동 세션 양쪽.
5. `WatchActivityRawReplayEngine`: 평상시 보관 표본(5초에 1개)으로는 2.56초 창이 서지 않는데도 묶음 통계로 다시 판정해 Watch 결과를 덮던 것을, 창이 없으면 Watch 결과를 그대로 두게 함.
6. 확인 질문이 걸린 동안 그 세션의 Watch 기록을 모두 지우던 것을 그 묶음과 겹치는 기록만 지우게 함.

**시험**

| 무엇 | 결과 |
| --- | --- |
| 패키지 `TaptionWatchSync` `swift test` | 47건 통과·실패 0(새 `WatchBehaviorRulesV3Tests` 14건: 합성 걷기, 불규칙 손동작 200창 중 걷기·달리기 20 이하, 약한 진동은 달리기 아님, 안정화, 묶음 해석, 옛 형식 읽기) |
| 아이폰 11 Pro(iOS 27.2) `FeatureEngineTests`·`SensorDayStoreTests`·`WatchSensorQueryPlanTests`·`AppleWatchNapPolicyTests` | 822건 중 통과 821·실패 1·건너뜀 0(`iphone11-r4.xcresult`). 실패는 `testImmediateSensorAnalysisKeepsEveryPendingDay`(이 파일에 이미 적힌 아이폰 11 시간 의존 실패, 이번 변경과 무관한 경로). 새 시험 4건 통과: 며칠 세션이 기록 하나가 되지 않음, 예전 통짜 기록 정리·손으로 고친 것 보존, 수면이 잠긴 집안일을 물려받지 않음, 드문 표본 재생이 Watch 판정을 덮지 않음 |
| 앞선 실행 | r1 시험 코드 컴파일 오류(인자 빠짐), r3 2건 실패(위 1건 + 기록 ID 방식이 바뀌어 낡은 `testOutOfOrderSameSequenceWatchRevisionDoesNotReplaceNewerState`, 시험을 `sensorChunkID`로 찾게 고침) |
| iPhone 앱 Debug 빌드 | 위 기기 시험 빌드로 확인 |
| Watch Debug 빌드(`generic/platform=watchOS`, 서명 없음) | BUILD SUCCEEDED(`watch-debug-build.log`, 같은 작업 트리의 WUI1112A01 화면 변경 포함) |
| 구조 점검 `architecture-metrics.py --check` | 통과 |

**하지 않은 것·한계**

- 실제 Watch 원본으로 새 규칙을 재생해 보지 못함. 임계값(주기 0.45, 달리기 0.15g, 변동 0.04g)은 합성 신호와 11-10 사본의 결과 기록으로만 정함. 새 Watch 빌드가 대표 Watch에 깔린 뒤 실제 기록 확인 필요.
- Watch는 설치·실행하지 않음(빌드만). TestFlight 올리지 않음.
- 예전 Watch 빌드가 보낸 묶음은 판정이 한 행동에 붙들린 채라, 걷기로 붙들린 묶음은 집 안 활동 기록이 안 만들어질 수 있음.
- 평상시 Watch 라벨을 iPhone 행동 엔진(`ActivityClassifier`·공백 추정) 입력으로 잇는 일, Watch 라벨 이름(eating·showering·housework)을 분류표(meal·shower·chores)와 맞추는 일은 하지 않음(제안).
- 따로 본 것: HealthKit 수면 기록의 근거에 출처 기기 이름이 그대로 들어감(`AppleHealthService.sleepActuals`). 원본 내보내기에 실려 나가므로 가리는 것이 좋음(이번에 고치지 않음).

### WUI1112A01 · Watch 페이스·위젯 UI 개편, Watch 앱 화면·성능 (2026-11-12)

- 대표 지시: 「애플워치 페이스 및 위젯 등 UI 최대 수정, 앱 기능 개선 및 성능 개선, 우리 앱에 맞게」.
- 위젯: 「BOKKI 오늘」(kind 그대로) — 모서리 자리 추가, 원형은 고양이를 기록 비율 고리가 감쌈, 「몇 분째」를 시스템 실시간 글자로(5분 격자로 늙던 것 해소), 다음 일정이 없으면 오늘 기록 시간. 새 위젯 「BOKKI 다음 일정」(사각·원형·모서리·한 줄, 남은 시간 실시간, 시작 1시간 전부터 고리)·「BOKKI 하루」(사각: 긴 분류 3개, 원형: 24시간 고리+기록 시간). 스마트 스택 relevance(확인 요청 90 > 수집 문제 80 > 15분 안 일정 70 > 1시간 안 40 > 활동 있음 10). 타임라인 5분 격자 13개 → 15분 격자+일정 시작·끝·확인 만료·자정 경계.
- 앱: 세로 넘김 4쪽 — 지금(고양이 자세·대분류 색 바탕·실시간 경과·다음 일정), 오늘(분류 고리·기록 비율·일정 완료 수·분류 5개), 일정(진행 중+남은 일정 6개, 읽기만), 상태(알림·수집·전송·최근 측정·지금 보내기, 고정밀 수집 중 심박·거리·표본 수). 확인할 활동이 있으면 맨 앞 쪽, 「맞아요」 더블 탭·확인 햅틱. 설정·일정 편집은 늘리지 않음.
- 성능: 첫 화면이 `WatchWorkoutManager`를 지켜보지 않음(실패 알림 껍데기와 상태 쪽만), 쪽은 값만 받아 `.equatable()`, 30초 주기 → 분 경계, 일정 정렬은 한 번. 위젯·앱의 저장값 JSON 풀기는 같은 바이트면 재사용(`TaptionWatchDecodeCache`).
- 단위 시험: `Packages/TaptionWatchSync` `swift test` 47건 통과(새 `WatchFacePolicyTests` 10건: 고양이 그림 이름·색·일정 목록·다가옴 비율·하루 고리·시간 글자·타임라인 경계·자정·relevance 순서·같은 바이트 한 번 풀기). `build/validation/WUI1112A01/package-test-3.log`.
- 빌드: Watch 앱+Watch 위젯 Debug(`generic/platform=watchOS`, 서명 없음) 성공 `watch-build-3.log`(첫 빌드는 위젯 바탕 지정 문법 오류 3건으로 실패 `watch-build-1.log`, 고친 뒤 성공). iPhone 앱 Debug(`generic/platform=iOS`, 서명 없음) 성공 `ios-build-1.log`.
- 12개 언어: 새 문구 9개 번역 추가, `check.py` 실패 0(긴 문구 3은 기존 지명). 기존 문구 재사용: 「이동|Movement」「일정|Schedule」.
- 구조 점검: 내 변경분 증가 없음(`@unchecked Sendable` 1 증가를 `OSAllocatedUnfairLock`으로 없앰). `force_try 0 → 1`은 다른 세션 시험 파일(`architecture-check.log`).
- 확인 못 한 것: 화면. 이 Mac에 watchOS 시뮬레이터 런타임이 없어 페이스·스마트 스택·앱 4쪽을 눈으로 보지 못함(빌드만). 실제 Watch 설치·기기 시험 없음. 작은 Watch(40mm)에서 글자 잘림, 모서리 자리의 고양이 크기, 실시간 시간 글자의 언어별 모양(「1시간 20분」「12분 후」)은 실제 Watch에서 확인 필요. 다시 그리는 횟수·배터리는 재지 않음(구조만 바꿈).

### PBD1111A01 · 장소도감 지도 아래 설명 (2026-11-11)

- 원인: 도감 항목에 설명 자료가 없고 `inlineMap`은 지도와 「큰 지도에서 보기」만 그렸다.
- 고침: 장소 id별 한·영 설명 777건(`scripts/place-book/descriptions.json` → `descriptions.py` → `MapHomePlaceBookDescriptions.swift`)을 `MapHomePlaceBookEntry.summary`로 읽어 지도 아래(`taptionFixed` 14pt, `tpSecondary`)에 그림, 비어 있으면 그리지 않음. 12개 언어는 `extract.py`(새 키 777) → 번역 → `check.py` → `generate.py`. 설명은 일반적으로 확실한 사실만 쓰도록 했고 AI가 작성·번역했다(사람 검수 없음, LNG1104A01과 같은 제한). 고유 이름 점검 때문에 「춘향전」 문장은 5개 언어에 「(Chunhyang)」을 붙였다.
- 단위 시험: 시뮬레이터 `InkWashThemeTests` 통과, 새 `testPlaceBookDescriptionsCoverEveryPlace`(모든 장소에 한·영 설명·영어 중복 없음·없는 id는 빈 글·서울 항목 전부 summary 있음) 통과(`build/validation/PBD1111A01/app-tests.log`).
- `check.py`: 실패 0(긴 문구 3은 기존과 같은 고유 이름). 번역 숫자 대조로 줄 어긋남 없음을 확인(불일치는 5·18, 1100 같은 표기 차이).
- 구조 지표: `architecture-metrics.py --check` 통과. 새 파일 pbxproj 4줄.
- 앱 Debug 빌드(generic iOS) 성공(`build/validation/PBD1111A01/app-build.log`).
- 메인 합치기(2026-11-11): `test.md`·`source.json` 충돌만 정리(source.json은 다시 뽑음, check 실패 0). 아이폰 11 실기기 `InkWashThemeTests`·`AssistantRelayTests`·`LedgerTests` 95건(통과 93, 건너뜀 2, 실패 0, `build/validation/PBD1111A01/iphone11-merge.xcresult`).
- 한계: 화면은 기기에서 직접 보지 않음. `UIText.xcstrings`는 생성물이라 키 순서 때문에 diff가 크지만 키는 777개 늘었을 뿐 빠진 것 없음.

### REV1111A03·SPD1111A01·LED1111A04 · 세 번째 리뷰 10건, 하루 지출 카운터, 하루 요약·카드·표 내보내기 (2026-11-11)

- 리뷰 10건 고침: (1) 같은 메모의 가계부 맞추기를 차례로(빨리 두 번 고쳐도 기록 하나) (2) 글꼴은 메뉴를 닫을 때 화면을 다시 만들어 적용(고르는 즉시 앱이 처음으로 돌아가던 것) (3) 가계부 창 호스트를 지도 앞 층에 늘 둠 (4) 금액 규칙: 번호·비번·코드 등은 숫자 바로 앞일 때만, 「주문」·「버스」 뒤 둥근 값은 금액, 10원 단위 허용 (5) 앱 되돌리기·다시 실행 뒤 바뀐 메모와 가계부를 맞춤 (6) 앱을 열 때 올해 집 레벨을 오늘 날짜로(성장 화면도 같은 값) (7) 메모 저장이 된 뒤에만 가계부를 맞춤 (8) 「메모로만」은 저장 성공 뒤 반영 (9) 시험 앱에 장부를 넣어 모델 경로를 시험(빨리 두 번 고치기·지우기) (10) 쓰지 않는 `dayLevels` 칸 삭제(옛 저장본 읽기는 그대로).
- 첫 실행(리뷰 수정 묶음): 아이폰 11 307건 실패 0, Release 빌드 성공(`build/validation/REV1111A03`).
- SPD1111A01 하루 지출 카운터·LED1111A04 하루 요약 지출 칸·하루 카드 「지출」·표(CSV) 내보내기: 아이폰 11 `LedgerTests` 등 338건 실패 0(`build/validation/SPD1111A01/iphone11-3.xcresult`). 중간에 컴파일 오류 2건(메인 액터·인자 순서) 고침. 언어 팩 `check.py` 실패 0, 구조 지표 통과. 화면·실제 엑셀 열기는 기기에서 보지 않았다.

### REV1111A02·HOM1111A01 · 두 번째 리뷰 10건, Release 글꼴 뿌리, 집 날마다 레벨업 (2026-11-11)

- 리뷰 10건 고침: (1) 메모 더하기·고치기·지우기 모든 길(지도 편집·메모 상세·목표·메모 입력·AI·AI 되돌리기)이 `AppModel.syncMemoLedger`를 지나 가계부와 맞춤 (2) 통화 표시 없는 숫자는 100으로 나눠떨어지고 7자리 이하일 때만, 번호·비번·코드·계좌·버스 같은 낱말이 있으면 안 봄 (3) 미확인 정리 창의 「›」는 창이 다 닫힌 뒤 연다 (4) 가계부 창 호스트를 늘 있는 하단 막대로 (5) 「메모로만」은 저장할 때만 반영 (6) 고르는 사이 바뀐 클립은 빼고 알림 (7) 통화 정규식 하나를 글자 상수로 (8) 단축어 다시 알림을 첫 화면 뒤 `.task`로 (9) 미확인 요청·분류 목록을 한 곳에서 (10) 지도 화면은 장부를 직접 지켜보지 않고, 이어진 메모 id가 실제로 바뀔 때만 받음.
- 같이 찾음(FNT1111A01 원인): 글꼴 선택을 더할 때 `TaptionFontRoot`가 Debug 분기에만 들어가 Release(TestFlight)는 글꼴을 바꿔도 다시 그려지지 않는 화면이 그대로였고 기본 글자도 시스템 글꼴이었다 → Release에도 둠. Release 빌드 성공.
- HOM1111A01: 집 레벨 = 그해 몇째 날. 지도 집·하루 카드는 보는 날짜의 건물. 기존 시험 기대값을 새 규칙으로 바꿈(달성 보상은 레벨을 올리지 않음, 1월 7일은 7) + 새 시험(11월 11일 315, 윤년 12월 31일 366, 기록 없는 날도 오름, 새해 1).
- 아이폰 11 실기기: 리뷰 수정 묶음 172건 실패 0(`build/validation/REV1111A02/iphone11.xcresult`), 집 레벨 묶음(`MapHomeGrowthPolicyTests`·`TimeScaleTests`·`MapHomePlaybackStaticLayersTests`·`LedgerTests`·`NLEOverwriteBatchTests`) 240건 실패 0(`build/validation/HOM1111A01/iphone11.xcresult`). 화면은 기기에서 보지 않았다.

### FNT1111A01 · 시스템 글자 모양을 앱 글꼴로 (2026-11-11)

- 8개 파일 44곳 `.font(.caption/.footnote/.headline/...)` → `.font(.taptionStyle(...))`. 남긴 것: 연결 키·코드의 `.monospaced()` 6곳.
- 아이폰 11 실기기 Debug 빌드 성공, `LedgerTests`·`AssistantRelayTests` 25건 실패 0(`build/validation/FNT1111A01/iphone11.xcresult`). 구조 지표 통과. 글꼴을 바꾼 뒤 화면이 바뀌는지는 기기 화면에서 보지 않았다(내비게이션 제목·목록 머리글은 시스템이 그리는 글자라 이번에 바꾸지 않음).

### UNC1111A01 · 미확인 구간 여러 개 한 번에 정하기 (2026-11-11)

- 아이폰 11 실기기: `NLEOverwriteBatchTests` 10(새: 고른 미확인 구간마다 요청 하나, 미확인이 아닌 구간은 빠짐, 조각 분류가 고른 분류)·`NLETrackTests` 64 실패 0(`build/validation/UNC1111A01/iphone11.xcresult`). 언어 팩 7개 문구 `check.py` 실패 0, 구조 지표 통과(사이드바 파일은 줄을 늘리지 않음). 창 화면은 기기에서 보지 않았다.
- 같은 실행 로그에서 단축어 실마리: Debug 빌드는 `AppShortcutsProvider` 형식이 `TaptionPlan.debug.dylib`에 있어 `updateAppShortcutParameters`가 「No app shortcuts provider mangled type name」(9004)로 실패한다(Debug 전용). 307 Release 실행 파일에는 `BokkiShortcuts`·`AddPaymentMessageIntent`가 들어 있다. 대표 기기에서 안 보인 원인은 아직 확인 못 함 — 다음 빌드에서 앱을 한 번 연 뒤 단축어 앱 확인이 필요.

### NLE1111A01 · 클립 편집 미확인 덮어쓰기, 여러 클립 한 번에 (2026-11-11)

- 원인: 덮기가 원본 기록이 없는 클립을 모두 건너뛰어, 시간 띠의 미확인 구간(원본 없음)이 덮이지 않았다. 고침: 원본이 있거나 미확인인 클립을 덮는다(원본 없이 채운 수면·활동 같은 분류는 예전대로 둠). 분류 메뉴에 「여러 개 골라 덮기」: 고르는 동안 클립을 누르면 넣고 빼며, 분류를 고르면 고른 클립 모두 한 번에 바뀐다(되돌리기 한 칸). 덮기 창에도 「고른 클립만」 범위.
- 아이폰 11 실기기: `NLEOverwriteBatchTests` 9(새: 미확인·고른 클립 덮기, 미확인 덮기가 저장 조각이 됨, 원본 없이 채운 분류는 그대로)·`NLETrackTests` 64 실패 0(`build/validation/NLE1111A01/iphone11-3.xcresult`). 중간에 기존 시험 2개가 「원본 없는 시간은 그대로」를 지켜 실패 → 덮는 범위를 「원본 있음 또는 미확인」으로 좁혀 통과. 언어 팩 `check.py` 실패 0, 구조 지표 통과. 화면은 기기에서 보지 않았다.

### LED1111A03 · 가계부를 메모와 하나로, 단축어 등록 (2026-11-11)

- 아이폰 11 실기기: `LedgerTests` 13(새: 메모 금액 알아보기 양·음 — 시각·날짜·전화·연도·붙은 단위는 금액 아님, 메모 저장·고침·금액 지움·메모로만·메모 지움에 따른 가계부 기록) · Assistant 3묶음 · `MemoTextPolishTests` · `NearbyMemoNotificationTests` 모두 98건 실패 0(`build/validation/LED1111A03/iphone11.xcresult`). Watch Debug 빌드 성공, 언어 팩 7개 문구 12개 언어 `check.py` 실패 0, 구조 지표 통과.
- 단축어: 307 아카이브에 `AddPaymentMessageIntent`와 앱 단축어 1개가 들어 있음을 확인했는데 대표 기기 단축어 앱에 안 보임. 실행 때 `updateAppShortcutParameters()`로 다시 알리고, 입력을 앞 결과(받은 메시지)에 잇게 함. 대표 기기에서 보이는지는 다음 빌드에서 확인할 몫.
- 확인 못 함: 메모 목록 거르기·합계 줄·칩·「+ 메모」 길게 누르기 화면.

### NGT1111A01 · 밤사이 진행 — 아이폰 11 검증 (2026-11-11 01:40~)

- 아이폰 11 Pro 실기기(시뮬레이터 아님) 앱 단위 시험 전체: 2,517건 중 통과 2,490, 실패 2, 건너뜀 25 (`build/validation/NGT1111A01/unit-iphone11.xcresult`, 19분). 실패 2건(`FeatureEngineTests` `testImmediateSensorAnalysisKeepsEveryPendingDay`·`testSensorAnalysisDefersBackgroundReadingsAndCoalescesOnForeground`)은 따로 다시 돌리면 둘 다 통과(`rerun-feature-iphone11.xcresult`). 전체 실행 부하에서 시간 기대가 밀리는 기기 타이밍 문제로 보고 코드는 그대로 뒀다(A13에서 20초 대기 안에 둘째 날 분석이 끝나지 않음). 화랑이 장식 시험(`testScarfAndRibbonStayOnTheBodyInEveryScene`)이 이 기기에서 수 분 걸린다.

### BKS1111A01·BKS1111A02 · 백업이 다른 기기에 오는지, 건강 표본 달 빼기 (2026-11-11)

- 아이폰 11에서 비밀번호 없이 iCloud 백업 폴더만 나열하는 기기 시험(`BackupArrivalProbeTests`, `TEST_RUNNER_TAPTION_BACKUP_PROBE=1`일 때만): 아이폰 18이 01:43~01:47(KST)에 올린 파일 57개가 보임(아직 내려받지 않은 자리표시자, `new-iphone11.log`). 2026-10 61.8MB·2026-11 51.6MB·설정 3.6MB, 2022-04~2026-09는 1~6MB씩, 2026-12~2029-03은 3~8KB(미래 일정). 복원은 대표가 아침에(비밀번호 필요) — 내려받기·복원은 확인하지 않았다.
- 맥 iCloud 폴더는 비어 있고 컨테이너 마지막 동기화가 11-07(맥에 앱이 없어 이 컨테이너를 받지 않는 것으로 봄). 그래서 아이폰 11에서 확인했다.
- BKS1111A02: 2022~2026-04 달은 건강 앱에서 가져온 `healthkit-*` 표본뿐인 달(앱은 반년 전 시작). 백업 질의·달 고르기·행 수·달 비우기에서 그 종류를 뺌. 시험 `testHealthKitSamplesAreNotBackedUp` 아이폰 11 통과(`TaptionBackupV2Tests` 48건 실패 0). 이미 올라간 옛 달 파일 삭제는 대표 판단으로 남김.

### LED1111A02·TAU1111A01 · 가계부·결제 감지·여행 화면 연결 (2026-11-11)

- 아이폰 11 실기기: `LedgerTests`(AI `addExpense` 읽기·거절, 환율, 최소 송금 정산, 장부·오늘 손익, 「AI가 한 일」 기록, 카드 문자 신한·KB·해외·취소·연도 넘김, 영수증 합계), `TripItemStatusTests`(이동 시간 경고), `TaptionRouteEngineAdapterTests`(대권 선·180도 나눔), `AssistantReviewFixTests`·`AssistantCommandEditTests`·`AssistantRelayTests` — 첫 실행 122건 중 실패 1(신한 문자: 같은 줄 뒤 「누적」 때문에 줄째 건너뜀 → 「누적」·「잔액」 앞까지만 보게 고침). 고친 뒤 아이폰 11에서 `LedgerTests` 12·`AssistantRelayTests` 8 실패 0(`ledger2-iphone11.xcresult`), Watch Debug 빌드 성공.
- 서버: `npm test` 84건 통과, 실서버 배포(`/kakao/category`·`/fx`·`addExpense`), 인증 없이 부르면 둘 다 401(경로 있음). 키로 부르는 실제 왕복(환율 받기)은 기기 화면에서 확인할 몫.
- 언어 팩 52개 문구 12개 언어, `check.py` 실패 0. 구조 지표·엔진 import 경계 통과.
- 확인 못 함: 가계부·붙여넣기·영수증·단축어 동작 화면, 실제 카드 문자 5건(대표), 카카오 머문 곳 이름이 실제로 나오는지.

### SLP1111A01 · 화면을 쓰는 동안 충전 정지 수면, 워치 수면 우선 (2026-11-11)

- 대표 신고: 11-10 23:17~11-11 00:58 테스트하느라 충전 연결·제자리, 워치는 충전 중인데 수면으로 기록. 원본(`build/validation/MOV1110A01/device4`): 그 시간 iPhone 표본 거의 전부 `screenIsOn=true`(10분 칸마다 여러 개), 기록은 `charging-inactivity-sleep`.
- 원인: 충전 정지 수면 엔진이 화면 켜짐을 깬 근거로 쓰지 않았다.
- 고침(대표 결정 「둘 다」): (1) 5분 안에 화면 켜짐 표본 3개 넘게 이어지면 그 시간(앞뒤 1분)은 수면에서 뺀다. 알림처럼 한 번 켜진 것은 세지 않는다(드문 밤 표본 시험 유지). (2) 같은 밤(앞뒤 6시간)에 워치·HealthKit 수면이 있으면 겹치지 않는 휴대폰 추정 수면도 버린다. 워치 기록이 없으면 추정 수면은 남는다. 뺀 시간은 기존 위치 기록(집에서 휴식)이 채운다.
- 검증: 시뮬레이터 FeatureEngine 697·AlgorithmUpgrade 30·AppleWatchNapPolicy 11 실패 0(새 시험: 화면 사용 중 충전 수면 없음, 워치 수면이 밤을 가짐). 아이폰 18 Release 306 설치. 기기에서 그 밤 다시 계산된 화면은 대표 확인 필요.

### MOV1110A01 · 잠긴 자동차 구간의 수단 물려받기 (2026-11-11 01:30)

- 대표 확인: 16:43~19:57 여전히 NG. 01:28 아이폰 18 원본(`build/validation/MOV1110A01/device4`): 4시간 덩어리는 사라지고 자동차는 20:04:40~20:44였지만, 회사 안 걷기 6개(16:51·17:38·18:06·18:34·18:47·20:00)가 근거 「iPhone Core Motion 걷기」인데 수단은 자동차·확정·잠김.
- 원인: `mergingLockedTravel`이 새 구간과 잠긴 예전 구간을 「짧은 쪽 기준 20% 겹침」으로 짝지어 예전 수단·확정을 물려준다. 4시간 자동차 구간 안의 짧은 걷기가 모두 자동차를 물려받았고, 그 값이 다시 잠겨 남았다.
- 고침: 수단 물려받기는 긴 쪽의 절반 이상 겹칠 때만, 걷기 근거뿐인 차량 잠금은 물려주지 않고 짝 없이 남으면 걷기로 되돌림(`UnobservedAppSpans.inheritsMode`·`repairedLock`).
- 검증: 원본 재생 `testReplayRebuildsTravelFromStays` → 회사 안 6개 모두 걷기, 자동차 19:57~20:44(`replay-build-4.log`). 시뮬레이터 FeatureEngine 696개 실패 0. 아이폰 18 Release 306 설치. 기기에서 다시 계산된 화면은 대표 확인 필요.

### MOV1110A01 · MAP1110A01 · GPT1111A01 · 대표 기기 확인 뒤 다시 고침 (2026-11-11)

- 대표 확인(아이폰 18): 재생·핸들로 지난 말풍선 다시 보임 OK. 기록 없는 날 집 가운데 NG(서울시청). 오늘 16:43~19:57 미확인으로 안 바뀜.
- 집 가운데 원인: 날을 바꾸면 `setMapPosition(.automatic)`이 먼저 불리고, 벡터 지도는 자동 위치에서 경로·화랑이가 없으면 서울시청(기본값)으로 간다. 앞서 고친 `focusMapOnAllRoutes`는 경로가 없는 날 `mapRouteFitRegion`이 지금 위치로 채워져 집 쪽으로 가지 않았다. 고침: 날 바꿀 때 집 카메라, 벡터 지도 기본값 앞에 집, 다른 날 빈 경로 맞춤은 집 먼저.
- 이동 원인(00:51 아이폰 18 원본 `build/validation/MOV1110A01/device3`, 재생 `testReplayRebuildsTravelFromStays`): 새로 만든 구간부터 16:43~20:44였다. 공백 앞 16:43:53(회사 체류의 마지막 GPS)에 표본이 하나 있어 「시작 뒤 첫 표본까지 30분」이 0초로 계산됐다. 고침: 시작 2분 안 표본은 앞 체류의 끝으로 보고 그 뒤부터 잰다. 재생 결과: 자동차 19:57~20:44, 16:43~19:57 이동 없음(`replay-build-2.log`). 공백 추정 기록(16:43~16:51 이동, 18:52~19:57 식사 후보)은 이미 사라져 있었다. 잠긴 예전 구간이 새 구간과 짧게 겹쳐 남는 경우도 막음(`UnobservedAppSpans.isSuperseded`).
- 시험(시뮬레이터): FeatureEngine 695개 실패 0(새 시험: 마지막 GPS가 있는 공백, 잠긴 예전 구간 대체).
- ChatGPT(GPT1111A01): OpenAI 도움말 기준 MCP 커넥터는 Business·Enterprise·Edu, Pro는 읽기만 → 화면 맨 위를 맞춤 GPT(Actions: `https://trip.bokkiyaw.com/openapi.json` + Bearer 연결 키)로, 배지 「유료 · 맞춤 GPT는 Plus 이상」. 실서버 `openapi.json` 200·OpenAPI 3.1·bearer·동작 7개 확인.
- Cue: App Store 6808613358(Cue by Manus, 대표 선택), 목록에 받기·연결·상태, 키를 만들면 1회용 주소로 안내 한 번에 복사.

### BUB1110A02 · MAP1110A01 · 1단계 아이폰 18 단위 시험 (2026-11-11)

- 실기기 iPhone 18 Pro Max 단위 시험 전체(오늘 23시 코드): 2,508개, 통과 2,481, 건너뜀 24, 실패 3(`build/validation/EXE1110A01/unit-iphone18.xcresult`). 실패: `MapHomeStickmanTests.testEveryHwarangSceneDrawsThroughItsWholeLoop`·`testScarfAndRibbonStayOnTheBodyInEveryScene`(실행기 「unexpected exit, crash, or test timeout」 뒤 다시 시작), `SensorDayStoreTests.testForegroundLiveLocationEmitsNewFixesInsideNormalSamplingInterval`(좌표 1개만 옴). 셋만 따로 다시 돌리니 모두 통과(`unit-iphone18-rerun3.xcresult`, 목도리 시험 혼자 123초) → 전체 실행 중 시간 초과·부하로 판단, 코드 결함은 확인되지 않음. 시험 뒤 Release 306 다시 설치(기기 앱 목록 확인).
- 말풍선(BUB1110A02): 시뮬레이터 `AssistantPhase3Tests` 34·`AssistantReviewFixTests` 29·`AssistantCommandEditTests` 14 실패 0(새 시험: kind 읽기·event 우선·지난 event 지우기·routine 남기기·예전 파일 읽기·기본 문구 30분 고정·대분류 매핑), `MapHomeStickmanTests` 52·`SensorDayStoreTests` 83 실패 0(`build/validation/BUB1110A02/sim.xcresult`). 서버 `npm test` 81개(kind 시험 포함) 통과, 배포(`relay-deploy.log`), 실서버 event 201·routine 201·반쪽 시간대 422(`relay-bubble-roundtrip.log`).
- 확인 못 함: 기기에서 재생·사이드바 핸들로 지난 말풍선 보이기, 앱 DB(`assistant-bubble`)에서 되살리기(새 기기·복원), 지도 기록 없는 날 집 가운데(MAP1110A01) 화면. 기본 문구는 기계 번역.
- l10n `check.py` 실패 0, 구조 지표 통과.

### CUE1110A01 · 「AI 연결」에 Cue 더하기 (2026-11-10)

- 시뮬레이터(BOKKI-Preview): `AssistantPhase3Tests`(31)·`AssistantReviewFixTests`(29)·`AssistantCommandEditTests`(14)·`AssistantRelayTests`(12) 86개 실패 0(`build/validation/CUE1110A01/assistant-sim.xcresult`). 새 시험: 토큰 50개가 모두 43자 base64url·서로 다름, Cue 키를 읽기·30일로 `POST /keys`에 올리고 몸통 `keys[0]`의 token·scope·expiresAt·pin 확인, 주 키는 Authorization에만 있고 몸통에 없음, 423 잠금 거절, 거절 이유 401·409·422·423·429 문구, 화면 키 가리기, 끊기 경고 문구. 만료 계산은 기존 `AssistantCommandEditTests`가 덮는다.
- 로그 확인: AI 연결 코드의 진단 기록은 상태 코드·개수만 남기고 토큰·PIN은 넣지 않는다(grep).
- l10n `check.py` 실패 0, 구조 지표 통과. 아이폰 18 Release 설치는 아래 기록(`release-device18-build.log`).
- 확인 못 함: Cue 앱에서 실제 등록(인증 칸 이름·헤더 지원 여부), 기기 화면.

### TAU1110A01 · 여행 자동화 1차: 요금표·여행 규칙·시차·대권 보간 (2026-11-10)

- 구현: `Packages/TaptionRouteEngine/Sources/TaptionRouteEngine/Travel/`에 `fares.json`·`travel_rules.json`·`travel_rules.md`(패키지 리소스)와 `FareCalculator`·`TravelRules`·`FlightTimeMath`·`GreatCircle`. 요금·임계값은 JSON에만 있음. 청소년·어린이는 비율이 아니라 나이별 요금표.
- 요금 확인(2026-11-10, 공식 페이지): 수도권 전철 1,550/900/550(10km, 5km마다 100/80/50, 50km 초과 8km마다), 대구 균일 1,500/850/400, 서울 간선·지선 1,500, 서울 광역 3,000, 경기 직행좌석·M 3,200. 미확인(JSON에 표시): 경기 버스 환승 추가 청소년·어린이 값, 대구 환승 30분.
- 검증: 패키지 `swift test` 105개 통과(새 35개, 메인 세션 재실행 포함). 가정→마곡나루 20.0km 1,750원, 대구 하양→중앙로 1,500원, 광역 3,000·직행좌석 3,200, 환승 29·30분 한 묶음/31분 분리, 이동 20% 마진 올림, 공항 대기 40분 별도 블록, 인천 19:00 → LA 같은 날 14:00(겨울 12시간 비행). 앱 Debug 시뮬레이터 빌드 성공, 번들에 세 파일 포함. 로그 `build/validation/TAU1110A01/`.
- 제한: 화면 연결 없음(엔진만). 항공편 대권 선은 가져온 항공편에 출발 공항 좌표가 없어 못 그림, 이동 시간 경고는 미리보기에 훅이 없음. 앱 런타임에서 번들 읽기는 빌드 산출물 확인까지. 나라별 공항 대기 값은 지시서 값 그대로(외부 검증 없음).

### REV1110A06 · AI 연동·판정·여행 상태·말풍선 전체 리뷰 수정 (2026-11-10)

- 원인: 독립 리뷰 세 건(`build/validation/REV1110A06/review-server.md` N1~N15·예전 3·4·7, `review-app-ai.md` 1~20, `review-other.md` 1~15).
- 서버: N1~N10·N12~N15 고침, N11 일부(목록에 없던 예전 v2 감싼 키는 처음 쓰일 때까지 목록에 안 보임). `POST /pin/reset`(주인 키만, 하루 3번, 모든 AI 연결 끊음)·`GET /pin` 추가. KV 쓰기 한도: 주인 하루 600, 서버 전체 하루 900(무료 플랜 기준, 사용자가 늘면 유료 전환 뒤 올려야 함). 메모·노트 글 한도를 앱 저장 한도에 맞춰 2000 → 1000자. `npm test` 75/75 통과(Node·가짜 KV/DO, 실제 Workers 런타임 미확인). 배포 안 함.
- 앱 AI: 1~20 고침. 키 바꾸기 뒤 예전 자료 지우기, 공유 수준 낮추면 서버 자료 지움, 쓰기 권한 끄면 바로 반영, `GET /pin`으로 PIN 상태 확인, 틀린 명령 하나가 큐를 막지 않음, 결과 장부, 되돌리기가 자동 기록을 덮지 않음, 「새 키로 바꾸기」 확인 창, PIN 잊음 → Face ID(기기 암호) 확인 → 초기화. 백그라운드에서도 명령 전부 반영(대표 결정).
- 판정·여행: 합친 이동 기록 숨기기·고치기 뒤에도 합친 채 유지, GPS 튐 거르기가 빠른 굽은 기차·몇 시간 뒤 재방문을 지우지 않음(원본은 그대로, 파생 경로에서만 뺌), 걷기·달리기 합치기 3분 상한, 짧은 정지 중 증분 재계산, 다시 가져오기에서 `status` 없으면 사용자 상태 유지, 핀 없는 일정도 상태 변경, VoiceOver 상태 읽기, 말풍선 폭을 실제 글꼴·창 폭으로.
- 검증(시뮬레이터 BOKKI-Preview iOS 27.1): 앱 단위 시험 전체 2,447개, 실패 0, 건너뜀 23(HealthKit·원본 재생·화랑이 그림 등 환경 조건 시험, 이번 변경과 무관), `final-unit-sim.log`. iPhone Debug 빌드·Watch Debug 빌드 BUILD SUCCEEDED(`final-ios-build.log`, `final-watch-build.log`). 패키지: TaptionRouteEngine 70개 통과, TaptionActivityEngine XCTest 47·Swift Testing 2 통과. `check.py` 실패 0(긴 문구 3), `architecture-metrics --check` 통과(206,496줄, 기준 205,101 +10% 안).
- 검증(실기기 iPhone 11 Pro, 공유 잠금 사용): 앱 단위 시험 전체 2,447개, 건너뜀 24, 실패 1(`final-unit-device.log`). 실패는 시간 측정 시험 `CategoryCacheBenchmarkTests.testStickmanActionCacheSpeedup`(×1.95, 기준 ×2)로 예전에도 부하 때 같은 모양으로 실패한 시험이고, 같은 빌드로 단독 3회 재실행 모두 통과(×2.4·×2.1·×2.3, `bench-rerun-1~3.log`). 앱 코드와 무관하다는 것을 코드로 입증하지는 않음. iCloud 원본 데이터로 받은 기기 검증은 하지 않음.
- 확인 못 함: 실제 서버 왕복(배포 전), Face ID 창, SwiftUI 화면(PIN 시트 전환·확인 창·연결 목록 호스트), VoiceOver 낭독, Watch 실기기. 번역은 기계 번역.
- 설치(실기기 iPhone 18 Pro Max, 커밋 `d111f8c0`): Release 빌드 성공(`build/validation/REV1110A06/release-device18-build.log`), `devicectl`로 설치, 기기 앱 목록에서 1.0 (305) 확인. 설치만 했고 기기 기능은 확인하지 않았다. 이 빌드의 AI 연결은 아직 배포하지 않은 3단계 서버 규격이라 실서버에서는 동작하지 않는다.

### BKP1110A02 · 백업 비밀번호를 잊었을 때 Face ID로 다시 보기 (2026-11-10)

- 해결: `BackupPasswordVault`(새 파일 `TaptionPlan/Core/BackupPasswordVault.swift`)가 6자리를 iCloud 키체인 동기화 일반 암호(`kSecAttrSynchronizable`, `AfterFirstUnlock`, 생체 접근 제어 없음)로 보관. 비밀번호를 정하거나 바꿀 때, 맞는 비밀번호를 확인했을 때, 입력한 비밀번호로 백업 목록이 열리거나 복원에 성공했을 때 저장(등록 비밀번호가 있으면 그것과 같을 때만). 「비밀번호를 잊었어요」(`BackupPasswordForgotView`)는 설정 보안 화면의 백업 비밀번호 칸·복원 비밀번호 칸·비밀번호 변경 카드에 있고, `.deviceOwnerAuthentication`을 통과해야 6자리와 「칸에 채우기」를 보여 줌. 기기 암호가 없으면 보여 주지 않음. 백업 파일 형식·키 유도·반복 횟수는 그대로.
- 검증(시뮬레이터 BOKKI-Preview, 실기기 아님): `BackupPasswordVaultTests` 11개 + `AppModelBackupConnectionTests`·`AppLockAndPINTests`·`FirstRunTutorialTests` 합쳐 50개, 실패 0(`tests-4.log`). 앱 Debug 시뮬레이터 빌드 BUILD SUCCEEDED(`debug-build-1.log`). `architecture-metrics --check` 통과. 실행 1~3회는 다른 작업자의 Assistant 파일 컴파일 오류로 빌드 실패(이 변경과 무관). 로그 `build/validation/BKP1110A02/`. 새 문구는 12개 언어로 번역해 `check.py` 실패 0(REV1110A06에서 함께).
- 확인 못 함: 실제 Face ID·기기 암호 창, iCloud 키체인으로 다른 기기에 동기화되는지(시뮬레이터에서는 키체인 쓰기·읽기·지우기만 확인).

### CLN1110A01 · 앱 자체 판정: 유령 체류 빼기·쪼개진 이동 잇기 (2026-11-10)

- 원인: (1) 경로 필터의 재기준(6점·90초 맞는 묶음)이 실내·지하에서 1~2분 다른 곳으로 튄 위치도 진짜 위치로 받아, 다른 곳 체류·왕복 이동이 생길 수 있었다. (2) Core Motion 기록은 30초 틈만 이어, 신호 대기·엘리베이터의 짧은 정지가 걷기를 2~3분 조각과 「정지·휴식」으로 나눴다. 분류 엔진도 짧은 정지에서 이동을 끊어 5분 미만 조각이 버려졌다.
- 해결: `RouteGhostExcursion`(경로 엔진) — 3분 미만, 앞뒤 위치와 각각 200m 넘게 떨어지고 앞→뒤 직선에서도 200m 넘게 벗어나며, 왕복 속도 40m/s 초과 또는 평균 정확도 50m 초과, 걷기·달리기 근거 없음을 모두 만족하면 `ghostExcursion` 결정으로 경로에서 뺀다(원본 표본·`normalizedSamples` 유지, 진단 `location.ghostExcursion` 수). `MovementFragmentMerge`(앱) — 같은 Core Motion 이동 사이 3분 미만 틈·3분 미만 정지를 잇고(장소 문맥 기록이 덮은 틈, 사용자 수정·숨김 조각은 넘지 않음, id는 첫 조각), 이동 구간은 걷기·달리기를 3분 미만 틈에서 더 긴 쪽 수단으로 잇되 확정 수단·등록 장소 체류 틈은 넘지 않는다. `ActivityFragmentBridge`(분류 엔진) — 자동 이동 + 3분 미만 휴식 + 같은 이동을 하나로, 첫 조각 id·흡수한 정지 근거 유지.
- 검증: `swift test` TaptionRouteEngine 63개 통과(새 `RouteGhostExcursionTests` 7개), TaptionActivityEngine XCTest 43개+Swift Testing 2개 통과(새 `ActivityFragmentBridgeTests` 4개, 이어 붙이기=전체 계산 일치 포함). 앱 `build-for-testing`(generic iOS, 서명 없음) TEST BUILD SUCCEEDED, `architecture-metrics --check` 통과. 로그 `build/validation/CLN1110A01/`.
- 원본 재생(시험 기기 없이 경로 엔진만): 로컬 원본 27개(106,316점)에서 유령 판정 9점 — 모두 같은 날(11-05 14:37) 한 점짜리 근사 위치(정확도 202m, 앞뒤와 약 450m)로 중복 내보내기. 1~2분짜리 유령 묶음은 로컬 원본에 없어 실제 효과는 미확인. `ghost-replay.txt`(좌표 없음).
- 확인 못 함: 앱 단위 시험 `MovementFragmentMergeTests`(12개)는 빌드만 됨 — 사용할 시뮬레이터가 없고 실기기 사용 안 함으로 실행 못 함. 실기기 하루 재계산 결과.

### UIT1110A01 · UI 시험 실패 정리 (2026-11-10)

- 예전 「23건」은 서로 다른 시험 14개였다.
  - 그중 6개(ClipEditor·ClipRoll·Overwrite)는 이 저장소에 없는 시험이었다(다른 프로젝트 번들이 섞인 실행).
  - 위치 확인 간격 시험은 11-09에 메뉴를 없애 지우고, 남는 도우미 2개도 지움(시험 빌드 통과).
- 남은 7개(첫 실행 튜토리얼 5, 수당 1, 그 밖 1)는 실기기에서 두 번 다 「Timed out while enabling automation mode」로 시험 실행기가 뜨지 않음. 대표가 UI 자동화를 켰다고 확인함. 재부팅 뒤 첫 실행에서 기기 화면의 암호 입력이 필요한 경우로 보이며 미해결.

### PLB1109A02·PLB1109A03 · 도감 전체화면·세 줄 메뉴·카드 사이 지도·입국 도장·시험 모드·장소 요청·여행 계획 (2026-11-09)

- 전체 단위 시험(시뮬레이터 BOKKI-iPhone11): 2,285건 실패 0·건너뜀 22(`build/validation/PLB1109A02/unit-full.log`), 구조 검사·번역 점검 통과.
- 시뮬레이터 화면 확인: 전체화면·닫기 표시, 세 줄 메뉴, 등록한 곳 제거, 다른 나라에서 2·3줄 빈 자리, 카드 줄 사이 지도(서울타워·도쿄 공항 2곳·오사카), 시험 모드(제목 5번 탭) → 도쿄 입국 도장 ENTRY·날짜, 도시 카드로 여행 추가, 날짜별 번호 핀과 경로 선(도쿄→오사카).
- 도감 777곳(국내 공항 5곳 추가, 인천공항은 공항 도장으로 변경, 공항 묶음 6곳). 여행 일정은 설정 `travelPlanStops`(옛 저장본 호환 시험 통과)와 그날 계획으로 저장.
- 확인 못 함: 장소 등록 요청 화면과 메일 전송·JSON 첨부 실동작(단위 시험은 JSON 내용만), 여행 계획의 장소 검색(시뮬레이터 키보드 입력 불가), 순서 변경·삭제 화면, 국내 공항 도장 그림, 닫기 버튼 탭, 실기기 전부.
- 메인 지도: 고른 날의 번호 핀과 점선 경로를 벡터 지도에서 화면 확인(도쿄 번호 핀·오사카 쪽 경로). Apple 지도 경로는 코드만 있고 화면 미확인.
- 입국 도장: 앱 언어와 무관하게 `09 NOV 2026`(일·월·년). 대표 지시로 구글 이미지 검색의 사진을 눈으로 보고 나라별 외곽·잉크 색을 정함(한국 청록 원형, 일본 스티커형 사각, 태국 빨강 사각, 중국 빨강 타원, 솅겐 검정 둥근 사각, 미국·인도·UAE 타원 등 46개). 작은 검색 썸네일 기준의 근사값이고 시기·공항별로 다르다. 인도네시아는 삼각형. 일본·홍콩·마카오·이스라엘은 스티커·종이 쪽지 형태(입국 코드 대신 줄무늬). 잉크 색은 사진 색을 그대로 쓰고 나라 영어명·입국 화살표·이중 테두리로 구성. 선 특징(이중선·굵고 가는 선·점선·톱니·구슬 테두리·칸막이)과 잉크 빠짐 질감을 나라별로 넣음. 배치는 위 나라 이름·가운데 큰 날짜·아래 ARRIVAL. 미국 계열은 파란 틀에 빨간 날짜. 스티커 코드 자리는 회사 홈페이지(bokkiyaw.com) QR. 대표 지시로 가장 최근 도안 기준, 국장·기관명·심사관 번호만 빼고 선·그림·색을 원안에 맞춤. 같은 도안은 미국·괌·사이판만(중복 금지 시험). 솅겐은 나라 코드로 구분. 번호는 날짜·나라로 만든 임의 숫자(자리 수만 맞춤, 대표 지시). 도시·공항 이름, 잉크 번짐·빠짐, 나라별 기울기, 화랑이 발자국 추가. `-stampPreview`로 전체 견본 확인. 국장·기관명·실제 문구는 쓰지 않음.

### TRP1109A01·PLB1109A04 · 여행 모드, 지도 고정 수정, 도장 쌓기, 도감 번역 (2026-11-09)

- 지도 고정: 시뮬레이터에서 광안대교 → 태종대 재현. 펼친 지도가 다른 줄로 옮길 때 같은 식별값을 재사용해 이전 지도가 남음. 명소별 식별값으로 수정. 아이폰 18 앱 로그는 파일 접근 실패로 읽지 못함.
- 여행 모드: 돋보기 옆 여권 아이콘(복귀는 집 아이콘), 미래만 선택, 날짜 줄·달력 별표. 하단 메뉴·사이드바 변경은 다음 작업. 도감의 여행 버튼·여행 추가 제거.
- 도장: 다른 날 다시 가면 쌓임(최근 4개, 횟수 표시), 화랑이 원형 도장(분홍 발바닥·검정 테두리·70%).
- 번역: 명소·시·도·종류를 12개 언어 팩에 넣음. 명소 이름은 Wikidata 라벨, 없으면 영어(`scripts/place-book/translate_labels.py`). 언어 변경은 화면을 새로 만들어 바로 반영.

### VER1109A01 · 장소 도감 미검증 항목, 기록 간격 메뉴 삭제, 멈춤 중 GPS (2026-11-09)

- 전체 단위 시험(시뮬레이터 BOKKI-iPhone11): 2,280건 실패 0·건너뜀 22(`build/validation/VER1109A01/unit-full.log`). 구조 검사·번역 점검 통과. 실기기가 `available`이 아니어 시뮬레이터로 대체, 실기기 미확인.
- 임의 GPS 단위 시험 통과: 20분 머묾은 찍힘, 10분·약 1.1km 밖·정확도 500m는 안 찍힘, 나리타·하네다·시내 숙소는 도쿄 도장, 서울은 아님, 전 명소가 자기 좌표에서 찍힘. 드라이브길은 멈추지 않고 지나가면 찍히지 않음(현재 동작, 대표 결정 대기).
- 시뮬레이터 화면: 위치 있는 사진을 넣어 반달 위쪽 넓힌 자리(y≈782, 보이는 반달 위)를 눌러 사진링 펼침 확인. 도쿄 카드 → 나리타 선택 → 메뉴·도감 닫히고 나리타에 핀. 덕수궁·흥인지문·나리타 3회 연속 정상. 이전에 지도가 안 움직인 2회의 원인은 확정하지 못했고 그 뒤 재현되지 않았다.
- 27곳 재검색: 21곳 추가(검색어 보강, 도로 일부는 주변 지명 좌표를 대표점으로 사용), 수록 766곳(국내 611·해외 155). 못 찾은 6곳: 김광석다시그리기길, 개항장, 트라이보울, 이천 도자예술마을, 정선5일장, 남사예담촌.
- 기록 간격 메뉴·튜토리얼 센서 주기 단계·배터리 표시 삭제(대표 결정). 값은 5분·balanced로 고정하고 옛 저장 값과 백업 값은 읽지 않음(복원 시험 통과).
- 멈춤 중 GPS(대표 결정): 머문 자리 감시 구역이 걸려 있고 이동 추적이 아니면 측정 구간에 GPS를 켜지 않고 10분마다 실측, 걷기·차량 등 움직임이나 구역 이탈 때 바로 켠다. 원본 21개에 같은 규칙을 적용한 모의 비교(`unit-3.log`): GPS 점 80,709 → 10분 66,022(5분 66,554·15분 65,777·30분 65,421), 체류 191 → 172건(5분 175·15분 170·30분 141), 머문 시간 27,980 → 27,281분(약 2.5% 감소), 휴대폰 수면 4 → 4. 모의는 점을 지운 비교이며 실제 배터리·iOS 깨어남은 측정하지 않았다. 이동 경로 파생은 비교하지 않았다.
- 후속(대표 결정): 드라이브 묶음(도로·다리)은 차·버스 등 이동 구간의 GPS(정확도 100m 이내)가 반경에 들면 머물지 않아도 도장(`MapHomePlaceBookDrivePass`, 임의 GPS 시험 통과, 실제 저장 기록으로 끝까지 돌려 보지는 않음). 위치 감시는 유지하고 메뉴 > 설정 > GPS 및 센서 데이터와 튜토리얼 권한 단계에 아이콘 안내 추가(12개 언어, 화면 확인은 한국어 메뉴만). 자신 없다고 보고된 아이콘은 세어 보니 102개라 공개 자료를 확인해 다시 그림(`icons/z1.json`·`z2.json`). 일부는 외관 자료를 못 찾아 일반 형상(통영·조도·횡성·동진대교, 양평대교, 군산근대역사박물관, 광주시립미술관 등).
- 최종 전체 단위 시험: 2,280건 실패 0·건너뜀 22(`unit-full-2.log`), 구조 검사·번역 점검 통과. 시·도·명소 이름은 한국어·영어만이라 다른 언어에서는 영어로 보임(`extract.py` 생성 자료 제외).
- 디스크 부족으로 빌드가 한 번 실패해 며칠 지난 `XCTestDevices` 복제본 5개와 `BRK1106A01`·`REV1107A01`의 `dd`를 지웠다.

### PLB1109A01·RNG1109A01 · 장소 도감 전국 시·도, 반달 터치 영역 (2026-11-09)

- 최종(대표 추가 지시 반영): 후보 772곳 중 745곳 수록(국내 590·해외 직항 도시 155), 아이콘 745개. 한 줄 메뉴 1차 나라 → 2차 지역별·종류별 → 3차 시·도·종류(명소·산·사찰·섬·바다·나무·숲·드라이브)와 위로가기. 다른 나라는 그 나라 직항 도시만. 직항 기준은 인천·김포·김해·제주·대구·청주 노선표(위키백과, 2026-11-09 조회, 무안은 운항 중단, 양양은 국제선 없음). 도시 도장은 반경 30km 또는 직항 공항 3km. 공항 둘 이상 6개 도시는 고르는 창. 드라이브는 「한국의 아름다운 길 100선」 게시 목록(번호 99건) 기준 + 알려진 코스, 도로는 한 지점 반경 5km 판정이라 일부 구간만 지나면 찍히지 않을 수 있다. 대조 실패 27곳은 제외(`check-4.log`). 국내 대조는 이름 일치 20km까지 허용.
- 최종 시험(시뮬레이터 BOKKI-iPhone11): `InkWashThemeTests`·`MapHomeGrowthPolicyTests` 46건 실패 0(`unit-4.log`), 구조 검사·번역 점검 통과. 앱 화면: 메뉴 1·2차 이동, 일본 도시만 표시, 도쿄 공항 선택창, 메뉴 > 장소 도감 > 덕수궁·흥인지문 카드로 메뉴가 닫히고 핀 표시 확인. 해외 공항 핀까지 끝까지 누른 것은 확인하지 않음. 지도 이동을 시험하던 중 카드를 눌러도 지도가 안 움직인 실행이 2번 있었고(그중 1번은 지연 적용 뒤), 뒤 2번은 정상. 원인은 확정하지 못했다. 전체 시험·실기기 미실행.
- 중간 기록: 도감 상단을 17개 시·도 전환으로(처음 서울), 해외 랜드마크는 도감에서 뺌(주간 보상 카탈로그·`MapHomeLandmarkSites` 표는 그대로). 후보 205곳 중 193곳 수록(서울 61). 좌표는 Wikidata, 없으면 OpenStreetMap Nominatim에서 찾아 대략 좌표 기준 건물 1.5km·동네 3km·자연 12km 안의 가장 가까운 항목만 씀(`build/validation/PLB1109A01/wikidata-osm-check.log`). 나머지 12곳은 대조 실패로 뺌: 서촌·이화동 벽화마을·김광석다시그리기길·전등사·금강보행교·헤이리·두물머리·용문사·통일전망대·선운사·새만금방조제·메타세쿼이아길(아이콘은 `scripts/place-book/icons/`에 있음).
- 아이콘: 명소별 도감 전용 SVG 193개(`Assets.xcassets/PlaceBook`), 205개 전체 시트를 눈으로 검수. 기존 주간 보상 그림은 그대로.
- 시험(시뮬레이터 BOKKI-iPhone11): `InkWashThemeTests`·`MapHomeGrowthPolicyTests` 44건 실패 0(`unit-1.log`, 모든 명소 그림 로드 포함). 앱 Debug 빌드 성공, 구조 검사·번역 점검 통과. 시뮬레이터 `-inkPreview`에서 서울·부산 전환, 도장 수 갱신, 그림 표시를 확인.
- 제한: 시·도·명소 이름은 한국어·영어만 있어 다른 언어에서는 영어로 보인다. 일부 그림은 실제 건물을 크게 단순화했다. 실기기 미확인. 전체 시험은 돌리지 않음.
- RNG1109A01: `touchExtra` 14 → 32pt(세로 36 → 54pt). 빌드만 확인. 이 시뮬레이터에 위치 있는 사진이 없어 반달이 뜨지 않아 탭은 확인하지 못했다.

### PLB1108A02·ALG1108A01 · 나라별 장소 도감, 저녁 휴대폰 수면 오탐 (2026-11-08)

- PLB1108A02: 도감 상단에서 10개 나라를 고른다(처음 한국). 나라 이름은 iOS 지역 이름을 앱 언어로 쓴다(새 번역 문구 없음). 등록한 곳은 나라와 무관하고, 도장·남은 곳 수는 등록한 곳 + 고른 나라 랜드마크다.
- ALG1108A01: 대표 확인으로 11-02 18:55–22:37은 오탐. 휴대폰만으로 잡힌 후보가 9~21시에 시작해 그날 자정 전에 끝나면 버린다. 규칙 버전 `classifier-v1r4`(지난 기록 재계산 한 번).
- 원본 재생(대표 원본 21개·42밤, r3 `ALG1102A01/alg1102-after2.log`와 비교): 바뀐 후보는 11-02 18:55–22:37(원본 6개에 중복 포함)뿐이고 같은 밤 00:00–01:50은 유지. 휴대폰 수면 합계 7,311 → 5,980분, 낮 창 안 0분. 자정을 넘긴 11-04 20:45~ 후보는 유지.
- 시험(시뮬레이터 BOKKI-iPhone11, 실기기가 `available`이 아니라 대체): `InkWashThemeTests`·`AppleWatchNapPolicyTests`·`FeatureEngineTests`·`TaptionActivityEngineAdapterTests`·`RawSensorReplayVerdictTests` 717건 실패 0·건너뜀 2(`build/validation/ALG1108A01/unit-1.log`). 패키지 `testPhoneOnlyRejectsDaytimeAndFragmentsBeforeArbitration` 통과. 시험 빌드 성공, 구조 검사·번역 점검 통과.
- 제한: 전체 시험은 돌리지 않았다. 도감 화면은 시뮬레이터·실기기 모두 눈으로 보지 않았고, 저장된 기록의 r4 재계산도 실기기에서 확인하지 않았다.

### DYN1108A01 · 다이나믹 아일랜드 펼침 화면을 오늘 요약으로 (2026-11-08)

- 대표 결정: 센서 칸 완전히 뺌, 분류별 시간 + 걸음·거리.
- 펼침 화면에서 파형·센서 막대·「최근 저장」 삭제. 화랑이·지금 활동 아래 대분류 상위 4개 2×2(색 점·이름·시간)와 걸음·이동 거리. 계산은 `TaptionSealedDayBuilder.categoryDurations`·`MapHomeCounterTimelinePolicy`·`MapHomeSidebarMajorCategory.presentation`·`DurationText` 재사용. `ContentState.daySummary` 선택 필드(옛 payload 읽힘). 재계산은 같은 날·같은 언어에서 1분에 한 번, 값이 같으면 보내지 않음(15초마다 보내던 동작 제거), 외부 화면 잠금 중 nil. 잠금 화면(`SensorCollectionLockScreenView`)은 별도 뷰라 그대로. 쓰지 않게 된 센서 표시 코드 제거, `WidgetShared.swift` 1,850 → 1,716줄(예산 낮춤). 수집은 그대로.
- 시험(시뮬레이터): `LiveActivityDaySummaryTests` 등 28건, `TaptionPlanWidget` 빌드(`build/validation/DYN1108A01/`). 합친 뒤 전체 단위 시험 XCTest 2,268건 중 실패 2건(`unit-full-1.log`): `testWalkerViewportUpdatesDoNotRestackMapSubviews`가 CTR1103A02의 픽셀 맞춤 전 기대값(오차 0.001)이라 반 픽셀(0.5pt)로 고침, `TimeScaleTests` 178건 재실행 통과(`timescale-rerun.log`). 전체 시험을 고친 뒤 다시 돌리지는 않았다. Swift Testing 51 통과.
- 실기기: 펼침 높이 안에 2×2·걸음 줄이 잘리지 않는지(12개 언어), 백그라운드 갱신, 외부 화면 잠금 시 숨김, 업데이트 직후 떠 있던 Live Activity.
- DYN1108A02(대표 결정): 상위 4개는 생활 분류만(미확인·수면·이동·일반 활동 제외). 외부 수신 센서 표시는 잠금 화면에 빨간 심박(`SensorExternalHeartPolicy`, Apple Watch 수신일 때만, 심박 없으면 ♥︎만).
- SBN1102A01: 대표 확인(구글 연결 기기에서 말풍선 뜸)으로 닫음.

### CTR1103A02 · Apple 지도 재생 중 카운터 흔들림 (2026-11-08)

- 확인된 주원인: `.monospacedDigit()`이 기본 글꼴 주아에서 효과 없음(11pt에서 `1` 4.52pt·`4` 6.91pt, 고정폭 기능 없음). 값이 0.25초마다 바뀔 때 글자가 좌우로 움직였다(`1,111`·`4,444` 폭 5pt 넘게 차이). 벡터 지도도 같은 뷰.
- 코드로 확인·기여도 미측정: 연봉 알약 `.animation`이 박자마다 재시작, 고정 크기 카운터의 `sizeThatFits` 재측정, 화랑이 `center` 소수점. 뒷받침 안 된 가설: `MKMapView.convert` 오차(240프레임 최대 0.00004pt, 실제 렌더 없는 측정).
- 수정: 고정폭 기능 없는 글꼴만 숫자 뒤 자간으로 가장 넓은 숫자 폭에 맞춤(`MapHomeCounterDigits`), 재생 중 연봉 알약 애니메이션 끔, 화랑이 원점 픽셀 맞춤·재생 중 표적 6pt 안이면 고정(`MapHomeAppleMarkerPlacement`), `knownContentSize`로 재측정 생략.
- 시험(시뮬레이터): 새 `MapHomeAppleCounterStabilityTests` 8 + `MapHomeLiveMapTests` 95 실패 0(`build/validation/CTR1103A02/unit1.log`, 뒤에 주석 한 곳만 고침). 구조 검사 통과.
- 실기기: ProMotion Apple 지도 재생에서 글자 흔들림(영상)·프레임, 주아 `1` 뒤 여백이 어색하지 않은지. 끊김은 따로 측정 못 함.

### PLY1108A01 · 지하철 재생에서 화랑이 사라짐·환승 때 뒤로 튐 (2026-11-08)

- 원인 1(사라짐): 선로·역 좌표와 예상 경로 좌표는 계산한 자리라 정확도 `-1`인데, 화랑이를 그리는 경로(`historicalPlaybackCoordinate` → `MapHomeView.isValid`)는 정확도 0 이상만 받아 nil이 됐다. 구동기는 위경도만 봐서 카메라·파란 화살표는 그려졌다. SUB1108A01 전에는 탑승 중에도 GPS 프레임이 먼저라 대부분 가려졌고, 선로가 먼저가 되며 탑승 전체가 숨었다. 11-05 재생: 22:30:32–22:32:51·22:36:20–22:53:05 동안 1,145초 숨음.
- 원인 2(뒤로 튐): 환승 걷기 22:32:51–22:36:20에 탑승 전 GPS와 환승 뒤 GPS를 잇는 직선 보간을 따라 내린 자리에서 865m 뒤로 튀었다(174회).
- 수정: `MapHomePlaybackLocation.drawableCoordinate`(위경도만 확인)로 화랑이 좌표를 받는다(실시간 센서 쪽 정확도 검사는 그대로). `subwayTransferCoordinate`: 20분 안에 이어진 두 탑승 사이는 앞 탑승 내린 선로 자리 → 그 사이 믿을 만한 GPS(150m 이하) → 다음 탑승 타는 자리를 시간 비율로 잇는다.
- 원본 재생(11-05 22:20–23:10 매초): 숨김 1,145초 → 0초, 뒤로 튐 174회(최대 865m) → 0(`build/validation/PLY1108A01/replay-before.log`·`replay-after-2.log`). 새 `PlaybackRideVisibilityTests`(수정 없이 돌리면 이탈 316m·뒤로 약 1.2km로 실패하는 것 확인), 관련 9개 클래스 266건 통과(건너뜀 7, `tests-related.log`). 구조 검사 통과.
- 합친 뒤 전체 단위 시험(SleepFusion·오프라인 지도 자동 누적·검색·도감·시간 간격 포함): XCTest 2,253건 실패 0·건너뜀 21, Swift Testing 51 통과(`build/validation/PLY1108A01/unit-full-1.log`).
- 실기기: 11-05 22:30–22:53 화랑이가 계속 보이는지, 환승 때 김포공항 근처에 머무는지, 예상 경로 구간(재생으로 재현 못 함).

### MAP1108A03 · 오프라인 지도 자동 누적·와이파이만·메뉴 삭제 (2026-11-08)

- 대표 결정: 내려받기 메뉴 없이 본 지역을 계속 쌓아 쓰고, 와이파이에서만 받고, 오래 안 쓴 것은 지운다.
- 수정: `OfflineVectorTileURLProtocol`이 OpenFreeMap GET을 모두 맡아 저장본이 있으면 먼저 주고, 없으면 별도 ephemeral 세션(프로토콜 미포함 + 처리 표시로 재귀 방지)으로 받아 MapLibre에 넘기며 조건이 맞을 때만 저장(200·본문 있음·타일 z ≤ 14, z/x/y 판 무관). 미리 받기 없음. TileJSON·글꼴·아이콘은 오프라인이거나 받기 실패일 때만 저장본. 와이파이(`satisfied` 이고 비싸지 않고 저데이터 아님)에서만 저장, 첫 상태 전·저장 직전 재확인. 와이파이에서는 저장할 본문을 받으려 조건부 헤더를 빼 304 대신 전체 본문을 받는다. User-Agent `BOKKIPlan/<버전> (iOS)`.
- 정리: 90일 넘게 안 쓴 파일 삭제 + 300MB·1만 파일 LRU, 앱 시작 10초 뒤·백그라운드 진입·저장 200건마다 또는 10분마다 utility 큐에서. 메모리 경고 시 색인 비움.
- 메뉴 「오프라인 지도」 행·시트·영역 내려받기·계획·범위 계산·진행 관리 코드 삭제(문구 22쌍 코드에서 사라짐, 번역 원본은 추출로 정리). `OfflineVectorMapDownloader.swift` → `OfflineVectorTileCache.swift`.
- 시험(시뮬레이터): `OfflineVectorTileTests` 17건 통과(가짜 연결 상태·받기 도구, `build/validation/MAP1108A03/unit-OfflineVectorTileTests-4.log`). 구조 검사 통과.
- 실기기: 와이파이에서 본 지역을 비행기 모드로 다시 열기, 셀룰러·저데이터 모드에서 저장 폴더가 안 늘어나는지, 지도 로딩 속도·끊김, 셀룰러 데이터 사용량.

### ALG1102A01 · SleepFusion 일원화 (2026-11-08)

- 따로 놀던 경로: 패키지 `SleepFusion.sessions`(앱에서 안 돎), 앱 `PhoneSleepFusion`(감지기 셋 최소 길이 5분·30분·1시간, 낮 제한 없음 — 낮에 폰이 가만히 있으면 수면, 5분 조각이 밤 전체 후보를 막음), `AppleWatchNapPolicy`(낮 창 따로), HealthKit 갱신 `SleepActualReconciliationEngine`(워치 수면이 들어와도 겹치는 휴대폰 수면을 안 지움).
- 단일 기준: 패키지 `SleepFusion`에 낮 창 9~21시·낮잠 4시간·휴대폰 수면 최소 30분, `isDaytime`·`isNap`·`acceptsPhoneOnly`·`phoneOnly`. `PhoneSleepFusion`·`AppleWatchNapPolicy`·HealthKit 갱신(`PhoneSleepFusion.droppingCovered`)·패키지 경로가 모두 이것을 거친다.
- 동작 변경: 휴대폰만으로 9~21시 안에서 시작·끝나는 수면은 버림, 30분 미만 휴대폰 후보는 중재 전에 버림, 건강 갱신에서도 워치·HealthKit과 겹치는 자동 휴대폰 수면을 바로 뺌(사용자 기록 유지). 낮잠 판정·원본·provenance·저장 형식 그대로. 제한: 20시에 누운 진행 중 휴대폰 수면은 21시 뒤에 보인다.
- 규칙 버전 `classifier-v1r2` → `classifier-v1r3`(지난 낮 오탐을 지우려 전체 기록 재계산 한 번).
- 원본 재생(대표 원본 21개·42밤): 휴대폰 수면 밤 38 → 38, 합계 7,396 → 7,311분, 낮 창 안 85 → 0분. 바뀐 밤은 AE321FD9 10-28 18:44–20:09(오탐) 하나, 같은 밤 23:05–01:25는 남음.
- 시험(시뮬레이터): 수면·분류·재생 8개 클래스 829건 실패 0·건너뜀 5(`build/validation/ALG1102A01/alg1102-after2.log`). 중간 실행 1건 실패는 UTC 자정을 밤으로 쓴 시험 날짜라 지역 자정으로 고침. 패키지 `swift test`의 `testTaxonomyV3HasHealthRunningAndSplitStudy` 2건 실패는 분류표 버전(5)과 기대값(3)이 어긋난 기존 실패로 보임(이번 변경 전 상태로 확인은 안 함). 구조 검사·import 경계 통과.
- 대표 판단 필요: 11-02 18:55–22:37 충전 정지 수면(21시를 넘겨 남음)이 오탐인지.

### ANI1104A01 · 위젯·잠금 화면 아틀라스 새 자세 (2026-11-08)

- 결과: 이미 반영됨. `TaptionHwarangPose` 33개 자세(`restCroissant`·`laptopWalk` 포함)가 위젯 아틀라스 세 털색(416×2112px, 64×33줄)과 Watch 자산 모두에 있다. 아틀라스는 dfe431e5(11-05)에서 다시 뽑혔고 그 뒤 고양이 그림 코드 변경 없음. 지금 코드로 다시 뽑은 세 장의 SHA-256이 저장본과 같다(`build/validation/ANI1104A01/ani1104-atlas-sha256.txt`). PNG·연결 변경 없음, 크기 영향 없음.
- 새 시험 `WidgetPoseAtlasTests`: 아틀라스 크기·칸마다 그림·지금 코드 그림과 알파 차이 2% 미만, Watch 털색×자세 그림 존재. 시뮬레이터 3건 통과, `TaptionPlanWidget` 빌드 성공(`ani1104-guard-test.log`·`ani1104-widget-build.log`).
- 실기기: 업무 휴식(크루아상)·업무 걷기 그림이 홈 위젯·잠금 화면·다이나믹 아일랜드·Watch에서 보이는지.

### INK1108A01 · 수묵 테마·도장·장소 도감 (2026-11-08)

- 대표 결정: 테마+도장+장소 도감 모두, 다크 모드에서도 한지 그대로, 핀 도장은 수묵 테마에서만, 랜드마크 반경은 종류별 기본값.
- 테마: 지도 스타일 「수묵」(`MapDisplayStyle.mapLibreInk`)을 고르면 `TaptionUITheme.ink`. 한지 #EFE6D2·면 #F8F2E4·선 #BFB39C·먹 #2B2925·보조 #5E574C·붉은 강조 #B8322A(흰 글자 대비 5.9:1, 보조 5.7:1 시험 고정). 지도는 한지 땅·옅은 회청 물·큰길만 가는 먹선·아이콘 투명도 0.32. OpenFreeMap 글꼴이 Noto Sans뿐이라 명조 느낌은 없음. 동결 파일을 늘리지 않으려 스타일 정의를 `MapHomeVectorStyle.swift`로 옮겨 `MapHomeVectorMap.swift` 1,347 → 880줄.
- 도장: 그날 `PlaceStay.placeKey == FrequentPlace.stablePlaceKey`인 머묾이 있으면 도장(머무는 중·자정 넘김 포함). 家·社·學·食, 그 밖은 이름 첫 글자(없으면 印). 찍힌 곳 붉은 도장 −8°, 아직은 점선. 머문 기록에서 매번 구하는 표시 값이라 SQLite·설정·백업 형식 그대로(새 저장값은 스타일 문자열 `mapLibreInk`뿐, 옛 빌드는 모르는 값을 애플맵으로 읽음 — 시험).
- 장소 도감: 메뉴 > 기록 > 「장소 도감」. 위치 정한 등록 장소 + 랜드마크 52곳 카드, 가 본 곳 색·도장, 아직 흑백·점선, 「찍은 도장 N · 남은 곳 M」. 랜드마크 반경은 건물 500m(25곳)·동네·해변 2km(12곳)·넓은 자연 5km(15곳).
- 시험(시뮬레이터): 에이전트 131건(InkWashThemeTests 12 포함) 통과, 합친 뒤 전체 단위 시험 XCTest 2,243건 실패 0·건너뜀 19, Swift Testing 51 통과(`build/validation/INK1108A01/unit-full-1.log`). 반경 변경 뒤 `InkWashThemeTests` 12건 통과(`landmark-radius-1.log`). 새 문구 9개 12개 언어. 화면 `build/validation/INK1108A01/ink1108-*.png`(도감은 견본 데이터).
- 미확인(실기기): 실제 도착 시 도장, 날 바뀌면 점선, 기록 많을 때 도감 여는 속도, 수묵 지도 가독성, 다크 모드 한지 유지.

### RFT1108A01 · 코드 리팩토링 상위 3개 (2026-11-08)

- 대상: 구조 지표의 가장 큰 파일 중 작업 중인 지도 홈·검색·튜토리얼과 겹치지 않는 셋. 동작·화면 문구 그대로, 코드는 옮기기 위주.
- `RecordSummaryEngine.swift` 2,988줄 → 10개 파일(최대 674줄: 분류 정책·기록 묶기·리포트 보관·하루 덮기·구간 교정·기간 칸·차트·메모 표식·일과·시계). 중복 4곳 모음(분석 범위 분기 6곳 → `RecordAnalysisScope.categoryID(for:)`·`phase(_:)`, 분류 사전 2곳, 밀리초 ID, ISO8601 칸 ID). 원본과 줄 단위 비교에서 빠진 것은 MARK·import뿐. 관련 9개 클래스 1,188건 통과.
- `DetailViews.swift` 2,900줄 → 9개 파일(최대 757줄: 빠른 동작·메모 상세·고양이 고르기·추정 상세·위치 타임라인·위젯 미리보기·분류 설정·앱 이름표·공용). "구간과 겹치는 항목 골라 시작순" 7곳 → `Array.overlapping(_:by:)`, 구간 비율 2곳 → `TimeSpan.clampedFraction(of:)`, `TravelMode.systemImage` 별칭 제거. 문자열 리터럴 전후 차이 0건. 앱 Debug 빌드, `MovementNameTests` 통과.
- `ReviewView+Clock.swift` 2,165줄(앱 최대 타입) → 6개 파일(최대 522줄) + 순수 계산 `ReviewClockGeometry`·`ReviewClockOpacity`(새 `ReviewClockGeometryTests` 7건). 문자열·함수 목록 전후 같음. `TimeScaleTests` 포함 185건 통과. 최대 타입 지표 2,162 → 2,127.
- 동결 목록에서 1,200줄 아래가 된 두 파일 항목 삭제, 구조 검사 통과.
- 합친 뒤 전체 단위 시험(BOKKI-iPhone11): 처음 세 번은 시험 러너가 연결 전에 멈추거나 앱 실행 실패(`unit-full-1~3.log`), 앱을 직접 띄우면 정상. 15:53 실행 중 MapLibre 내부 스레드 SIGSEGV 기록 1건(`~/Library/Logs/DiagnosticReports/TaptionPlan-2026-11-08-155327.ips`). 시뮬레이터를 지운 뒤 XCTest 2,231건 실패 0·건너뜀 19, Swift Testing 51건 통과(`build/validation/RFT1108A01/unit-full-4.log`). MapLibre 종료는 이번 실행에서 다시 나오지 않았다.
- 미확인: 화면이 예전과 똑같이 보이는지(눈금판·직선 시간표·상세 화면) 실기기·화면 확인.

### TRV1108A01 · 도시 요약 여행 지도 영상 (2026-11-08)

- 1 스타일: 재생 영상 시트에서 「경로 재생 / 도시 여행 지도」. 기록에 시·군 이름이 없어 위치 표본·체류를 앱에 넣은 Natural Earth 도시 목록(7,342곳)의 가까운 도시(35km, 큰 도시 가중)로 묶고, 45분 넘게 머문 곳만 들른 도시. 구간 수단은 도시 사이 이동 기록의 거리 최대 수단(없으면 멀고 빠르면 비행기, 나머지 자동차). 카메라 고정, 구간을 좌우로 번갈아 휘는 곡선으로 하나씩 그림(비행기 점선), 수단 아이콘·현재 도시 고리·이름표 겹침 피함, 맨 위 「서울 → … · 도시 수 · 기간 · 총 거리」. 길이 1초 + 구간마다 2.3초 + 2.5초, 60초 상한.
- 2 바탕: Natural Earth(공개 도메인, 저장소 태그 v5.1.2 GeoJSON) 세계 1:110m + 동아시아 1:10m(Douglas–Peucker 0.003°), 화면이 동아시아 안일 때만 1:10m. 색은 팔레트·다크 여부에서 중간 톤(L* 25~85 시험). 「Natural Earth」 표기. 번들 +460,173B(`ne-basemap.bin` 117,991B, `ne-cities.tsv` 342,182B). 생성 `python3 -I scripts/natural-earth/build.py --cache <폴더>`(두 번 같은 바이트).
- 3 직접 입력: 「내 기록 / 직접 입력」, 「경로 편집」 목록 편집기(도시 추가·삭제·순서·수단·날짜), 도시 검색은 앱 안 목록 → `MKLocalSearch`(현재 위치 둘레). 새 도시 기본값은 다음 날·거리로 수단(350km 이상 비행기, 80km 이상 기차, 그 밖 자동차 — 부산→제주는 기차로 잡혀 고쳐야 함). 「직접 고치기」로 기록 여행을 초안으로 복사. 초안은 `UserDefaults` JSON만.
- 4 세로 MP4: 기존 저장은 1080×1920 HEVC였지만 그릇이 MOV였다. `MapHomePlaybackVideoWriter` 기본을 `.mp4`로 바꿔 기존 하루·여러 날 영상도 MP4. 새 스타일도 1080×1920·30fps·HEVC MP4, 사진 저장은 기존 경로.
- 시험(시뮬레이터): `TravelMapTests`·`TravelMapVideoRenderTests`·`MapHomeRangePlaybackTests` 47건, `MapHomePlaybackMusicTests` 11건 통과(실제 파일의 `ftyp`·9:16·코덱 확인 포함). 구조 검사 통과. 새 문구 20개 12개 언어. 렌더 프레임 `build/validation/TRV1108A01/snapshots/travel-map-3.png`(0~2는 이름표 고치기 전). 로그 `build/validation/TRV1108A01/`.
- MOV·MP4 속도 비교(대표 질문, Mac에서 1080×1920 HEVC 370프레임 3회): MOV 1.46~1.48초, MP4 1.45~1.46초로 같다(압축이 시간을 쓰고 그릇은 차이 없음). 공유 호환이 넓은 MP4 유지.
- 미확인: 실기기 렌더 시간(4구간 약 12초·370프레임), 사진 앱 저장·재생, 기존 영상 MP4 전환 뒤 저장, 실제 기록 기간의 도시 뽑기, 시트·편집기 화면. 날짜변경선을 넘는 여행은 다루지 않음.

### SUB1108A01 · 지하철 탄 구간은 선로로만 그리고 재생·거리도 선로 (2026-11-08)

- 원인: 공백을 따로 그린 게 아니라 지하철 노선 모양이 두 가지였다. 파란 선만 `SubwayTrackCatalog.following`(실제 선로)이고, GPS 끊긴 조각·회색(미확인) 발자국(`subwayGapRoutes`·`subwayGapPoints`)·확정 노선·재생 위치(`subwayGapCoordinate`)는 역과 역을 직선으로 이은 좌표를 썼다. 그래서 회색 발자국이 선로 옆 직선으로 찍혔다. 재생은 탑승 중 5분 이하로 떨어진 GPS 두 점의 직선 프레임을 먼저 따라갔고, 거리는 역 직선 길이의 시간 몫이었다. 11-05는 환승으로 두 조각(22:30–22:32, 22:36–22:53)인데 같은 6개 역 노선이라 첫 조각(2분)이 노선 전체 14.2km를 그렸다.
- 수정(`SubwayRideTrack.swift`): 지하철·기차 탑승의 선로 좌표·길이·겹침 판정, 선로 위 투영·조각 자르기(양 끝은 탑승 직전·직후 5분 안 선로 300m 안 GPS, 없으면 노선 처음·끝). 선 조각·회색 발자국·확정 노선·재생 위치 모두 선로 좌표. 탑승 중 재생은 직선 프레임보다 선로 우선(기차 포함). 오늘 화면의 `gps-gap` 예상 경로는 탑승과 겹치면 안 그림. 거리는 선로 길이 × 같은 탑승(같은 노선·20분 안 조각) 안 시간 몫, 분류 끝 단계와 하루 요약·카운터에서 같은 계산. 저장 구간·원본은 그대로.
- 판단(대표 확정 2026-11-08: 선로 위에 둠): 회색 발자국을 지우지 않고 선로 위로 옮겼다(MAP1106A01의 경로 변경·삭제 메뉴 유지). 탑승 구간 회색 발자국 자체를 없애려면 `MapHomeUnconfirmedPaws.plan`의 `gapTravel`에서 탑승을 빼면 되고, 그 메뉴는 사라진다.
- 11-05 원본 재생 전후: 회색 발자국 선로 이탈 최대 882m/964m → 0m, 재생 이탈 평균·최대 139/855m·152/973m → 0/0m, 그린 선 조각 14,169m+6,981m → 2,075m+5,574m(탄 몫만), 지하철 거리 11,378m → 14,154m(선로 14,169m), 하루 이동 거리 37,973m → 40,749m.
- 시험(시뮬레이터): 새 `SubwayRideTrackTests` 6, `RouteTimelineDataTests` 134, 관련 9개 클래스 1,121건 통과(건너뜀 5). 앱 Debug 빌드(시험에 포함). 구조 검사 통과. 로그 `build/validation/SUB1108A01/`(`replay-before.log`·`tests-after-2.log`·`tests-related-2.log`). 실기기 미확인.

### OVW1108A01 · 전체 덮기 대표 결정 6건 (2026-11-08, OVW1026A01 이어받음)

- 1 상세활동: 덮기 창에 「상세활동도 지움」(기본 꺼짐). 켜면 실제로 바뀌는 대분류 클립 안 상세를 지우고(경계는 갈라 안쪽만) 지울 수를 미리 보인다.
- 2 직접 입력: `ActualRecord.userOwned`(수동·`manuallyCorrected`·`lockReason == .user`·교정표, 예전 클립 덮개 포함)가 범위에 있으면 「함께 덮기 / 직접 입력 N개 건너뛰기 / 취소」. 건너뛴 원본 구간은 덮지도 합치지도 저장 요청도 없음, 편집기 위 4초 알림.
- 3 수면: 사라지거나 생기는 수면 분을 소수 첫째 자리 시간으로 「수면 N시간이 바뀝니다」, 변화 없으면 숨김.
- 4 한 번에 저장: `saveClipEditBatch(main:detail:)`가 요청을 값에 차례로 반영(`ActivitySectionEditStaging`)한 뒤 `persist()` 1회. 실패·되읽기 실패면 메모리(그 사이 다른 변경이 있으면 이번 편집의 역만)·저장소를 편집 전으로, 편집기는 열린 채 알림. 메인에 합칠 때 브랜치 기반이 옛 코드라 빠져 있던 「전체 기록을 불러온 뒤에만 저장」 막기(NLE1103A04)를 다시 넣었다. 요청마다 저장하던 `applyClipEditRequests`는 지움.
- 5 합치기: 같은 원본 구간끼리만(동작 그대로) + 창 안내와 회귀 시험.
- 6 되돌리기: 저장 성공 시 `userEditUndoHistory` 한 칸(자동 기록 표시 사본·지운 상세·확정 수면 포함), 되돌리면 전부 복원(시험).
- 함께 고침: 대분류 요청의 확정 수면을 가장 긴 조각 하나로 판단하던 것을 조각마다로(클립 편집 모든 대분류 저장에 적용). 상세 요청은 예전대로.
- 시험(시뮬레이터): 새 `NLEOverwriteBatchTests` 8 + `NLETrackTests` 63 통과, `FeatureEngineTests` 693 통과, 구조 검사 통과(편집기 동결 예산 1245 → 1213). 새 문구 11개 12개 언어. 로그 `build/validation/OVW1108A01/`. 화면 시험·실기기 미실행.
- 위험: 되돌리기 칸이 자동 기록까지 담아 저장마다 전체 기록 비교 1회(실기기 약 2만 8천 행). 예전 클립 덮개도 직접 입력으로 세어 확인 창이 자주 뜰 수 있음. 건너뛰기를 고르면 창에 보인 수면 시간이 실제보다 클 수 있음.

### MAP1108A02 · 벡터 지도 오프라인 내려받기 (2026-11-08, CTR1103A02 이어받음)

- 대표 결정: Apple 지도 타일은 계속 저장하지 않고 앱의 벡터(OSM) 지도만 오프라인 저장.
- 제공처: OpenFreeMap(`tiles.openfreemap.org/planet`). 약관(openfreemap.org/tos·FAQ)은 한 번에 3,000 타일 또는 50MB 이하·병렬 4 이하·앱을 밝히는 User-Agent 조건으로 오프라인 영역 저장을 허용하고, 그 밖의 대량 수집은 금지.
- 구현: 보이는 벡터 지도 영역의 z(기본 8~14, 최대 14) 타일을 받아 `Application Support/OfflineVectorMap`(iCloud 백업 제외)에 파일로. 한 번 3,000개·추정/실측 50MB 상한, 전체 300MB·1만 파일 LRU, 메모리 경고 시 색인만 비움. 병렬 2·요청 간 0.1초, User-Agent `BOKKIPlan-OfflineMap/<버전> (iOS)`. `OfflineVectorTileURLProtocol`을 MapLibre 세션에 끼워 저장본이 있는 타일은 먼저 쓰고, TileJSON·글꼴·아이콘은 오프라인일 때만. 취소·이어 받기·전체 삭제. 메뉴 > 화면 > 표시에 「오프라인 지도」. SQLite·MapKit 무관.
- 시험(시뮬레이터): `OfflineVectorTileTests` 16건 통과(가짜 fetcher, 실제 네트워크 없음). 앱 Debug 빌드, 구조 검사 통과. 새 문구 18개 12개 언어 추가(`check.py` 실패 0). 로그 `build/validation/MAP1108A02/test-OfflineVectorTileTests-2.log`.
- 미검증: 실기기 내려받기, 비행기 모드에서 저장 타일 표시, MapLibre가 URLProtocol을 실제로 거치는지(세션 설정 시점), MapLibre 자체 캐시와의 관계, 시트 화면. 넣지 않은 것: 등록 장소+반경 영역 선택, 영역별 목록, 저장 타일 만료.

### LCH1108A01 · 시작 지연(빌드 251~254 이후 약 2초) 원인 (2026-11-08, ALL1108B01)

- 결론: 코드 회귀가 아니라 비교 조건이 섞였다. 로그 환경 헤더로 기기가 둘(A: 대표 일상 폰, B: 다른 기기·10-30~11-01만)이고, 252–256 느린 시작 99건 중 97건이 B(행 수 비슷한데 해독 500–1,500ms로 A의 약 5배). 기준 381ms는 249·250의 몇 분 간격 따뜻한 재시작 값이었다.
- A 기기 공백 뒤 첫 시작만 비교: 244–246 0.55–0.7초(26–28k행) → 256–285 0.95–1.9초(34–38k행). 늘어난 몫은 `repository_local_load` read_ms. 같은 `records` 표의 HealthKit 원본 약 126만 행을 차가운 캐시로 흩어 읽는 비용으로 추정(미검증). 250~255 사이 저장소 코드 변경 없음, 시작 중 메인 스레드 지연 5–30ms.
- 수정(동작 변경 없음): `initial_launch_started`에 `device_model`·`idle_s`(직전 세션 뒤 쉰 초)·`prewarmed`, 진단 환경 헤더에 `device_model`. 건강 비공개 처리에서 지워지지 않는 시험 포함.
- 로그 질문: LCH1027A08 `timeline_window` 1,142건 있음. LCH1028A01 10–31초 시작은 245 이후 사라짐(양보 있음 중앙값 3.13초·없음 1.59초). RBK1028A01 저장 뒤 다시 읽기 245 27/27 → 255 이후 0(클립 편집 경로는 로그 없음). BGR1028A01 `user_error` 0건, 실패 30건 모두 240–244, 17건이 잠금 중 HealthKit 거부(`refreshHealthData` showErrors 경로 추정). ARC1030A03 `daily_card_schedule` 143건 모두 권한·예약·08:00 정상 — 전달 안 된 원인은 로그로 안 보임. GPS1105A01 빌드 266에서 정지 뒤 깨우는 이벤트 없음·폰 움직임 없음, 머무름 구역은 283부터.
- 두 번째 기기(B)는 대표 확인으로 아이폰 18 Pro Max(시험기). 그 기기는 시험 때 앱이 Debug 시험 호스트로 바뀌어 느려지므로, B의 느린 시작은 Debug 빌드 영향으로 본다.
- 시험(시뮬레이터): `DiagnosticsLogSupportTests` 18건 통과, 앱 Debug 빌드, 구조 검사 통과. 로그·분석 `build/validation/LCH1108A01/`. 실기기에서 새 필드 기록 확인 필요. 제안(미구현): HealthKit 원본을 다른 표로 분리해 차가운 read 줄이기 — 스키마 변경이라 별도 요청.

### SRC1108A01·INF1108A01·BAR1108A01 · 현재 위치 기준 검색·(i) 내리기·하단 메뉴 입체 바탕 (2026-11-08)

- SRC1108A01 원인: 검색 범위 중심이 보고 있는 지도이고 Apple 검색의 범위는 '우선'일 뿐이라 미국·홍콩 결과가 섞였다. Apple 검색은 이름 앞부분으로 찾아 「사이언스」로 「LG사이언스파크」가 안 걸렸고, 앱 안 자료는 등록 장소·지하철역만 찾았다.
- SRC1108A01 수정: 중심을 현재 위치(최소 0.5°, 약 55km)로, 추천·검색 모두 `regionPriority = .required`로 먼저 찾고 없을 때만 `.default`로 다시(`MapHomeSearchRunner`, `MapHomeSearchCompleter`). Apple 결과는 현재 위치에서 가까운 순. 다녀온 곳(`snapshot.places`의 건물·장소 이름)을 중간 글자로 찾아 등록 장소 다음·지하철역 앞에, 무리마다 가까운 순. 튜토리얼 장소 고르기(다녀온 곳 결과도 바로 저장)·대중교통 지점 검색에도 같은 방식. 새 문구 「다녀온 곳|Visited place」 12개 언어.
- INF1108A01: 출처 (i) 여백을 없어진 왼쪽 아래 원형 단추 기준(메뉴+62pt)에서 `메뉴 높이 + 8 − 안전 영역`으로. `updateUIView`에서 안전 영역이 정해진 뒤 맞춘다(동결 파일 줄 수 그대로).
- BAR1108A01: `MapHomeBottomBarShape`(알약 ∪ 위 가운데 반달, `Path.union`)·`MapHomeBottomBarBackground`(단추 팔레트 그라데이션·위쪽 반사·안쪽 선·바깥 선·그림자 두 겹). 반달 단추를 사진 층에서 하단 메뉴의 `safeAreaInset`으로 옮겨 넓은 화면에서도 메뉴 가운데에 붙는다(겹침 overlay로 두었을 때는 누름이 지도로 갔다).
- 시험(시뮬레이터 BOKKI-iPhone11): `MapHomeSearchPolicyTests`(현재 위치 중심·중간 글자·가까운 순 새로) + `MapHomeLiveMapTests` + `NLETrackTests` 162건 실패 0, 앱 Debug 빌드 성공, 번역 `check.py` 실패 0, 구조 검사 통과. 로그 `build/validation/SRC1108A01/unit-2.log`, `build/validation/BAR1108A01/unit-1.log`.
- 화면(시뮬레이터): iPhone에서 반달 묶음 테두리·(i) 위치, iPad에서 반달이 메뉴 가운데·누르면 링이 펼쳐지고 메뉴만 테두리(`build/validation/BAR1108A01/*.png`). 첫 누름이 한 번 안 먹은 적이 있어 실기기 확인 필요. 시뮬레이터는 한글 입력이 안 돼 실제 Apple 검색 결과는 미확인.

### CLP1105A01 · 등록 지점 걷기 반경 절반 규칙·흡수 줄 이름 (2026-11-08, ALL1108B01)

- 대표 결정: 등록 장소 반경 안 걷기는 그 곳 대분류에 흡수, 반경 밖으로 나가면 반경 절반 지점을 지난 때부터 걷기.
- 원인: 흡수는 엔진이 아니라 화면 파생(`MapHomePlaceFirstPolicy`)에서 머문 시간과 70% 겹침만 보고 했고 위치 반경은 보지 않았다. 흡수한 줄 이름은 `TimelineRowKind.title(forCategoryID:)`가 업무·식사에 nil이라 "걷기"로 남았다.
- 수정(`MapHomePlaceWalkRadiusSplit.swift`): 중심·반경 있는 등록 지점에 닿은 걷기를 앞뒤 2분 포함 GPS(정확도 100m 이하)로 본다. 정확한 표본이 반경 밖에 있었을 때만 "나갔다"로 보고, 절반을 넘은 때(직선 보간·분 반올림)부터 다시 절반 안으로 들어온 때까지만 걷기, 앞뒤는 대분류+상세 걷기. 절반~반경 사이 왕복은 안. 사용자 기록·표본 없음·중심 없음은 예전 규칙. 줄 이름은 `RecordClassificationCatalog` 대분류 이름으로. 원본·provenance 그대로(화면 파생만). Watch·위젯의 걷기 장소 판정은 그대로.
- 시험(시뮬레이터 BOKKI-iPhone11): 새 `PlaceWalkRadiusSplitTests` 9 + `MapHomeSidebarNoteTests`·`NLETrackTests` 79건 실패 0, 관련 분류·재생 클래스 733건 실패 0(원본 재생 7건은 자료 없어 건너뜀). 구조 검사 통과. 로그 `build/validation/CLP1105A01/clp-walksplit-1.log`·`clp-related-3.log`. 실기기·실제 원본 재생 미확인.

### RNG1108A01 · 하단 반달 손잡이 붙이기·메뉴 「사진(하단링)」 삭제 (2026-11-08)

- 원인: 반달(72×36pt)이 하단 메뉴 위 2pt(`reservedHeight + 2`)에 떠 있고 아래로 퍼지는 그림자 때문에 틈이 보였다. 링은 메뉴 「사진(하단링)」(`mapHomeShowsPhotoRing`, 기본 꺼짐)을 켜야만 나왔다.
- 수정(`MapHomePhotoRingTab`): 56×22pt, 하단 메뉴에 1pt 겹쳐 붙이고 그림자는 위로만, 누르는 자리는 위로 14pt 넓힘. 메뉴 토글·저장 키 삭제, 오늘 사진이 있으면 늘 반달로 접힌 채 시작하고 누르면 펼친다. 앱 시작 때 사진 권한 요청은 「사진(지도)」가 켜졌을 때만(링 때문에 권한 창이 새로 뜨지 않음 — 권한이 없으면 반달도 안 보임).
- 시험(시뮬레이터 BOKKI-iPhone11): `MapHomeLiveMapTests`·`NLETrackTests` 159건 실패 0, 앱 Debug 빌드 성공, 번역 `check.py` 실패 0(문구 1개 빠짐), 구조 검사 통과. 오늘 날짜·위치 EXIF 사진을 넣어 반달이 메뉴에 붙어 보이고 누르면 링이 펼쳐지는 화면 확인(`build/validation/RNG1108A01/folded-tab.png`·`opened-ring.png`). 실기기 미확인.

### REV1026A01·IPD1102A01·TUT1105A02 · UI 시험 실제 통과 (2026-11-08, ALL1108A01)

- REV1026A01 원인: 지운 시뮬레이터에서는 첫 실행 튜토리얼이 지도 위를 덮는다(UI 시험 프로세스에는 XCTestCase가 없어 건너뛰지 않음). `launchHome`은 없어진 옛 권한 시트의 「전체 건너뛰기」만 기다려 메뉴 버튼을 끝내 못 찾았다. 앱 문제가 아니라 시험이 낡았다. `UITestWait.reachMapHome`이 「바로 시작」·닫기로 튜토리얼을 닫고 시스템 권한 창을 거절한 뒤 메뉴 버튼을 기다린다.
- 언어 팩 시험: 홈을 `mapHomeDateBadge`로 찾고, 튜토리얼 19단계까지 넘기고, 넓은 화면 하단 바 위치를 실제 배치로 계산하고, 메뉴·패널을 ×로 닫는다(아래로 끌기로는 닫히지 않아 예전 iPhone 실행은 메뉴 0장으로 "통과"였다). 설정 앱으로 넘어가는 줄은 건너뛴다.
- IPD1102A01: 앱 수정 없음. 700pt 실패(546.8 > 410)와 듀오 메뉴 15pt 넘침은 REV1107A02의 한 열 메뉴로 사라졌다(600·700pt 패널 402.8pt). 듀오 안쪽 크기 669×951·951×669를 아이패드에서 `-debugViewportWidth/Height`로 확인해 넘침 없음. 실제 BOKKI-iPhoneDuo 시뮬레이터는 바깥 466pt 화면만 보여 넓은 화면 시험은 의도대로 건너뜀.
- TUT1105A02: 새 시험 `testCloseButtonClosesFirstRunAndReplay` — 첫 실행 2단계에서 닫기 → 지도, 다시 켜도 닫힘 유지. 다시 보기(메뉴 > 설정 > 다시 보기) 2단계에서 닫기 → 덮개 닫힘.
- 결과(각 클래스 전 시뮬레이터 지움, 병렬 끔): `TaptionPlanWideLayoutUITests` IPD-iPad11 7/7, BOKKI-iPhone11·Duo 1 통과·6 건너뜀(넓은 화면 전용). `TaptionPlanLanguagePackUITests`(ko) iPad·iPhone11 1/1(iPhone 47장). 튜토리얼 닫기 iPad·iPhone11 1/1. iPad 1회차에서 시험 시작 전 러너 abrt 1회, 같은 바이너리 2회차 통과. 로그 `build/validation/REV1026A01/agent-r1`~`agent-r4`.
- 남은 것: 언어 팩 시험은 ko만. 실제 듀오 펼침·분할 화면은 시뮬레이터로 못 본다(대표 실기기 확인).

### RIG1103A02·HMM1101A01 · 워치 낮잠 판정·지난 날짜 전체 재계산 (2026-11-08, ALL1108A01)

- RIG1103A02(대표 결정: 애플워치로 잰 낮 수면만): `AppleWatchNapPolicy` — 잠든 표본이 Apple Watch 등급이고 직접 입력이 아니며, 지역 10~20시 안에서 시작·끝, 3시간 이하, 그 밤(전날 18시~그날 12시)의 가장 긴 세션이 아니면 낮잠. 자동 건강·워치 수면 기록만 제목 `낮잠`·behavior `nap`으로 바꾸고 근거를 더하며 원 근거·`modelVersion`은 둔다. 규칙에서 벗어나면 수면으로 되돌린다. 사용자 기록·폰 정지 수면은 건드리지 않는다. 적용은 `SleepActualReconciliationEngine.applying` 한 곳(건강 갱신·워치 스냅숏 둘 다 지남).
- HMM1101A01(대표 결정: 전체 기간): `ClassificationRules.version = classifier-v1r2`로 날짜별 재계산 표식 버전을 올림(기록 `modelVersion`은 그대로). `ClassificationBackfill`이 오늘을 뺀 지난 날을 최신부터 하루씩, 진행을 `meta` 표식으로 남겨 이어 하고, 끝까지 돌면 `classification-backfill:<버전>`을 남긴다. 앱이 앞으로 오면 30초 뒤 utility로 시작, 날 사이 2초, 하루 갱신 중엔 기다리고 뒤로 가면 멈춘다. 하루마다 `refreshSensorTimeline(containing:)` → (건강 앱이 켜져 있으면) 그날 수면 다시 읽어 낮잠 붙이기 → `persist()`. 사용자 기록 보존은 기존 `prepare`·`mergingLockedClassifications`.
- 시험(시뮬레이터 BOKKI-iPhone11): 새 `AppleWatchNapPolicyTests` 9·`ClassificationBackfillTests` 7 + `ClassifierMigrationTests` 22 = 38건 실패 0. 관련 `FeatureEngineTests`·`TaptionActivityEngineAdapterTests`·`MapHomeStickmanTests` 776건(건너뜀 5) 실패 0. 구조 검사 통과. 로그 `build/validation/HMM1101A01/backfill-nap-*`.
- 기준 변경(대표 결정 2026-11-08): 9~21시·4시간 이하로 바꿈. `AppleWatchNapPolicyTests` 9·`ClassificationBackfillTests` 7 = 16건 실패 0(`build/validation/RIG1103A02/nap-9-21-1.log`).
- 위험·남은 것: 업데이트 뒤 첫 실행에 데이터 있는 모든 날을 다시 계산한다(1,000일이면 앱을 앞에 둔 시간으로 30분 이상). 실기기 발열·전력, 실제 워치 낮잠 원본 확인이 남았다. 마지막까지 돌면 실패한 날이 있어도 완료로 두고, 그날은 열 때 다시 계산된다.

### RVW1030A01 · 복원 원자성·백업 조각 크기 암호화(TAPTBK03) (2026-11-08, ALL1108A01)

- 새 형식 TAPTBK03: 헤더 평문은 형식·버전·KDF(알고리즘·솔트·반복)·봉인뿐(키 집합 시험으로 고정). 봉인 헤더는 1024바이트 배수로 채워 행 수·시간대 길이가 새지 않는다. 프레임은 `봉인 길이 u32` + 봉인이고, 코덱·압축 전 크기·본문 길이는 봉인 안. 봉인 평문 길이를 Padmé로 맞춰(부풀림 최대 11.7%, MB 프레임 3% 이하) 길이로 새는 정보를 O(log log L) 비트로 줄였다. 아직 보이는 것은 프레임 수와 총 크기. 6자리 비밀번호·KDF는 그대로.
- 옛 TAPTBK02는 계속 읽는다(대표 결정, AGENTS.md에 예외로 적음). 새 백업은 3으로, 내용이 같아 다시 쓰지 않는 2 파일은 2로 남는다. `scripts/taption-backup-decode.py`가 2·3을 읽는다(그동안 `version != 1`만 받고 원본 이벤트 줄에서 멈추던 결함도 고침).
- 복원 원자성: 백업을 `.taption-restore-staging/<uuid>/staging.sqlite`에 끝까지 풀어 트레일러 행 수·SHA-256을 확인한 뒤 ATTACH + `BEGIN IMMEDIATE` 한 트랜잭션으로 합친다(`TaptionStoreBackupRestore.swift`). 커밋 전 실패(통신·복호화·잘림·충돌·디스크·취소)면 저장소 그대로, 준비 파일 삭제. 메모 저장소는 다른 파일이라 표시를 남기고 커밋 뒤 합치며, 끊기면 다음 엔진 작업에서 마저 합친다.
- 시험: `swift test` TaptionPlanStore 16건(새 8건: 2 고정 파일·3 왕복·Padmé·변조·틀린 비밀번호·헤더 필드), 앱 `TaptionBackupV2Tests`·`AppModelBackupConnectionTests` 53건(새 6건) 실패 0, 구조 검사 통과. 로그 `build/validation/RVW1030A01/rvw1108-*`.
- 제한: 메모 쪽은 커밋 뒤 단계라 즉시 원자적이지 않다. 복원 중 준비 파일만큼 디스크가 더 든다. 실기기·실제 iCloud 파일 미확인.

### SML1108A01 · 작은 코드 항목(GRW1021E01·CARD1022N01·NLE1105A01·REV1102A01·MLG1105A02·ANI1104A01·STK1104A01) (2026-11-08, ALL1108A01)

- GRW1021E01: 생성 스크립트가 없어 같은 96×96 SVG 틀로 `Landmark_kr_namsan`(언덕 위 탑)·`Landmark_kr_hallasan`(눈 덮인 화산·화구호) 추가. 앱 안 모습은 미확인.
- CARD1022N01: 고르기 목록의 「사진」이 값이 안 채워져 늘 0이었다 → 하루 사진 수(이미 허용된 경우만, 권한 창 없음)와 「메모 수」를 채운다(`MapHomeCardMetricOption`, `ApplePhotoLibraryService.momentCount`).
- NLE1105A01: 파생 걷기 상세를 고쳤을 때 저장 요청 하나·구간 600–700 업무/700–730 회의/730–900 업무, 지우면 업무로 되돌아오는 시험 추가.
- REV1102A01 원인·수정: 위치 '사용 중' 창이 12초 넘게 열려 있으면 '항상' 요청을 보내지 않고도 보낸 것으로 기록해 영영 막혔다. 실제로 보낼 때만 기록하고, 튜토리얼 뒤 한 번 허용(`LocationAlwaysUpgradePolicy`).
- MLG1105A02: 모든 벡터 스타일의 모든 글자 레이어(번지 제외)가 영어일 때 `name:en`을 먼저 읽는지 실제 스타일 JSON으로 잠그는 시험 추가.
- ANI1104A01: 업무 휴식(`restCroissant`)·업무 걷기(`laptopWalk`) 자세는 이미 아틀라스 행에 있다. 위젯 아틀라스 PNG가 11-05에 갱신돼 있어 새 자세가 들어 있을 가능성이 크다. 다시 뽑기는 시험이 돌지 못해 못 했다.
- STK1104A01(측정, Release generic iOS 서명 없음, 3b19339d): `.app` 167,756KB(얇게 하기 전), 본 실행 파일 88,058,624B, `Assets.car` 12,541,752B(7.3%). 스티커는 코드로 그려 `Assets.car` 몫 0%, 스티커 소스는 컴파일 산출물의 약 2.0%. `build/validation/STK1104A01/summary.txt`.
- 시험: 디스크가 가득 차(ENOSPC) 이 묶음의 단위 시험은 끝까지 돌지 못했다. 합친 뒤 전체 단위 시험에서 확인한다.

### OPT1102A01 · 재생 프레임에서 고정 레이어 떼어 내기 (2026-11-08, ALL1108A01)

- 원인: 재생 중 60Hz 오버레이 평가마다 발자국 ForEach(수백 개)·장소 핀 본문(집 핀 클로저로 비교 실패)·집 땅 칸 계산·구역 필터·발자국 시각 필터가 다시 돌았다. 코디네이터 CALayer는 있었지만 값을 넘기는 곳이 없었다.
- 수정(`MapHomePlaybackStaticLayers.swift`): 발자국 묶음은 generation 불변 값(열쇠에 재생 분 없음)으로 캐시하고 재생 중에는 코디네이터 레이어(`layerPawprints`)가 그린다. 안개는 시각 정렬 색인으로 같은 집합을 고른다. 장소 핀·구역 고리·집 땅은 `.equatable()`로 위치만 바뀌면 본문을 다시 평가하지 않는다.
- 보이는 차이: 재생 중 발자국 레이어가 SwiftUI 오버레이 아래라 집 땅 칸·구역 고리가 발자국 위에 그려진다(재생이 아닐 때는 같음). 재생 중 발자국 접근성 동작 없음.
- 시뮬레이터 새 시험 7건 + 기존 109건 통과, 구조 검사 통과, 동결 파일 무변경. 로그 `build/validation/OPT1102A01/static-layers-*`.
- 남은 것(실기기): 아이폰 18 프레임 측정(`scripts/playback-bench.sh`), 겹침 순서 눈 확인, Release 크기, AirPods 재생 알림.

### ARC1103A01 · 안 6·A안 나머지·B안 일부 (2026-11-08, ALL1108A01)

- 안 6: 지도 홈 본문이 읽지 않는 `@State` 25개(작업 핸들·세대 번호·재생 시각·경로 통계)를 관찰하지 않는 `MapHomeViewWork`(`MapHomeView+Work.swift`)로 옮기고 예전 이름의 전달 속성을 둠. `@State` 680→657, `stride.MapHomeView` 6,424바이트.
- A안: 대부분 11-05에 이미 `SensorTimelineDerivation`으로 들어가 있었고, 남은 경로 측정값 모으기·장소 이름표를 백그라운드로(`Task.detached` 수 변화 없음). 활동 배열이 같으면 `snapshotRevision`을 올리지 않는다.
- B안: 앱·시험 전용 타입 3개를 `WidgetAppOnly.swift`로 옮겨 `WidgetShared.swift` 1,977→1,850행(예산 낮춤). 나머지 공유 타입 패키지 이동은 Phase 2와 묶임.
- 시뮬레이터 791건 실패 0·건너뜀 5, 앱·iPhone 위젯·Watch 위젯 빌드 성공, 구조 검사 통과. 로그 `build/validation/ARC1103A01/*-1108*`. 실기기 시작·저장 수치는 미측정.

### RVW1030A01·NLE1103A04 · 저장 실패 되돌리기·같은 장소 합치기·불러오기 전 저장 막기 (2026-11-08, ALL1108A01)

- 되돌리기(`AppModel+EditRollback.swift`): 활동·시간 교정, 조각 교정, 미확인 분류, 기록 삭제, 클립 적용, 계획 추가·수정·이동·길이·삭제, 장소 확정이 저장에 실패하면 편집 전으로 되돌리고(그 사이 다른 변경이 있으면 이 편집 차이만 거꾸로) 실행취소 항목을 지운 뒤 알린다. 취소로 끝난 저장은 조용히 되돌린다. 전체 스냅샷 저장은 순번(`SnapshotWriteLedger`)으로 뒤에 더 새 저장이 줄 서 있으면 옛 값을 쓰지 않는다.
- 같은 장소 합치기(`PlaceStayMergeEngine`, 층 판정 뒤): 중심 50m 이하·틈 10분 이하면 하나로. 남는 쪽은 등록 지점 > 이름 있는 곳 > 이름 없는 곳, 같으면 긴 쪽. 사용자 확정·걷기·이름이 다른 두 곳·다른 등록 지점·층이 다른 곳은 합치지 않는다.
- 클립 편집 「적용」은 그날과 전체 기록을 다 읽기 전에는 꺼지고(`NLEClipSaveGate`), 모델도 그 전에는 바꾸지 않는다.
- 시뮬레이터 새 시험 13건 + 관련 기존 774건(2 건너뜀) 실패 0, 구조 검사 통과. 로그 `build/validation/RVW1030A01/w1108/`.
- 제한: 장소 이름 수정은 동시 변경이 있으면 되돌리지 못하고 알림만 뜬다. 끌기로 이어 붙인 계획 이동은 실행취소 항목을 남긴다. 장소 합치기는 재계산된 날의 `places`에 반영된다(실기기 미확인).

### RPY1108A01 · 원본 재생 회귀(HMM1101A01·ALG1102A01·MEAL1103A1·CLP1105A01·RFA1105A02) (2026-11-08, ALL1108A01)

- 원본: 지정 폴더에는 없어 대표 iCloud `Taption-Raw-2Days-*.json` 21개를 저장소 밖에서 썼다. 등록 장소는 체류 근거로 되살렸다(식당 반경 40m는 가정).
- HMM1101A01: 21개 중 버스 이동이 없어 버스 판정은 미검증(버스 원본 필요). 사용자 편집 날 3개는 재계산 전후 사용자 기록 동일, 혼합 판정 차이는 11-04 09:25–09:26 1분(걷기→자동차) 하나. 172681F1에 같은 수동 기록이 id만 다르게 최대 5벌(NLE1103A04 중복과 같은 모양, 뒤 파일에는 없음).
- ALG1102A01: 남은 5개 재생에서 사용자 기록·원본 해시 보존. 임시 경로 요청 0건이라 도로 매칭은 실제 자료에서 돈 적이 없다. AE321FD9 10-28 18:44–20:09 폰만으로 잡힌 수면은 오탐으로 보이나 라벨 없음. SleepFusion 일원화는 하지 않음.
- MEAL1103A1 원인·수정: 회사로 묶였을 때 잠긴 자동 `근무`가 등록 식당 근거의 새 식사 판정을 덮었다. `RestaurantMealActualEngine.freshWins` 추가(사용자 기록이 아니고 식당 근거가 있으면 새 판정). 편집 전 원본은 11:53–12:39 식사로 나온다. 편집 후 원본은 10:06–19:34 전체가 수동 업무라 식사가 나오지 않는다(사용자 우선 — 클립 편집이 그때 화면의 잠긴 근무를 수동으로 굳힌 것으로 추정).
- CLP1105A01: 11-04 재생 기대대로(회사 안 걷기 = 업무+상세 걷기, 식당 = 식사). 걷기를 흡수한 대분류 블록 제목이 "걷기"로 남는 문제(`TimelineRowKind.title(forCategoryID:)`가 work·eating에 nil) 발견, 미수정.
- RFA1105A02: 11-01 저장 비교값과 4일 모두 같음(일치율·저장 구간·혼합·사용자 기록).
- 새 시험 4건(`RawReplayRegressionTests`, 익명화 조각) 포함 관련 10개 클래스 855건 중 842 통과·13 건너뜀(환경변수 재생)·실패 0. 로그 `build/validation/<ID>/rpy1108-*`.

### LNG1104A01 · 워치 언어 전달·12개 언어 AI 검수 (2026-11-08, ALL1108A01)

- 원인: iPhone은 payload `languagePreference`로 고른 언어를 보내고 있었지만 워치 번역 표가 워치 앱 그룹 값만 읽어 워치 기기 언어로 보였다. 위젯은 처음 읽은 선택을 붙잡고 있었고, 언어를 바꿔도 위젯·워치가 바로 갱신되지 않았다.
- 수정: 워치가 payload를 적용·복원할 때 `AppLanguagePreference.adoptPhoneSelection`(바뀐 때만 저장, nil·모르는 값은 자동). 위젯 둘은 `UITextPack.reloadSelection()`. iPhone 언어 메뉴에서 고르면 위젯 payload 재생성·워치 전송·타임라인 재로드. payload 형식 무변경.
- 시험: `swift test` TaptionWatchSync 23건 통과(새 2건), 앱 `FirstRunTutorialTests`+워치 payload 3건 20건 통과, 워치 스킴 빌드 성공. 로그 `build/validation/LNG1104A01/watchlang-*`.
- 번역 AI 검수(사람 검수 대신): 12개 언어 2,756항목 전부 읽고 649건 수정(ja 56·zh-Hans 41·zh-Hant 59·de 55·fr 30·it 71·es 24·pt-BR 21·vi 28·id 51·th 113·hi 100). 용어 통일(대분류·상세 활동·Live Activity), 오역(it 시급→'Orario', fr rest→'le reste', th '그날'→'오늘' 등), hi에 남은 영어 18건. `check.py` 실패 0. 기록 `build/validation/LNG1104A01/review-2026-11-08.md`.
- 남은 것: Apple 공식 용어 일부(수면 단계·'My Watch')와 버튼 잘림은 화면 확인 필요.

### LOGFIX1108A01 · 로그 분석으로 찾은 세 가지 수정 (2026-11-08, ALL1108A01)

- BGR1028A01: 잠금 중 HealthKit "보호 데이터 접근 불가"(HKError 6)는 배너를 띄우지 않고(`HealthRefreshErrorPolicy`), 보호 데이터가 없으면 읽지 않고 미뤘다가 잠금이 풀릴 때 한 번 다시 읽는다(`health_refresh_deferred`·`health_refresh_retry_after_unlock`). 배경 갱신 종료 기록에 `user_error`(120자)·`user_error_state`·`user_error_category`.
- GPS1105A01: 머무름 구역은 0.5m/s 미만으로 2분 머물렀거나 동작 센서가 멈춤일 때만 건다(`StayRegionArmingPolicy`). 위치·방문으로 깨어나 구역을 벗어났을 때 `startUpdatingLocation`은 iOS가 멈춘 경우에만 부른다(`LocationPauseRegionPolicy`). 구역 이탈 이벤트는 예전처럼 다시 켠다. `sensor_stay_region_armed`에 `trigger`.
- ARC1030A03: 하루 카드 알림을 누르면 `daily_card_tapped`(전달→탭 초), 앱이 앞일 때 받으면 `daily_card_presented`.
- 시뮬레이터 97건 통과(새 3개 클래스 15건 + 센서·머무름·저장소 기존), 구조 검사 통과. 로그 `build/validation/LOGFIX1108A01/`.
- 남은 것(실기기): 이동 중 구역 걸기 횟수가 줄었는지, 잠금 중 배경 갱신에 배너가 없는지, 멈춰 있는 동안 위치가 거의 오지 않아 2분 조건이 늦게 차는지.

### BGM1104A02 · 곡 끝 무음·곡 유사성 (2026-11-08, ALL1108A01)

- 측정(ffmpeg): 앞 무음은 10곡 모두 약 0초. 끝은 디지털 0이 아니라 잔향 꼬리로, 진폭 0.01 아래가 0.81~1.62초.
- 수정: 파일은 그대로 두고 `MapHomePlaybackMusicStream.audibleLength`가 끝에서 거꾸로 훑어 진폭 0.005(약 −46dB)를 넘는 마지막 표본까지만 반복 길이로 쓴다. 기존 2,048프레임 이음 크로스페이드가 그 자리에서 돈다. 잘린 꼬리 0.64~1.61초. 반복 주기가 그만큼 짧아진다.
- 시뮬레이터 `MapHomePlaybackMusicTests` 12건 통과(새 `testLoopLengthDropsTrailingSilence` 포함), 구조 검사 통과. 로그 `build/validation/BGM1104A02/`.
- 곡 유사성(오프라인): 리듬(스펙트럼 플럭스 자기상관) 곡끼리 최대 0.23으로 서로 다름. 음높이 분포는 모두 장조라 0.96 수준으로 구별력이 없다. 상용곡 대조(Shazam)는 여기서 할 수 없어 남는다.
- 남은 것: 실기기에서 반복 이음 청취, 음악 든 긴 영상 렌더.

### PRF1101A01 · 영상 렌더러 조회 자료 공유 (2026-11-07)

- 변경: `MapHomePlaybackTimeline`이 만들 때 `MapHomePlaybackLookup`을 한 번 만들고, 프레임마다 좌표(`resolveOrGap(lookup:)`)와 속도(`lookup.speed`)에 쓴다. 예전에는 프레임마다 장소 사전을 다시 만들고 속도 때문에 하루 측정값을 전부 훑었다. 실시간 구동기와 같은 경로다.
- 시뮬레이터(BOKKI-iPhone11): `PlaybackVideoTimelineTests`(좌표 = `resolveOrGap` 일치 포함)·`MapHomePerformanceHelperTests` 15건 통과, 구조 검사 통과. 로그 `build/validation/PRF1101A01b/test.log`.
- 남은 것: 실기기 영상 렌더 시간 비교는 하지 않았다.

### NTF1107A01 · 센서 수신 알림 없애기 (2026-11-07)

- 원인: 백그라운드 새로고침·전환마다 "센서 기록 확인" 로컬 알림을 다시 예약해 앱 밖에서 주기적으로 떴다.
- 수정: 예약 경로(`scheduleSensorWakeNotificationIfNeeded`, `SensorBackgroundWakeNotification.schedule`)를 지우고, 남은 예약·도착 알림은 앱이 앞으로 올 때 지운다.
- 시뮬레이터(BOKKI-iPhone11) Debug 빌드 + `SensorBackgroundCoordinatorTests` 8개 통과. 로그 `build/validation/NTF1107A01/test.log`.
- 남은 것: 실기기 백그라운드 이동 중 알림 없음은 아직 확인하지 않았다(대표 확인).

### BRK1106A01 · 회사 근무 중 휴식 판정 (2026-11-06)
- 변경: `WorkBreakPattern`(새 파일)이 자동 `근무` 기록 안에서 화면 켜짐+손 떨림(가속 표준편차 ≥0.008g) 표본이 3분 이내 간격으로 5분 넘게, 손에 든 표본 2개 이상 이어지면 `휴식`(work)으로 잘라 낸다. 화면 꺼짐·모름, 걷기 등 이동, 충전, 책상에 평평히 둔 정지 표본은 구간을 끊는다. 첫 조각은 원래 id, 나머지는 안정 id. `StationaryContextActualEngine.records` 끝에서 적용.
- 원본 재현(대표 iCloud 원본 11-05·11-06, 같은 규칙의 Python 재현, `replay-1106.txt`): 11-06 근무 10:22–17:04에 휴식 1건 12:55–13:04(9분). 11-05 근무 12:30–17:53에 3건(12:30–12:44, 16:40–16:55, 16:58–17:05). 앱 안 재계산 결과는 아직 보지 않았다.
- 단위 시험(실기기 iPhone 18 Pro Max 00008160-000E195A1140000A, with-device-lock, 병렬 끔): `FeatureEngineTests`·`MapHomeStickmanTests` 769건, 실패 0, 건너뜀 5(`unit-iphone18.xcresult`). 새 시험 `testWorkBreakCutsHandheldScreenUseOutOfWork`·`testWorkBreakIgnoresStaleScreenDeskChargingAndWalking` 통과.
- 앞선 시도: iPhone 11 Pro에서 같은 범위를 돌리다 대표 요청으로 중단했다(746건 통과 시점, `testImmediateSensorAnalysisKeepsEveryPendingDay` 1건 실패 — 21.6초 걸린 시간 의존 실패로 보이며 iPhone 18에서는 통과). `unit-device.log`.
- 앱 Debug 빌드(iPhone 18 대상) 성공(`appbuild.log`). 구조 검사 통과(`arch.log`). 로그: `build/validation/BRK1106A01/`.
- 남은 것: 실기기 회사 하루에서 휴식이 실제로 보이는지(대표). 표본이 15–47분씩 비는 시간은 판정할 근거가 없어 휴식으로 잡지 않는다.

### AIT1018A01 · 제목·메모 추천(Apple 온디바이스 모델)·빌드 179 (2026-10-18)
- 구현: 지원 기기(`SystemLanguageModel` available)에서만 계획 추가 화면의 메모(일반 계획)·루틴 이름(반복 루틴)을 자동 작성하고, 추천 칩 최대 3개를 보여준다. 미지원 기기는 공란. 사용자가 쓴 값은 덮어쓰지 않는다. 입력 맥락은 기기 안에서만 쓴다.
- 실기기 단위 테스트: iPhone 18 Pro Max에서 `PlanTextSuggestionFormatTests` 4개 통과(`device-xcui-18c.log`). 실제 모델 생성 품질은 아직 확인하지 않았다.
- 실기기 UI 스모크: iPhone 18 Pro Max `testLaunchShowsHomeWithoutChangingData` 1차 실패(`device-xcui-18c`): 앱 창 확인 조건이 `runningForeground` 대기에서 막힌 것으로, 권한 알림은 시스템 쪽이라 앱 트리에서 찾지 못했다. 시스템 알림을 SpringBoard에서 찾고 앱 창 존재를 확인하도록 고친 뒤 재실행(`device-xcui-18d`)에서 **TEST SUCCEEDED**. iPhone 11 Pro는 수정 전 실행에서 통과(`device-xcui-11c`).
- 빌드 번호 178 → 179: `CURRENT_PROJECT_VERSION` 8곳과 네 `Info.plist` 모두 179.
- 제한: 추천 품질·실제 자동 작성 화면은 실기기에서 직접 확인하지 않았다. 권한 알림을 여러 기기에서 다룰 때 대상이 바뀔 수 있다.

### COM1016A01 · 44pt 터치 영역 1차 (2026-10-18, 홈 화면 제외)
- 수정: `Theme.swift`에 `taptionTouchTarget`·`taptionHitOutset`을 추가해 보이는 크기와 배치는 그대로 두고 터치 영역만 넓힌다(패딩+contentShape+음수 패딩, `nonisolated`). 아이콘 전용 버튼 8곳에 적용했다: 캘린더 보내기(34)·메모 메뉴(28×24)·사진 선택(42×34)·미리보기 화살표(34)(`DetailViews`), 메모 동작 3개(22, 가로는 간격 3pt라 이웃과 겹치지 않게 1.5pt만, 세로 44)(`GoalsView`), 기록 페이저(28)(`ReviewView`), 색상 스와치(31)(`AddPlanSheet`), 닫기(40)(`AppShellView`). 설정 화면은 이미 44pt 최소 높이를 쓰고 있어 건드리지 않았다. 카테고리 칩은 라벨 전체가 48×46이라 이미 충분하다. 장식용 아이콘 배경(행 안의 24~29pt)은 터치 대상이 아니라 대상에서 뺐다. `MapHomeView`는 수정하지 않았다.
- 검증: generic이 아닌 전용 시뮬레이터 대상 Debug 빌드 `BUILD SUCCEEDED`, 경고·오류 0(`touch44-build2.log`). 첫 빌드는 `PhotosPicker` 라벨의 격리 오류로 실패해(`touch44-build.log`) 수정자를 `nonisolated`로 바꿨다. 새 시뮬레이터 설치·실행에서 홈 화면이 정상 표시됨을 스크린샷으로 확인했다(`touch44-shots/launch-01.png`, 권한 팝업 포함).
- 제한: 시뮬레이터 접근 권한을 받지 못해 탭·화면 이동을 하지 못했다. 수정한 8곳의 실제 화면과 터치 동작, 이웃 컨트롤과의 겹침은 눈으로 확인하지 않았다. 관련 단위 테스트가 없어 새로 만들지 않았다(뷰 수정자). 슬라이더 손잡이(22, 드래그)·`GoalsView` 범위 손잡이는 탭 대상이 아니라 바꾸지 않았다. 메모 동작 3개의 가로 터치 폭은 약 25pt로 44pt에 못 미친다(레이아웃 변경 필요).

### COM1016A01 · 대기질 중계 호스트 설정·마이그레이션 재시도 테스트 경합 수정 (2026-10-18)
- 수정: 앱 target Debug/Release 빌드 설정에 `AIR_QUALITY_PROXY_HOST = <대기질 중계 주소>`를 넣었다(`project.pbxproj` 2곳). Worker 주소는 `/airkorea/stations?ping=1`에 HTTP 200으로 응답했다. 서비스 키 등록·Workers Logs 설정은 대표 작업이라 확인하지 못했고, 실제 대기질 값이 내려오는지는 확인하지 않았다.
- 분류: `testFailedPrimaryMigrationCanRetryOnNextLoad`는 시작 커밋 2a25758 이후 `MigratingPlanRepository`·테스트 본문이 바뀌지 않았다(`git diff 2a25758 HEAD`로 확인, 바뀐 곳은 백그라운드 보호·문구 현지화뿐). 첫 저장 실패 뒤 `finishMigrationTask`가 끝나기 전에 재로드하면 `guard migrationTask == nil`에 막혀 재시도가 예약되지 않는 기존 타이밍 경합이다. 시작 커밋에서 실행해 재현하지는 않았고 코드 판독으로 분류했다. 테스트가 재시도될 때까지 `load()`를 반복하도록 고쳤다(앱 코드 변경 없음).
- 자동 검증: 신규 전용 시뮬레이터 `TaptionPlan-COM1016A01-b`(iOS 27.0)에서 `testAirQualityProxyHostIsValidatedAndNeverContainsASecret`·`testAirQualityHasNoOverseasFallbackWithoutKey`·`testFailedPrimaryMigrationCanRetryOnNextLoad` 3개 통과, `TEST SUCCEEDED`(`aq-host-02.xcresult`, `aq-host-test2.log`). 빌드된 Debug 앱 `Info.plist`의 `AIR_QUALITY_PROXY_HOST`가 위 호스트로 치환된 것을 읽었다.
- 제한: 기존 전용 시뮬레이터 253B15E0이 사라져 새로 만들고 `taptionplan-sim.txt`를 갱신했다(이전 값은 `previous-sim-udid.txt`). 이전 `aq-host-01`·`aq-host-build`는 시뮬레이터 없음과 락 대기열 고장으로 결과 없음. 공유 락 `xcode.queue`가 비어 있는데 다른 프로젝트 `acquire` 프로세스 여러 개가 9~10시간째 대기 중이라 제 것만 종료했다. 대기질이 실제 화면에 표시되는지, 179 빌드·배포는 하지 않았다.

### COM1016A01 · 병합 후 전체 회귀·iPhone 18 Debug 설치·Cloudflare Worker 생성 (2026-10-17)
- 병합: 디자인 토큰(824490f)·영어화(7b95250)·성장 시트 캐시(f54c585)를 main에 합쳤고, 충돌 해결 때 빠진 테스트 클래스 닫는 괄호 2줄을 a418a9c로 고쳤다(첫 전체 실행이 이 컴파일 오류로 실패). SettingsView의 한국어 오류 문구 2곳도 영어화했다.
- 전체 회귀(병합 상태, 전용 시뮬레이터, 다른 프로젝트 빌드와 동시): `merged-full-02.log` 로그 기준 고유 1,534개 통과, 실패 1(기존 StoreKit). 실행이 마무리 단계에서 멈춰 결과 번들은 없고 `SQLitePlanRepositoryTests`·`SensorDayStoreTests` 일부가 돌지 않아 `merged-rest-01`로 다시 실행: 155 통과, 실패 1(`testFailedPrimaryMigrationCanRetryOnNextLoad`). 이 테스트는 단독 재실행(`merged-two-01`)에서도 실패했다. 0.5초 안에 이관 재시도가 끝나기를 기다리는 시간 의존 테스트이나, 시작 커밋에서의 재현을 아직 확인하지 않아 이번 변경 때문이 아니라고 단정하지 않는다. 성능 테스트 `testThirtyDayApp…P95`는 부하 중 계속 실패(기존). 병합 상태 generic iOS Debug `BUILD SUCCEEDED`.
- iPhone 18 Pro Max 설치: 병합 main(미커밋 SettingsView 영어화 포함)의 Debug 빌드를 `devicectl install app`으로 설치, outcome success, 앱 목록 readback 1.0(178). 번호는 TestFlight 178과 같지만 내용은 이후 변경을 포함한다. 기존 데이터 유지. 프록시 호스트 미설정이라 대기질은 표시되지 않는다.
- Cloudflare: 대표 계정에 Worker `taption-airkorea-proxy`(`<대기질 중계 주소>`)를 만들었다. 중계 코드는 편집기 초안으로 입력해 미리보기에서 not_found/invalid_station/not_configured 응답을 확인했으나, 프로덕션 배포 클릭은 권한 판정이 막아 대표가 직접 눌러야 한다. 서비스 키·로그 끄기도 대표 작업이다.
- 정리: 디스크가 100%에 가까워 이전 xcresult 4개(약 420MB)를 삭제했다.

### COM1016A01 · 성장 시트 캐시·날짜 포맷터·백그라운드 모델 생성 시간 진단 (2026-10-16, 178 이후)
- 수정: `MapHomeGrowthSheet.history`가 저장 값당 한 번만 디코딩하도록 `MapHomeGrowthHistoryCache`를 쓰고, 시트의 날짜 문구 `DateFormatter` 생성을 `MapHomeDateText`로 바꿨다. UI 없는 깨움이 만드는 `AppModel`의 초기화 시간을 `background_model_created` 로그(`init_ms`)로 남긴다(측정만, 동작 변경 없음). 화면 배치는 바꾸지 않았다.
- 자동 검증: `MapHomePerformanceHelperTests`·`MapHomeGrowthPolicyTests`·`TimeScaleTests` 196개 통과·실패 0(`sheet-fmt-01.log`, 로그 기준 집계).
- 제한: 시간 단축을 측정하지 않았다. `init_ms`는 실제 깨움이 일어난 뒤 진단 로그에서 읽어야 한다. 설정 시트의 `dateStyle` 포맷터 2곳은 바꾸지 않았다.

### COM1016A01 · 대기질 중계 서버(B안)·센서 갱신 롤백 보호 (2026-10-16, 178 이후)
- 수정(앱): `AirQualityContextService`가 data.go.kr을 직접 부르지 않고 중계 서버(`AIR_QUALITY_PROXY_HOST`, 호스트 이름만)의 `/airkorea/stations`·`/airkorea/measurement?stationName=`을 호출한다. 앱에서 서비스 키를 모두 제거했고 `Info.plist`의 `AIRKOREA_SERVICE_KEY`를 `AIR_QUALITY_PROXY_HOST`로 바꿨다. 값이 비어 있거나 `$(`로 시작하거나 `/`·`:`·공백을 포함하면 사용하지 않는다(대기질 미표시). 빌드 설정에는 아직 호스트를 넣지 않았다.
- 수정(서버): `server/airkorea-proxy/`(Cloudflare Worker). 경로·메서드·파라미터를 허용 목록으로 제한하고 측정소 이름 형식을 검사하며 측정소별로 캐시한다(목록 24시간, 측정값 30분). 상류의 오류 응답(키·한도)은 캐시하지 않고 502로 바꾼다. 키는 `wrangler secret`에만 둔다. 요청·IP를 기록하지 않는다. 배포는 하지 않았다.
- 수정(센서 갱신): 갱신 중 `persist()`가 호출됐으면(사용자 편집) 취소·실패 때 snapshot 전체 되돌리기를 건너뛰고 지문을 지워 다시 계산하게 했다. 재현 테스트는 없다(코드 판독 기반, 갱신 함수 안에서는 `persist()`를 부르지 않음을 확인).
- 문서·CI: `PRIVACY.md`에 중계 서버 경유와 호스팅 업체의 IP 처리 가능성을 명시했고, CI에 중계 서버 테스트 job을 추가했다(GitHub 러너에서 실행해 본 적 없음).
- 자동 검증: 서버 `npm test` 6개 통과(상류 키 전달·응답에 키 미포함·잘못된 경로/메서드/이름 거부·오류 비캐시·키 미설정 503). 앱 `FeatureEngineTests`+`HealthPurposeStringContractTests`+`WeatherRetiredProviderTests` 실행 결과 로그 기준 659 통과·1 실패(기존 `testStoreKitProductPurchaseEntitlementAndRestore`)(`aq-proxy-02.log`). 신규 `testAirQualityProxyHostIsValidatedAndNeverContainsASecret`와 수정된 에어코리아 테스트 2개, 건강 문구 계약 테스트가 통과했다.
- 제한: 결과 번들(`aq-proxy-02.xcresult`)이 마무리되지 않아 숫자는 로그에서 집계했다. 중계 서버를 실제 배포·호출한 적이 없고 data.go.kr 응답과 한도·상업 이용 조건은 확인하지 못했다. 서버 배포·키 발급·호스트 설정 전에는 앱에서 대기질이 표시되지 않는다. 이 변경은 178에 포함되지 않았다. 롤백 보호의 실기기 효과는 미확인이다.

### COM1016A01 · Open-Meteo 기록 폐기·개인정보 문구 정정·조사 (2026-10-16)
- 대표 결정: 부산은 다시 써 보고 재현 여부를 본다. 개인정보(App Store Connect 라벨)는 대표가 나중에 확인한다. Open-Meteo 시절 기록은 지운다. 해외 대기질 제공자와 건강 데이터의 iCloud 포함 범위를 조사한다.
- 수정: `WeatherTimelineEngine.coalesced`가 `providerName`이 `Open-Meteo`로 시작하는 날씨 행을 걸러내고, 남은 행의 Open-Meteo 대기질 값은 비운다. 로드·raw 재생·병합이 모두 이 함수를 거친다. 저장된 raw 봉투와 이전 백업 파일은 수정하지 않았다. 다음 저장 때 스냅샷에서 해당 행이 빠진다. 신규 `WeatherRetiredProviderTests` 2개, 오래된 fixture 1개(`testWeatherTimelineKeepsSameDisplayedWeatherContinuous`의 대기질 제공자) 갱신. `WeatherRetiredProviderTests`+해당 테스트 3개 통과, 먼저 돌린 `FeatureEngineTests`·`LocalizationCatalogTests` 659개 중 2개 실패(기존 StoreKit, fixture 1개는 위에서 수정).
- `PRIVACY.md`: 건강 데이터(HealthKit 파생)는 iCloud에 올리지 않고, 백업에는 iPhone 위치 기록·방문 장소·Apple Watch 동작 센서 표본이 포함되며 복구 키가 사용자의 iCloud 계정에 있다고 정정했다(코드 판독 결과, `PlanDailyBackup`·`PlanRepository.iCloudSafe`·`cloudRawSensorPayload`).
- 조사 결과(정적 판독, 실행 아님): HealthKit에서 온 활동·수면·심박·운동 경로는 업로드되지 않는다(`PlanRepository.swift` 1640-1690, HealthKit import store는 백업 제외). Watch 가속도 chunk(CoreMotion)와 iPhone GPS는 필터 없이 올라간다. 복구 키는 사용자의 비공개 CloudKit에 있어 Apple 계정 수준의 접근이 가능하다. 4자리 PIN으로 감싼 키도 있다. 심사 지침 5.1.3의 "건강 정보" 범위에 Watch 동작 센서를 포함하는지는 대표/심사 판단이며 코드는 바꾸지 않았다.
- 해외 대기질 조사(웹, 가격은 공식 페이지 미명시 항목 있음): Open-Meteo Standard 월 $29/100만 호출 + CC BY 4.0/CAMS 출처 표시(모델 약 45km), OpenWeatherMap Air Pollution 무료 100만/월·상업 허용(AQI 1-5, 출처 표시 필요, 약관 PDF 미확인), WAQI는 유료 앱 금지, Google은 약 $450/월(100k, 캐시 없이). WeatherKit에는 대기질 API가 없다. 키는 얇은 프록시로 숨겨야 한다. 구현·계약은 대표 결정 전이다.

### COM1016A01 · WeatherKit 병합 검증과 오래된 기대값 2건 갱신 (2026-10-16)
- 병합: 에이전트 브랜치의 5a 커밋(Open-Meteo 제거·WeatherKit attribution·개인정보 문서)을 `main`에 `30cd228`로 가져왔다(충돌 없음). 병합본 `FeatureEngineTests`+`LocalizationCatalogTests` 657개 중 655 통과, 실패 2(`testManualCloudBackup…`, `testStoreKitProductPurchaseEntitlementAndRestore`, 모두 위 기존 실패)이며 generic iOS Debug `BUILD SUCCEEDED`(`merge-5a-01.xcresult`, `debug-merge-5a-01.log`).
- 갱신: `testHealthBackgroundObserversOnlyWakeForTimelineInputs`의 기대 타입을 현재 정책(workout·수면·심박·걸음, HKS1004A01의 8개 읽기 범위)에 맞춰 mindfulSession→heartRate로 고쳤다. `testManualCloudBackupRejectsIncompleteSensorArchiveBeforeReplacingGeneration`의 기대 오류를 `invalidArchive`→`localSensorArchiveIncomplete`로 고쳤다(AppModel의 현재 계약, DEVELOPMENT.md). 이전 세대·raw 보존 검증은 그대로다. `HealthKitIntegrationTests` 전체와 수동 백업 2개 포함 37개 통과(`stale-fix-01.xcresult`).
- 남은 기존 실패 2건: `testStoreKitProductPurchaseEntitlementAndRestore`(iOS 27 StoreKitTest, IAP는 보류 중이라 건너뜀 처리하지 않고 실패로 둔다), `testThirtyDayAppColdAndWarmLoadP95StaysInteractive`(부하 의존 성능 기준 5초, 다른 프로젝트 빌드 동시 실행 중 5.6~38초).
- 미확인: WeatherKit attribution의 실제 화면 렌더, 한국어 조건 문구, 앱 전체 재실행(병합 후 전체 1,6xx개는 실행하지 않았다).

### COM1016A01 · 전체 앱 회귀 (2026-10-16, WeatherKit 병합 전 e9cbdae~b77874b 상태)
- 실행: `TaptionPlanTests` 전체, 전용 시뮬레이터 iOS 27.0(`full-01.xcresult`). 결과 **1,623 통과 · 4 실패 · 0 건너뜀**(총 1,627).
- 실패 4개: `HealthKitIntegrationTests.testHealthBackgroundObserversOnlyWakeForTimelineInputs`(관찰 타입 기대값에 Mindful 포함, 실제는 4종), `FeatureEngineTests.testManualCloudBackupRejectsIncompleteSensorArchiveBeforeReplacingGeneration`(기대 `invalidArchive`, 실제 `localSensorArchiveIncomplete`), `FeatureEngineTests.testStoreKitProductPurchaseEntitlementAndRestore`(StoreKitTest 구매가 entitlement가 되지 않음), `SensorDayStoreTests.testThirtyDayAppColdAndWarmLoadP95StaysInteractive`(P95 5.6초 > 5초).
- 원인 분류: 시작 시점 커밋 `2a25758`을 별도 워크트리에서 같은 시뮬레이터로 실행하면 **같은 4개가 동일하게 실패**한다(`baseline.xcresult`, 성능 테스트는 119초로 기준 100초 초과). 이번 세션 변경으로 생긴 회귀가 아니다. 단독 재실행(`full-01-rerun-01.xcresult`)에서도 4개 모두 재현되었다.
- 추정(미확인): 앞의 두 개는 HKS1004A01(HealthKit 최소 범위)·BAK1014A01(`localSensorArchiveIncomplete` 구분)로 코드가 바뀐 뒤 테스트 기대값이 갱신되지 않은 것으로 보인다. StoreKit은 이전 기록의 iOS 26.5 skip 보호가 iOS 27에서는 적용되지 않아 실제 실행된 것으로 보인다. 성능 테스트는 다른 프로젝트의 빌드가 같은 Mac에서 동시에 도는 부하의 영향이 크다. 4개 모두 이번에 수정하지 않았고 통과로 처리하지 않는다.

### COM1016A01 · 4단계 빠른 성능 수정 1차 (2026-10-16)
- 수정(`MapHomeView.swift`): 읽을 때마다 JSON 디코딩하던 `homeGrowthHistory`를 `MapHomeGrowthHistoryCache`로 저장 값당 한 번만 디코딩하게 했다(마커·재생 마커·주석마다 약 11회 읽던 경로). 헤더 날짜 문구 3곳의 `DateFormatter` 생성을 형식·로케일별 재사용(`MapHomeDateText`)으로 바꿨다. 포맷터 시간대는 `autoupdatingCurrent`로 맞춰 시간대 변경을 따른다. 화면 배치는 바꾸지 않았다.
- 자동 검증: 신규 `MapHomePerformanceHelperTests` 2개 포함 `TimeScaleTests`·`MapHomeGrowthPolicyTests`·`MapHomeStickmanTests` 237개 실패·건너뜀 0(`phase4-quick-01.xcresult`, 전용 시뮬레이터).
- 제한: 시간 단축을 측정하지 않았다(Instruments 계측 전). 디코딩 횟수 감소는 코드 구조에서 나온 것이다. `MapHomeGrowthSheet.history`와 다른 `DateFormatter` 3곳은 이번에 바꾸지 않았다. 누적 변경(1·2·4단계) 이후 generic iOS Debug `BUILD SUCCEEDED`(`debug-phase4-01.log`, 경고 0).

### COM1016A01 · 2단계 경로 필터 1차 (2026-10-16)
- 수정(`RouteLoggerRouteFilter`): (1) 15분 넘는 공백 뒤 지상 이동으로는 불가능한 먼 점이면 다음 점을 본다. 다음 점이 공백 전 기준점으로 돌아오고 먼 점을 따르지 않으면 먼 점을 `impossibleSpeed`로 거부한다. 다음 점이 없거나 먼 점을 따르면 기존대로 받아들여 비행·장거리 이동을 보존한다. (2) 거부된 점이 6개 이상, 90초 이상 서로 일치하면 기준점이 이상치였다고 보고 새 기준으로 다시 잡는다(오래된 첫 점이 실제 경로를 계속 거부하던 문제). 3초짜리 짧은 급이탈은 기존 테스트대로 계속 거부한다. 일자 projection 3→4, 지도 캐시 키 `route-document-v9`→`v10`으로 파생값만 재계산한다.
- 변경 전 재현: 신규 4개 중 `singleFarFixAfterGapIsRejectedWhenNextFixReturnsToTheAnchor`, `staleFirstFixDoesNotRejectTheRealRouteForever`는 수정 전 필터에서 실패했고(2개 실패, 5 issue) 수정 후 통과한다. 나머지 2개는 기존 동작을 보존하는 보호 테스트라 양쪽 모두 통과한다.
- 자동 검증: Route 패키지 52개(기존 48 + 신규 4) 통과, Core 134개 통과, 앱 `RouteTimelineDataTests`·`MapHomePawprintInteractionTests`·`SensorDayStoreTests`·`SQLitePlanRepositoryTests`·`TimeScaleTests` 472개 실패·건너뜀 0(`phase2-filter-02.xcresult`, 전용 시뮬레이터 TP-COM1016A01).
- 제한: 합성 trace 검증이며 실제 10:10 부산 원본은 복호화 키가 없어 대조하지 못했다. 이 수정이 대표 사례의 직접 원인이라고 단정하지 않는다. 다음 점이 없는 마지막 먼 점은 여전히 수용된다. 앱 `FeatureEngineTests`는 이번 묶음에서 실행하지 않았다(전체 회귀에서 실행 예정). Debug 빌드는 `debug-phase4-01.log`에서 통과했다. 첫 시도(`phase2-filter-01`)는 다른 프로젝트의 시뮬레이터와 겹쳐 앱 실행 실패로 중단했고 결과로 사용하지 않았다.

### COM1016A01 · 1단계 안정성 1차 (2026-10-16)
- 수정: (1) `PlanRepository`의 백그라운드 작업 만료 핸들러가 작업을 끝내지 않던 문제를 `BackgroundTaskAssertion`으로 고쳤다. 핸들러가 직접 종료하고, 할당을 못 받아도 쓰기를 버리지 않고 실행한다(이전에는 CancellationError로 조용히 버렸다). (2) HealthKit observer completion을 한 번만 호출하게 하고 20초 제한과 백그라운드 할당을 추가했다. (3) `sceneEnteredBackground`에 백그라운드 할당을 걸고, 취소한 센서 갱신이 정리된 뒤 강제 저장하게 했다(갱신 중이면 강제 저장이 trailing 쓰기로 미뤄지던 경로). (4) 복원의 `allArchives()` 읽기와 전체 archive 복호화·병합을 `PlanBackupWorker`로 옮겼다(`selectedSnapshotArchivesOffMain`, `loadLatestBackupOffMain`, 순수 `nonisolated` 디코드).
- 변경 전 재현: 신규 `testRestoreReadsAndDecodesArchivesOffTheMainThread`가 수정 전 코드에서 `TEST FAILED`(`restore-baseline-01.log`). 수정 후 통과.
- 자동 검증: `SecurityBackupCoreTests` + `DiagnosticsLogSupportTests` 176개 통과, 실패·건너뜀 0(`phase1-backup-01.xcresult`). generic iOS Debug `BUILD SUCCEEDED`(`debug-phase1-01.log`).
- 제한: (1)(2)(3)은 단위 테스트가 없다. UIApplication 백그라운드 할당과 HealthKit 실제 wake는 기기에서만 재현된다. 코드 판독과 빌드 통과만 근거이며 실기기 효과는 미확인이다. 센서 갱신 롤백(`performSensorTimelineRefresh`)은 갱신 중 사용자 편집이 메모리에서 사라지는지 재현 전이라 수정하지 않았다(`persistDeviceLocalSnapshot`은 갱신 중 저장을 이미 미룬다). 레거시 일자 DB 이관·백그라운드 깨움마다 AppModel 재생성은 미착수.

### COM1016A01 · 0단계 기준선 (2026-10-16)
- 변경: CRS1015A01 변경을 95255af로 커밋(push 안 함). 하드코딩 경로(`~/...`)로 파일을 쓰던 임시 고양이 시트 테스트 `testTempRenderCatContactSheet`(138줄)와 `import SwiftUI // TEMP-CAT-SHEET`를 삭제했다. `.gitignore`에서 `Package.resolved`를 빼고 Xcode workspace의 `Package.resolved`를 추적한다. `.github/workflows/ci.yml`을 추가했다(패키지 테스트·경계 검사·앱 generic iOS Debug 빌드).
- 검증: `scripts/check-app-engine-import-boundary.sh` 통과. `swift test` Core 134개·Activity 33개 0실패, Route는 swift-testing 48개 통과, Engine은 XCTest 1개 통과. 앱 테스트 타깃 `build-for-testing`(generic iOS Simulator) `TEST BUILD SUCCEEDED`(삭제한 테스트 외 컴파일 오류 없음). 로그: `build/validation/COM1016A01/`.
- 제한: 앱 단위 테스트는 실행하지 않고 컴파일만 확인했다(삭제한 테스트 외 코드 변경 없음). CI는 GitHub 러너에서 실행해 본 적이 없다(Xcode 버전 지원 미확인). 정적 감사 항목은 코드 읽기 결과이며 실행·계측 전이다.

### PKG0920A01 · App Group host 주입

- Core에 `TaptionPlanAppGroupProviding`, 고정 provider, 동기화된 주입 API를 추가했다. 앱·Watch·iPhone 위젯·Watch 위젯의 초기화에서 기존 `group.com.taption.plan`을 host가 주입하며, Core는 기본값 fallback을 유지한다. `TaptionPlanDeviceLocalStorage`도 공통 주입 식별자로 컨테이너를 찾는다.
- package contract 테스트에서 provider 변경, 빈 식별자 무시, reset 후 기존 기본 ID 회귀를 통과했다. 명령 `swift test --package-path Packages/TaptionPlanCore --scratch-path build/validation/PKG0920A01/core-tests --filter CoreEngineContractsTests/testSharedContainerUsesHostProviderAndPreservesDefaultIdentifier`.
- 전체 Core package 100/100 통과: `build/validation/PKG0920A01/core-tests-final.log`. 앱 generic Debug 빌드 통과. 최종 설치본은 위 HME 기록의 세 기기 readback에 포함.
- 아직 남음: Watch/Widget 실제 프로세스별 App Group 데이터 연속성과 기존 컨테이너 파일 readback 실기기 검증.

### GRW1021E01/F01 — 랜드마크 52개, 지도에서 땅 이어 붙이기 (2026-10-21)
- 랜드마크 52개: 한국에 N서울타워·한라산 추가(한국 7개, 나머지 9개국 5개씩). 그림 파일이 없어 두 곳은 무늬 심볼로 표시. 카탈로그·후보 중복 제거 테스트 52로 갱신, 관련 테스트 257건 아이폰11 통과.
- 지도 땅 연결: 벡터 지도의 집 핀 둘레에 한 칸 4m(최대 확대 80m에서 약 66pt, 14pt 미만이면 안 그림) 격자로 그림. 붙일 땅이 남아 있으면 이을 수 있는 빈 칸이 점선 "+", 눌러 이어 붙임(성장 화면과 같은 규칙·저장값, 지도 회전을 따라 회전, 기울이면 숨김). 성장 화면에 안내 문구 추가. Debug 빌드·설치 성공.
- 제한: 지도에서 칸이 집 핀과 정확히 맞는지, 눌러서 붙는지는 실기기에서 확인하지 못함. Apple 지도 스타일 미지원. 집이 등록돼 있어야 보임. 한 칸 크기(4m)는 임의 값이라 조정 가능.

### DLK1024B12 · 딥링크·알림 라우팅 복구와 남은 항목 처리 (2026-10-24)
- 목적: 죽어 있던 위젯·알림 딥링크를 살리고, 지난번에 실패로 남았던 UI 테스트 4건을 고치고, 실기기 확인 경로와 IAP 심사 상태를 확정한다. 원인·해결 목록은 `temp.md`의 같은 ID 항목에 있다.
- 고친 것:
  1. `TaptionDeepLink`에 `.sensor` 추가. 위젯이 실제로 보내는 네 호스트(`today`·`sensor`·`cats`·`plan/<id>`)를 모두 해석한다. 이전에는 `taptionplan://sensor`가 파싱 단계에서 nil이었다.
  2. 링크 → (날짜, 열 화면) 번역을 `TaptionDeepLink.mapHomeDestination(planStart:now:)` 순수 함수로 모으고, `AppModel.pendingMapHomeRoute`를 `MapHomeView`가 `onAppear`/`onChange`에서 한 번만 소비한다. `.today`=오늘, `.sensor`·`.cats`=오늘+현재 위치 따라가기, `.plan`=그 계획 날짜+하루 요약.
  3. `AppShellView`의 세 곳(`handleOpenURL`·`handlePlanNotification`·`performInitialLaunchPreparation`)에서 `legacyUIEnabled` 가드를 뺐다. 위젯·알림 링크가 이제 실제로 화면을 옮긴다.
  4. 딥링크 라우팅에 관측 지점 추가: `deep_link_routed`(host·route·plan_found). 이전에는 "링크가 안 먹는다"는 말이 나와도 파싱 실패인지 화면 이동 실패인지 가릴 수 없었다.
- 지난번 실패 4건의 진짜 원인: 실패 시점 접근성 트리를 다시 보니 시스템 HealthKit 시트가 아니라 **앱이 직접 그리는 첫 실행 권한 안내 시트**였다. 그 시트는 '전체 건너뛰기' 앱 버튼으로 닫히므로 XCUITest로 닫을 수 있다(이전에 시도한 '허용 안 함'은 시스템 시트 버튼이라 효과가 없었다). `launchMapHome` 헬퍼를 만들어 시트를 건너뛰고 하단 바가 **눌릴 수 있게** 될 때까지 기다린 뒤 시작하도록 네 테스트를 바꿨다.
- 빌드: Debug(시뮬레이터) `warning:` 0건, Release 아카이브 **ARCHIVE SUCCEEDED**(`archive-232.log`).
- 단위 테스트: `testWidgetDeepLinkParsesExactPlan`(확장)과 `testDeepLinkMapsToMapHomeDestination`(신규) 2건 통과(`dlk-tests.xcresult`).
- UI 테스트: 하드닝 후 `TaptionPlanSmokeUITests` 8건 전부 통과(`app-tests-6.xcresult`, `passedTests: 8`, `skippedTests: 0`). 그 전에 같은 클래스를 돌렸을 때는 `testOpenAlarmSettingsAndToggle`이, 그 다음에는 `testMemoMicButtonRepro`가 실패했는데 둘 다 실패 시점 접근성 트리가 12줄짜리 빈 창이었다 — 앱 결함이 아니라 런치 오버레이가 걷히기 전에 탭한 타이밍 문제였다. 그래서 `isHittable` 대기와 스크롤 재시도를 넣었다.
- 전체 앱 테스트: **한 번에 끝까지 돌린 회차는 없다.** 두 번 시도했고 둘 다 시뮬레이터 쪽에서 끊겼다. ①`app-tests-5`: 1,581건 중 통과 1,578·실패 1(`testOpenAlarmSettingsAndToggle`, 위 타이밍 문제)·건너뜀 2. ②`app-tests-6`: UI 8건 통과 후 단위 테스트 호스트가 "test runner hung before establishing connection"으로 붙지 못해 9건만 기록. 그래서 시뮬레이터를 재시작한 뒤 번들을 나눠 돌렸고, 그 결과가 최종 수치다: **단위 `TaptionPlanTests` 1,573건 중 통과 1,571·실패 0·건너뜀 2**(`unit-7.xcresult`, `result: Passed`) + **UI `TaptionPlanSmokeUITests` 8건 전부 통과**(`app-tests-6.xcresult`). 합계 1,579 통과·0 실패·건너뜀 2. 건너뜀 2건은 시뮬레이터에 HealthKit 권한이 없어 앵커·커서 질의가 실패하는 통합 테스트다. 실패·건너뜀을 통과로 묶지 않는다.
- E2E 확인(시뮬레이터, BOKKI-verify2): `xcrun simctl openurl`로 링크를 쏘고 앱 진단 로그에서 확인했다. `{"event":"deep_link_routed","fields":{"host":"today","route":"today"}}`, `{"host":"sensor","route":"live_location"}` 두 건이 기록됐고, sensor 링크 직후 지도가 서울에서 부산(시뮬레이터 위치)으로 이동해 캐릭터를 중심에 두었다(스크린샷 `probe-att/…png`). 외부에서 여는 링크라 iOS가 '열기' 확인창을 띄우므로 임시 UI 테스트로 그 버튼만 눌렀고, 확인 후 그 테스트는 지웠다.
- TestFlight: 먼저 빌드 232를 올려 **UPLOAD SUCCEEDED**(Delivery UUID `e42c3130-55ca-4195-b635-b49b359ecd5c`)·**VALID**·내부 그룹 연결까지 확인했다. 그 뒤 구조 게이트(동결 파일 `MapHomeView.swift`는 늘리면 안 됨) 때문에 라우팅 표를 `MapHomeRoute.apply`로 옮기는 **동작 동일 리팩터**를 했는데, 그러면 232 바이너리와 HEAD 소스가 달라져 같은 빌드 번호로 다른 바이너리가 생긴다. 그래서 최종 소스로 **빌드 233**을 다시 아카이브·업로드했다(아래 수치가 233 기준).
- 빌드 233 산출물: 앱 `com.taption.plan` 1.0(233), 위젯 `com.taption.plan.widget` 233, Watch 디렉터리 없음. `xcodebuild archive` **ARCHIVE SUCCEEDED**(`archive-233.log`), `-exportArchive` **EXPORT SUCCEEDED**, `TaptionPlan.ipa` 44,627,883바이트. 업로드 **UPLOAD SUCCEEDED**, App Store Connect **VALID**, `TP Taption Plan 내부 테스트`에 연결해 readback에서 `buildAttached: true`·`processingState: VALID`·`expired: false`·테스터 `<대표 메일>` 노출 확인(`testflight-readback.json`).
- IAP 심사 제출: **하지 못했다.** `com.taption.plan.pro`(비소모품, 1.0(1), 가격 스케줄·ko/en 현지화·심사 스크린샷 모두 있음, `READY_TO_SUBMIT`)를 심사 제출에 넣고 `submitted`로 바꾸자 Apple이 거부했다: "App 6797370230 must have an approved appStoreVersions for at least one of platforms [IOS], or an appStoreVersions must be included in this review submission." 이 앱은 아직 승인된 버전이 없어서, IAP만 따로 심사에 올릴 수 없다. 앱 버전 1.0을 같은 제출에 넣어야 하는데 그러면 앱 전체가 App Store 심사로 간다. 게다가 버전 1.0에는 App Review 연락처(`appStoreReviewDetail`)가 아직 없다. 만든 빈 제출은 항목을 지웠고(제출 자체는 API로 삭제 불가 — 남아 있어도 다음 제출에서 재사용된다).
- 하지 않은 것: 실기기 확인. 실기기 UI는 내가 조작할 수 없고, 대표 기기에 테스트 러너를 설치해 UI 테스트를 돌리는 것은 기기를 점유하므로 하지 않았다. TestFlight 232가 그 확인 경로다.

### DPL1024A01 · 파이프라인 측정 (2026-10-24)

문서·측정 도구만 추가했다. 앱 코드·스키마·백업 포맷은 바꾸지 않았으므로 앱 테스트·빌드는 돌리지 않았다(AGENTS.md 「문서 전용 변경」).

#### 실행한 것

| 명령 | 결과 |
| --- | --- |
| `python3 scripts/pipeline-bench.py --rows 20000 --out build/validation/DPL1024A01-smoke` | 스키마·질의·색인 경로 동작 확인(20,000행) |
| `python3 scripts/pipeline-bench.py --rows 525600 --out build/validation/DPL1024A01` | 26초, 525,600행 기준 측정 완료 |
| `swift scripts/codec-proxy-bench.swift 20000` | 코덱 4단계 분해 완료 |

#### 측정값 (합성 525,600행 = 1분 간격 1년)

- 적재 5.61초 = 93,684행/초. 파일 250.3MB, 행당 499.4바이트(64,084페이지 × 4,096).
- `day_slice` 5.52ms(1,441행·60열) / `day_slice_hot` 0.83ms(6열) → **6.6배 차이**.
- `day_ranges` 93.06ms(전체 스캔 + 임시 B-tree) → `readings(day, ts)` 색인 시 18.32ms(5.08배), 대신 파일 +16.2MB.
- `backup_days`는 색인 추가 후 14.86 → 18.04ms로 **느려졌다**(0.82배). 색인을 늘리면 계획이 바뀐다.
- 핫 열 커버링 색인은 +76.5MB(30.6%)를 쓰고 하루 0.15ms를 아낀다 → 채택하지 않는다.

#### 코덱 (대리 측정)

`JSONEncoder.encode` 11.2µs · `JSONSerialization` 파싱 17.7µs · `JSONSerialization.data` 13.7µs · `JSONDecoder.decode` 13.5µs. 쓰기 경로 31.0µs, 왕복 35.9µs/행.

#### 한계

1. 합성 데이터다. 실제 기기 데이터의 열 채움률에 따라 바이트/행이 달라진다.
2. `all_readings` 2,202ms는 Python이 60열을 튜플로 만드는 비용을 포함해 **과대**다. 크기 비교로만 쓴다.
3. 코덱은 `SensorReading` 대신 같은 모양의 56필드 구조체를 쓴 **대리 측정**이다. 절대값이 아니라 단계 간 비중만 읽는다.
4. 실기기·시뮬레이터에서 잰 값이 아니다. Instruments 확인은 P1 구현 뒤로 남긴다.
5. P0~P3는 설계만 했고 구현하지 않았다. 코드 변경 0줄이므로 "개선됐다"고 주장하지 않는다.

#### DPL1024A01 · P0 구현 검증 (2026-10-24)

| 검증 | 명령 | 결과 |
| --- | --- | --- |
| 새 단위 테스트 | `xcodebuild test … -only-testing:TaptionPlanTests/TaptionStoreQualityTests` | **10개 통과, 실패 0** |
| 저장소 회귀 4개 스위트 | `… -only-testing:SQLitePlanRepositoryTests -only-testing:SensorDayStoreTests -only-testing:TaptionBackupV2Tests -only-testing:AppModelBackupConnectionTests` | **98개 통과, 실패 0** |
| 앱 Debug 빌드 | `xcodebuild build … -destination 'generic/platform=iOS'` | **BUILD SUCCEEDED**, `error:` 0, `warning:` 0 |
| 구조 게이트 | `python3 scripts/architecture-metrics.py --check docs/architecture-baseline.json` | **기준선 통과** (`TaptionStoreV2` 1,493 → 1,422줄) |

로그: `build/validation/DPL1024A01/{build-debug.log,test-quality.log,test-store-regression.log}`.

##### 구현 중 실제로 고친 것

1. **테스트가 `handle()`을 부를 수 없었다.** `OpaquePointer`가 Sendable이 아니라 액터 밖으로 못 나온다(`non-Sendable 'OpaquePointer'-typed result can not be returned from actor-isolated instance method`). 운영 코드에 테스트용 통로를 만드는 대신, 테스트가 별도 `sqlite3_open` 연결로 행을 직접 넣게 바꿨다.
2. **`testReadableRowIsNotCounted` 픽스처가 틀렸다.** `(id, ts, day)`만 넣은 행은 `SensorReading`의 필수 필드가 없어 해독에 실패한다 — 코드 결함이 아니라 픽스처가 잘못이었다. 실제 `SensorReading`을 `appendImmutableReadings`로 넣도록 고쳤고, 그 김에 "실제 모델 값은 어느 열과도 어긋나지 않는다"(오경보 0)를 함께 단언한다.
3. **구조 게이트가 주석을 셌다.** 새 파일 주석에 `@unchecked Sendable`이라는 낱말을 그대로 썼더니 `unchecked_sendable`이 25 → 26으로 늘어 게이트가 실패했다. 실제로는 `Mutex`를 써서 그 표시를 쓰지 않는다. 주석 문구를 바꿔 해결.

##### 한계

1. **실기기에서 재지 않았다.** 시뮬레이터(iOS 27.0, `BOKKI-verify`)에서만 돌았다.
2. **전체 스위트를 돌리지 않았다.** 변경에 직접 맞는 4개 스위트 + 새 테스트만 돌렸다(AGENTS.md 「변경에 직접 맞는 테스트부터」). 전체 회귀는 별도 실행이 필요하다.
3. **계수는 프로세스 안에만 있다.** 앱을 다시 켜면 0에서 시작하고, 진단 로그에 남은 것만 나중에 읽을 수 있다.
4. **G4는 `dayRanges()`를 부를 때만 잰다.** 현재 그 함수의 호출부가 0곳이라 실제로는 잠들어 있다. 진단용 `dayDrift()`를 직접 부르면 잰다(테스트가 그 경로를 확인).
5. P1~P3은 착수하지 않았다.

#### DPL1024A01 · P1 구현 검증 (2026-10-24)

| 검증 | 명령 | 결과 |
| --- | --- | --- |
| 새 단위 테스트 | `xcodebuild test … -only-testing:TaptionPlanTests/TaptionStoreColumnCodingTests` | **10개 통과, 실패 0** |
| 저장소 회귀 5개 스위트 | `… -only-testing:TaptionStoreQualityTests -only-testing:SQLitePlanRepositoryTests -only-testing:SensorDayStoreTests -only-testing:TaptionBackupV2Tests -only-testing:AppModelBackupConnectionTests` | **108개 통과, 실패 0** |
| 앱 Debug 빌드 | `xcodebuild build … -destination 'generic/platform=iOS'` | **BUILD SUCCEEDED**, `error:` 0, `warning:` 0 |
| 구조 게이트 | `python3 scripts/architecture-metrics.py --check docs/architecture-baseline.json` | **기준선 통과** (`TaptionStoreV2` 1,422 → 1,354줄) |

로그: `build/validation/DPL1024A01/{test-codec-4.log,test-store-regression-p1.log,build-debug-p1-final.log}`.

##### 새 테스트가 증명하는 것

| 테스트 | 확인 내용 |
| --- | --- |
| `testColumnRowMatchesTheLegacyJSONPath` | 표본 1,000행에서 예전 코덱(테스트 안에 옮겨 둔 4통과 구현)과 새 코덱의 행이 같다. 실수는 **최대 5 ULP** 차이까지만 허용하고 그 이상은 실패. 차이가 실제로 존재하는지도 센다(오경보 방지) |
| `testExtraJSONKeepsTheSameShapeAndValues` | `extra`의 키 구조가 같고 값이 허용 오차 안. 텍스트는 달라질 수 있음을 명시적으로 확인 |
| `testRoundTripKeepsEveryColumnExactly` | 열 60개의 값은 **정확히** 왕복. `extra`만 JSON 단계가 남아 몇 ULP 흔들린다 |
| `testLegacyEncodedFileIsStillReadable` | 예전 코덱이 만든 행 200개를 실제 sqlite 파일에 넣고 `readingsLoadResult`로 읽어 전부 일치 |
| `testNewlyWrittenFileRoundTripsThroughTheStore` | 새 코덱으로 쓴 파일을 저장소 API로 다시 읽어 일치 |
| `testSameStoredContentToleratesTheLegacyTruncation` | 예전 파일에서 읽은 값과 원본이 "같은 내용"으로 판정된다(복원 시 거짓 충돌 방지) |
| `testSameStoredContentRejectsMeaningfulDifference` | 1e-6 차이는 충돌, 1e-15 차이는 충돌 아님 |
| `testNoColumnIsDemotedForRealModelValues` | 실제 모델 값으로 56열 어디에서도 강등 0 |
| `testNonFiniteValueThrowsLikeJSONEncoder` | NaN은 예전과 같이 던진다 |
| `testColumnCodecIsFasterThanTheLegacyJSONPath` | 쓰기 5% 이상 빠름 + 읽기 10% 이상 느려지지 않음 |

##### 구현 중 실제로 고친 것

1. **`JSONSerialization` 파서가 double을 잘랐다.** 예전 코덱은 모델을 JSON 텍스트로 쓴 뒤 `JSONSerialization`으로 다시 읽었는데, 그 파서가 `0.019532305288943785`를 `0.01953230528894378`로 바꿨다(표본 최대 5 ULP). 같은 텍스트를 `Double(_:)`로 읽으면 정확히 복원되므로 손실은 파서 한 곳이다. 새 경로는 그 단계가 없어 값이 정확하다. 그 결과 **예전 파일의 값과 같은 기록을 다시 쓴 값이 마지막 비트에서 다르고**, `sameStoredContent`가 이를 충돌로 오판해 복원할 때마다 "충돌 N건"이 뜰 수 있었다. 그래서 이 함수를 새 파일로 옮기고 실수를 상대 1e-12까지 같은 값으로 보게 했다(넘는 차이는 그대로 충돌).
2. **예상 −31%가 실현되지 않았다.** 대리 측정(`scripts/codec-proxy-bench.swift`)은 JSON 4단계를 따로 재서 87%로 보였지만, 실제 `SensorReading` 1,000행으로 재면 **쓰기 1.20×, 읽기 0.98×·1.04×(개선 없음)**. 남은 비용은 JSON이 아니라 행마다 56번 `column.path.split(separator: ".")`로 문자열을 쪼개고 `[String: Any]`로 복싱하는 일이었다. 설계 문서 2-3-1에 정정을 적었다.
3. **시뮬레이터 자산 카탈로그 빌드가 `Operation not permitted`로 실패했다.** `build/ArchiveDD`의 `Debug-iphonesimulator` 산출물에서 `actool`의 rename이 막혔다(디스크 여유 110GB, 같은 폴더에서 `mv`는 성공). P0 때 쓴 `build/validation/DPL1024A01/TestDD`로 파생 데이터를 바꿔 해결했고, 그 뒤로는 같은 오류가 재현되지 않았다.

##### 한계

1. **실기기에서 재지 않았다.** P1 속도 수치는 시뮬레이터(iOS 27.0, `BOKKI-verify`) 값이고 실행마다 절대값이 20~30% 흔들린다. 읽는 것은 배수뿐이다.
2. **읽기 경로는 빨라지지 않았다.** P1의 근거였던 "코덱이 하루 조회의 90%"가 틀렸다. 다음 근거는 2-3-1의 실측이다.
3. **전체 스위트를 돌리지 않았다.** 변경에 직접 맞는 5개 스위트 + 새 테스트만 돌렸다.
4. **`sameStoredContent`의 허용 오차는 새 의미다.** 1e-12 상대오차까지 같은 값으로 본다. 센서 값의 의미 있는 변화보다 훨씬 작지만, 예전에는 정확히 같아야 통과하던 판정이 느슨해졌다.
5. **P2·P3은 착수하지 않았다.**

#### DPL1024A01 · P2 1단계 — 열 경로 사전 계산 (2026-10-24)

P1 결정(남긴다)에 따라 P2로 넘어갔으나, 표를 쪼개기 전에 읽기 경로를 먼저 분해했다.

##### 분해 측정 (`testReadPathBreakdown`, 1,000행, 최소 3회)

| 항목 | 고치기 전 | 고친 뒤 |
| --- | ---: | ---: |
| 전체 | 134.3ms | **75.7~77.2ms** |
| `extra` 파싱 | 7.1ms | 6.9ms |
| `put` + 사전 | 79.6ms | 29.5~34.0ms |
| └ 그중 `path.split` | **53.2ms(전체의 40%)** | **0** (미리 쪼갬) |
| 디코더 | 47.6ms | 36.3~39.3ms |

##### 검증

| 검증 | 명령 | 결과 |
| --- | --- | --- |
| 코덱 + 저장소 6개 스위트 | `xcodebuild test … -only-testing:…` (6개) | **119개 통과, 실패 0** |
| 앱 Debug 빌드 | `xcodebuild build … -destination 'generic/platform=iOS'` | **BUILD SUCCEEDED**, `error:` 0, `warning:` 0 |
| 구조 게이트 | `python3 scripts/architecture-metrics.py --check …` | **기준선 통과** (`TaptionStoreV2` 1,354줄 그대로) |

로그: `build/validation/DPL1024A01/{test-read-breakdown.log,test-codec-5.log,test-p2-step1.log,build-debug-p2step1.log}`.

##### 구현 중 실제로 고친 것

1. **`take`/`put`이 행마다 경로를 쪼개고 있었다.** `columns`는 고정인데 `column.path.split(separator: ".").map(String.init)`을 행×56번 호출했다. 1,000행에서 53.2ms(읽기의 40%). `columnParts`(열 순서와 같은 배열) + `columnPartsByName`(테스트가 직접 만든 열용)로 한 번만 쪼개게 바꿨다.
2. **첫 분해 출력이 틀렸다.** `decodeOnly`를 "디코더 단독"으로 설계했는데 실제로는 `reading(from:)` 전체를 다시 부른 값이라 `put`이 두 번 들어갔다. 뺄셈이 음수(=145.6ms)를 냈다. 지금은 전체 − `extra` − `put`으로 계산한다.

##### 한계

1. **시뮬레이터 값이다.** 실행마다 절대값이 20~30% 흔들려 배수만 읽는다.
2. **`testColumnCodecIsFasterThanTheLegacyJSONPath`의 읽기 비교는 이제 의미가 없다.** 예전 경로도 같은 `take`/`put`을 쓰므로 둘 다 빨라졌다(1.0×). 이 테스트는 P1의 JSON 제거만 본다.
3. **표 분리(P2 원안)는 하지 않았다.** 스키마·백업 포맷 무변경. 하루 투영이 실제로 몇 열을 쓰는지 확인하지 않았고, 융합 엔진은 많은 열을 쓴다.
4. **전체 스위트를 돌리지 않았다.** 변경에 직접 맞는 6개 스위트만 돌렸다.
5. **실기기에서 재지 않았다.**

### OVW1026A01 · 나뉜 클립을 한 번에 덮는다 (2026-10-26)

- 요청 ID: `OVW1026A01`
- 요청(대표): "bokki studio의 자막 합치기 기능처럼, 여러 개로 나뉜 클립을 편집할 때 세그먼트를 한 번에 전체에 적용(덮기)할 수 있는 기능을 추가해줘. 동작 방식과 적용 범위, 기존 자막 합치기 기능과의 연관성을 고려해서."

#### 1. 왜 필요한가

- 분류를 바꾸는 길은 `categoryMenu` 하나뿐이었고, 그 메뉴는 **지금 고른 클립 하나**를 바꾼다. 센서는 하루를 원본 기록마다 잘게 나누므로(예시 하루가 여덟 구간), 하루를 한 분류로 정리하려면 메뉴를 여덟 번 열고 여덟 번 골라야 했다. 되돌리기도 여덟 칸 쌓여, "아까 그거 취소"가 여덟 번이 된다.
- BOKKI STUDIO의 자막 합치기는 나뉜 자막을 한 번에 하나로 만든다. 같은 자리에 같은 손짓이 필요했다.

#### 2. 동작 방식

| 단계 | 무엇을 보여 주고 무엇을 하나 |
| --- | --- |
| 문 | 분류 메뉴 맨 아래 「전체 덮기」(`rectangle.on.rectangle`). 클립 하나 고치기와 같은 메뉴에 두어 '하나 / 전체'를 같은 자리에서 고르게 한다 |
| 범위 | `하루 전체` / `같은 분류만` 두 가지. 세그먼트에 **바뀔 클립 수**를 함께 적는다(`하루 전체 8`) |
| 분류 | 2열 칩 10개(활동·업무·수업·취미·수면·이동·식사·운동·건강관리·미확인), 44pt |
| 합치기 | 「같은 분류끼리 합치기」 기본 켜짐, 지금 합칠 수 있는 곳 수를 함께 적는다 |
| 누르기 전 | `클립 8개를 '운동' 분류로 덮습니다`. 분류를 고르기 전에는 덮기 단추가 잠긴다 |
| 누른 뒤 | 한 번에 덮고, 되돌리기 **한 칸**만 쌓는다 |

- `하루 전체`는 기록이 있는 클립 전부, `같은 분류만`은 지금 고른 클립의 분류와 같은 클립만 바꾼다.
- **기록이 없는 시간은 덮지 않는다.** `parent.sourceIDs`가 빈 클립(센서 기록 없이 하루를 채운 구멍)은 건드리지 않는다. 센서에 없는 시간을 지어내지 않는다는 이 트랙의 규칙과 같은 이유다.
- **이미 같은 분류인 클립은 세지 않는다.** 그래야 창이 보여 주는 수와 실제로 바뀌는 수가 같다(둘 다 `NLEOverwritePolicy`·`NLETrack.overwrite`에서 같은 조건으로 센다).
- 「보이는 구간」은 범위에 넣지 않았다. 이 편집기는 하루를 **세로로** 세운 타임라인이라, 같은 손짓이 배율에 따라 다른 시간을 덮게 된다(하루 전체에서 화면에 든 6시간과 12배 확대에서 든 1시간이 같은 자리다). 범위가 눈금에 따라 달라지는 단추는 누를 때마다 결과가 다르다.
- 저장은 지금 계약 그대로다. `editRequests`가 원본 구간(`parent`)마다 `cover` 요청 하나를 내므로, 여덟 클립을 덮어도 요청은 구간 수만큼만 나가고 원본 기록의 출처는 그대로 남는다.

#### 3. 기존 자막 합치기와의 연관

- 자막 합치기가 "나뉜 것을 하나로"라면, 여기서는 **덮기(같은 분류로 통일)** 가 본체이고 **합치기**가 그 뒤를 잇는다. 덮은 뒤 같은 분류가 된 이웃을 붙여야 실제로 원하는 모양(하루가 몇 개의 띠로 정리됨)이 된다. 그래서 둘을 한 창에 두었다.
- `NLETrack.mergeAdjacent`는 `origin`이 이어져 있으면 합친 구간으로 넓힌다. 그래서 **가르기→합치기는 저장할 것이 없는 왕복**이 되고(되돌리기만 남고 저장은 0건), 한쪽 조각의 분류를 바꾼 뒤 덮고 합치면 **합쳐진 구간 전체**가 바뀐 것으로 남는다. 합치기가 `origin`을 버리고 한쪽 것만 쓰면 후자가 앞 조각만 바뀐 것으로 남아, 저장하면 뒤 조각이 예전 분류로 되돌아간다.
- 합칠 수 있는 단위는 **같은 원본 구간 안**이다. 센서가 나눈 구간끼리는 원본 기록이 달라 하나로 붙이면 그 시간을 누가 소유하는지 정할 수 없다(요청도 구간마다 나간다). 그래서 덮은 뒤에도 여덟 띠가 여덟 개로 남는다 — 색만 같아진다.
- `NLETrack.merge`(클립 두 개를 직접 합치는 기존 함수)도 같은 `merged`를 쓰게 바꿨다. 예전에는 분류의 세 필드만 비교해 `id`·`systemImage`가 다른 분류도 합쳐졌다.

#### 4. 확인 (실측)

| 화면 | 파일 | 확인한 것 |
| --- | --- | --- |
| 덮기 전 | `artifacts/OVW1026A01/overwrite-before.png` | 대분류 줄이 수면·업무·식사·일상·이동·일상·취미·수면 여덟 구간 |
| 창(분류 전) | `artifacts/OVW1026A01/overwrite-sheet-empty.png` | `하루 전체 8` / `같은 분류만 1`, 안내 문구, 「덮을 분류를 고르세요」, 덮기 단추 잠김, 합칠 곳이 없어 「합치기만」 없음 |
| 창(분류 후) | `artifacts/OVW1026A01/overwrite-sheet-picked.png` | 운동 칩 선택 표시, 「클립 8개를 '운동' 분류로 덮습니다」, 덮기 단추 켜짐 |
| 덮은 뒤 | `artifacts/OVW1026A01/overwrite-after.png` | 대분류 여덟 구간이 모두 운동(붉은색), 머리말 `바뀐 클립 8개 · 적용하면 저장`, 「되돌리기」 켜짐·「다시」 꺼짐, **센서 원본 줄은 그대로**(수면·업무·식사·일상·이동·일상·취미·수면) |

- Debug 빌드 `BUILD SUCCEEDED`, `warning:` **0건**.
- 구조 게이트: `MapHomeNLEClipEditor` 1,401 / 1,430, 신규 파일 `MapHomeNLEOverwriteSheet` 345 · `MapHomeNLEPreviewHost` 84(1,200 이하), `MapHomeView` 22,046 / 22,072, import 경계 통과.
- 단위 테스트 `NLETrackTests` 31건 통과(신규 7건) — 빈 시간 보호, 하루 전체 수, 같은 분류 한정, 이미 같은 분류면 0, 가르기→합치기 무변경, 덮고 합치면 합친 구간 전체가 바뀜 + 조각 하나, 창이 보여 준 수 = 실제 수, 분류 없는 요청은 합치기만.
- UI 테스트 `TaptionPlanOverwriteUITests` 1건 통과(`OVW1026A04.xcresult`) — 분류 메뉴 → 전체 덮기 → 분류 전 덮기 잠김 → 운동 선택 → 「클립 8개」 표시 → 덮기 → 창 닫힘 → 대분류 줄에 운동 3개 이상 → 되돌리기 켜짐 → 한 번에 되돌리면 운동 0개.
- 기존 클립 UI 테스트 5건 통과(`OVW1026A05.xcresult`) — 미리보기 구간에 고정 원본 ID를 넣은 뒤에도 롤 편집 2건·도구 3건 그대로.
- 전체 단위 테스트 `TaptionPlanTests` **1,629건 중 1,627 통과 · 실패 0 · 건너뜀 2**(`OVW1026A06.xcresult`). 직전 실행(BOT1026A01)은 1,622건이었으니 신규 7건이 그대로 늘었다. 그때 실패했던 성능 시험 `testThirtyDayAppColdAndWarmLoadP95StaysInteractive`는 이번에는 통과했다(부하 플레이크).

#### 5. 확인하지 못한 것

- 시뮬레이터는 `-nlePreview`의 예시 하루만 본다. **실기기에서 확인할 것**: ① 덮은 뒤 「적용」이 원본 구간마다 요청 하나로 나가고 저장이 한 번에 끝나는지, ② 상세활동 줄이 있는 날에 대분류를 덮은 뒤 상세활동 하나를 지웠을 때 그 자리가 **덮은 분류**를 잇는지(`parent.fillOption`은 덮기가 건드리지 않는다 — 저장 뒤 다시 열면 새 분류로 맞춰지지만, 같은 편집 세션 안에서는 예전 분류가 남는다), ③ 아주 잘게 나뉜 날(구간 50개 이상)에서 창이 버벅이지 않는지(창을 그릴 때마다 `mergeableCount`가 트랙을 복사해 합쳐 본다).
- 큰 글자 설정에서 2열 칩과 범위 세그먼트(`하루 전체 8`)가 잘리지 않는지는 보지 못했다.

### LCH1027A02 · 확대한 시간 사이드바의 손잡이가 선택 시각 자리에 선다 (2026-10-27)

- 요청(대표): "사이드바 확대하고 현재 위치 누르면 시간이 현재 시간이랑 확대된 사이드바랑 안맞음"
- 무엇을: 시간 사이드바 손잡이(선택 시각)의 세로 위치를 **선택 시각의 자리**로 계산한다. 창을 세로로 끄는 동안에만 트랙 가운데에 고정한다.

#### 1. 원인

- `MapHomeTimeSidebar`의 `isViewportInteraction`은 **확대 상태 전체**를 참으로 봤다:
  ```swift
  private var isViewportInteraction: Bool {
      visibleDurationMinutes < MapHomeTimeSidebarMath.fullDayMinutes && !isHandleDragging
  }
  ```
  그리고 본문이 그 값으로 손잡이 y를 갈랐다: 참이면 `verticalInset + trackHeight / 2`, 거짓이면 `position(minute:window:)`.
- 그래서 확대해 둔 동안에는 손잡이가 **언제나 트랙 가운데**에 있었고, 그 자리의 눈금은 창의 가운데 시각이었다. 선택 시각이 창의 가운데가 아니면 손잡이의 시각과 그 자리 눈금이 어긋난다. 지도·경로·날씨는 선택 시각을 따르므로 **지도는 A시각, 사이드바 손잡이는 B시각**이 된다.
- 선택 시각이 창 가운데를 벗어나는 길은 흔하다: ①시간이 흘러 지금이 창 아래쪽으로 내려갈 때(60분 창이면 30분 만에 아래 끝까지 간다) ②「현재 위치」로 선택이 지금으로 돌아왔는데 창은 보던 자리에 남아 있을 때 ③자정·지금 경계에서 창이 밀렸을 때(`startMinuteRevealingSelection`은 선택이 창 안에 있으면 창을 옮기지 않는다).
- **하루 전체에서는 보이지 않는다.** 1,440분이 트랙 약 600pt라 1분이 0.4pt다. 60분 창에서는 1분이 약 10pt라 30분 어긋나면 300pt — 화면 절반이 어긋난다. 그래서 "확대하면 안 맞는다"로 보였다.
- 같은 원인으로 손잡이가 자기 캡슐(부모가 `selectedMinute`로 그리는 2시간 띠) 밖으로 나가기도 했다.

#### 2. 바꾼 것

- 새 파일 `TaptionPlan/UI/MapHomeTimeSidebarHandleMath.swift`:
  ```swift
  enum MapHomeTimeSidebarHandleMath {
      static func y(minute: Int, window: ClosedRange<Int>, trackHeight: CGFloat,
                    verticalInset: CGFloat, isViewportDragging: Bool) -> CGFloat {
          guard !isViewportDragging else { return verticalInset + trackHeight / 2 }
          return verticalInset + trackHeight * MapHomeTimeSidebarMath.position(minute: minute, window: window)
      }
  }
  ```
  가운데 고정은 **실제로 창을 끄는 동안**(`viewportDragStartMinute != nil`)에만 한다. 그때는 창이 손가락을 따라가고 선택 시각이 가운데 시각으로 다시 계산되므로 가운데에 붙여야 손가락 밑에 머문다.
- `MapHomeTimeSidebar`의 `isViewportInteraction`을 지우고 위 함수를 부른다. 파일 3,093 → **3,090**줄, 동결 예산도 3,090으로 다시 잠갔다.
- 「현재 위치」(`requestAndFollowUserLocation`)가 날짜와 시간선 선택을 함께 지금으로 되돌린다(`selectedTimelineMinute = nil`, `isTimelineSelectionPinned = false`). 예전에는 날짜를 오늘로 맞추는 부수 효과로만 선택이 풀렸고, 하단 바에만 그 줄이 있어 다른 호출부(위젯·알림 딥링크, 클래식 레이아웃 단추)는 지도만 지금으로 가고 시간선은 보던 시각에 남았다. 날짜를 오늘로 맞추는 줄은 하단 바에서 지우고 한 곳에만 둔다.

#### 3. 확인

- 새 시험 `testZoomedSidebarKeepsTheHandleOnTheSelectedMinuteNotTheMiddle` — 60분 창(09:36–10:36)에서 선택 10:30이면 손잡이는 0.5가 아니라 0.9 지점(200pt 트랙에서 190), 창을 끄는 동안은 0.5(110), 하루 전체(720/0…1440)는 예전과 같은 0.5(110).
- 전체 `TaptionPlanTests` **1,643건 중 1,640 통과 · 실패 1 · 건너뜀 2**. 실패 1건은 `testStoreKitProductPurchaseEntitlementAndRestore`("External StoreKit purchase did not become an entitlement")로, LCH1027A01에서도 같은 건이 단독 재실행에서 통과한 환경 문제다.
- 구조 게이트(`MapHomeView` 22,019/22,072 · `MapHomeTimeSidebar` 3,090/3,090)와 import 경계 통과.

#### 4. 확인하지 못한 것

- **기기에서 확대한 뒤 손잡이가 눈금을 따라 내려가는 장면**. 시뮬레이터에는 두 손가락 확대를 넣을 수단이 없어(UI 시험 타깃 없음, `idb`/`cliclick` 없음) 계산과 단위 시험으로만 확인했다. 확인 방법: 지도 홈에서 시간 사이드바를 두 손가락으로 확대한 뒤 5분쯤 기다리면 손잡이가 가운데에서 아래로 내려가고 그 자리 눈금이 손잡이의 시각과 같아야 한다.
- 「현재 위치」를 눌렀을 때 시간선이 지금으로 돌아오는 장면(시뮬레이터에 오늘 기록이 없다). 재생 중 취소와 함께 기기에서 볼 항목이다.
- 곁들여 발견한 것(고치지 않음): 메뉴를 열면 `mapSideRails`가 사라져 사이드바가 언마운트되고, 다시 닫으면 사이드바는 하루 전체로 돌아가지만 부모가 들고 있는 `timeSidebarVisibleStartMinute`/`Duration`은 확대 상태 그대로 남는다. 그 상태에서는 부모가 그리는 선택 캡슐·날씨 띠가 사이드바와 다른 창을 쓴다. 같은 날짜에서 `model.selectedDate`만 바뀔 때도 `weatherVisible*`만 하루 전체로 되돌아간다. 둘 다 「시간선 창은 한 곳에서만 정한다」로 정리해야 하는 별개 항목이다.

### LCH1027A03 · 시간선 창을 한 곳에서만 정한다 (2026-10-27)

- 무엇을: 시간선이 보이는 창(시작 분·길이)을 `MapHomeView`가 **하나만** 들고, 시간 레일·날씨 띠·선택 캡슐이 같은 값을 함께 쓰게 했다. `MapHomeTimeSidebar`의 `@State visibleStartMinute`/`visibleDurationMinutes`를 `@Binding`으로 바꾸고 `onViewportChanged` 콜백을 없앴다.
- 계기: `LCH1027A02`에서 곁들여 발견한 두 어긋남. 둘 다 "같은 창을 두 곳이 따로 들고 있다"에서 나왔다.

#### 1. 어긋나던 두 장면

- **메뉴를 열었다 닫으면**: `mapSideRails`가 `if !isMenuOpen`이라 사이드바가 언마운트되고, 다시 닫으면 `@State`가 새로 시작해 **하루 전체**로 돌아간다. 그런데 부모의 `timeSidebarVisibleStartMinute`/`Duration`은 확대 상태 그대로 남는다(그 값은 자식이 `onViewportChanged`로만 갱신). 그래서 부모가 그리는 선택 캡슐(2시간 띠)과 날씨 띠는 60분 창 기준으로, 레일은 하루 전체 기준으로 그려져 서로 다른 곳을 가리켰다.
- **같은 날짜에서 날짜만 바뀔 때**(예: 「현재 위치」가 `model.selectedDate = Date()`를 넣는 순간): `onChange(of: model.selectedDate)`가 `weatherVisible*`만 하루 전체로 되돌리고 `timeSidebarVisible*`는 건드리지 않았다. 두 시간축이 갈라졌다.

#### 2. 바꾼 것

- `MapHomeTimeSidebar`: `@State` 두 개 → `@Binding` 두 개, `init`에 `visibleStartMinute:`/`visibleDurationMinutes:` 추가, `onViewportChanged`(속성·인자·할당·호출 4곳) 삭제. `body`의 `onChange` 두 개(부모에게 알리던 것)도 삭제.
- `MapHomeView`: `weatherVisibleStartMinute`/`weatherVisibleDurationMinutes` `@State` 삭제, 날짜 변경 때 그 둘만 되돌리던 두 줄 삭제, 날씨 띠에 `timeSidebarVisible*`를 넘김, 사이드바에 `$timeSidebarVisibleStartMinute`/`$timeSidebarVisibleDurationMinutes`를 넘김.
- 결과: 창을 쓰는 곳이 하나라 두 시간축이 갈라질 자리가 없다. 메뉴를 열었다 닫아도 **확대 단계가 유지된다**(예전에는 레일만 하루 전체로 돌아갔다).
- 크기: `MapHomeTimeSidebar` 3,090 → **3,081**줄(동결 예산도 3,081로 재잠금), `MapHomeView` 22,019 → **22,013**줄(예산 22,072 그대로).

#### 3. 확인

- 전체 `TaptionPlanTests` **1,643건 중 1,641 통과 · 실패 0 · 건너뜀 2**. 지난 두 실행에서 실패하던 `testStoreKitProductPurchaseEntitlementAndRestore`도 이번에는 통과했다 — 환경 문제라는 판단이 맞다.
- 구조 게이트(`MapHomeTimeSidebar` 3,081/3,081 · `MapHomeView` 22,013/22,072)와 import 경계 통과.

#### 4. 확인하지 못한 것

- **화면에서 세 곳이 같은 창을 쓰는 장면**. SwiftUI 상태 소유를 옮긴 변경이라 단위 시험으로 잠글 수 없다(순수 계산이 아니라 배선이다). 기기에서 볼 것: ①시간 사이드바를 확대한 뒤 메뉴를 열었다 닫으면 확대 단계가 그대로인지 ②그 상태에서 선택 캡슐·날씨 띠가 레일과 같은 자리에 있는지 ③같은 날짜에서 「현재 위치」를 눌러도 날씨 띠가 하루 전체로 튀지 않는지.
- `onViewportChanged`가 사라지면서 자식이 부모에게 알리던 시점이 없어졌다. 자식이 창을 쓰는 곳은 제스처·`onChange`·`zoomResetToken` 처리뿐이고 모두 뷰 갱신 밖이라 문제가 없어야 하지만, "Modifying state during view update" 경고가 실제로 나오지 않는지는 화면을 띄워 봐야 한다.

### LCH1028A01 · 시작 겹침 — 배경 갱신이 화면에 자리를 내준다 (2026-10-28)

- 요청 ID: `LCH1028A01`
- 무엇을: 콜드 스타트에서 BGAppRefresh가 앱을 깨우고 곧바로 사용자가 앱을 열면, 배경 갱신이 화면 쪽과 같은 일을 나눠 하며 시작을 느리게 만들던 것을 고쳤다.
- 계기: `LCH1027A06`에서 "`background_refresh`가 `bootstrap_local_snapshot`과 같은 초에 시작하면 `bootstrapped`가 554ms → 1,975ms"로 남긴 항목.

#### 1. 무엇이 문제였나 (실기기 로그)

- 10-27 23:24 세션(`B5B0FDD3`, 빌드 244)에서 `background_refresh`가 `bootstrap_local_snapshot`과 **같은 초**에 시작했다. 같은 앱·같은 빌드의 06:14 세션(`8FC77E81`)과 비교하면:

| 항목 | 겹치지 않은 회차 | 겹친 회차 |
|---|---|---|
| `bootstrap_local_snapshot` | 517ms | 1,946ms |
| `repository_local_load` 읽기 / 해독 | 428 / 85ms | 765 / **1,066ms** |
| `bootstrap_preparation` | 46ms | **4,657ms** |
| 첫 화면(`initial_launch_ready`) | 1,158ms | 3,142ms |

- 데이터가 늘어서가 아니다. 행 수는 26,726 → 26,826으로 100행 차이다. **해독(decode)만 12.5배**가 됐다 — CPU를 나눠 쓴 흔적이다.

#### 2. 고친 것

- `performBackgroundRefresh`가 `bootstrap()` 뒤에 장면이 떠 있는지 본다. 떠 있으면 `background_refresh_yielded`를 남기고 **성공으로 끝낸다**.
- 근거: 화면 쪽(`sceneBecameActive` → `scheduleForegroundPreparation`·`scheduleForegroundRefresh`·`updateForegroundLiveLocationTracking`)이 같은 일을 곧바로 한다. 배경 갱신이 또 하면 권한 갱신·센서 추적 재개·통합 갱신·저장을 두 번 하고, 특히 `waitForPersistedReading`은 `samplingWindow + 2`초까지 기다린다. 로그에서 그 회차의 배경 갱신은 6,819ms 만에 취소됐는데, 그 시간이 정확히 `bootstrap_preparation` 4,657ms와 겹쳤다.
- 계측 추가: `bootstrap_preparation_pass`(준비가 몇 번 돌았는지). 4,657ms가 "도중에 개정이 올라와 여러 번 돌아서"인지 "CPU가 밀려서"인지 다음 로그로 가른다.
- `AppModel` 클래스 줄 예산(13,552)이 1줄 남아 있어 주석과 `defer`의 `fields`를 압축해 자리를 만들었다. 클래스 **13,551줄 유지**.

#### 3. 확인

- 새 시험 `testBackgroundRefreshYieldsWhileTheSceneIsActive` — 화면이 없을 때는 저장까지 가고(대조군, `saveCount > 0`), `sceneBecameActive()` 뒤에는 저장 횟수가 늘지 않는다. `CountingPlanRepository` 스텁으로 저장 횟수를 센다.
- 단위 전체 `build/validation/LCH1028A01/unit-all.xcresult` — **1,648건 중 1,646 통과 · 실패 0 · 건너뜀 2**(4분 35초).
- `scripts/analyze-diagnostics.py`의 시작 절에 적재·준비 시간과 `준비 반복` 횟수, `배경 갱신이 화면에 자리를 내준 횟수`를 더했다.
- 구조 게이트·엔진 경계 통과.

#### 4. 확인하지 못한 것

- **실제로 얼마나 빨라지는지는 빌드 245 기기 로그로만 확인된다.** `background_refresh_yielded`가 찍히고, 겹친 회차의 `bootstrap_preparation`이 46ms대에 가까워지는지 본다.
- 해독 12.5배 지연 자체는 앱 코드의 동시성만으로 설명되지 않는다. BGAppRefresh가 앱을 백그라운드로 깨울 때 iOS가 프로세스 QoS를 낮추는 몫이 섞여 있을 수 있는데, 그건 앱에서 잴 수 없다. `bootstrap_preparation_pass`가 1회로 나오면 남은 지연은 "밀린 것"이라는 뜻이다.

### PLY1029A04~A07 · ZMP1029A01 · WRK1029A02 · NLE1029A01/A02 (2026-10-30)
- 단위 전체 **1,680건 중 1,677 통과 · 실패 0 · 건너뜀 3**(`build/validation/PLY1029A06/unit.xcresult`). 그 전 회차(`PLY1029A04/unit2.xcresult`) 실패 1건은 `testJoinedSleepYieldsOneRequestAcrossMidnight`의 기대값 오류(고정자료 전날 수면 22:00인데 23:00으로 단언) — 고쳐서 `NLEMultiDayTests`+`NLETrackTests` 36건 통과(`nle.xcresult`).
- 경로 다듬기 포함 집중: `PlaybackPathSmoothingTests`·`TimeScaleTests`·`MapHomeLiveMapTests` **254건 통과**(`PLY1029A07/focused.xcresult`).
- 기기 재생 측정(빌드 249 기록, A05 설치 뒤): 재생 2회 틱 12ms 초과 87%·98%, 틱 242~263개. 원인(분 알림이 정지 구간에서 매 프레임)을 A06에서 고쳤고, A06 이후 기기 측정은 아직 없다.

### ARC1030A03 검증(2026-10-30)
- 단위 테스트 `build/validation/ARC1030A03/t2`: 1,688개 중 통과 1,684, 실패 1(`testStoreKitProductPurchaseEntitlementAndRestore`, 시뮬레이터 앱 실행 오류와 함께 24초 지연), 건너뜀 3. 단독 재실행 `t3` 통과. 이전 전체 실행 `t1`은 1,685 통과·실패 0(앞 두 수정 시점).
- 실기기 눈 확인 전: 카메라 충돌 해소, 발자국 꼬리, 달력 점 채움.

### RVW1030A01 코드 리뷰 반영 검증(2026-10-30)
- 시뮬레이터(BOKKI-iPhone11): TaptionActivityEngineAdapterTests·TaptionBackupV2Tests·MapHomeLiveMapTests 통과(`build/validation/RVW1030A01/targeted3.log`).
- 실기기(소설가유모씨의 iPhone 11 Pro, devicectl 기본): 같은 3묶음 116개 전부 통과, NaN 테스트 `evidenceTravelLookupPreservesFirstMatchAndInclusiveBoundaries` 포함(`build/validation/RVW1030A01/dev11-targeted.log`). 이전 기기 NaN 실패는 이 변경으로 해결됨. 전체 기기 스위트는 아직 안 돌림.
- 디스크가 꽉 차 실패 → 대표 승인 후 DerivedData만 비움(8.6GB). build/ 산출물·시뮬레이터는 그대로.

### RVW1030A01 백업 원본(raw_events) 포함 + 형식 버전 2(2026-10-30)
- 시뮬레이터: TaptionBackupV2Tests 전체 통과(`build/validation/RVW1030A01/backup.log`). 왕복 테스트에 원본 이벤트(같은 달 복원, 다른 달 제외) 검증 추가.
- 미검증: 실기기 백업·복원, 버전 1 파일을 여는 앱 동작(기존 백업 47개는 그대로 남아 있음).

### LOC1031A01
- 시뮬레이터 Debug 빌드 통과(build/validation/LOC1031A01/build.log). 단위 테스트·기기 확인은 하지 않음.
- LOC1031A01 추가(대표 영상): 현재 위치 버튼 후 배율이 흔들림 → 배율 80 버튼에서 자동 줌을 20초 멈춤. 기기 빌드 통과, 기기 동작은 대표 확인 대기.

### UIX1101A02~A04
- 단위 테스트 314개 통과(build/validation/UIX1101A03/unit.log: TimeScaleTests·MapHomeSidebarDisplaySettingsTests·MapHomeLiveMapTests·NLETrackTests·전환 저장 테스트). TimeScaleTests의 판타지 지도 레이어 실패(이전 변경의 기대값 누락)도 함께 고침.
- 시뮬레이터 Debug 빌드 통과(UIX1101A04/sim-build.log), 기기 Debug 빌드 통과·아이폰 11 Pro 설치·실행. 시뮬레이터 부팅 실패(Invalid argument)로 화면 캡처 없음. 기기 화면 미확인.

### PRF1101A01 성능·지도·터치 (2026-11-01, 세션 B worktree `claude/festive-easley-28e7c8`)
- 가드: `architecture-metrics.py --check` 통과(사이드바 3301→2787, MapHomeView 22914→22885, VectorMap 1461→1443, LiveMapPolicies 1341→1304, AppleIntegrations 4870→4863, ScheduleView 11822→11817 예산 낮춤), `check-app-engine-import-boundary.sh` 통과.
- 패키지: `swift test --package-path Packages/TaptionPlanCore --filter RuntimeEfficiencyTests` 10건 통과(창 끝 마지막 값 1회 전달 2건 추가).
- 단위(시뮬레이터 BOKKI-iPhone11, 병렬 끔): `build/validation/PRF1101A01/unit-4.xcresult` 283건 전부 통과(MapHomeLiveMapTests·TimeScaleTests·MapHomeSidebarAndPlaybackPolicyTests·MapHomePerformanceHelperTests·MapHomeSidebarDisplaySettingsTests·MapHomePlaybackContinuityTests·PlaybackPathSmoothingTests·PlaybackVideoTimelineTests·FeatureEngineTests/testHealthRefresh…). 새 시험: 색인 속도=선형 탐색 동일, 마커 투영(카메라 같으면 바뀐 것만 1건·먼 발자국 제외), revision, 프레임률 정책, 정지 GPS 완화, 모션 묶음.
- 화면(시뮬레이터): `ui-1.xcresult` 5건 중 4 통과·1 건너뜀 — testPerfSidebarHandleDrag·testPerfMapPanAndPinch·testLaunchShowsHome·testTimelineZoomButtons 통과, `testPlayTogglesInOneSlotAndMapMoveCancelsIt`은 새벽(자정 후 5시간 미만)이라 시험 자체가 건너뜀 → 재생 HUD 화면 시험은 미검증.
- 빌드: 앱 Debug(generic iOS) `build-3.log` 성공.
- 미검증: 실기기 설치·`playback-bench.sh`/`map-pan-bench.sh` 프레임(drv_avg_ms·tk_12_17+·map_frames÷ticks)·발열(thermal) 수치는 대표 승인 전이라 측정하지 않음. 위젯 reload 1회·HealthKit hourly·GPS 정지 완화의 실기기 배터리 효과도 미측정.
### WTH1101A01 · UIX1101B01 · UIX1101B02 · UIX1101B03 (2026-11-01)
- 지난 날씨 칩(오늘 칩을 지금 시각에서 나눔), 지도 유리 → 반투명 면 + 0.6pt 테마 선, 사이드바 시간 글자 테마 배경색 1pt 테두리, 스플래시를 storyboard와 같은 크기·자리로 고정.
- 단위(시뮬레이터 BOKKI-iPhone11): `MapHomeLiveMapTests`·`TimeScaleTests` 260건 통과(새 시험 `testWeatherSpanCrossingNowSplitsIntoPastAndRemainingParts` 포함, `build/validation/WTH1101A01/unit.xcresult`). 스플래시 수정 뒤에는 단위 시험을 다시 돌리지 않았다(화면 코드만).
- 기기: 아이폰 11 Pro(00008030-001628201AD2802E)에 Debug 빌드 256 설치 성공(`build/validation/UIX1101B03/device-*.log`). 화면 확인은 대표.
- 가드: `architecture-metrics.py --check` 통과(`MapHomeTimeSidebar` 2,780 · `AppShellView` 1,640).

### CRS1101A01 백그라운드 센서 큐 강제 종료 수정
- 충돌 기록(아이폰 11 Pro, `systemCrashLogs`): 2026-11-01 09:14~13:51 TaptionPlan 7회, 모두 `closure #2 in AppleSensorCollector.startHardwareStreams()` → `_swift_task_checkIsolatedSwift` → `dispatch_assert_queue_fail`(EXC_BREAKPOINT/SIGTRAP). `--console` 실행에서도 "App terminated due to signal 5".
- 수정 뒤: 기기 Debug 빌드·설치 성공, 재생 벤치 새 로그 패키지 생성(14:06), 13:51 이후 새 충돌 기록 없음. 단위 전체 `unit-all.xcresult` 1,729건 중 통과 1,725·실패 0·건너뜀 4.
- 재생 벤치(아이폰 11 Pro, 어제 하루 13.5초, Debug): 빌드 255 → 지금
  | 항목 | 빌드 255 | 수정 후 |
  | --- | --- | --- |
  | fps | 57 | 59 |
  | 20ms 초과 | 23 | 12 |
  | 최대 프레임 | 83ms | 40ms |
  | 드라이버 평균/최대 | 0.50 / 2.59ms | 0.19 / 0.73ms |
  | counterBadges 호출/합계 | 107회 / 30ms | 111회 / 50ms (PRF1101B01 전 810회 / 124ms) |
- 한계: 60Hz 기기·Debug 빌드·각 1회 측정. 120Hz와 장시간 발열은 미측정. 이 충돌은 시뮬레이터·단위 시험이 못 잡는 종류라 실기기 실행이 필요하다.

### HMM1101A01 이동 수단 혼합 판정 (2026-11-01)
- 실제 원본 replay(시뮬레이터, 10-28~10-30, RPL1101A01과 같은 파일, `build/validation/HMM1101A01/`): 규칙+역 감지기+혼합 최종 판정이 10-28 09:20 지하철(인천2호선 경로)·20:17 지하철(공항철도 경로), 10-29 09:03·19:42 자동차, 10-30 09:33 자동차. 규칙 결과와 달라진 구간은 0건으로, 이 자료에서 혼합의 실제 효과는 없다. 시험은 Core Motion 기록 없이 저장 구간 경계를 입력으로 쓰므로 앱의 실제 구간 생성 전체를 재현한 것은 아니다.
- 단위(시뮬레이터): `TaptionPlanTests` 전체 1,734건 — 통과 1,729, 실패 0, 건너뜀 5(replay 2건은 환경변수 없을 때 건너뜀). 새 시험 4건은 HMM 교정·규칙 유지·지하철/기차 생성 금지·덮는 비율과 점수 조건. 가드 2종 통과.
- 기기: 아이폰 11 Pro Debug 빌드 성공. 설치는 2회 실패(연결 끊김·IXErrorDomain) 후 3회째 성공. 실패 사이 19:47:39에 설치되어 있던 이전 빌드가 장면 생성 감시 시간 초과로 종료됨(0x8BADF00D, 기기 발열 serious, 앱 CPU 0.5초, 주 스레드는 UIKit objc 잠금 대기, 앱 코드 프레임 없음). 새 빌드는 90초 실행 동안 새 충돌 기록 없음. 화면에서 혼합 판정이 실행됐는지와 HMM 추가 계산 시간은 재지 않았다.
- 미확인: 버스 탄 날, 사용자 수정 기록이 든 원본, 사람이 붙인 정답.

### THM1101A01 지도 스타일과 UI 테마 통합
- 단위 전체 `unit-all.xcresult`: 1,736건 중 통과 1,730·실패 1·건너뜀 5. 실패 `testColorTokensKeepReplacedLiterals`는 내가 시뮬레이터에 갈색 테마를 남겨 둔 상태에서 양피지 값을 비교해서 났다. 시험에서 테마를 양피지로 고정하도록 고친 뒤 `TaptionUIThemeMapTests`·`TimeScaleTests` 178건 통과(`unit-3.xcresult`). 고친 뒤 전체를 다시 돌리지는 않았다.
- 가드: 구조 지표(AppShellView 초과는 쓰이지 않던 하단 inset 삭제로 해소)·import 경계 통과.
- 시뮬레이터 화면(BOKKI-iPhone11): 판타지→양피지, 야간→남색, 산책→보라, 실외→갈색 전환과 지도 위치 유지를 눈으로 확인. 어두운 테마의 밝은 단추+흰 글자 결함을 찾아 `tpPrimaryFill`로 고침. 위치 권한이 없으면 테마를 바꿀 때 권한 안내가 다시 뜨고, 권한을 준 뒤 보라→갈색 전환에서는 뜨지 않았다. 달력·시간표·클립 편집기와 연한 활동 색 위 글자는 못 봄.
- 기기: 아이폰 11 Pro Debug 빌드·설치 성공(첫 시도, 위 시험 수정·inset 삭제 전 빌드). 기기 화면은 대표 확인 전. 위젯·워치·스플래시는 테마를 따르지 않는다.

### SBN1102A01 · ACC1102A01 · RIG1102A02 (2026-11-02, 커밋 전)
- 단위: `MapHomeSidebarNoteTests`·`TimeScaleTests` 178건(`SBN1102A01-unit.xcresult`), `MapHomeGrowthPolicyTests`·`MapHomeLiveMapTests`·`MapHomeSidebarNoteTests` 111건(`ACC1102A01-unit.xcresult`), 마커 크기 변경 뒤 `MapHomeStickmanTests`·`MapHomeLiveMapTests`·발 위치 시험 134건(`RIG1102A02-unit.xcresult`) 모두 통과. 전체 단위·화면 시험은 다시 돌리지 않았다. 구조 지표 통과.
- 시뮬레이터 화면: 현재 위치 마커가 새 크기로 나오는 것 확인. 재생 화면은 같은 마커 코드지만 직접 보지 못했다. 카운터 창과 머리 사이가 조금 벌어졌다.
- 미확인: 말풍선은 시뮬레이터에 메모를 만들지 못해(글자 입력 실패) 화면으로 못 봤다. 52개 완료 문구, N 모자 그림도 앱 화면으로 못 봤다. 기기 설치 안 함.
- 아이폰 18 Pro Max: 위 변경(커밋 전, 5edd5857 기준 작업 트리) Debug 빌드·설치 성공(첫 시도, `RIG1102A02-device18.log`). 기기 화면·발열은 대표 확인 전.

### ICN1102A01 · RIG1102A02 메뉴 · PAW1102A02 (2026-11-02, 커밋 전)
- 위치 아이콘 8종을 집 그림과 같은 연두색 받침·갈색 윤곽·하이라이트로 다시 그림. 미리보기 `build/validation/ACC1101A01/place-icons.html`.
- 단위: `MapHomeGrowthPolicyTests`·`MapHomeLiveMapTests` 111건 통과(`build/validation/ICN1102A01/refine-unit-002524.xcresult`). 전체 단위·화면 시험은 다시 돌리지 않았다.
- 시뮬레이터 화면(TaptionPlan-Check, 아이폰 실기기 아님): 위치 메뉴 아이콘 8개, 행동 분류 9칸의 화랑이가 칸 안에 있음을 확인. 이동 칸은 나무 조각과 땅 띠가 그림 틀에서 네모나게 잘려 보인다.
- 미확인: 지도 위 장소 아이콘, 재생 중 화랑이 불투명, 10-30 출근 발자국(시뮬레이터에 원본 없음). 이 변경은 기기에 설치하지 않았다.

### HAT1102A01 · CAT1102A02 · WTH1102A01·A02 · PIN1102A01 (2026-11-02, 커밋 전)
- 단위: `MapHomeStickmanTests`·`MapHomeLiveMapTests` 150건 통과(`build/validation/HAT1102A01/unit8.log`). 그림은 테스트 미리보기(`build/validation/ACC1101A01/scenes-preview*.png`)로 확인. 이 뒤의 자전거 자세·검색창 조건 수정과 미리보기 테스트 삭제 후에는 앱 Debug 빌드 전이다. 전체 단위·화면 시험은 다시 돌리지 않았다.
- 시뮬레이터(TaptionPlan-Check, 실기기 아님, 벡터 지도): 수정 전 화랑이 위 핀치는 줌이 안 되고 지도가 끌리거나 하루 요약이 열림, 빈 지도는 줌됨. 수정 후 화랑이 위 핀치 줌과 한 번 탭(하루 요약) 정상. 길게 누르기 메뉴 뜸. 사이드바 날씨 색·아이콘, 메뉴 머리글 없이 지도 화면까지 확인.
- 미확인: 집에 있을 때의 핀치(집 미등록), Apple 지도 핀 위 핀치, 집 아이콘 날씨의 지도 화면, 재생 중 탈것·걷기/달리기 장면, 메뉴 표시 그룹 화면, 녹화 메뉴 새 항목, 모든 기기 확인.

### AIM1102A01 메모 AI 문장 다듬기 (2026-11-02, 커밋 전)
- 단위: `MemoTextPolishTests` 20건 통과(`build/validation/AIM1102A01/unit-065705.xcresult`). 전체 단위 시험은 돌리지 않았다.
- 빌드: 앱 Debug 시뮬레이터 빌드 성공(`build/validation/AIM1102A01/build.log`), 새 파일·편집기 파일 경고 0.
- 가드: import 경계 통과. 구조 지표는 실패(`metrics.log`): `unchecked_sendable` 25→26, `largest_type_lines`, `MapHomeLiveMapPolicies.swift`, `MapHomeView.swift` 초과. 이 작업이 건드리지 않은 다른 세션의 커밋 전 변경에서 나온 항목이고, `MemoTextPolish`·`MapHomeStickerEditor`는 지표 위반에 없다. 공용 작업 트리 기준 가드는 아직 통과가 아니다.
- 시뮬레이터 화면(AIM-iPhone17Pro, UI 시험 `testMemoPolishRow`, `ui2-074622.xcresult`, 캡처 `shots-ui2`): 빈 메모에서 버튼 꺼짐, 글을 쓰면 켜짐, 누르면 진행 표시, 실패 시 글 유지와 안내 문구 확인.
- 시뮬레이터 제한: `availability`는 available이지만 시뮬레이터에 모델 자산이 없어 생성이 실패한다(UnifiedAssetFramework 5000). 그래서 다듬은 글 적용과 되돌리기 단추는 시뮬레이터 화면으로 못 봤고 단위 시험으로만 확인했다. Apple Intelligence 꺼짐·모델 준비 중 문구와 미지원 기기의 숨김도 화면으로 못 봤다.
- Mac 온디바이스 모델(앱 밖 임시 실행, 실기기 아님): 같은 지시문으로 6건을 돌렸다. 한국어 맞춤법 수정, 영어 유지, 숫자 유지, 질문 글에 답하지 않고 그대로 반환을 확인. 한국어 2건은 어미가 존댓말로 바뀌었다("해야 합니다", "맛있었어요").
- 실기기: 미확인. 설치하지 않았다. 아이폰에서 실제 생성·속도·되돌리기 확인이 남았다.
- 알려진 제한: 다듬은 뒤 「위치 추가」로 화면을 닫았다 돌아오면 되돌리기 기록이 사라진다. 기존 메모는 이 동작이 지금 글을 저장한다.

### PAW1102A03 · SAL1102A01 (2026-11-02, 커밋 전)
- 원본 근거: iCloud `Taption-Raw-2Days-9724E116…json`(저장소 밖, 복사 안 함). 11-02 08:00~09:08, 17.9km가 `사용자 확인 기억`의 노선 없는 지하철 확정, 자동차 모션 95%(1,627건 중), GPS 1,625건, CarPlay 08:00:11~09:11:26. 내보낸 원본에는 역 근처 보강값이 없어, 막는 장치가 풀린 원인은 코드 추론이다. 수정 후 이 원본으로 재생해 보지는 않았다.
- 단위: 전체 1,761건 중 통과 1,752, 실패 4, 건너뜀 5(`build/validation/PAW1102A03/all.log`). 실패 4건을 고친 뒤 `FeatureEngineTests`·`MapHomeVectorRouteRenderingTests` 681건 통과(`r.log`). 고친 뒤 전체는 다시 돌리지 않았다. 지도 경로 시험은 이번에 통과했으나 앞선 실패의 원인(창 없음)은 고치지 않았다.
- 지하철 관문으로 기존 시험 2건의 기대값을 바꿨다(워치 진동만, 복합 신호만으로는 지하철이 아님). 실제 지하철 탑승 기록으로는 검증하지 않았다.
- 시뮬레이터(TaptionPlan-Check, 실기기 아님): 메뉴 머리글 화랑이, 표시 메뉴 카운터·사이드바·지도 그룹 펼침, 연봉 입력칸 탭 시 키보드 유지·밖 탭 시 내려감·저장 버튼. 지도 그룹 안 항목과 사이드바 항목 화면은 스크롤해서 보지 않았다.
- 미확인: 기기에서 다음 출근의 수단·발자국·임시 경로, 저장된 지하철의 자동차 전환.

### SHT1102A01 하단 시트 끊김 (2026-11-02, 커밋 전, 측정 도중 중단)
메인 세션 지시로 측정을 끝내지 못하고 중단했다. 아래 효과는 **미확정**이며 120Hz 달성은 확인하지 못했다.
- 측정 방법: 시뮬레이터 SHT-iPhone17Pro(iOS 27.0, 실기기 아님, 화면 틱 60Hz), Release + `-D BENCH`, 원본 2일 분량을 넣고 `-autoBenchSheets`로 달력·카운터 상세·녹화·하루 요약 시트를 6회씩 연다. 지표 `cpu_ms`는 연 뒤 1.2초 동안 메인 스레드 CPU, 중앙값. 로그는 `build/validation/SHT1102A01/`.
- 표본 분석(수정 전, 메인 스레드): 시간 대부분이 `UISheetPresentationController._sheetLayoutInfoLayout`, `SheetBridge.present`, `_UIHostingView.layoutSubviews` 등 시스템 시트 띄우기 안의 SwiftUI 레이아웃이다. `MapHomeView.body`는 약 10%이고 그중 약 30%가 날짜 배지(ICU). 내용이 단순한 녹화 시트의 비용이 달력과 비슷해, 시트 내용 계산은 주원인이 아니다. 지도 렌더는 시트를 여는 동안 메인 스레드 표본에 나타나지 않았다.
- 실기기 기존 로그(2026-10-30 `TAP1031A01`, 달력 1회): 첫 틱까지 258ms, 최대 간격 32ms. 측정 링크가 60Hz라 120Hz 여부는 알 수 없다.
- 고친 것: 달력 달별 값·칸 정보·제목·내용 높이 기억(최근 6개월), 달 계산을 시트가 올라온 뒤 0.45초로 미룸, 카운터 상세 내용 1회 생성, 날짜 배지·사진 권한 조회 재사용, 시트 4종이 열리고 닫히는 1.2초 동안 120Hz 요청(`MapHomeInteractionMonitor`, 다른 시트는 미적용).
- 분리 비교(같은 소스에서 위 수정만 뺀 앱, 다시 열기 `cpu_ms`, 믿을 수 있는 1쌍 `iso1`): 달력 151→118(-22%), 카운터 118→103(-13%), 하루 요약 109→103(-6%), 녹화 115→129(+12%). 수정 없는 앱끼리도 회차 차이가 약 ±10%(`iso2-base2`: 135/124/104/121)라 **효과가 확인된 것은 달력뿐이고 나머지 3종은 오차 안**이다. 처음 여는 경우는 쌍이 부족해 판단하지 않는다.
- 쓰지 않는 값: `iso2-after2`, `iso3-base2`는 다른 작업 부하(load 약 50)로 값이 2~3배 뛰어 제외. `iso3-after2`는 측정 전에 중단.
- 효과로 보지 않는 값: `compare.txt`의 약 50% 감소(달력 328→162, 녹화 274→132)는 빌드 시점이 약 3시간 다른 앱의 비교다. 다른 세션 변경과 부하 차이가 섞여 있고, 분리 비교에서 같은 폭으로 재현되지 않았다.
- 단위: `MapHomeGrowthPolicyTests` 29건 통과(새 시험 4건 포함, `unit3.log`). 첫 두 번은 시험 실행기 연결 멈춤·앱 실행 실패로 시험이 돌지 않았다(`unit.log`, `unit2.log`). 전체 단위 테스트는 실행하지 않았다.
- 빌드: 앱 Debug 시뮬레이터 빌드 성공(`debug-build.log`), Release 측정 빌드 성공(`build-after2.log`).
- 가드: 앱·엔진 경계 통과. 구조 지표는 이번 점검(13시경) 통과. 12시경에는 `unchecked_sendable` 25→26(`MapHomeDictationRequestBox`), `TaptionActivityEngineAdapter.swift` +2줄이 걸렸으나 둘 다 이 작업의 변경이 아니다. 이 작업으로 커진 `MapHomeLiveMapPolicies.swift`·`MapHomeView.swift`는 모니터와 측정기를 `MapHomeInteractionMonitor.swift`로 옮겨 기준선 아래로 낮췄다.
- 미확인: ProMotion 실기기에서 시트가 실제 120Hz로 올라오는지, 달력·카운터·녹화·하루 요약의 체감 개선, 달력을 다시 열 때 이전 값이 보였다가 바뀌는 모습과 빈 화면 번쩍임 여부(화면 확인 안 함).

### DUO1102A01 · 아이폰 듀오·아이패드 전체 화면 (2026-11-02, 시뮬레이터만)
- 변경: 앱·위젯·테스트 target `TARGETED_DEVICE_FAMILY = "1,2"`, `Info.plist` 가로 방향·`~ipad` 방향 추가, `UIApplicationSupportsMultipleScenes = false`, 방향 규칙(짧은 변 600pt 이상만 회전), 폭 600pt 이상 넓은 배치(`MapHomeWideLayoutPolicy.swift`).
- 단위: `MapHomeWideLayoutPolicyTests` 4건 통과(iPad 11, `ipad-v3`). 전체 단위 테스트는 돌리지 않았다.
- 앱 Debug 시뮬레이터 빌드: 성공(`build-1.log`, 테스트 실행 빌드 포함).
- 화면 시험 `TaptionPlanWideLayoutUITests`:
  - 아이패드 11 iOS 27.0, 세로 834×1210·가로 1210×834: 2건 통과(`ipad-v3.log`, `shots-ipad-v3/`). 메뉴 왼쪽 아래·폭 402pt, 사이드바 오른쪽 전체 길이, 날짜 줄 332pt 이하, 달력·메뉴 패널 폭 제한, 회전 뒤 선택 날짜·달력 시트·재생 유지.
  - 듀오 바깥 466×678 iOS 27.1: 1건 통과·회전 시험 건너뜀(세로 전용, `duo-final-5.log`, `shots-duo-final/`). 가로 요청에도 세로 유지. 오른쪽 안전 영역까지 하단 메뉴 배경을 칠한 뒤다.
  - 일반 아이폰 17 Pro 402×874 iOS 27.0: 1건 통과·회전 시험 건너뜀(`iphone-final-5.log`, `shots-iphone-final/`). 세로 배치 변화 없음, 가로 요청에도 세로 유지.
  - 듀오·아이폰 결과는 시험 코드를 마지막으로 고치기 전 실행분이다. 그 뒤 앱 코드는 이 작업에서 바꾸지 않았으나 다른 세션 변경이 같은 작업 트리에 들어왔을 수 있다.
- 가드: 구조 지표 기준선 통과, 앱·엔진 경계 통과(이번 점검). 앞선 점검의 구조 지표 실패는 다른 세션 변경분이었고 지금은 통과한다.
- 미확인(그대로 남김):
  - **듀오 펼침(안쪽 669×951) 화면·가로/세로**: 시뮬레이터를 펼칠 수단이 없었다. Device Hub 접근 요청이 거절됐고, `simctl io --display=3` 캡처는 전부 검은 화면이다(`duo-display3-attempt.png`). 폭 계산 단위 테스트로만 확인했다.
  - **접고 펴는 전환 중 상태 유지**: 아이패드 회전으로 같은 크기 변경 경로만 확인했고 실제 접힘 전환은 못 봤다. 접을 때 허용 방향을 다시 묻는 코드도 동작 미확인이다.
  - **듀오 안쪽의 시트 폭**: 안쪽 화면의 size class를 몰라 시트가 폭만큼 늘어나는지 미확인이다. 아이패드에서는 늘어나지 않았다.
  - **아이패드 분할 화면**: 실제 분할 폭 화면 미확인, 폭 계산 단위 테스트만 있다.
  - **회귀 UI 테스트**: `TaptionPlanBottomBarRecordUITests`·`TaptionPlanDateStripSwipeUITests`·`MapHomeDateStripTests`는 실행 도중 중단돼 결과가 없다.
  - **실기기**: 설치·실행 안 함.
  - **달력 시트 아이패드 가로**: 시트가 화면 아래로 잘려 나머지는 스크롤해야 한다.
- 출시 영향: 아이패드 지원으로 App Store에 아이패드 스크린샷이 필요하고 심사도 아이패드 기준을 받는다.
- 로그·스크린샷: `build/validation/DUO1102A01/`.

### CNT1102A01 사이드바 핸들에 따른 카운터 (2026-11-02, 커밋 전)
- 단위(시뮬레이터): `MapHomeCounterTimelinePolicyTests` 10건 포함 691건 통과, 실패 0(`build/validation/MEA1102A01/unit2.log`). 시각 자르기, 자정 넘긴 구간의 그 날 몫, 겹친 구간 1회 계산을 확인했다. 이어서 전체 1,765건 중 통과 1,760, 실패 0, 건너뜀 5(`build/validation/TFB1102A02/full-retry2.log`, 시뮬레이터). 앞선 두 번은 테스트 시작 전 러너 연결 실패로 멈췄다. 화면 시험 전체는 돌리지 않았다.
- 시뮬레이터 화면: 핸들을 14:21에서 06:14로 끌자 카운터에 걸음·거리 행이 0으로 나타났다. 이 시뮬레이터에는 기록이 없어 값이 실제로 바뀌는 것은 화면에서 보지 못했다. 기기 확인은 남았다.
- 13:50 원본 조사: 구간 13개가 겹치지 않고 합계 20.2km로 이중 저장은 보이지 않았다. 누적돼 보인 주원인은 핸들과 무관하게 하루 합계를 보여 준 것이다. 걷기 거리는 만보계 기준이라 GPS보다 길 수 있고(281m 대 108m) 바꾸지 않았다.
- 가드 2개 통과. TestFlight 257에는 들어 있지 않다.

### SUB1102A01·UIK1102A01·ALT1102A01 지하철 탑승 판정·아이콘·장소 높이 (2026-11-02, 커밋 전)
- 단위(시뮬레이터): 전체 1,768건 중 통과 1,763, 실패 0, 건너뜀 5(`build/validation/SUB1102A01/final1.log`). 이후 발바닥 좌표만 바꾸고 앱 빌드 성공(`app-build.log`), 단위 테스트는 다시 돌리지 않았다. 화면 시험(UI 테스트)은 돌리지 않았고, 날짜 줄을 다시 쓴 만큼 `TaptionPlanDateStripSwipeUITests`도 미실행이다.
- 원본 재생(11-02 18:11 내보낸 원본, 시뮬레이터): 인식기가 17:43–18:11 지하철(마곡나루>계양>검암>검바위, 공항철도>인천2호선)을 찾았고 다른 탑승은 찾지 않았다. 아침 07:57–09:08은 CarPlay 근거 자동차로 남았다. 인식기만 돌린 결과로, 앱 저장 경로와 기록 이름 변경은 기기에서 확인하지 않았다. 아직 내리지 않은 상태의 원본이라 하차 후 판정은 검증되지 않았다.
- 알려진 제한: 탑승 후 하차역 체류가 5분 미만이면 게이트가 탑승 전체를 지워 다시 자동차로 돌아갈 수 있다(대표 결정 대기).
- 시뮬레이터 화면: 떠 있는 알약 하단 메뉴, 둥근 아이콘, 고양이 귀 메뉴 칩, 메뉴 머리글, 달력 요약 아이콘, 날짜 줄 스와이프 후 자석 스냅(2일→5일, 가운데 정렬), 클립 편집 센서 줄 탭 팝업(측정값 없는 경우)을 확인했다. 실기기 120Hz·체감은 확인하지 않았다.
- 화면 미확인: 발바닥 간격 수정 후 모습과 걸음 동작, 메모 시트, 하루 카드 랜덤 장면과 저장 이미지, 데이터 보호 버튼 글자, 영어 층 표기(단위 테스트만). 화면에서 대분류 아이콘은 카운터·달력에서만 봤고 타임라인 사이드바와 분류 선택 메뉴 일부는 아직 SF Symbols다.
- 장소 높이: 단위 테스트로 겹친 반경에서 층 차이로 후보를 빼는 것을 확인했다. GPS 허용 오차가 12m 이상이라 3~4층 차이는 GPS만으로 못 가른다.

### 11-02 지하철 인식·아이콘·글꼴 묶음 커밋 시점 (SUB1102A01·UIK1102A01·ALT1102A01·GCL1102A01)
- 이 커밋 시점 검증: 시뮬레이터용 `build-for-testing` 성공(`build/validation/UIK1102A01/pre-split-build.log`), 가드 확인. **이 코드 그대로의 전체 단위 테스트 결과는 아직 없다.** 직전 코드로 아이폰 11 Pro에서 돌린 실행은 최신 수정을 넣으려고 중간에 끊었고, 끊을 때까지 813건 통과·실패 0이었다(`device-unit2.log`).
- 원본 재생(11-02 18:11 내보낸 원본, 시뮬레이터, 정차 조건을 엄격히 하기 전 코드): 17:43–18:11 마곡나루>계양>검암>검바위 인식, 아침 자동차는 유지. 엄격화 후 재생은 아직 안 했다.
- 알려진 제한: 아이패드에 깔린 앱은 빌드 256(아이폰 호환 모드)이었다. 빌드 258 산출물은 `UIDeviceFamily` 1·2로 확인했다.

### 11-03 실기기 검증 (아이폰 11 Pro 00008030…, SUB1102A01·UIK1102A01·ALT1102A01·GCL1102A01)
- 전체 단위(실기기): 1,773건 실행, 건너뜀 4, 실패 3건(판정 13개) (`build/validation/UIK1102A01/device-unit5.log`, 커밋 전 작업 트리). 실패: `testRailJourneyIsJudgedOverTheWholeRide`(실제 결함, 역 밖 정차 규칙 수정), `testStickmanActionCacheSpeedup`(기준 2.0 대 1.95), `testRoutesRemainVisibleAcrossZoomAndOffscreenRoundTrip`(FLK1020A01 간헐 실패 기록 있음).
- 재실행(실기기): 위 3개 테스트 클래스 22건 통과, 실패 0(`device-recheck.log`). 두 간헐 실패의 원인은 확인하지 않았다. 수정 뒤 전체를 다시 돌리지는 않았다.
- 시뮬레이터: 같은 묶음과 원본 재생 24건 통과. 재생에서 11-02 17:43–18:11 지하철(마곡나루>계양>검암>검바위), 다른 탑승 없음. 원본 재생은 실기기에서 돌리지 않았다.
- 설치: 아이폰 11 Pro Debug 설치·실행 성공. 화면 결과는 대표 확인 대기. 저장된 기록이 실제로 지하철로 바뀌는지, 구글 메모, 사진 핀 배치, 테마 색은 기기에서 내가 보지 못했다.

### 11-03 아이콘 테두리·글꼴·층수·클립 반영 (UIK1102A01·NLB1103A01, 아이폰 11 Pro)
- 실기기 단위: `NLETrackTests`·`MapHomeCounterTimelinePolicyTests` 58건 통과, 실패 0(`build/validation/UIK1102A01/device-final.log`). 전체 단위 테스트는 이 변경 뒤 돌리지 않았다.
- 아이폰 11 Pro Debug 설치·실행 성공. 화면 확인은 대표 대기(테두리 2겹, 카운터 글꼴 즉시 변경, 층수 저장, 경계 넘는 클립 반영).
- 미해결: 사이드바 구글 아이콘 말풍선 원인을 찾지 못했다. 구글 메모를 말풍선에 넘기는 코드만 넣었고 재현은 못 했다.

### ARC1103A01 전체 구조 성능 개선 (2026-11-03, worktree `claude/structure-performance-e6fb21`)
- 안 목록과 전후 수치: `docs/STRUCTURE_PERFORMANCE.md`. 측정 시험: `StructurePerformanceProbeTests`, 계약 시험: `SnapshotObservationTests`(6건 통과).
- 단위(시뮬레이터 iPhone 17 Pro `ARC1103A01`, 병렬 끔, Debug): `build/validation/ARC1103A01/after-1.xcresult` 전체 1,839건 중 통과 1,832 · 실패 1 · 건너뜀 6. 실패는 `SensorDayStoreTests.testThirtyDayAppColdAndWarmLoadP95StaysInteractive`(warm P95 7.76ms, 기준 5ms) 시간 판정이다.
- 그 실패의 원인은 가르지 못했다. 단독 재실행은 시뮬레이터 잠금 대기 1시간 초과(rc 75)로 돌지 못했다. Mac 부하가 큰 때의 일시 실패인지 이번 변경 때문인지 미확인이며, 합친 뒤 다시 돌려야 한다. 이 시험이 지나는 경로에 이번 변경(`snapshot` 접근자)이 포함될 수 있어 무관하다고 단정하지 않는다.
- 측정 환경: 시뮬레이터 Debug, 합성 자료(기기 로그의 행 수 기준). 기기 시작 수치(`repository_local_load` 등)는 지난 로그 `CRS1101A01`의 집계이고, 이번 변경으로 다시 재지 못했다.
- 빌드: 위 단위 시험의 시뮬레이터 Debug 빌드만 했다. generic iOS 빌드·위젯·워치 제품 빌드는 안 했다. 실기기 설치·재생 벤치는 안 했다.
- 가드: `architecture-metrics.py --check`, `check-app-engine-import-boundary.sh` 통과.
- 저장 포맷: 바꾸지 않았다. `known`·`lastSynced`는 메모리 값이다. 시험: `testUnchangedSaveEncodesNothingAndChangedRowsStillReachDisk`, `testRevertingARowToItsEarlierValueReachesDisk`.
- 미적용: 안 6번(`@State` 묶기), "합친 뒤" A~D안. 저장소 메모리 감소는 재지 못했다.
### OPT1102A01 재생 마커·배터리·시작·앱 크기 최적화 (2026-11-03, 시뮬레이터만)
브랜치 `claude/optimization-d6ea46`. 실기기 설치·측정은 하지 않았다(세션 규칙). 로그는 `build/validation/OPT1102A01/`.

- 단위 테스트(시뮬레이터 iPhone 17, iOS 27.0, 병렬 끔): `RuntimeEfficiencyTests`(새 파일)·`MapHomeLiveMapTests`·`MapHomeStickmanTests`·아틀라스 비트맵 테스트 **162건 중 161 통과, 실패 0, 건너뜀 1**(`unit-final.log`). 첫 실행의 실패 1건은 새 테스트의 수정 시각 비교 정밀도 문제였고 테스트를 고쳐 통과했다. **전체 단위 테스트는 실행하지 않았다.**
- 빌드: 시뮬레이터 Debug `build-for-testing` 성공(`build-final.log`). 가드 2개 통과(`check-app-engine-import-boundary.sh`, `architecture-metrics.py --check`).
- 재생 비교(시뮬레이터, Debug, 합성 경로 720점, `mapLibreCasual`, 다른 세션 부하 있음): 합성 데이터는 저장소 밖이고 실제 위치가 아니다.

| 코드 | 틱 | 시간(초) | 오버레이 평가 | 평가/초 | 평가/틱 | 20ms 초과 틱 | 50ms 이상 틱 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| v0 이전(`TimelineView`) | 2041 | 110.2 | 2628 | 23.8 | 1.29 | 1529 | 967 |
| v1 현재 커밋 | 1782 | 112.5 | 1706 | 15.2 | 0.96 | 1284 | 1001 |
| v2 현재+`MapHomeView` 패치 | 1957 | 109.8 | 1759 | 16.0 | 0.90 | 1295 | 965 |

  - v1은 하루 앞 날짜의 같은 합성 경로로 잰 값이다(`simbench-v1-revision`). 같은 조건의 재측정은 잠금 대기 시간 초과로 실행되지 않았다.
  - 시뮬레이터는 초당 약 18틱이라 프레임 개선은 판단할 수 없다. 50ms 이상 틱은 줄지 않았다. 평가 횟수만 근거로 삼는다. 평가 시간 자체와 120Hz·배터리는 재지 못했다.
  - 코디네이터 레이어는 단위 테스트(숨김·위치·그리는 순서·그림 공유)만 통과했다. v2 재생은 끝까지 돌았지만 중간 화면에 발자국이 화면 안에 없어 레이어 그림을 눈으로 확인하지 못했다(`simbench-v2/shot-mid.png`).
- 앱 크기(actool 컴파일 결과, iphoneos): 앱 `Assets.car` 17,577,992 → 12,072,136바이트(-5.51MB, -31%). 원본 카탈로그 12MB → 4.6MB. 지운 것: 앱 쪽 아틀라스 7장(위젯 appex에서 읽음, 시뮬레이터 앱에서 조회 테스트 통과), 코드 참조 0건을 `git grep`으로 확인한 이미지 6개(`MapHomeNotionGPS`, `MapHomeHouseMarker`, `MapHomeHomeIcon`, `MapHomeNotionMascot`, `MapHomeCompass`, `MapHomeMainMenu`). 동적 조회(`PlaceIcon_`, `Landmark_`, `Hat_`, `HomeEvolution`)는 유지. 워치 카탈로그 사본 7MB는 iPhone 배포에 안 들어가 그대로 둔다. **Release 산출물 전체 크기는 재지 못했다.**
- MapLibre 크기: `ios-arm64` 프레임워크 8.7MB(바이너리 7,823,648바이트). MapKit은 시스템 프레임워크라 앱 크기에 더해지지 않는다. 대표 결정 사항이라 빼지 않았다.
- AirPods: 15초 타이머 제거(연결 중 시간당 240회 → 0회, 계산값). 재생 알림으로 대체했고 `stop` 경로만 단위 테스트로 확인했다. **실제 AirPods·전력은 확인하지 못했다.**
- 활동 갱신: 콜백을 센서 큐로 옮겼다. 전후 수치는 재지 못했다. 실기기 활동 갱신도 확인하지 못했다.
- 설정 파일: 시작 때 바뀐 키만 쓰고, 내용이 같으면 저장을 건너뛰며, 새 파일은 이진 형식이고 옛 XML도 읽는다(단위 테스트). 시작 시간 전후는 재지 못했다.
- 제스처: 공용 `MapHomeObservedGestures`·`MapHomeMapGestures`로 합쳐 두 지도에서 중복을 지웠다(단위 테스트, 실제 핀치·팬 조작은 미확인).

### ACC1102A01 (2026-11-03, 시뮬레이터) 모자 17·스카프 17·꼬리 리본 18, 종류별 동시 착용
- 단위: `MapHomeGrowthPolicyTests`·`MapHomeStickmanTests`·`MapHomeLiveMapTests` 184건 통과(`build/validation/ACC1102A01/unit-1.xcresult`, ACC-iPhone17 iOS 27.0, 병렬 끔). 새 시험: 옛 `equippedAccessory` JSON 해독, 종류별 동시 착용, 52개 그림·색 표, 22장면 8프레임 몸 밖 이탈, 자동차 턱 밑 띠. 전체 단위·화면 시험은 돌리지 않았다.
- 이탈: 시험 기준은 큰 크기·`small` 모두 맨몸 윤곽에서 6단위 밖 12화소 이하, 캔버스 잘림 0, 스카프 `fr.alps`·리본 `au.opera` 한 벌. 임시 Catalyst 도구 측정 최대값은 큰 크기 1화소, `small` 7화소(둘 다 시험과 프레임 수·배율이 다름).
- 시트: 앱 번들 에셋으로 만든 `build/validation/ACC1102A01/sheets/accessories-all-scenes.png`·`accessories-small.png`(22장면×8프레임)·`accessories-catalog.png`(52개)를 눈으로 봤다. 앞의 두 장은 4벌을 장면별로 돌려 입혔고, 52개 전부를 입혀 보지는 않았다. 세 번째로 모든 아이콘의 무늬가 카탈로그에서 그려지는 것을 확인했다.
- 보이는 부위: 지하철·기차·버스·비행기·배는 목과 꼬리가 가려 시험에서 윤곽 변화 0이고 그리지 않는다. 자동차는 턱 밑 띠만 그린다.
- 빌드·가드: 앱 Debug 빌드 성공(`debug-build.log`), 경계 가드·구조 지표 통과. 네 제품 빌드, 실기기 설치·화면은 하지 않았다.
- 제한: 일일 카드는 합칠 때까지 모자만 보인다(`temp.md`). 샤워 장면에서 모자가 샤워기 앞에 겹치는 것은 이번 변경 전부터 있는 그림 순서라 고치지 않았다. 착용 해제 동작은 없다.

### RIG1103A01 · RIG1103A02 (2026-11-03, 시뮬레이터) 화랑이 동작 수정과 일상 분류 16개
- 단위: `MapHomeStickmanTests`·`TaptionActivityEngineAdapterTests`·`MapHomeLiveMapTests` 188건 통과, 실패·건너뜀 0(`build/validation/RIG1103A01/unit-6.xcresult`, RIG1103-sim iPhone 17 iOS 27.0, 병렬 끔). 이 시험의 빌드로 앱 Debug 컴파일을 확인했다. 전체 단위·화면 시험, 위젯·워치 빌드, 패키지 `swift test`는 돌리지 않았다.
- 앞선 실행: `unit-1`은 디스크 부족 링크 실패, `unit-2`는 디스크 감시 중단, `unit-3`은 기기 잠금 대기 시간 초과로 시험이 돌지 않았다. `unit-5`는 188건 중 6건 실패(시험의 비트맵 행 뒤집힘, 실타래 시각, 행동 수 24, 자동 낮잠 기대값, 옷걸이·꼬리 리본 이탈)로 고쳐 `unit-6`에서 통과했다.
- 가드: 구조 지표(`arch.log`, 처음엔 `HwarangRig.swift` 1,341줄로 실패해 `HwarangRigProps.swift`로 나눔)·경계(`boundary.log`) 통과.
- 시트(눈으로 확인): `sheets/rig-motions.png`, `daily-scenes.png`, `accessories-all-scenes.png`(앱 에셋), 그루밍·샤워는 `fast-groom-forward.png`, `fast-groom-tail-sway.png`, `fast-shower-rack.png`(Mac Catalyst로 그림 코드만 묶은 것, 옷걸이 시트의 빨간 모자는 임시 그림). `fast-groom-forward.png`는 꼬리 살랑임을 넣기 전 그림이다.
- 그루밍: 대표 참고 그림과 지시대로 든 다리를 머리보다 높이, 혀를 크게, 가까운 앞다리는 얼굴 왼쪽 아래 바깥 바닥, 먼 앞다리는 턱 밑, 다른 뒷다리는 바닥을 따라 앞으로, 꼬리는 몸 앞으로 돌아 좌우로 살랑인다. 대표의 최종 확인은 받지 못했다.
- 식사: 그릇을 발 앞 아래로 내려 머리·그릇 겹침 0화소를 0.05초 간격 전 프레임 시험으로 확인, 입을 박자에 맞춰 크게 벌린다. 건강(`.health → .stretch`)에 요가 매트. `.stretch`는 첫 실행 안내의 카운터 단계에도 쓰여 거기에도 매트가 보인다. 꼬리 부풀림은 식사·실타래·캣휠 끝 박자. 샤워 때 장식을 벗어 옷걸이에 건다(착용 시에만 보임).
- 분류: 표 v4. 활동 장보기·친구 만남·데이트·가족·통화, 취미 독서·게임·음악·영상 보기·반려동물 돌보기, 건강관리 낮잠·명상·병원·미용실, 집안일 빨래를 더했고 요리는 기존 항목을 쓴다. 모두 직접 고르는 항목이다. v3 항목 유지, 저장 JSON 왕복, 대분류 유지를 시험했다. 저장 스키마는 바꾸지 않았다.
- 낮잠: 활동에 두면 `ActualRecordCategoryResolver`가 글자로 수면으로 바꿔 수면 통계에 섞여 건강관리에 뒀다. 자동으로 잡으려면 HealthKit `SleepSession`이 있어 낮 시간 짧은 수면 조건을 더할 수 있으나, 엔진을 고치지 않았고 실제 데이터로 재 보지도 않았다.
- 제한: 실기기 설치·화면, 앱에서 직접 골라 저장하는 흐름은 확인하지 않았다. 재생 `.stay` 프레임은 대분류 장면이 나온다. `accessoryEscape`의 `clipped` 계산은 비트맵 행이 위아래로 뒤집혀 있어 아래쪽 잘림을 제대로 재지 못한다(기존 시험, 고치지 않음).
### SKY1103A01 집 아이콘 하늘 (2026-11-03)
- 시뮬레이터 단위(iPhone 17 Pro, iOS 27.0): `MapHomeHomeSkyTests` 10건 통과, `MapHomeStickmanTests` 56건 중 55건 통과·건너뜀 1건(`testWriteGroomingSheetWhenRequested`, 요청 시에만 시트 작성), 실패 0(`build/validation/SKY1103A01/unit6.log`). 전체 테스트는 돌리지 않았다.
- 계산 근거: 서울 춘분·하지·동지 일출·일몰이 기억해 둔 공개값과 3분 안, 정오 고도 0.6° 안. 공개값은 이번에 원문을 다시 대조하지 않았다. 달 위상은 2026-08-12 일식(삭)·2025-03-14 월식(망)·2025-04 상현·하현 시각과 비교. 롱위에아르뷔엔 백야·극야, 극점·날짜 변경선에서 NaN 없음.
- 시트(테스트 안 `ImageRenderer`로 합성, 실제 핀 뷰가 아니다): `build/validation/SKY1103A01/sheets3/` — `sky-times-weather.png`(새벽·일출·낮·일몰·노을·밤 × 맑음·흐림·비·눈), `sky-day-heading.png`(2시간 간격, 지도 0°·180°·90°), `sky-moon-phases.png`, `sky-levels.png`, `sky-motion.png`. 눈으로 보고 삭 무렵 달, 정오 해 높이, 90° 호, 일몰 땅색을 고쳤다.
- 앱 Debug 빌드(generic iOS): 성공(`build-device2.log`). 가드: 경계 통과, 구조 지표 통과(`guard-metrics2.log`).
- 실행하지 않은 것: 실제 앱 화면에서의 애니메이션(`-pinPreview`, 지도 위 집), 재생 중 프레임 측정, 저전력·동작 줄이기·조도 낮음 분기, 실기기. Apple 지도에서 집이 화면 밖일 때 그림이 멈추는지는 MapKit이 주석 뷰를 치우는 동작에 기대며 측정하지 않았다(벡터 지도는 마커 컬링을 코드로 확인).
- 시트는 정오 호·달 호·날씨 겹침만 보여 주며, 시간 흐름에 따른 실제 움직임의 느낌은 대표 확인이 필요하다.
- 집 그림 해 장식 제거(대표 지시, 2026-11-03): `c.sun` 15곳과 `kit._sun`을 지우고 `tools/generate_home_evolution.py`로 다시 생성. SVG는 Lv.14·16·33·43·57·67·113·120·157·161·325·335·337·350·361 15개만 바뀌었고, 366개 모두 서로 다르며 `--check` 통과. `--fit`은 돌리지 않아 집 크기는 그대로다. 시뮬레이터 단위: `MapHomeHomeSkyTests` 10건·`MapHomeGrowthPolicyTests` 30건 통과, 실패 0(`unit7.log`). Debug 빌드 성공(`build-device3.log`), 가드 2개 통과. 시트 `sheets-nosun/sky-levels.png`로 5개 레벨을 눈으로 확인했고 나머지 10개는 그림을 보지 않았다. 실기기와 성장 카드 화면은 확인하지 않았다.
### ALG1102A01 · 알고리즘 7영역과 3개 원 판정 (2026-11-03)

환경은 모두 시뮬레이터(iPhone 18 Pro, iOS 27.0)와 macOS 패키지 시험이다. 실기기 설치·저장 검증은 하지 않았다.

- 앱 시험: `xcodebuild test-without-building`, 대상 클래스 8개(`RailRideLikelihoodTests`, `UnobservedStayEngineTests`, `AlgorithmUpgradeTests`, `PlaceZoneStayTrackerTests`, `RawSensorReplayVerdictTests`, `MapHomeCounterTimelinePolicyTests`, `FeatureEngineTests`, `RouteTimelineDataTests`). 859건, 통과 859, 실패 0, 건너뜀 0(xcresult 요약). 전체 단위 테스트는 돌리지 않았다.
- 재생 시험 `RawSensorReplayTests`는 위 859건에 없다. 수정 전 기준 실행에서만 돌렸다.
- 앱 Debug 빌드: `build-for-testing` 성공(`TEST BUILD SUCCEEDED`). 패키지: TaptionRouteEngine 33·51건, TaptionActivityEngine 28·2건 통과. TaptionClassifierEngine은 `swift test` 실행 시험 0건이라 이 경로로는 확인되지 않았고, 앱 시험에서 간접 사용만 확인했다.
- 가드 2개 통과: `check-app-engine-import-boundary.sh`, `architecture-metrics.py --check`.
- 원본 재생: 11-01·11-02 내보내기 1개(D514C36B). 라벨은 11-02 하루이고 저장소 밖(공유 노트 폴더)에 있다. 라벨은 대표 설명과 원본을 보고 붙였으며 대표 확인 전이다.

| 영역 | 전 | 후 | 근거·제한 |
| --- | --- | --- | --- |
| 철도 (11-02 저녁) | 인식 17:43–18:11 | 인식 17:43–18:11, 라벨 16/16분, 가능도 +7.3 | 전후 같음. 값이 하루 데이터로 맞춰졌을 수 있음 |
| 자동차 오판 (11-02) | 0분 | 0/590분 | 아침 CarPlay 포함. 환승 18:01–18:09는 탑승 구간에 들어가 오판 집계에서 뺐다 |
| 합성 음성 시험 | 없음 | 빨간불 차량·끊김 없는 차량·차량 오디오 모두 지하철 아님 | 합성만 |
| 식사 후보 (11-02) | 후보 없음 | 12:20–13:02 1건, 라벨 41/41분, 오탐 0/365분 | 낮은 신뢰도. 확인 전 업무를 자르지 않음 |
| 위치 재시작 | 재시작 처리 없음 | 영역 이탈·큰 위치 변화·방문으로 재시작 | 반경 계산만 시험. 실제 동작 미검증 |
| 임시 경로 | 틈 분류 없음 | sparse/missing 분리 | 11-01·11-02 모두 sparse 0건, 임시 요청 0건이라 실데이터 효과는 측정 못 함. 합성만 |
| 체류 (11-02) | 저장 14건 | 새 계산 5건, 키 2개 | 라벨 없음. 줄어든 것이 맞는지는 미확인 |
| 3개 원 r=30m (11-02) | 조각 10, 15분 이상 3건 115분 | 조각 6, 15분 이상 2건 316분 중 관측 안 됨 254분 | 가장 오래 머문 저장 체류 중심을 등록 지점으로 가정. 라벨 없음 |
| 3개 원 r=120m (11-02) | 조각 6, 3건 115분 | 조각 2, 2건 319분 중 관측 안 됨 254분 | 같은 가정 |
| 층 (11-02) | 처음·끝 방식 3건 | 변화율 방식 1건 | 라벨 없음 |
| 층 (11-01) | 1건 | 1건 | 조용한 밤 흐름 합성 시험은 통과하나 이 날 건수는 줄지 않았다 |
| 수면 | 누적 걸음으로 깨어남 판정 | 증가분으로 판정 | 합성 통과. 11-01 저장 2건 대 새 계산 1건은 라벨이 없어 판정 못 함. 11-02는 0건 |
| 걸음·거리 (11-02) | 한 줄 합산 2397보 | 기기별 iPhone 2397보 | 이날 워치 표본이 없어 차이 없음. 합성만 |
| 걷기 거리 (11-02) | 저장 4226m | GPS 766m, 걸음 추정 356m | 보폭 미보정(기본 0.7m). 합계가 저장값과 크게 달라 원인 미확인 |

- 불변식: 재생에서 원본 해시와 사용자 기록(`userOwned`)은 철도 재명명 전후 같았다. 다른 영역의 사용자 기록 불변은 합성 시험으로만 확인했다.
- 미실행: 나머지 원본 5개 재생, 전체 단위 테스트, 화면 시험, 실기기, 하루 빼고 검증(라벨이 하루뿐).
- 로그: `build/validation/ALG1102A01/s7.log`, `s7.xcresult`, `s7.build.log`, 기준 `baseline.log`.
### IPD1102A01 · 아이패드 UI 재구성 (2026-11-03, 시뮬레이터만)
- 변경: 폭 600pt 이상에서 메뉴·달력·하루 요약·하루 카드를 왼쪽 패널로(지도는 남는 폭 360pt 이상이면 패널만큼 줄임), 집 성장은 패널 안 화면, 달력(화면 폭 1050pt 이상)·클립 편집(폭 760pt 이상)·가로 메뉴는 여러 열, 시간 레일 52pt, 날짜 줄이 닿지 않으면 왼쪽 위 버튼 유지. 구성안 `docs/IPAD_UI.md`. 대표 지시로 메뉴를 화면 끝까지 올리는 안은 뺐다.
- 앱 Debug 시뮬레이터 빌드(build-for-testing): 성공(`build-7.log`).
- 가드: 구조 지표 기준선 통과, 앱·엔진 경계 통과. `MapHomeView` 11,630줄(예산 11,635).
- 단위: `MapHomeWideLayoutPolicyTests` 9건 통과(아이패드·아이폰 양쪽), `MapHomeDateStripTests` 5건 통과(아이폰). 전체 단위 테스트는 돌리지 않았다.
- 아이패드 11 iOS 27.0 `TaptionPlanWideLayoutUITests`(`ipad-7.log`, 시험 7건: 통과 5, 실패 2):
  - 통과: 넓은 배치·방향, 회전 유지(날짜·달력·재생), 하루 요약·집 성장, 하루 카드, 클립 편집 두 열(세로·가로).
  - 실패 `testMenuStaysBelowTopRowAndLandscapeFitsWithoutScrolling`: 듀오 안쪽 가로 크기(951×669)에서 왼쪽 열 `내 차 등록`이 패널 아래로 약 15pt 넘친다(638.5 > 623.4). 미해결 결함이다. 같은 시험에서 아이패드 세로·가로와 듀오 세로 단계는 통과했다. 아이패드 가로는 맨 아래 버전 줄까지 스크롤 없이 들어갔다(권한 카드가 뜬 상태).
  - 실패 `testSplitWidthsKeepPanelAndSidebar`: 600pt는 통과, 700pt에서 패널 폭 546.8 > 410. 캡처를 보면 시험용 폭 고정(`-debugViewportWidth`)이 화면 높이를 약 700pt로 줄여 가로로 판정됐다. 시험 도구 문제로 보이나 고쳐 확인하지 못했다.
- 아이폰 17 Pro iOS 27.0(402×874, `iphone-7.log`, 시험 11건: 통과 3, 실패 2, 건너뜀 6): 하단 메뉴 녹화, 날짜 배지 오늘 복귀, 넓은 배치·방향(세로 유지, 날짜 줄을 펴면 왼쪽 위 버튼 숨김) 통과. 건너뜀 6건은 넓은 화면 전용 시험이다.
  - 실패 `testSwipeMovesByDistanceAndTapSelects`, `testDateStripKeepsMovingAcrossRepeatedSwipes`: 변경 전 커밋 098ac3f6에서도 같은 위치에서 실패했다(`base-datestrip.log`). 이 변경 때문은 아니며 원인은 조사하지 않았다.
- 시험 완화: 날짜 줄 폭 검사를 340pt에서 600pt로 늘렸다. 접근성 프레임이 화면 밖 날짜 칸까지 잡혀 590pt로 읽힌다. 보이는 폭 약 330pt는 캡처로만 봤다.
- 미확인: **실기기 설치·실행 안 함**. 실제 분할 화면과 듀오 펼침은 띄우지 못해 Debug 전용 폭·높이 고정(`-debugViewportWidth/Height`)으로만 봤다(폭 고정 결과는 위 제한 있음). 듀오 가로·세로 수치는 이 고정 크기의 아이패드 시뮬레이터 값이다. 권한을 모두 허용해 권한 카드가 없는 상태의 메뉴는 화면으로 못 봤다. 메뉴 외 다른 시트(장소·마커·설정 등)는 바꾸지 않았다.
- 로그·스크린샷: `build/validation/IPD1102A01/`(`shots-final-ipad/`, `shots-final-iphone/`).

### SUB1103A01 지하철 탑승 중 자동차·예상 경로 없음 (2026-11-03)
- 재생(시뮬레이터, 11-03 원본 2개, 저장소 밖 보관): 09:42 시점 원본에서 두 번째 열차가 지하철(09:39~09:42), 09:55 이후 원본에서 09:24~09:55 한 번의 탑승(가정>서구청>아시아드경기장>검바위>검암>계양>마곡나루). 11-02 저녁은 23:47까지 늘어나던 것이 18:17에서 끝난다. 11-02 아침 CarPlay 차는 지하철이 되지 않는다.
- 실기기 단위: `RailRideLikelihoodTests`, `RouteTimelineDataTests` 포함 전체 통과.
- 원인: 지하철 Wi-Fi·수직 이동을 전용 신호로 세지 않았고, 환승 뒤 다음 역 전에는 자동차로 표시됐으며, 자동 판정은 `isConfirmed`가 꺼져 노선을 그리지 않았다.
- 미확인: 실기기 출근에서 탑승 도중 표시와 예상 경로 화면(대표 확인 필요). 탑승 도중 지하철로 바꾼 구간은 다음 역 전 10분까지만 유지한다.

### PLB1103A01 지하철 재생 수단·표본 공백 (2026-11-03, 커밋 전)
- 재생 덤프(시뮬레이터, 빌드 260 원본 11-03, `RawSensorReplayTests.testDumpPlaybackTimeline`, 09:20~10:00): 자동차 프레임 수정 전 09:30·09:40~09:47 → 수정 후 0건. 09:47:30~09:56은 프레임 없이 위치가 계속 나온다.
- 화면에서 화랑이·포커스가 유지되는지는 대표 재생 확인 전이다. 사라짐의 원인은 위치 튐으로 추정한 것이다.
- 전체 단위(실기기 iPhone 11 Pro, `build/validation/PLB1103A01/device2.xcresult`): 1,916건 중 통과 1,907, 실패 1, 건너뜀 8. 실패는 `testScarfAndRibbonStayOnTheBodyInEveryScene`의 signal kill(단독 실행은 통과). 처음엔 메모리로 추정해 3프레임으로 줄였으나, 기기 기록으로 `cpu_resource_fatal`(CPU 48초/50초, 한도 60초 80%)로 확인했다. 아래 CPU 조치로 바꿨다.

### 11-03 오후 묶음 검증 (PLB1103A01·A02, HGT1103A01, STN1103A01, CAT1103A01·A02, NLE1103A01, SUM1103A01, CTR1103A01, HAT1103A01, CAL1103A01)
- 시뮬레이터(TaptionPlan-Check, 실기기 아님) 전체 단위: 1,924건 중 통과 1,914, 실패 0, 건너뜀 10 (`build/validation/PLB1103A01/simfull.xcresult`).
- 실기기 전체 실행은 BOKKI CAM 벤치마크 요청으로 827건 통과 시점에 중지했다. 기기 CPU 한도(`cpu_resource_fatal`) 조치는 기기 전체 실행으로 끝까지 확인하지 못했다.
- 화면 미확인(대표 확인 필요): 미확인 구간 수단·이동·방향·사이드바 아이콘, 끊긴 구간만 그리는 예상 경로, 층수 높이 측정, 역 이름, 야간 테두리, 식당 동작, 행동 분류 상세, 클립 편집 합친 칸, 요약 카드 집, 카운터 접기, 서울타워 모자, 일정 시간.
- 조치와 제한: 층 높이는 지점 안에서만 재고, 기압은 같은 방문 안에서만 비교해 다른 날에는 GPS 고도 12m 허용 오차를 쓴다.

### SEA1103A01·MAL1103A01 계절 지도와 개발자 메일 (2026-11-03, 커밋 전)
- 시뮬레이터(실기기 아님) 전체 단위: 1,926건 중 통과 1,916, 실패 0, 건너뜀 10 (`build/validation/SEA1103A01/simfull.xcresult`). 365일 글자 대비는 미리보기 스크립트로 계산했다(흰 글자 5.14, 면 위 강조 5.0, 보조 글자 5.26, 글자 11.96).
- 미리보기 영상은 색 확인용 그림이고 앱 화면이 아니다. 앱에서 날짜를 넘길 때의 색 변화, 메일 작성 화면, zip 해제는 기기에서 확인하지 못했다. 단위 테스트는 zip 머리와 CRC만 본다.

### HWK1103A01 분류표 v5, 회사 일정 회의, 이동 장면, 하루 카드 집 (2026-11-03, 커밋 전)
- 시뮬레이터(실기기 아님) 전체 단위: 1,931건 중 통과 1,921, 실패 0, 건너뜀 10 (`build/validation/HWK1103A01/full3.xcresult`).
- 구조 지표 검사는 실패 상태다: `StationaryContextClassifier.swift` 1,217줄(예산 1,200), `RecordSummaryEngine.swift`·`MapHomeView.swift` 소폭 증가. 커밋 전에 정리한다.
- 메뉴·클립 편집·하루 카드 화면은 보지 못했다. 회의 판정은 합성 시험만 통과했고 `snapshot.calendarEvents`만 읽으므로 구글 일정은 아직 판정에 들어가지 않는다. 지난 기록은 읽을 때만 새 대분류로 해석한다.

### SLP1103A01 · CAL1103A01 (2026-11-03)
- 시뮬레이터 전체 단위 테스트 `build/validation/CAL1103A01/full3.xcresult`: 1,941건 중 통과 1,932, 실패 0, 건너뜀 9. 시트 작성 시험을 켜고 돌린 결과다. 실기기 실행 없음(BOKKI Cam 벤치마크 종료 보고 전).
- 앱 Debug 빌드: 위 시험의 시뮬레이터 빌드로 성공(서명 끔). 구조 지표·엔진 경계 검사 통과.
- `FoundationModels`는 `LC_LOAD_WEAK_DYLIB`로 연결됨을 `otool`로 확인. iOS 18 기기에서 실행해 보지는 않았다.
- 장면 시트 `build/validation/CAL1103A01/sheet/lying.png`를 눈으로 확인: 깊은 수면(베개·배), REM(안대), 회복(슈퍼맨), 투약, 병원, 휴식 4종, 집에서 휴식(상자).
- 대표 수정 후 다시 그림: 병원 체온계 제거, 슈퍼맨·불가사리 다리를 몸통과 한 윤곽으로, 배 까기는 뒷다리 생략, 안대를 둥근 띠로. 시트 `build/validation/CAL1103A01/sheet-h/lying.png`, 시뮬레이터 화랑이 시험 `pose-h.xcresult` 66건 전부 통과. 구조 지표·엔진 경계 통과. 도중 `pose-c`~`g`는 새 함수가 선 끝 설정을 남겨 Z 글자 모양이 달라져 실패했고 설정을 되돌렸다. 전체 단위 테스트는 이 수정 뒤 다시 돌리지 않았고 앱 화면과 실기기에서는 보지 않았다.
- SLP1103A01 완료: 대표가 `sheet-h/lying.png` 그림을 이대로 두기로 했다(2026-11-03). 시트 확인·행동 단위 테스트·시뮬레이터 앱 Debug 빌드 기준 충족, 실기기 미확인.
- 그림 수정 뒤 시뮬레이터 전체 단위 테스트 `build/validation/CAL1103A01/full-final.xcresult`: 1,941건 중 통과 1,931, 실패 0, 건너뜀 10(이전 대비 시트 작성 시험 1건이 환경변수가 없어 건너뜀). 실기기 실행 없음.
- 화면 확인(시뮬레이터 iPhone 11 Pro Max, 임시 시험으로 달력 일정 4건을 넣음, 시험 코드는 되돌림): 오늘 일정 목록에 제목별 분류 표시. 주간 회의=업무-회의, 치과 검진=건강관리-병원, 친구 저녁 약속=식사, zzzz=분류 없음(모두 단어 규칙). 2단계 메뉴로 명상을 고르면 `직접` 표시, 앱 재시작 후 유지, `자동으로 판정`으로 되돌아감. 하루 카드 집 표시는 Lv.5 값을 넣어 그림으로만 확인(`daycard-5.png`), 실제 기록 경로 아님. 클립 편집은 `-nlePreview`로 표시 확인, 선택한 클립의 위 손잡이가 제목(`업무`)을 가린다.
- Apple AI: 시뮬레이터는 `isAvailable == true`인데 모델 자산이 없어 호출이 실패하고 nil을 돌려준다. 단어 규칙으로 넘어가는 경로는 확인됨. 실제 응답은 이 Mac의 기기 안 모델에 앱과 같은 지시문·항목 22개를 주어 스크립트로 측정(`build/validation/CAL1103A01/mac-ai.txt`, 아이폰 결과 아님). 21건 중 오답 예: 치과=전화, dentist=전화, 운동=샤워, zzzz=샤워, 내일 출장=데이트, 점심 약속=데이트, 팀 점심=회의, 마트=식사, 엄마 생신=데이트, 지시를 넣은 제목=회의. `none`은 한 번도 나오지 않았다. 지금 순서(AI가 단어 규칙보다 먼저)로는 규칙이 맞히는 제목도 틀린다. 코드는 고치지 않았다.
- 대표 결정(A: 규칙 먼저, 지시문 개선 후 재측정, 그래도 틀리면 끈다) 측정: 규칙에 안 걸리는 제목 16건에 지시문 3종을 시험해 틀린 항목 배정 10·10·6건. 가장 나은 지시문에 답 검증 단계를 더해 12건을 추가한 28건에서 맞음 19, 못 찾음 5, 틀림 4(운동=샤워, 게임=샤워, 결혼기념일=데이트, 콘서트=데이트). `build/validation/CAL1103A01/mac-ai-tune.txt`, Mac 모델 결과이고 아이폰에서는 재지 않았다. 틀린 답이 남아 AI 호출을 뺐다(`CalendarTitleIntelligence.swift` 삭제, 저장값에서 `source` 제거). 사용자가 고른 값 > 단어 규칙만 남는다.
- AI 제거 후 시뮬레이터 전체 단위 테스트 `build/validation/CAL1103A01/full-noai.xcresult`: 1,941건 중 통과 1,931, 실패 0, 건너뜀 10. 구조 지표·엔진 경계 통과. 제거 후 일정 메뉴 화면은 다시 보지 않았다.
- 아이폰 18 Pro Max 실기기: `1659e336` Debug 빌드(263) 성공, `devicectl`로 설치 시도, 결과는 `build/validation/CAL1103A01/dev18-build.log`. 설치만 확인했고 일정 화면·구글·Apple 기능은 기기에서 보지 않았다.
- 자세 경로 수정(대표): 집에서 박스·불가사리가 일반 활동에 밀리던 것을 고치고, 운동 뒤 30분은 슈퍼맨, 회복·투약·휴식을 메뉴에서 고를 수 있게 했다. 잠금화면·다이나믹 아일랜드용 자세 27종 4프레임을 털색 7종으로 생성(`TaptionPoseAtlas*`, 합계 2.5MB, 위젯 target). 시뮬레이터 전체 단위 테스트 `build/validation/CAL1103A01/full-pose.xcresult`: 1,944건 중 통과 1,934, 실패 0, 건너뜀 10. Live Activity 실제 표시는 기기에서 보지 않았다. 홈 화면 위젯과 워치는 다른 벡터 그림을 써서 새 자세가 아직 나오지 않는다.
- 미실행: 실기기(BOKKI Cam이 아이폰 11 Pro에서 20:11부터 검증 중, 아이폰 18 Pro Max는 연결 안 됨), 실제 구글 계정(대표 로그인 필요).
- 발견: `accessoryEscape`의 `clipped`는 비트맵 행을 위에서 세어 캔버스와 비교한다. `isPainted` 주석대로 행이 아래부터 쌓이면 y가 뒤집힌 채 검사하는 것이다(추정). 고치지 않았다.
- 시뮬레이터 화면: 하루 요약 시트만 열어 봄. 하루 카드의 집 표시, 일정 메뉴, 클립 편집은 화면으로 확인하지 못했다.
- 미검증: 실제 구글 계정 연결, Apple Intelligence 모델 응답(기기 필요), 실제 회사 일정의 회의 판정.

### PLY1103A01 · CHR1103A01 · MEM1103A01 (2026-11-03)
- 아이폰 18 Pro Max 앱 임시 폴더에서 오늘 원본을 꺼내(`-exportRawOnLaunch` 개발 인자, `build/validation/PLY1103A01/container/raw.json`, 저장소 밖) 영상 09:20~10:05와 대조했다.
- 하차: 오늘 지하철 구간이 09:21:10~10:05:49로 회사까지 이어졌고 노선이 계양에서 끝나 09:44 이후 열차가 계양에 멈췄다가 09:56에 약 7km 튀었다. `SubwayAlighting`으로 마지막 차량 표본 뒤 3분 넘는 걷기의 시작을 하차로 삼고 노선을 걷기 시작점 근처 역까지 이었다. 같은 원본 재생에서 09:47~09:55 위치가 8,761m → 14,294m로 이어지고 09:56부터 지하철이 아니다(시뮬레이터, `fix.log`).
- 집 점프: 영상 09:47~09:54에 카메라가 가정로의 집에 있다. 내보낸 원본 재생에서는 재현되지 않아, 프레임이 없는 시각에 예상 경로 좌표가 표본보다 앞서는 경로가 원인이라고 추정하고 앞뒤 표본이 있으면 예상 경로를 쓰지 않게 했다. 기기에서 다시 재생해 확인이 필요하다.
- 방향: 진행 방향이 0.8초 이상 같은 쪽일 때만 돌린다. 단위 테스트 통과, 기기 영상 미확인.
- 메모 마이크: 듣는 동안 정지 아이콘. 빌드만 확인, 화면 미확인.
- 캐릭터: `build/validation/CHR1103A01/characters.png` 시트 확인. 대표 판단 전. 앱 화면도 고른 고양이로 그린다(대표 선택 A). 아이폰 18 설치까지 했고 지도에서 실제 표시는 보지 않았다. 안내 문구의 `화랑이` 이름은 그대로다.

### CHR1103A01 추가 · PLY1103A01 미확인 구간 · MEM1103A02 · 마이크 언어 (2026-11-03)
- 시뮬레이터 전체 단위 테스트 `build/validation/CHR1103A01/full-final.xcresult`: 1,962건 중 통과 1,952, 실패 0, 건너뜀 10. 클립 편집 변경 포함, 애플 지도 작업 미포함. 구조 지표 통과. UI 테스트와 실기기 동작은 이 묶음에서 돌리지 않았다.
- AI 다듬기: 이 Mac 기기 안 모델로 표본 3건 측정(`polish.txt`, 말투 문구 추가 전). 맞춤법은 고치지만 논리 오류는 못 고치는 경우가 있었다. 아이폰 미측정.

### WGP1103A01 · 홈 화면 위젯 새 자세 (2026-11-03)
- 조사: 위젯 `WidgetWalkingCat`은 벡터가 아니라 옛 12동작 아틀라스(`TaptionCatAtlas*`)를 쓴다. 워치 앱·워치 컴플리케이션은 고양이를 그리지 않는다(SF Symbols만 사용, `CatAnimationShared.swift`도 워치 타깃에 없음). `TaptionPlanWatch/Assets.xcassets`의 아틀라스 7종은 코드에서 참조되지 않는다.
- 변경: 위젯이 트랙 끝에서 멈춘 칸(20초 주기 중 4초)과 동작 줄이기 상태에서, 진행 중인 항목의 제목이 `TaptionHwarangPose`에 있고 털색이 화랑이·춘향이·윤복이면 자세 아틀라스를 그린다(`TaptionCatPoseSprite`). 걷기·달리기·놀람, 그 밖의 털색과 제목은 기존 그림이다. 자세 아틀라스·`HwarangPoseAtlas.swift`는 메인 폴더 미커밋(CHR1103A01)의 사본이다.
- 단위 테스트(시뮬레이터 BOKKI-iPhone11): `testWidgetCatShowsDetailSceneOnlyWhileRestingWithAtlasCoat`·`testCatPickerPreviewIncludesAndAnimatesEveryWidgetAction` 2건 통과. 전체 단위 테스트는 실행하지 않았다.
- 빌드(코드 서명 끔, generic 대상): `TaptionPlanWidget`·`TaptionPlan`(iOS), `TaptionPlanWatchWidget`·`TaptionPlanWatch`(watchOS) 모두 `BUILD SUCCEEDED`. 시뮬레이터 산출물 위젯 `Assets.car`에 `TaptionPoseAtlas` 3종이 들어 있다.
- 그림 확인: 커밋하지 않은 임시 테스트로 스프라이트를 렌더링했다. 털색 3종·자세 4종이 맞는 칸으로 잘렸고, 윗줄 그림이 번져 위아래 0.5pt를 잘라 내 없앴다.
- 미확인: 실제 홈 화면 위젯 표시와 타임라인 재생. 실기기 설치·TestFlight는 하지 않았다. 워치는 코드 변경이 없고 위 빌드 통과만 뜻한다.
- 결정(대표): 워치에는 고양이를 넣지 않는다.
- 로그: `build/validation/WGP1103A01/`

### ICN1104A01 지도 홈 평면 아이콘 입체감 (2026-11-04)
- 단위 테스트: `TaptionRaisedFaceTests` 4개(임시 칩 렌더 1개 포함, 커밋 전 뺌)·`MapHomeDateStripTests` 5개, 실패 0(iOS 27.0 시뮬레이터, `test.log`). 전체 단위 테스트는 돌리지 않았다.
- 앱 Debug 빌드: exit 0(`build-final.log`). 구조 지표: 통과.
- 화면(시뮬레이터, 실기기 아님): 양피지 홈·날짜 줄 전후 확인. 전 화면은 같은 기준 커밋(1659e336)의 다른 worktree 빌드다. 일정·메모·스티커 아이콘은 실제 화면이 아니라 렌더 이미지로 전후 비교했다(`chips-before-top-after-bottom.png`).
- 제한: 야간·계절 화면은 사진 권한 창이 가운데를 가린 채로 찍혀 오른쪽 사이드바·날짜 배지·시간 손잡이만 확인했다. 시뮬레이터 탭 권한을 받지 못해 창을 닫지 못했고, `simctl privacy grant`로도 창이 사라지지 않았다. 야간 날씨 칩·미확인 아이콘은 광택 수정 전 화면으로만 봤고, 계절 날씨 칩·미확인 아이콘은 보지 못했다. 날짜 줄은 양피지만 확인했다.
- 관찰: 날씨를 못 불러온 화면에서 사이드바가 날짜 배지보다 약 4pt 왼쪽에 있었다. 이 변경은 위치 코드를 건드리지 않았지만 변경 전과 같은 조건으로 비교하지는 못했다.
- 미확인: 실기기 재생 체감(대표 확인).

### ICN1104A01 메인 합치기 뒤 전체 단위 시험 (2026-11-04, 시뮬레이터)
- `e07dbb01` 포함: 1,975건 중 1,962건 통과, 실패 0, 건너뜀 13 (`build/validation/TFB1104A01/check4.xcresult`). 늘어난 건너뜀 2건은 시트 생성용 환경 변수가 없는 시험이다.
- 이전 실행 check3는 시뮬레이터 앱 실행 실패(`Host is down`)로 시험 0건 실행, 코드 실패 아님.
- 세션 로그는 `build/validation/ICN1104A01/`로 옮겼다. 야간·계절 테마 일부와 실기기 체감은 미확인이라 temp.md 항목을 유지한다.
### NLE1103A04 클립 편집 수동 기록 중복 저장 수정 (2026-11-04)
- 시뮬레이터 `RFA1102A01`(실기기 아님) 단위: `NLETrackTests`·`NLESubActivityTests`·`NLEMultiDayTests`·`TimeScaleTests` 242건 통과(`build/validation/NLE1103A04/unit1.xcresult`), `FeatureEngineTests` 679건 통과(`unit2.xcresult`). 전체 단위 테스트는 실행하지 않았다.
- 앱 Debug 빌드(시뮬레이터 대상) 성공(`build.log`).
- 아이폰 18 내보낸 기록 `raw2.json`을 저장소 밖에서 같은 규칙으로 계산(앱 실행 아님): 11-02 구간 편집 48건 → 17건, 11-03 44건 → 11건. 자동·기타 수동 기록 138건은 그대로. 11-02에 구간이 일부만 겹치는 구간 편집 쌍 4개는 남는다(정확히 같은 구간만 지운다).
- 확인 못 함: 실기기 저장·불러오기, iCloud 병합 실제 동작. 저장 ID가 지워진 뒤 SQLite 행 삭제는 코드(`sync`의 deletes)로만 확인했다.
- 후속(구조 지표): 위 커밋 `246b5369`은 `RecordSummaryEngine.swift`가 기준 2,988줄을 넘어 지표 검사에 실패한다(커밋 때 미실행). 정리 함수를 `NLETrack.swift`로 옮겨 통과했다(`build/validation/NLE1104A01/unit4.log` 실행 직전 `METRICS 0`).
- 옛 기록·백업 호환(시뮬레이터 `RFA1102A01`, 실기기 아님): `testOldBackupWithDuplicateOverridesRestoresCleanly` 통과(`build/validation/NLE1104A01/unit4.xcresult`). 사본이 든 저장소와 그 상태로 만든 백업에서 시작해 불러오기 정리 → 저장 → 다시 백업 성공 → 같은 기기에 옛 파일 복원 → 빈 새 기기에 옛 파일 복원 → 저장까지, 모두 최신 1개·자동·다른 수동 기록만 남는다.
- 호환 시험의 한계: "옛 백업"은 사본을 넣어 현재 엔진으로 만든 파일이다. 이전 빌드가 실제로 만든 파일은 쓰지 않았다. 이번 변경은 백업 형식·스키마를 바꾸지 않는다. 불러오기 정리 때 `reviewArchives`는 무효화하지 않는다.
- 대표 결정(메인 세션 전달): "B. 같은 구간은 최신 하나만 남기기". 내용이 다른 이전 편집도 지워지며, 정리 직전 백업을 따로 만들지 않는다.
- 정리된 기록이 시작 중 덮어쓰기로 사라질 수 있는지(코드·시험 틀 확인, 실제 앱 재현 아님): 불러오기 실패 뒤에는 막히지만, 불러오기가 끝나기 전에는 `persist`가 막히지 않는다. 처음 작성한 복원 시험이 이 순서로 저장소를 비워 실패했고(`unit2.xcresult`), 시험은 앱의 정상 순서로 고쳤다. 앱 쪽은 고치지 않았고 대표 결정 대기다.
- 확인 못 함: 실기기 저장·불러오기, iCloud 병합, 전체 단위 테스트.

### NLE1104A01 클립 편집 세 줄·타임 핸들 (2026-11-04)
- 전부 시뮬레이터 `RFA1102A01` 결과이며 실기기 설치·손 감각은 확인하지 않았다(이 세션은 실기기 설치 금지). 화면 자료는 미리보기 표본이다.
- 최종 소스 단위: `NLETrackTests`·`NLESubActivityTests`·`NLEMultiDayTests`·`AppModelBackupConnectionTests`·`TaptionBackupV2Tests` 114건 통과(`build/validation/NLE1104A01/unit4.xcresult`).
- 최종 소스 화면: `TaptionPlanClipRollUITests`·`TaptionPlanClipEditorToolsUITests`·`TaptionPlanOverwriteUITests` 7건 통과(`ui4.xcresult`). 스와이프로 선택 안 됨·탭 선택·재탭 취소, 핸들 이동과 12:00 경계 붙기를 포함한다.
- 구조 지표 `scripts/architecture-metrics.py --check docs/architecture-baseline.json` 통과.
- 앱 Debug 빌드: 최종 소스의 단독 `xcodebuild build`는 실행되지 않았다. 장치 잠금 대기 1시간 초과로 종료 코드 75였다(`build4.log`, 빌드 실패 아님). 디스크 여유 4.4GB로 기준 8GB 미만이라 다시 돌리지 않았다. 대신 `unit4`가 같은 소스로 앱을 Debug arm64 시뮬레이터용으로 컴파일했고, 소스 수정 시각은 모두 그 시험 전이다. 앞 단계 소스의 단독 빌드는 성공했다(`build.log`, `build3.log`).
- 앞선 실행: `unit1` 312건 중 311건 통과·1건 건너뜀(`testWriteGroomingSheetWhenRequested`). `unit2` 96건 중 95건 통과·복원 시험 1건 실패(위 덮어쓰기 순서). `unit3` 96건 통과(시험 순서를 고치기 전 판). `ui3` 7건 중 5건 통과·2건 실패: 처음 배율이 6시간으로 바뀐 뒤 남은 확대 단추 시험이며 고쳐서 `ui4`에서 통과했다.
- 확인 못 함: 실기기 손 감각, 실제 기록의 장소 줄, 전체 단위 테스트.

### NLE1103A04·NLE1104A01 메인 합치기 뒤 시험 (2026-11-04, 시뮬레이터)
- `acbc069f`·`c4e3e6c4`·`1c300f6a` 포함: 단위 시험 전체와 클립 화면 시험 3개 클래스 1,993건 중 1,980건 통과, 실패 0, 건너뜀 13 (`build/validation/TFB1104A01/check5.xcresult`).
- 대표 결정 B(같은 구간은 최신 하나만 남긴다). 정리 전 자동 백업은 없다. 옛 빌드가 만든 실제 백업 복원, 실기기 저장·손 감각, iCloud 병합은 미확인이다. 세션 로그는 같은 ID 폴더로 옮겼다.
- 배포 조건: 시작 중 저장 틈 처리와 대표의 "지금 백업" 뒤에만 TestFlight·실기기에 넣는다.
### BKL1104A01 다른 기기 iCloud 백업 목록·복원(2026-11-04, 중간 커밋)
- 앱 target 시뮬레이터 Debug 컴파일·링크 성공(`build/validation/BKL1104A01/tests-1.log`). 그 실행은 테스트 파일의 동시성 오류 1곳으로 테스트가 돌지 않았다. 오류를 고친 뒤 재실행은 기기 잠금 대기 1시간 시간 초과(종료 코드 75)로 시작하지 못했고, 다음 재시도는 디스크 부족에 따른 메인 세션 지시로 중단했다. **단위 테스트는 한 건도 실행하지 못했고, 고친 테스트 파일이 컴파일되는지도 확인하지 못했다.**
- 메인 세션이 빌드 금지를 푼 뒤 재시도(2026-11-04): 잠금 획득 시점의 여유 공간 8GB 기준을 넘기지 못했다. 잠금 후 7GB로 두 번 멈췄고, 이어서 2시간 기다렸지만 8GB에 이르지 못해 04:53께 종료했다(종료 코드 77, 그때 여유 5GB). 앱 Debug 단독 빌드도 실행하지 못했다. 위 미실행 상태는 그대로다.
- 구조 지표 기준선 통과.
- 실제 상태(Mac, 이름·크기만 읽음, brctl 마지막 동기화 2026-11-03 23:47): `Documents/TaptionBackup` 0개. `Documents/Taption Plan`에 이전 엔진 파일(`.taptionbackup`, `.dailycomplete`)만 있다. 내용은 열지 않았다.
- 미검증: `NSMetadataQuery` 시스템 구현과 실제 기기 간 내려받기·복원(실기기 없음), 화면 손 확인.
### MAP1104A01 벡터 지도 이름 표시 (2026-11-04, 미완료·코드 미커밋)
- 시뮬레이터(실기기 아님) 앱 Debug 빌드: 글자 층을 넣기 전 코드(측정용 카메라 인자만 추가)로 성공. 글자 층을 넣은 코드는 성공한 빌드가 없다.
- 관련 단위 테스트 3건: 실행되지 못했다. 빌드 실패 `cannot find 'MapHomeVectorLabels' in scope`(`build/validation/MAP1104A01/unit1.log`). 원인은 새 파일에 준 빌드 ID `A50000000000000000000002`가 MapLibre 항목과 겹친 것으로 보인다. ID를 고쳤지만 디스크 부족으로 다시 빌드하지 못해 해결 여부는 미확인이다.
- `-autoBenchMapPan` 변경 전 수치는 무효다: 측정 스크립트가 끝나기 전의 로그 패키지를 읽어 같은 값(749프레임·최대 42ms)이 여러 줄 반복됐고 다음 실행이 이전 측정을 끊었을 수 있다. 변경 후 측정은 하지 않았다. 전후 비교 결과는 없다.
- 구조 지표 검사: 통과(코드 변경을 작업 폴더에 둔 상태). 타일 확인(z14 서울 실물): `poi`에 상호·역·버스정류장·지하철 출입구, `housenumber`, 한국 동 이름은 `place`의 `quarter`가 있고 `building`에는 이름이 없다. `name:ko`는 `poi` 일부에만 있어 `name`으로 대체한다. 코드의 아이콘 이름은 스프라이트 목록에 모두 있음을 확인했다.
- 미실행: 스타일 JSON의 실제 렌더링·화면 확인(네 스타일 모두), 이동 끊김 비교, 재생 영상 렌더러(같은 JSON을 쓴다) 영향, 실기기.

### MAP1104A01 재개 결과 (2026-11-04, 위 미완료 기록을 대신한다)
- 모두 시뮬레이터(iPhone 17 Pro, iOS 27.0) Debug 빌드 값이다. 실기기 미실행(메인 세션 담당). 네트워크 타일을 쓰고 측정 내내 시뮬레이터의 iCloud 안내창이 지도 위에 떠 있었다(전후 동일).
- 위 기록의 빌드 실패는 빌드 ID 충돌이 원인이었고 ID 수정으로 해결됐다. 앱 Debug 빌드 성공, 관련 단위 테스트 3건 통과(`build/validation/MAP1104A01/unit3.xcresult`). 전체 단위 테스트는 실행하지 않았다. 구조 지표·엔진 경계 검사 통과.
- `-autoBenchMapPan` 12초, 명동 부근, 계절 스타일. 변경 전 2회, 변경 후 2회(`bench-before.txt`, `bench-after3.txt`, `bench-after4.txt`).
  - fps: 14배율 전 38.0·33.7 / 후 33.8·42.6. 16배율 전 32.6·40.6 / 후 56.7·55.7. 18배율 전 36.5·40.7 / 후 53.7·52.3.
  - 20ms 초과 프레임: 14배율 전 251·306 / 후 294·191. 16배율 전 283·241 / 후 39·51. 18배율 전 245·224 / 후 78·91.
  - 메인 스레드 CPU(ms): 14배율 전 1031·1198 / 후 1586·1234. 16배율 전 1571·1539 / 후 2294·2380. 18배율 전 1587·1657 / 후 2762·2720. CPU는 늘었다.
  - 16·18배율에서 fps가 오른 이유는 재지 않았다. 변경 전의 `poi` 점 층이 13배율 이상 계속 그려지던 것을 14배율 미만으로 줄인 영향으로 추정한다. 측정 간 차이가 커서 14배율은 차이가 없다고 본다.
- `symbol-sort-key`를 넣었던 판은 16배율 약 15fps, 18배율 약 2.5fps(`bench-after.txt`)였고 빼서 위 수치가 됐다. 이 속성을 다시 넣지 않는다.
- 화면(`build/validation/MAP1104A01/sheet1.jpg`~`sheet3.jpg`): 계절 14·16·18배율은 최종 코드로 봤다. 판타지 14·16·18배율, 야간·고대비 16배율은 `symbol-sort-key`를 빼기 전 코드로 봤고 색·층은 같다. 상호·역·버스정류장·지하철 출입구·번지·동·도로·공원 이름과 아이콘이 나오고 글자는 읽을 수 있다.
- 타일에 없거나 안 한 것: `building`에 이름이 없어 `poi`에 등록된 건물만 이름이 나온다. 버스 노선·지하철 호선 번호는 타일에 없다. 철도 선로는 판타지 외 스타일에 그리지 않았다. 일부 번지가 `Jan-64`처럼 나오며 타일 값 그대로다(원본 오염 추정).
- 벡터 지도 `mapView(_:didFinishLoading:)`는 시뮬레이터에서 호출되지 않았다(메서드 안 임시 로그 1회 실행, 거기서 부르던 카메라 함수의 로그 4회 실행 모두 0회). 스타일 JSON을 바로 넘겨 위임자 지정 전에 지나가는 것으로 추정한다. 이 때문에 기존 `-autoBenchMapPan`은 시뮬레이터에서 지도를 밀지 않았다(프레임만 세어 약 60fps, CPU 약 90ms). 측정 연결을 `attach`로 옮겼다. 같은 메서드의 다른 호출은 `attach`·`updateUIView`에도 있어 그대로 뒀다. 이 측정 장치로 시뮬레이터에서 잰 과거 수치는 의심해야 한다. 실기기 호출 여부는 미확인이다.
- `scripts/map-pan-bench.sh`: 앱이 시작 직후에도 패키지를 만들어 측정 전 로그를 읽을 수 있어, 이번 실행의 12초 측정이 든 패키지를 기다리게 고쳤다. 실기기로 실행하지 않았고 문법 검사만 했다. 측정용 인자 `-debugMapCamera=위도,경도,줌`을 더했다.
- `-benchMapStyle`은 저장값을 읽기 전에 적용돼 스타일이 뜻대로 안 바뀌는 경우가 있었다(판타지는 적용 안 됨). 그래서 메뉴에서 스타일을 고른 뒤 쟀다. 고치지 않았다(`MapHomeView`).
- 재생 영상 렌더러(`MapHomePlaybackVideoRenderer`)도 같은 스타일 JSON을 써 글자가 들어가지만 영향은 재지 않았다.

### BKL1104A01·MAP1104A01 메인 합치기 뒤 전체 단위 시험 (2026-11-04, 시뮬레이터)
- `8ba6b01a`까지: 1,991건 중 1,978건 통과, 실패 0, 건너뜀 13 (`build/validation/TFB1104A01/check8.xcresult`). 그 안의 TaptionBackupV2Tests·AppModelBackupConnectionTests 포함.
- 직전 check6의 실패 1건은 시험이 준비 단계 백업의 사본 2개까지 센 것이어서 기준값을 고쳤다(`c6703237`).
- 실기기 기기 간 복원, NSMetadataQuery 실제 동작, 오픈맵 실기기 화면·끊김, 재생 영상 영향은 미확인이다. 세션 로그는 같은 ID 폴더로 옮겼다.

### PLR1104A01 · 여러 날 여행 영상 1단계 중간 (2026-11-04)
- 단위(시뮬레이터 BOKKI-iPhone11): `MapHomeRangePlaybackTests`·`PlaybackVideoTimelineTests` 23건 통과(`build/validation/PLR1104A01/unit3.xcresult`). 전체 단위 테스트는 실행하지 않았다.
- 앱 Debug 빌드(generic iOS, 구간 선택 화면 제외 상태): 성공(`debug-build.log`).
- 렌더 측정 실패: 합성 3박 4일 12초(`MapHomeRangeRenderBenchTests`, 시뮬레이터)가 16초 뒤 `mapLoadFailed`(`bench1.log`). 지도 스타일 15초 대기 초과이며 원인은 아직 모른다. 영상 파일·프레임·메모리·타일 초과 수치는 없다.
- 미검증: 실기기 설치·렌더·사진 저장, 구간 선택 화면, 경로선·날짜·지도 출처의 실제 그림.
- `mapLoadFailed` 조사: 비동기 시험 함수에서는 지도가 프레임 2장(`fully=false`)만 그리고 멈췄다(`bench2.log`). 동기 함수에서 기대값으로 기다리게 바꾸자 `fully=true`·`didFinishLoadingMap` 뒤 첫 프레임이 4.03초에 기록됐다(`bench3.log`). 비동기 시험 환경에서 멈추는 현상이고 앱 코드 결함은 아닌 것으로 본다(실행 루프 모드 원인은 추정). 앱에서 직접 확인한 것은 아니다.
- 합성 렌더는 첫 프레임 뒤 디스크 부족 공지로 중단했다(프로세스 종료). 영상 파일·렌더 시간·메모리·타일 초과 수치는 없다.

### PLR1104A01 · 재개 측정 (2026-11-04)
- 코드 패치(구간 화면·하루 영상 가리기·쓰기 실패 점검)는 커밋 전이다. 시뮬레이터 시험 빌드 컴파일 성공, 관련 단위 25건 통과(`unit4.xcresult`, 마지막 두 작은 수정 `makePlan`·쓰기 실패 점검 이전). 렌더 시험 1건 실패(아래).
- 구조 지표 `--check` 통과(수정 전 `detached_tasks` 34→35를 없앰). `MapHomeView.swift` 줄 수 변화 없음.
- 렌더 미완주: 단독 실행 2회 모두 첫 프레임(720개 중 1개) 뒤 진행 없음(`bench4.log` 3,000초, `bench5.log` 900초). 15초 감시 기록은 `applicationState`=1(비활성)로, 렌더러가 활성 상태를 기다리는 `waitUntilActive`에서 멈춘 것과 맞는다. 비활성이 된 이유는 확인하지 못했다(시험 앱의 권한 알림 등은 추정). 같은 조건에서 지도 로드 `mapLoadFailed`도 1회 재현(`unit4.log`).
- 영상 파일·프레임 눈 확인·렌더 시간·메모리 수치는 여전히 없다. Debug 빌드는 디스크 여유 5.5GB로 시작하지 않았다.

### PLR1104A01 · 커밋 전 검증 (2026-11-04)
- 앱 Debug 빌드 성공(`generic/platform=iOS`, `debug-build2.log`). 설치·실행은 하지 않았다.
- 단위(시뮬레이터 BOKKI-iPhone11): `MapHomeRangePlaybackTests` 18건·`PlaybackVideoTimelineTests` 7건, 25건 통과(`unit5.xcresult`). 렌더 측정 시험은 넣지 않았고 전체 단위 테스트는 실행하지 않았다.
- 구조 지표 `--check` 통과.
- 시뮬레이터 렌더 재시도는 대표 선택 B로 중단. 렌더 완주·영상 파일·프레임 눈 확인·사진 저장·실기기 수치는 없고 메인 세션 실기기 확인으로 넘긴다. 구간 선택 화면도 직접 띄워 보지 않았다.

### PLR1104A01 메인 합치기 뒤 전체 단위 시험 (2026-11-04, 시뮬레이터)
- 2,017건 중 2,003건 통과, 실패 0, 건너뜀 14 (`build/validation/SAV1104A01/check8.xcresult`). 구조 지표·엔진 경계 통과. 렌더 완주·구간 화면·사진 저장은 실기기에서 아직 확인하지 않았다.
### STK1104A01·MAP1104A01 메모 스티커 1,382장과 지도 메모 아이콘 (2026-11-04)
- 환경: 시뮬레이터 STK-iPhone17Pro(iOS 27.0)와 맥 `swiftc`. 실기기 설치·저장 검증은 하지 않았다.
- 단위(시뮬레이터, 앱·테스트 Debug 빌드 포함, `build/validation/STK1104A01/unit1.log`): `StickerCatalogTests` 11건 중 9건 통과, 2건 실패. 통과: 옛 JSON 해독, 새 id 왕복, 옛 6개 id 조회, `iconSymbol`·말풍선 아이콘, 줄 해석·id 중복, 파싱·테두리, 단색만 색 바뀜(픽셀 비교), 깨진 색 대체, 렌더 비용. 실패: `testColorRuleMatchesStyle`(`deco.bead`), `testDrawingsStayInsideCanvas`(8장 잘림).
- 실패 뒤 그림 문구 9장을 고쳤다. **이 수정 뒤 시뮬레이터 재실행은 하지 못했다**(대표 지시로 디스크 부족 때 새 빌드·시험 금지, 대기 중이던 시험을 취소). 대신 같은 판정을 맥 `swiftc` 임시 점검으로 돌려 1,382장 위반 0건을 확인했다. 앱 target 빌드도 이 수정 전 코드 기준이다. 수정은 문자열 데이터뿐이고 `swiftc` 컴파일은 통과했다.
- 렌더 비용: `testRenderCostReport`가 1,382장을 156px로 두 번 그리고 해석까지 1.57초(시뮬레이터). 한 장 약 0.6ms 이하로 추정(로그에 수치 줄이 남지 않아 전체 시간으로 계산). 실제 스크롤·프레임은 재지 못했고 실기기 수치가 아니다.
- 크기: 새 소스 약 243KB. Debug 시뮬레이터 오브젝트 합계 2.38MB(최적화 전, 고르기 화면 0.69MB 포함). Release·앱 크기 전후 비교는 재지 못했다.
- 구조 지표 `--check` 통과. `check-app-engine-import-boundary.sh`는 돌리지 않았다.
- 시트(`scripts/sticker-sheet/run.sh`, 앱과 같은 그리기 코드, 맥 렌더): 21장. 작업자가 분류별로 보고 고쳤고, 나는 고양이·음식·일정·글귀·장소 일부만 직접 봤다. 나머지 분류는 내가 직접 보지 않았다.
- 실행하지 않은 것: 고르기 화면과 지도 메모 저장을 실제 앱 화면에서 조작(지도 마커·사이드바·말풍선·글상자 표시 포함), 어두운 화면, 전체 단위 테스트, generic iOS Debug 빌드.
- 재실행(같은 날, 그림 9장 수정 뒤, 코드 `30f35cae`): 시뮬레이터 `StickerCatalogTests` 11건 모두 통과, 실패 0(`build/validation/STK1104A01/unit2.log`). 앞의 실패 2건도 통과. 렌더 비용: 1,382장 층 9,270개, 해석 전체 113.6ms, 156px 그리기 전체 635.0ms, 평균 0.46ms/장, 최악 `cat.chunhyang.happy` 2.58ms. 시뮬레이터 수치이고 실기기·실제 스크롤 프레임이 아니다. 앱 Debug 시뮬레이터 빌드는 이 시험과 함께 성공(generic iOS는 아님). 경계 스크립트·구조 지표 통과.
- 화면 확인은 아직 못 했다. 앱을 설치·실행해 권한 첫 화면까지만 봤다. 시뮬레이터 조작 도구의 기기 접근 승인이 나지 않았고, 디스크가 4.4GB로 줄어 UI 시험을 새로 빌드하지 않았다.
- 화면 확인(시뮬레이터 STK-iPhone17Pro, iOS 27.0, 코드 `30f35cae` 빌드, `build/validation/STK1104A01/screens/`): 지도 길게 누름 → 위치 메모 추가에서 위치가 채워지고 `basic.memo`가 기본 선택. 고르기 화면 분류 탭·격자 표시. 단색(기본 분류)은 색 줄이 보이고 분홍을 고르면 격자 전체가 바뀐다. 다색(음식 파스타)을 고르면 색 줄이 숨고 최근 탭이 생긴다. 저장 뒤 지도 말풍선·사이드바 시간 옆·사이드 말풍선·글상자 왼쪽 아이콘 모두 고른 스티커로 보였다. 길게 누른 자리와 말풍선 꼬리 위치가 맞았다. 메모 저장 뒤 지도·사이드바 표시 기준을 충족해 MAP1104A01을 닫는다.
- 미검증: 실기기 설치·표시, 실제 스크롤 프레임(1,382장 중 음식 탭만 열어 봤고 스크롤은 측정하지 않음), Release 크기, 시트 17장 눈 확인. 고르기에서 색 줄이 숨을 때 격자가 위로 올라붙는 움직임이 있다(기능 문제는 아님). 시뮬레이터 `text` 입력(붙여넣기)은 메모 칸에 들어가지 않아 키보드를 눌러 입력했다. 앱 결함인지 시뮬레이터 도구 문제인지는 가리지 않았다.

### NRM1104A01 근처에 남긴 메모 알림 (2026-11-04)
- 변경: `UNLocationNotificationTrigger`(일회성, 진입만, 반경 200m)로 장소 최대 10곳을 등록한다. 대상은 아이콘을 직접 고른(저장된 아이콘이 있고 `basic.memo`가 아닌) 지난날 위치 메모. 100m 안의 메모는 한 장소로 묶는다. 저장·앞으로 나옴·설정 변경 때 다시 맞춘다. 기본 켜짐, 메모 글 표시, 재알림 1일. 권한을 요청하는 코드는 없다. 일정 알림 상한을 60→50으로 줄였다. 데이터 전체 삭제·초기화 때 근처 알림도 지운다. 외부 전송 없음, 진단 로그에는 개수만 남긴다.
- 단위(시뮬레이터, `with-device-lock.sh`, `unit2.log`): `NearbyMemoNotificationTests` 8건·`StickerCatalogTests` 11건 모두 통과. 첫 실행 `unit1.log`는 테스트의 메모 종류 값 오타로 컴파일 실패, 고친 뒤 통과. 전체 단위 테스트는 실행하지 않았다.
- 시뮬레이터(STK-iPhone17Pro, iOS 27.0, `screens/`): 알림 미허용 상태에서 알림 설정 화면을 열면 토글은 켜짐, "알림 권한이 꺼져 있어 보내지 않아요" 표시, 시스템 권한 창이 뜨지 않았다. 기존 알람 토글로 알림을 허용한 뒤 어제 날짜 하트 메모를 저장하면 `PendingNotifications.plist`에 `nearby-memo-…` 1건이 생겼고, 같은 때 있던 오늘 메모(파스타)는 등록되지 않았다. 기본 아이콘 제외는 단위 테스트만이다. 토글을 끄면 대기 0건, 다시 켜면 1건으로 돌아왔고 `lastFired`는 비어 있었다(잘못된 전달 판정 없음).
- 실패: 실제 알림 수신을 시뮬레이터에서 확인하지 못했다. 앱을 백그라운드에 두고 위치를 벗어났다가 되돌리기(2분), 경로 이동(`simctl location start`, 3분) 모두 대기 목록에 그대로 있고 전달 0건이었다. 메모 좌표가 지도를 길게 눌러 잡은 값이라 반경 안에 있었는지는 추정이다. 원인이 시뮬레이터 한계인지 코드인지 가리지 못했다.
- 미검증(실기기 필요): 실제 진입 알림과 잠금 화면 글자, 앱 미실행·강제 종료·재부팅 뒤 전달, 대략적 위치 동작, 재알림 1일 재등록, 위치만 거부한 분기의 화면. 위치·정확도 분기는 단위 테스트만이다.
- 제한: 앱이 돌지 않으면 등록된 곳만 울리고 목록이 갱신되지 않는다. 기본 아이콘을 일부러 고른 메모는 구분하지 못해 제외된다. 알림을 눌러도 그 메모로 이동하지 않고 앱만 열린다.
- 빌드·가드: generic iOS Debug `BUILD SUCCEEDED`(서명 끔, `build-ios-debug.log`), 경계 스크립트 통과, `architecture-metrics.py --check docs/architecture-baseline.json` 통과(`guard-metrics-check.log`).
- 로그: `build/validation/NRM1104A01/`.

### STK1104A01·NRM1104A01 메인 합치기 뒤 전체 단위 시험 (2026-11-04, 시뮬레이터)
- 2,036건 중 2,022건 통과, 실패 0, 건너뜀 14 (`build/validation/SAV1104A01/check10.xcresult`). 구조 지표·엔진 경계 통과.
- 합치기 때 `MapHomeView` 메모 아이콘 충돌을 새 `StickerGlyph`와 입체 원 배경으로 풀었다. 이 조합을 화면으로 보지는 않았다. 근처 알림의 실제 전달은 실기기에서 아직 확인하지 않았다.

### NLE1104A02 클립 편집 장소 줄 (2026-11-04, 시뮬레이터)
- 전체 단위 시험: 2,040건 중 2,026건 통과, 실패 0, 건너뜀 14 (`build/validation/NLE1104A02/check1.xcresult`). 구조 지표·엔진 경계 통과. 새 시험 3건이 등록 판정·이동 클립 맞춤·지도 이름·짧은 체류 제거·GPS 공백 잇기를 본다. 첫 실행(`unit1`)에서 범위 계산 충돌을 잡아 고쳤다.
- 화면: `-nlePreview`에서 "집 → 회사" 칸 확인(`editor.png`), 확대·축소 단추 입체 효과(메인 지도 화면), 메뉴 명언 가운데 배치(`menu-top.png`).
- 제한: 실제 `PlaceStay` 기록으로 돌려 보지 않았다(`raw2.json`에 체류가 없다). 지도 검색 이름은 실행하지 않았고 실기기 확인이 남았다. 이동 클립 없이 빈 시간으로 추정한 이동 칸은 활동 줄을 바꾸지 않아 활동과 다를 수 있다. 찾은 이름은 메모리에만 둔다.

### LNG1104A01 12개 언어 팩 (2026-11-04, 시뮬레이터)
- 변경: `.text` 호출을 유지한 채 한국어·영어는 기존 경로, 그 외 12개 언어는 `UIText.xcstrings`의 `ko|en` 키로 찾는다. 변수로 받은 문구는 `runtimeText`로 분리했다. 통화·거리·속도·온도는 `AppRegion`이 언어를 따라 정하고, 통화가 원이 아니면 세금·주휴수당·법정 수당을 계산하지 않고 시급·월급·연봉을 세전/세후로 직접 넣는다. 저장값은 바꾸지 않는다. 일본어·중국어·태국어·힌디어는 시스템 글꼴, 나머지 번역 언어는 Pretendard, 글꼴 메뉴는 숨긴다. 미지원 언어 대비를 영어로 바꿨다.
- 번역: 2,648개 문구(영어 약 11,490단어)를 언어당 AI 번역 후 별도 에이전트가 검수했다. 검수 수정 ja 25, zh-Hans 17, zh-Hant 36, de 23, fr 16, it 21, es 23, pt-BR 12, vi 24, id 17, th 9, hi 24건. 사람 검수 없음(대표 결정). 튜토리얼 문구 등 나중에 찾은 70개는 번역만 하고 별도 검수를 거치지 않았다. it·vi 검수는 긴 문구의 뒷부분을 잘라 읽었다.
- 자동 점검: `scripts/l10n/check.py` 실패 0(누락·남은 한글·자리 표시자·고유 이름). 원문의 2.5배를 넘는 긴 문구 0.
- 단위: 패키지 `UITextPackTests`·`AppRegionTests`·`AppLanguagePreferenceTests` 20건 통과. 앱 `TaptionPlanTests` 2,036건 중 2,022건 통과, 실패 0, 건너뜀 14(`build/validation/LNG1104A01/unit-4.xcresult`). 구조 지표·엔진 경계 통과. 화면 시험(UI 테스트 전체)은 돌리지 않았다.
- 화면(시뮬레이터 LNG-iPhone17Pro, `build/validation/LNG1104A01/screens/`): 힌디어 새 설치에서 튜토리얼 16단계·급여 직접 입력(₹, 세전/세후)·달력·메모·메뉴까지 표시를 봤다. 일본어·독일어는 홈·달력·메모·메뉴를 코드 수정 전 빌드로 봤고, 그 사이 변수 문구 수정 전 화면에서 찾은 `0m`은 원인을 고쳤으나 고친 뒤 일본어·독일어 화면을 다시 찍지는 않았다. 나머지 9개 언어 화면은 보지 않았다. 메뉴 안쪽 화면은 언어·위치 항목까지만 돌았다.
- 찾아 고친 것: 리터럴이 `String` 판을 골라 변수 문구가 번역되지 않던 문제, 튜토리얼 문구 추출 누락, 사이드바 한글 접근성 문구, 지도 글자 언어.
- 빌드(서명 끔): generic iOS Debug `BUILD SUCCEEDED`(`build-final.log`, 앱·위젯 번들에 `ja.lproj` 확인), generic watchOS Debug `BUILD SUCCEEDED`(`build-watch.log`, 워치 앱·워치 위젯 번들에 `UIText.strings` 확인). 빌드 번호는 바꾸지 않았다. 설치·실행은 하지 않았다.
- 미검증(메인 세션 실기기 필요): 네 제품 표시, 워치, 위젯·잠금 화면 언어와 통화, 스와힐리어 등 미지원 언어 → 영어, `es-419`·`zh-HK`·`pt-PT` 결과, iOS 앱별 언어 설정, 지도 드래그·시간표 스크롤 프레임, 언어별 잘림.
- 남은 표시 차이: 메뉴 상단 명언은 원래 영어 고정이다. 스티커 1,382장 이름(VoiceOver 전용)은 영어로 읽힌다. 글귀 스티커 그림 속 글자, 판정 키워드, 레거시 화면의 고정 한글은 이번 범위 밖이다. 저장된 날씨 문구는 저장 당시 언어로 보인다. 날짜 칩(시스템 DatePicker)이 시뮬레이터에서 기기 지역 형식으로 나왔다.
- 아직 안 한 것: 언어 메뉴 제거(대표 결정: 검증 뒤), 앱 스토어 메타데이터 13벌.


### LNG1104A01 메인 합치기 뒤 전체 단위 시험 (2026-11-04, 시뮬레이터)
- 2,040건 중 2,026건 통과, 실패 0, 건너뜀 14 (`build/validation/LNG1104A01-main/check1.xcresult`). 구조 지표·엔진 경계 통과.
- 합친 뒤 언어별 화면과 실기기는 보지 않았다. 언어 팩을 만든 뒤 메인에 들어간 NLE1104A02·NRM1104A02 문구는 번역에 들어 있지 않을 수 있다(추출을 다시 돌리지 않았다).

### CAL1104A02·PLY1104A03 구글 일정 읽기, 재생 사진 7칸, 명언, 오픈카 (2026-11-04, 시뮬레이터)
- 전체 단위 시험: 2,042건 중 2,028건 통과, 실패 0, 건너뜀 14 (`build/validation/PLY1104A03/check2.xcresult`). 구조 지표·엔진 경계 통과.
- 화면: 사진 7칸 미리보기(`strip.png`, `-photoStripPreview`, 자리표시 그림), 메뉴 명언과 고양이 세로 맞춤(`menu-top.png`), 오픈카 시트(`sheet/car.png`). 처음 12% 확대는 차 앞이 잘려 10%로 줄였다.
- 제한: 구글 일정 실제 수신은 확인하지 못했다. 캘린더 선택·주소 인코딩 단위 시험만 했다. 표시로 켠 공유 캘린더 일정도 활동 판정에 쓰인다. 실제 사진 재생 화면과 재생 하단 위치는 기기에서 확인이 남았다.

### GOO1104A01 BOKKI Plan OAuth 클라이언트 (2026-11-04)
- Google Cloud에 새 프로젝트, Calendar API, 동의 화면, iOS 클라이언트, 테스트 사용자 1명을 설정했다. 정책 동의는 대표가 했다.
- 크롬에서 새 클라이언트의 로그인 주소를 열어 "BOKKI Plan(으)로 이동" 표시를 읽었다. 로그인·앱 연결·일정 수신은 하지 않았다.
- 전체 단위 시험: 2,042건 중 2,028건 통과, 실패 0, 건너뜀 14 (`build/validation/CAL1104A02/check1.xcresult`).

### PRV1104A02 일정 데이터 처리와 대기질 중계 주소 (2026-11-04, 시뮬레이터)
- 일정 제목 근거를 iCloud 스냅샷과 연결 해제에서 지우고, 전체 삭제에서 구글 연결을 해제한다. 전체 단위 시험 결과는 `build/validation/PRV1104A02/check3.xcresult`.
- 대기질 중계를 새 주소 `air.bokkiyaw.com`에 연결했다. 접속 응답 200만 확인했고 실제 대기질 자료는 다음 빌드에서 확인한다. 이전 주소는 267까지의 빌드가 쓰므로 켜 두었다.
- Bokki Plan 개인정보처리방침을 실제 사이트에 올렸다(대표 승인). `/privacy/plan/` 200 확인.

### GOO1104A01 구글 인증 준비 (2026-11-04)
- 개인정보처리방침을 `/privacy/plan/`에 올렸다(대표 승인). `bokkiyaw.com` 도메인 소유를 Search Console에서 DNS TXT로 확인했다. 동의 화면에 홈페이지·방침 주소·승인 도메인을 넣고 `calendar.readonly` 범위를 추가했다.
- 남음: 시연 영상, 인증 제출(대표 확인 후), 게시. 게시 상태는 테스트 중이다.

### FBK1104B01·LNG1104A02·ANI1104A01·BGM1104A02·PLR1104A02 대표 피드백 묶음 (2026-11-04, 시뮬레이터)
- 전체 단위 시험: 2,068건 중 2,053건 통과, 실패 0, 건너뜀 15 (`build/validation/FBK1104B01/full2.xcresult`). 패키지 `AppLanguagePreferenceTests`·`UITextPackTests` 16건 통과. 구조 지표·엔진 경계 통과. 음악 입력 객체 때문에 `unchecked_sendable` 기준을 21에서 22로 올렸다(전용 큐에서만 쓴다).
- 번역: 새 문구 26개를 12개 언어로 넣었다. `check.py` 실패 0. 별도 AI 검수는 하지 않았다.
- 식사: 등록 식당에서 표본이 1시간까지 비어도 앞뒤가 안이면 식사로 잇고 업무를 자른다(단위 시험). 원인은 코드로 추정한 것이고 대표 기기의 그날 자료로 확인하지 못했다.
- 회의: 앞뒤 업무에 합쳐져 사라지던 것을 따로 표시한다(단위 시험). 구글 일정 실제 수신은 확인하지 못했다.
- 슬라이드바 수면 위치·재생 메모 순서: 단위 시험. 메모 상단 애니메이션과 3초 표시는 화면으로 보지 않았다.
- 화면(시뮬레이터): 일본어 지도 홈, 재생 사진 2배(`-photoStripPreview`), 집 핀 말풍선(`-pinPreview`). 애플 지도의 사진·메모 핀, 회사·식당 아이콘 설정, 언어 메뉴 목록, 지도 위 화랑이 말풍선은 화면으로 보지 않았다(코드와 빌드만).
- 애니메이션: 세 고양이 시트 확인. 위젯·잠금 화면은 아틀라스를 다시 만들지 않아 옛 자세다.
- 음악: 8초 렌더 2건을 ffprobe로 읽었다. 음악 있음 AAC 44.1kHz 스테레오 8.000초, 음악 없음 오디오 트랙 없음. 곡 추가로 약 12.0MiB 늘었다. 곡 끝 약 1초 무음(한 곡 측정)으로 반복 때 쉼이 있다. 유사성 시험(Shazam 등)은 아직 안 했고 미리듣기 소리와 시트 화면은 보지 않았다.
- 기간: 1일·1주일·1달·1년·특정 날짜(366일 상한). 1년은 합성 데이터의 계획 단계까지 시험했고 실제 1년 자료·긴 영상 렌더는 못 했다. 기록 없는 날은 앞뒤를 직선으로 잇고 안내한다(대표 선택 A).
- 언어 제한: 글꼴과 지도 글자는 언어를 바꾼 뒤 다시 실행해야 적용된다. 시스템 문구도 다음 실행부터 따른다.
- 실기기: 설치·실행하지 않았다.

### LNG1104A01 인수인계 정정 (2026-11-04)
- 위 LNG1104A01 기록을 바로잡는다. 일본어·독일어 화면 서술은 일부 부정확하다. 독일어는 변수 문구 수정 뒤 빌드로 찍어 `0 Min.`이 정상이었고, 두 언어 모두 최종 빌드로 다시 찍지 않았으며 스크린샷은 지워졌다. 최종 빌드로 화면을 본 언어는 힌디어뿐이다. 나중에 찾은 70개 문구는 별도 AI 검수가 없었고, 이탈리아어·베트남어 검수는 긴 문구의 뒷부분을 잘라 읽었다. UI 테스트 전체는 돌리지 않았다.
- 2026-11-04 추출을 다시 돌려 메인에 뒤늦게 들어온 문구까지 맞췄다(FBK1104B01 기록). 이번 26개도 별도 AI 검수는 없다. 일본어 지도 홈은 메뉴 고정 경로로 269 직전 코드에서 봤다.

### GOO1104A01 구글 인증 제출 (2026-11-04)
- 대표가 확인 문구 2개를 직접 체크하고 제출했다. 인증 센터를 읽어 브랜딩 "인증되었으며 사용자에게 표시", 데이터 액세스 "앱의 데이터 액세스를 검토하는 중"을 확인했다. 승인 결과는 아직 없다. 시험 일정은 지웠다.
- 영상은 아이폰 실기기 녹화(구글 로그인, 동의, 연결, 12월 31일 일정이 업무-회의로 표시)다. 동의 화면은 한국어이고 메일·지도·개인 기록은 가렸다. 대표 채널에 일부 공개로 올렸다.

### TFB1104B06 빌드 273 외부 베타 심사 제출 (2026-11-04)
- 빌드 273을 외부 그룹 `TP 지인 테스트`에 연결하고 베타 심사에 제출했다. 제출 응답은 `WAITING_FOR_REVIEW`였고, 바로 다시 읽으니 `APPROVED`, 외부 상태 `IN_BETA_TESTING`, 그룹 빌드 목록 262·273이었다(`build/validation/TFB1104B06/submit.log`, `readback.json`). 이어서 공개 링크를 켜고 제한 20명을 읽어 확인했다(`build/validation/TFB1104B06/public-link.log`, git 제외). 공개 저장소라 주소는 이 기록에 적지 않는다. 지인 실제 설치는 아직 확인 전이다.

### MLG1105A01 앱 언어 변경 시 오픈맵 글자 갱신 (2026-11-05, 시뮬레이터)
- 시뮬레이터 BOKKI-iPhone11(실기기 아님): `MapHomeStartupCameraTests` 9건 통과(새 시험 2건 포함, 실제 `MLNSymbolStyleLayer`의 글자 식이 스타일을 다시 읽지 않고 `name:ko`에서 `name:ja`로 바뀌는 것 확인), `TimeScaleTests` 178건 통과, 실패·건너뜀 0 (`build/validation/MLG1105A01/map-tests2.xcresult`, `style-tests.xcresult`). 첫 실행 `map-tests.xcresult`는 시험 코드의 접근 오류로 컴파일 실패했다.
- 전체 단위 시험, 실기기 빌드·설치, 실제 지도 화면의 일본어 표시는 확인하지 않았다. 시뮬레이터로 돌린 이유는 대표 기기의 TestFlight 앱을 Debug 빌드로 덮어쓰지 않기 위해서다.
- OpenFreeMap 타일 설명에서 `poi`·`place` 층에 `name:ja` 필드가 있는 것을 읽어 확인했다.

### FRT1105A02·RNG1105A01·MTG1105A01·REC1105A01·GRW1105A01·CAT1105A01·NLE1105A01·MEM1105A01·MLG1105A02 튜토리얼과 대표 피드백 묶음 (2026-11-05, 시뮬레이터)
- 시뮬레이터 BOKKI-iPhone11(실기기 아님): 앱 단위 시험 전체 2,078건 중 통과 2,063, 실패 0, 건너뜀 15 (`build/validation/FRT1105A02/unit-full.xcresult`). 언어 팩 `check.py` 실패 0. 엔진 import 경계 통과.
- 임시 시뮬레이터(시험 뒤 삭제)에서 `testKoreanWalkthrough` 통과, 18단계 캡처 (`build/validation/FRT1105A02/walk2.xcresult`). 지도·클립 그림 캡처를 눈으로 확인했다. 먼저 돌린 `walk.xcresult`는 기존 시뮬레이터에 앱이 있어 첫 화면에서 실패했다.
- 그 뒤 튜토리얼 클립 그림의 겹침 값만 고치고 Debug 시험 빌드를 다시 했다.
- 확인하지 못한 것: 실기기 설치·동작 전부, 팝업 속도 개선 효과(실행 측정 없음), 실제 Apple Intelligence의 메모 다듬기 결과, 상세 활동 저장 결과, 녹화 화면·반경 지도·회의 무늬·검색창·핀의 실제 화면, 영어 UI 시험.
- 식당 미감지(MLD1105A01): 코드 수정 없음. 받은 원본을 Python으로 재현해 11-04 점심 11:06:27–15:36:48 위치 표본 0건, 저녁은 높이 검사가 식사 기록을 지우고 자동 걷기 세션이 대분류를 이동으로 덮음을 확인했다. 앱 재생으로 확인한 것은 아니다.

### MEA1105A01 등록 식당 식사 판정 (2026-11-05)
- 시뮬레이터 재생(앱 코드, `build/validation/MEA1105A01/replay-*.xcresult`, 입력은 `build/validation/MLD1105A01/device/`): 11-04 저녁 식사 기록 17:50–18:12 생성, 시간 막대 식사 17:56–18:09. 앞뒤 8분은 이동 구간이 이겨 걷기로 남는다. 11-03 점심 식사 기록 11:53–12:45는 생기지만 시간 막대는 업무 그대로다. 원본에 같은 시간의 수동 편집 업무 기록(11:55–12:07, 12:08–12:25, 12:40–12:46)이 있어 자르지 않는다. 11-04 점심은 표본이 없어 식사 기록이 없고, 재생은 식사 후보를 다루지 않았다.
- 실기기 아이폰 18 Pro Max: `UnobservedStayEngineTests`·`FirstRunTutorialTests`·`MemoTextPolishTests`·`MapHomeStartupCameraTests`·`NLETrackTests` 120건 통과, 실패·건너뜀 0 (`device-tests.xcresult`). Debug 빌드(273) `devicectl` 설치·실행 성공, 프로세스 유지 확인. 화면은 눈으로 보지 못했고 기존 기록이 그대로인지도 읽어 확인하지 않았다.
- 화면 UI 시험은 기기에서 돌리지 않았다. 새 설치 상태가 필요해 기기 데이터를 지우게 되기 때문이다.
- 높이 검사 예외를 "수직 오차 12m 이하의 GPS는 계속 믿는다"로 좁혔다. 처음 고친 판은 `PlaceZoneStayTrackerTests.testRestaurantMealsUseZoneAndKeepHeightRule`이 잡았다(식당 위층 사무실이 식사로 잡히는 회귀). 고친 뒤 시뮬레이터 전체 단위 시험(병렬 끔) 2,082건 중 통과 2,066, 실패 0, 건너뜀 16 (`build/validation/MEA1105A01/unit-full2.xcresult`). 병렬로 돌린 `unit-full.xcresult`에서는 `SensorDayStoreTests.testThirtyDayAppColdAndWarmLoadP95StaysInteractive`도 실패했으나 단독·병렬 끔 실행에서는 통과했다.
- 위 실기기 시험·설치는 이 좁힘, 식사 제목의 표시 이름, 재생 사진 디밍 전의 코드다.

### REC1105A02 화면 녹화에 고른 음악 넣기 (2026-11-05)
- 수정: 녹화를 멈춘 뒤 영상을 다시 인코딩하지 않고 고른 곡을 넣은 새 mp4를 저장·공유한다. 녹화 중에는 소리를 내지 않는다. 합성에 실패하면 음악 없는 원본을 저장하고 알린다.
- 단위 시험: `MapHomePlaybackMusicTests` 11건 통과. 시뮬레이터 IPD-iPad11(`music2.xcresult`), 실기기 iPad Pro(`music-ipad.xcresult`). 시험 영상은 쓰기 도구로 만든 h264이며, 실제 ReplayKit 녹화 파일로 돌린 것은 아니다.
- Debug 빌드: 실기기 시험 과정에서 Debug로 빌드해 iPad Pro에 설치했다. 앱을 직접 실행해 녹화하지는 않았다.
- 미확인: 실기기에서 녹화한 뒤 저장된 영상의 소리. 이 항목은 `temp.md`에 남긴다.
- l10n: `check.py` 실패 0. 이번 점검에서 `상세`, `일정에서 고르기` 12개 언어 누락을 발견해 채웠다. 이 둘은 빌드 274에서 번역 언어일 때 영어로 보인다(NLE1105A01 문구, 274 전에 점검을 다시 돌리지 않았음).

### WCH1105A01 Watch 앱 개선과 포함 (2026-11-05, 진행 중)
- 빌드 연결: TaptionPlan 타깃에 `Embed Watch Content`와 의존성을 연결했다. 수정 초기 코드로 `release.sh --no-upload --no-bump --allow-dirty`를 돌려 아카이브·내보내기 성공, 네 번들 번호 275를 읽었고 IPA에 `Watch/`가 있었다(`build/validation/WCH1105A01-archive/`). 이후 화면·위젯·수집 수정 뒤의 Release 아카이브는 아직 돌리지 않았다.
- iPhone 연결부: 상태 문구 구분, 건강 조회와 Watch 동기화 함께 요청, 연동 토글이 수집 프로필을 끔, 첫 실행 안내 복구.
- Watch 화면·위젯·수집: 오늘 카드(분류별 시간 Optional 필드, 이전 값 디코드 시험), 다음 일정, 상태 줄과 상세 화면, 위젯 재구성(옛 이름 제거, 신뢰도 게이지 제거), 백그라운드 새로고침 추가. 운동 세션 시작 경로는 iPhone 요청뿐임을 코드로 확인했고 바꾸지 않았다.
- 튜토리얼: 17단계 Apple Watch 추가(19단계). Watch 유무 질문, 받는 정보·하는 일 안내, Watch 앱 열기, `WCSession` 값으로 설치 확인. iOS는 앱이 대신 설치하는 API를 주지 않는다.
- 단위 시험: `TaptionPlanTests` 2,041건 실패 0, 건너뜀 16(IPD-iPad11 시뮬레이터, 병렬 끔, `unit-full.xcresult`).
- 튜토리얼 UI 시험: 새 시뮬레이터에서 영어 걷기 통과(`tutorial-ui.xcresult`). 같은 실행의 나머지 3건은 이미 설치된 상태라 실패했고, 각각 새 시뮬레이터에서 다시 돌려 통과했다(`tutorial-test*.xcresult`). 시뮬레이터에서는 묻기 화면까지만 봤다.
- watchOS Debug 빌드 성공(서명 끔, `watch-build2.log`). 이 Mac에 watchOS 시뮬레이터 런타임이 없어 Watch 화면·위젯은 **눈으로 보지 못했다.**
- 번역: `check.py` 실패 0.
- 미확인(iPhone 18과 Watch가 devicectl에서 unavailable): 실제 설치, Watch 앱 열기 주소(`itms-watchs://`), 설치 확인, 화면, 동기화, 활동 확인 저장, 백그라운드 수집, 배터리, 기존 iPhone 기록 유지.

### PHO1105A01 지도 사진 반달 탐색 (2026-11-05)
- 지도 사진을 누르면 그날 사진 전체를 누른 사진부터 반달로 띄운다. 좌우로 밀면 넘어가고, 빠르게 튕기면 더 넘어간다. 가운데를 누르면 전체 화면, 옆 사진을 누르면 그 사진으로 간다. 바깥을 누르면 닫힌다. 격자 시트는 없앴다.
- 단위 시험: `NLETrackTests` 60건 통과, 전체 단위 시험에 포함.
- 시뮬레이터: `-photoBrowserPreview` 예시 화면에서 밀기(6→11)·전체 화면 열기·닫기를 직접 해 봤다(자리 표시 이미지).
- 미확인: 실제 사진과 지도 핀에서 시작하는 흐름. 전체 화면 사진 크기 수정은 시험 빌드에 들어 있으나 실제 사진으로 보지 못했다.

### WCH1105A02·CLP1105A01·VID1105A01·PHO1105A01 대표 제보 묶음 (2026-11-05)
- Watch: 수집 프로필 기본값이 끔이라 설치해도 꺼져 있었다. Watch 앱을 처음 확인하면 한 번만 저전력으로 켠다. 메뉴에 설치 여부·버전·업데이트 버튼, 움직임 수집과 건강 데이터 전송 설정을 넣었다. Watch 앱이 버전을 iPhone에 알린다. 앱이 없으면 설치 안내를 한 번 띄운다. 버튼은 iPhone의 Watch 앱을 연다(앱이 직접 업데이트할 수 없음).
- Watch "확인 중": 대표 화면에서 iPhone 아일랜드도 같은 시각 "확인 중"이었다. iPhone 판단(90초 안 표본·활동 기록 기준)이 그대로 전달된 값으로 보이며 코드 변경 없음. 재현 근거는 스크린샷뿐이다.
- 시계 페이스에 안 나옴: 원인 미확인. 276 산출물의 위젯 Info.plist·확장 지점·앱 그룹 권한은 정상으로 읽었다. 실제 Watch 진단 필요.
- 11-04 원본(`Taption-Raw-2Days-D40DB567…`): 실제 활동 132건 중 39건이 `사용자가 행동 구간을 편집함` 근거의 수동 기록이다(회사 안 1~2분 걷기 포함). 회사 체류는 10:15–11:06, 15:36–17:50, 18:12–19:46이고 11:06–15:36은 위치 표본이 없다.
- 장소 우선: 대분류 파생 값에 적용. 등록 지점 안 걷기는 수동 기록이어도 그 곳의 대분류와 상세 걷기로 보인다(대표 지시 기준의 제 판단). 원본은 그대로다. 받은 원본 재생으로 결과를 돌려 보지는 않았다.
- 파생 걷기 상세를 클립 편집에서 고쳤을 때의 저장 동작은 시험하지 않았다.
- 영상: 여러 날 30fps, 작은 이동 프레임 대기 0.2초, 경로 1,200점, 만드는 중 쓸어 내리기 막음. 시간 단축은 측정하지 않았고, 타일이 늦으면 일부 프레임이 덜 그려질 수 있다.
- 사진: 호 전체 스와이프, 전체 화면 아래로 쓸어 닫기. 음악 미리듣기는 무음 모드에서도 재생. 날씨 끄면 메모·일정이 사이드바 옆으로. 아일랜드 펼침 화면을 두 칸 6개 막대로 조정. 화면 확인은 안 함.
- 시험: `TaptionPlanTests` 통과(`build/validation/WCH1105A02/unit-full.xcresult`), `check.py` 실패 0, iOS Debug 빌드 성공. 실기기 미확인.

### PIN1105A01·TUT1105A01·RFA1105A02·RFA1105A03 (2026-11-05, 커밋 전)
- 위치 핀(PIN1105A01): 공용 `MapHomePlacePinPicker`를 튜토리얼(340pt)·메뉴 위치 설정(시트 전체 높이)·설정 화면에 넣었다. 정책 단위 시험 통과, 튜토리얼 UI 시험 통과, 튜토리얼 캡처를 눈으로 확인했다. 시뮬레이터에서 지도를 실제로 끌거나 저장하지는 않았고, 메뉴 시트 화면은 보지 못했다.
- 튜토리얼 멈춤(TUT1105A01): 273 로그 근거. 05:22:05 앱이 건강 권한을 먼저 요청, 05:25:29 HealthKit 오류 5, 같은 시각 재요청, 05:25:41 완료. Watch는 페어링됨·앱 미설치. 튜토리얼이 끝나기 전에는 앱이 먼저 묻지 않게 했다. 멈춤 재현과 실기기 확인은 안 했다.
- 센서 계산(RFA1105A02): 체류·층·이동 계산을 `SensorTimelineDerivation.swift`로 옮겨 주 스레드 밖에서 돌린다. 잠근 이동 합치기와 저장은 주 스레드 최신 snapshot에서 하고, 계산 중 snapshot이 바뀌면 마지막 단계를 다시 한다. snapshot 쓰기를 한 번으로 묶었다. 편집 충돌 경로를 직접 겨냥한 새 시험은 없고, 실기기 끊김도 측정하지 않았다.
- 위젯(RFA1105A03): 위젯 target에서 `PlanningEngine.swift`를 뺐다. 위젯이 쓰는 엔진은 `WidgetSharedEngines.swift`(앱·위젯 공용)로, 작은 정책은 쓰는 모델 파일로 옮겼다. 위젯 깨끗한 빌드 23초 → 16초(각 1회, 같은 Mac). 저장소 소스는 위젯 인텐트가 DB를 직접 쓰므로 그대로 뒀다.
- 시험: `TaptionPlanTests` 2,051건 실패 0, 건너뜀 17(IPD-iPad11 시뮬레이터, `build/validation/RFA1105A03/full.xcresult`), iOS·watchOS Debug 빌드, 구조·경계·번역 점검 통과, 기준선 낮춤.

### BDG1105A01·WLK1105A01·PRM1105A01·CAT1105A02·PNC1105A01·SPK1105A01·VID1105A02·VID1105A03·CAL1105A01·RNG1105A01·RST1105A01·MNU1105A02·SAL1105A01 대표 제보 묶음 (2026-11-05, 커밋 전)
- 단위(시뮬레이터 BOKKI-iPhone11, 실기기 아님, `build/validation/PNC1105A01/unit10.log`): 새 시험과 `NLESubActivityTests`·`NLEMultiDayTests`·`RouteTimelineDataTests`·`MapHomeLiveMapTests`·`StickerCatalogTests` 합쳐 273건 실패 0. 그 뒤 사이드바 갱신 키 한 줄을 더해 앱 Debug 빌드만 다시 통과(`build3.log`). 전체 단위 시험은 돌리지 않았다.
- 실기기 시험 시도(iPhone 11 Pro)는 20분 넘게 끝나지 않아 멈췄다. TaptionPlan-Check에서 두 번 "test runner hung"이 나 BOKKI-iPhone11로 옮겼다.
- 걷기 원인: 대표 11-05 원본에서 `걷기` 12:30–14:55 기록 id가 자동 세션 `F5D35C9F`와 같다. 최근 업로드의 같은 모양 13건 중 판독이 있는 12건 모두 자동 세션.
- 튄 경로: 대표 원본 14:37:13 오차 202m `approximate` 한 점. 파란색은 속도 색의 끝값(2초에 438m)이다.
- 휴식 후보: 대표 11-05 원본 대조로 화면 켜짐 5분 이상은 12:30–12:49, 14:48–14:55. 심박은 쓰지 않았다.
- 시뮬레이터 화면(실기기 아님): Apple 지도 메모 핀 위 좌우 핀치 정상, 달력 시트 내용 높이로 열림. 수정 전 빌드로 같은 조작을 비교하지 않아 이 수정이 대표 기기 증상의 원인인지는 재현으로 확정하지 못했다. 벡터 지도 화랑이 위 좌우 핀치는 정상.
- 영상: Apple 스타일에서 렌더러가 nil이 되는 경로를 코드로 고쳤다. 시뮬레이터에 여러 날 기록이 없어 실제 영상 저장은 확인하지 못했다. 읽기 캐시의 체감 속도도 재지 않았다.
- UI 시험 `testSkipStepAndBack`: 시뮬레이터가 이미 튜토리얼을 마친 상태라 시작 화면을 찾지 못해 실패(`ui1.log`). 하단 이전·오른쪽 위 건너뛰기는 빌드만 확인.
- 확인 못 함: 사진 링(시뮬레이터에 사진 없음), 권한 모두 허용의 실제 요청 순서, 급여 세 탭 화면, 안개 드롭다운, 연필 편집, 표식 열 배치 화면, 실기기 전체.
- 활동 칼로리·몸무게 권한(CAL1105A02): 계산 단위 시험과 `HealthReadScopeTests` 통과. 실제 건강 앱 값과 몸무게 권한 창은 실기기에서 보지 못했다.
- 전체 단위(시뮬레이터 BOKKI-iPhone11, 실기기 아님, `unit-all.xcresult`): 2,118건 중 통과 2,100·실패 1·건너뜀 17. 실패는 달력 지표 목록을 고정한 `testCalendarTimeTextFormatsCellsAndDurations`로, 새 지표 `calories`를 기대값에 더하고 그 클래스만 다시 돌려 통과(`unit-growth.log`). 전체를 다시 돌리지는 않았다.
- 튜토리얼 UI 시험과 아래 화면 미확인 항목은 그대로 남아 있어 이 요청들을 `temp.md`에서 지우지 않는다.

### PNC1105A02·RNG1105A02·RNG1105A03·TUT1105A02 핀치 띠·사진 링·튜토리얼 닫기 (2026-11-05, 커밋 전)
- 핀치 재현(시뮬레이터 TaptionPlan-Check, 실기기 아님): 수정 전 x=110↔300 좌우 핀치는 축소 없이 약 112pt 이동만 했고, x=90↔280과 x=40↔230은 축소됐다. 수정 후 x=110↔300이 축소됐다. 화랑이 위 x=190↔220 벌리기는 수정 전에도 확대됐다. 수정 전후 지도 그림이 달라 보여 같은 표시 조건이라고 단정하지 않는다. 띠에서 시작한 지도 이동과 손잡이 드래그, 미확인 표시 탭은 다시 확인하지 않았다.
- 사진 링(같은 시뮬레이터, 시험 사진 4장): 입력 없이 기다리면 가운데도 같은 크기로 줄고 어두워지며 시각 표시가 사라졌다. 좌우로 밀면 다시 커졌다. 메뉴와 달력을 열면 링이 보이지 않았다. 다른 시트는 코드로만 넣었다.
- 튜토리얼 닫기: Debug 빌드만 통과. 화면에서는 열지 못해 미확인.
- 단위(BOKKI-iPhone11): `FirstRunTutorialTests`·`MapHomeTimeRailCardTests`·`TimeScaleTests` 통과(`unit.log`). 전체 단위 시험은 돌리지 않았다. 구조 지표와 번역 점검 통과.
- 281 기기에는 이 수정이 없다. 로그: `build/validation/PNC1105A02/`.

### GPS1105A01·TRN1105A01·VID1105A04 대표 제보 원인 조사 (2026-11-05, 코드 수정 없음)
- 위치: 281·280 로그와 11-05 원본 대조. 17:56:12→22:16:11 빈 구간, 양 끝 거리 27m, 걷기 원본 약 39분, 일시정지 로그 0건.
- 지하철: 22:45:53까지 `subway=0`, 22:48:45에 `subway=2`, 저장 구간 끝 22:48:44, 원본은 22:49:55까지 `automotive`. 저장 구간 밖 표시 경로는 코드로 확인했고 기기 화면 기록과 시각 대조는 하지 않았다.
- 영상: 코드 읽기만 했다. 업로드 로그에 `playback_video_render`가 없어 생성 시간을 재지 못했다.

### TRN1105A01·VID1105A04 지하철 표시 유지·여러 날 영상 캡처 (2026-11-05, 기기 미확인)
- 지하철 단위(BOKKI-iPhone11 시뮬레이터): `MapHomeLiveMapTests` 새 시험 포함 `MapHomeRangePlaybackTests`·`FirstRunTutorialTests`와 함께 138건 실패 0(`build/validation/TRN1105A01/unit.log`). 이후 정책을 `MapHomePlaybackMath.swift`로 옮기고 Debug 빌드 재확인.
- 대표 원본 대조(규칙을 파이썬으로 옮긴 계산이며 앱 재생 아님): 11-05 22:36 이후 `automotive` 100점 중 83점이 지하철로 바뀜, 첫 점 22:46:48. 11-04 `automotive` 2,232점과 11-05 자동차 구간에서 오판 0건. 22:36~22:46은 움직임이 `unknown`이라 이 수정이 닿지 않는다.
- 영상: 코드와 단위 시험만. 시험 전 시뮬레이터 측정은 15초 영상(450프레임)의 3.6%까지 333초 뒤 `디스크 가득참`으로 실패했다(`bench-before3.log`). 시뮬레이터 값이고 완주하지 못해 기기 시간으로 읽지 않는다. 수정 후 측정은 하지 않았고, 생성 시간과 지도 빈 칸은 기기에서 확인해야 한다.
- 실기기 설치·탑승 시험은 하지 않았다. GPS1105A01은 대표 답만 받았고 수정하지 않았다.

### GPS1105A01 머문 자리 30m 감시 구역 (2026-11-06, 커밋 전)

- 단위(BOKKI-iPhone11 시뮬레이터): `UnobservedStayEngineTests`·`MapHomeLiveMapTests` 103건 실패 0(`build/validation/GPS1105A01/unit.log`). 앱 Debug 빌드는 이 시험 실행에 함께 포함됐다. 구조 지표 통과.
- 시험한 것은 반경·재설정 계산뿐이다. 구역이 실제로 걸리는지, 벗어날 때 앱이 깨어나 점을 남기는지는 시뮬레이터·실기기 모두 확인하지 않았다. 배터리 영향도 재지 않았다.
- 제한: iOS 구역 감시는 짧은 거리에서 늦거나 울리지 않을 수 있어 30m가 실제 깨어남 거리를 뜻하지 않는다. 282에는 이 수정이 없다.

### WCH1106A01 Watch 앱 반복 충돌 (2026-11-06)
- 대표가 보낸 충돌 기록 두 개(빌드 278 `…141701`, 280 `…175535`, watchOS 26.6, Watch6,11, 백그라운드 `wcd` 깨움)를 각 아카이브 dSYM으로 기호화했다. 둘 다 `TaptionWatchStableID.ambientAccelerationChunkID` `WatchSyncProtocol.swift:198`(`applyAmbientDrain` ← `refreshAmbientRecording`)의 Swift 넘침 정지였다. arm64_32에서 Int는 32비트라 UInt32 최댓값을 Int로 바꾸는 순간 멈춘다.
- 수정: `UInt32(exactly:)`로 비교. 64비트 iPhone에서 같은 입력의 ID는 같다(`testAmbientChunkIDKeepsSessionPrefixAndSequenceSuffix`). Watch가 컴파일하는 소스에 같은 변환이 다시 들어오면 실패하는 시험을 넣었다(첫 실행에서 내 주석 문구를 잡아 고쳤다).
- 시험: `WatchSensorQueryPlanTests` 통과, watchOS Debug 빌드 성공(서명 끔, `watch-build.log`), 전체 단위 시험은 아래 HLT1106A01 실행에 포함.
- 함께 발견: Watch에서 `ambientAccelerationSequence`는 마이크로초 순번이라 기준 시각 뒤 약 35분이 넘으면 nil을 돌려 가속도 보관 표본이 더 쌓이지 않는다(멈추지는 않음). 고치지 않았다.
- 시계 페이스에 위젯이 안 나오는 원인은 여전히 모른다. 283 산출물의 위젯 번들 ID·확장 지점·앱 그룹·프로비저닝·지원 크기는 정상이고 위젯 충돌 기록은 없다(대표 확인).
- 실기기 미확인: 다음 빌드에서 Watch 충돌 기록이 더 생기지 않는지.

### HLT1106A01 새 설치는 설치 시각부터 건강 기록 (2026-11-06)
- `HealthRecordingStart`: 첫 실행에서 저장소를 읽은 직후 한 번 정한다(기록 없음→그 시각, 기록 있음→제한 없음). 과거 가져오기 시작, 앵커 증분 조회 조건, 활동 요약 시작, 직접 조회(운동·수면·걸음·칼로리 합계)를 그 시각 이후로 좁혔다.
- 단위 시험: `HealthRecordingStartTests` 2건. 시험 앱이 첫 실행에서 기준선을 정해 기존 과거 표본 시험 3건이 잘려 실패했고, `HealthKitIntegrationTests`가 시험 동안 기준선을 비우게 고쳐 통과했다.
- 전체 단위 시험(BOKKI-iPhone11 시뮬레이터, 병렬 끔): 2,076건 실패 0, 건너뜀 17(`build/validation/HLT1106A01/unit-full2.xcresult`). 구조 지표 기준선 통과.
- 실기기 미확인: 새로 설치한 기기에서 설치 전 건강 기록이 안 들어오는지, 기존 기기 기록이 그대로인지.

### MAP1106A01 · 지하철 미확인 회색 발자국 겹침 (2026-11-06)
- 근거: 대표 화면 녹화(24초)와 iCloud 원본 `Taption-Raw-2Days-D4BAE2CA…json`·로그 `TaptionLogs-20261106-125939`(빌드 283). 11/6 09:35–10:13 지하철 1구간(인천2호선→공항철도, 미확정), GPS 신뢰 표본 344개, 2분 넘게 끊긴 곳은 09:35–09:42(가정→아시아드경기장)와 10:04–10:13(계양 이후) 두 곳뿐.
- 원인: 미확정 지하철 전체가 `rail` 예상 경로로 들어가 역 직선 위에 회색 발자국이 찍혀, 1초 GPS 발자국 옆에 나란히 보이고 시간 비율 컷오프로 화랑이보다 앞서 나갔다. `subwayGapPoints`와 같은 구간을 두 번 그렸다.
- 수정: 노선 좌표가 있는 지하철의 `rail` 경로 발자국을 빼고 끊긴 조각 발자국에 그 경로를 달았다(탭 확정·삭제 유지). 사용자가 확정한 경로 구간은 끊긴 조각 회색도 그리지 않는다.
- 결과(시뮬레이터 BOKKI-iPhone11): `RouteTimelineDataTests`·`MapHomeStickmanTests` 213개 실행, 실패 0, 건너뜀 5(기존). 시험 빌드로 앱 Debug 컴파일 성공. 구조 지표 기준선 통과. 로그 `build/validation/MAP1106A01/`.
- 남음: 실기기에서 같은 날 재생 화면 확인(대표).
- 추가(13:31 대표 화면): 확정 지하철 구간의 GPS 발자국을 장부에서 빼던 규칙(`lineDrawnSpans`)과 그 시험을 없애고, 확정 구간의 회색 조각을 그리지 않게 했다. 사진링은 커져 있을 때 링 밖 첫 터치로 줄고, 크게 보이는 시간을 2초로 줄였다(재생 사진 줄도 같은 값).
- 결과(시뮬레이터 BOKKI-iPhone11): `RouteTimelineDataTests`·`MapHomeStickmanTests`·`MapHomeGrowthPolicyTests`·`NLETrackTests` 305개 실행, 실패 0, 건너뜀 5(기존). 구조 지표 통과. 사진링 터치·발자국 화면은 시험으로 확인하지 않았다(실기기 확인 필요). 로그 `unit3.log`.
- 코드 리뷰 7건 반영: 발자국 규칙 `plan`(메모 키 포함), 결정·확정 구간 회색 제외, 확정 경로 직선 발자국 제외, 철도 구간 장부 50m·approximate 거르기, 사진링 지도 탭으로 줄이기. 새 시험 2개(`testSubwayPawPlanDrawsGapsOnlyForUndecidedRides`, `testPawprintLedgerSkipsLooseFixesOnRail`).
- 결과(시뮬레이터 BOKKI-iPhone11): 같은 4개 묶음 307개 실행, 실패 0, 건너뜀 5(기존). 구조 지표 통과. 화면 동작은 미확인. 로그 `unit4.log`.

### WCH1106A02 · Watch 가속도 수집 36분 뒤 멈춤 (2026-11-06)
- 수정: `ambientAccelerationSequence`를 마이크로초에서 초 단위로 바꾸고(32비트 68년), Watch 세션 키를 `.v2`로 바꿔 iPhone의 세션별 처리 위치와 섞이지 않게 했다. 새 시험 `testAmbientSequenceFitsThirtyTwoBitsLongAfterArming`, 마이크로초 값을 가정한 기존 시험 3곳을 초 단위로 고쳤다.
- 결과(시뮬레이터 BOKKI-iPhone11): `WatchSensorQueryPlanTests`·`SensorDayStoreTests`·`FeatureEngineTests` 792개 중 실패 1(`testSceneActivationPublishesLocalSnapshotBeforeDeferredRefresh`, 단독 5회 반복은 모두 통과 → 타이밍 흔들림, 이번 변경과 무관한 경로). watchOS Debug 빌드 성공(서명 없음). 구조 지표 통과. 로그 `build/validation/WCH1106A02/`.
- 남음: 실기기 Watch 하루 착용에서 가속도가 36분 넘어도 계속 들어오는지.
- WCH1106A01 위젯 점검(284 아카이브, 정적): Watch 앱 `PlugIns`에 위젯 확장이 있고 번들 ID(`…watchkitapp.widget`)·extension point·앱 그룹(`group.com.taption.plan`)·arm64/arm64_32·`containerBackground`·지원 크기 3종이 모두 정상. 외부 프레임워크 링크 없음. 바이너리 minos 26.0(사용 기기 watchOS 26.6이라 문제 아님). 원인 못 찾음. Watch는 이때 devicectl에서 `unavailable`이라 기기 로그를 받지 못했다. 위젯 목록에는 위젯 이름(`BOKKI 오늘`)이 아니라 앱 이름(`BOKKI Plan`) 아래에 묶여 나온다.

### SUB1106A01 · 출발역 근처 집 체류가 지하철로 잡힘 (2026-11-06)
- 근거: iCloud 원본 `Taption-Raw-2Days-0134D2B1…`·로그 `TaptionLogs-20261106-170447`. 지하철 09:23:58–10:22:49(탑승 확정), 집 표본 37.5241,126.6725는 가정역 중심에서 약 179m, 09:29부터 걷기로 역 이동.
- 수정: `stationJourney` 첫 역 도착 시각을 역 120m 안 첫 표본으로 늦춘다(체류 판정 220m·5분은 그대로).
- 결과(시뮬레이터 BOKKI-iPhone11): `FeatureEngineTests`·`RouteTimelineDataTests` 820개 실패 0. 새 시험 `testStationJourneyStartsWhenReachingStationNotAtNearbyHome`. 구조 지표 통과. 이미 저장된 확정 경로(09:23:58)는 저장된 구간을 쓰므로 그대로일 수 있다(실기기 확인 필요).

### DIR1106A01 · 이동 수단 좌우 방향 (2026-11-06)
- 수정: `MapHomeApplePlaybackMath.heading(at:readings:)`를 앞뒤 15초 창·12m 이동·정확도 100m 이내 표본으로 바꾸고 하루 끝 두 표본 대체를 없앴다. `MapHomeStickmanFacing`은 움직이는 동작일 때만 좌우를 바꾸고, 지하철·기차는 즉시, 나머지는 0.3초(이전 0.8초) 유지 뒤 돈다.
- 결과(시뮬레이터 BOKKI-iPhone11): `AlgorithmUpgradeTests`·`MapHomeStickmanTests`·`MapHomeLiveMapTests` 205개 실패 0·건너뜀 5(기존). 새 시험 `testReadingHeadingUsesWindowAndIgnoresJitter` 통과. 앱 Debug 컴파일 성공, 구조 지표 통과. 화면 재생은 미확인.

### PLY1106A01 · 회사 재생 동작·말풍선, 상세 묶기, 사용자 분류 메뉴·아이콘 (2026-11-06)
- 변경: `railAction`이 재생 시각에 걸친 상세만 본다. 대분류 줄의 상세 이름 '휴식'도 휴식 자세(업무→회사에서 휴식). 말풍선 문구: 회사에서 업무/걷기/휴식, 학교에서 학습/휴식. 클립 편집 상세 줄은 1분 이내로 맞닿은 같은 상세(제목·행동 같음, 같은 대분류 구간)를 한 클립으로 묶고 원본 ID를 모두 지닌다. 분류 메뉴는 사용자 분류를 "내가 만든 분류" 절로 나눈다. 분류 추가 화면은 메뉴와 같은 고양이 그림(`NLECategoryIcon`)으로 동작을 고르고 기호는 자동, 메뉴도 고른 동작(`MapHomeCustomAnimations`)을 쓴다. 번역 7개 × 12개 언어 추가(`check.py` 실패 0, `generate.py`).
- 시험(실기기 iPhone 18 Pro Max, with-device-lock, 병렬 끔): 1차 `testRailActionUsesOnlyDetailAtPlaybackMinute` 실패(휴식이 업무 자세) → 상세 이름 휴식 처리 추가. 2차 `MapHomeStickmanTests`·`NLETrackTests`·`NLESubActivityTests`·`TimeScaleTests`·`MapHomeLiveMapTests`·`FeatureEngineTests` 1,119건 통과·건너뜀 5·실패 0(`build/validation/PLY1106A01/unit2.xcresult`). 구조 검사 통과.
- 남은 것: 실기기 11-06 재생(회사 시간 업무·휴식·걷기 전환, 말풍선), 클립 편집 걷기 묶음, 분류 메뉴·추가 화면 확인(대표).

### SUB1106A02·CTR1107A01·RNG1106A01(수정) · 지하철 선로 모양, 화랑이 탭 카운터, 사진링 지도 탭 접기 (2026-11-07)
- 지하철 선로: `scripts/subway-tracks/build.py`가 OSM Overpass 철도 선로(원본 `build/validation/SUB1106A02/osm/`, ODbL)로 같은 노선·같은 도시 이웃 역 710쌍 중 696쌍의 선로를 찾아 `SubwayTrackData.swift`(45KB)를 만든다. 길이/직선 중간값 1.016, p90 1.163, 1.5배 초과 6쌍. 오버레이·예상 경로가 `SubwayTrackCatalog.following`으로 끼운다. 지도 출처에 "지하철 선로 모양 © OpenStreetMap contributors (ODbL)" 추가.
- 발견·수정: 역 목록의 1~4호선 등은 서울·부산·대구가 같은 노선 이름과 순서 번호를 써서, 이웃 역이 다른 도시 역으로 이어졌다(서울 2호선 이웃 쌍 대부분이 무효). 앱 `SubwayStationCatalog.adjacency`와 생성 스크립트 모두 노선을 20km 무리(도시)로 나눈 뒤 잇는다(`cityGroups`, 좌표 없는 역은 순서 ±1이 많은 무리).
- 카운터: 화랑이 탭(벡터·애플 지도·보이스오버)이 카운터 창 보이기·숨기기. 숨김 중엔 아이콘·누를 자리 없음. 접기 화살표·`MapHomeCounterFold` 삭제. 하루 요약은 집 아이콘·하단 `집`.
- 사진링: 아래로 끌어 접기 제거, 지도 탭으로 접기, 반달은 하단 `집` 단추 위. 쓰지 않게 된 `shrinkRequest` 제거.
- 번역: 새 문구 4개 × 12개 언어, `extract.py`가 생성 자료 파일을 건너뛰게 함, `check.py` 실패 0.
- 시험(실기기 iPhone 18 Pro Max, with-device-lock, 병렬 끔): 1차 서울 2호선 시험이 도시 섞임으로 실패 → 위 수정. 최종 `FeatureEngineTests`·`NLETrackTests`·`MapHomeLiveMapTests`·`RouteTimelineDataTests`·`RailRideLikelihoodTests`·`RawSensorReplayTests`·`MapHomeStickmanTests` 1,076건 통과·건너뜀 10·실패 0(`build/validation/SUB1106A02/unit6.xcresult`). 구조 검사 통과.
- 남은 것: 실기기 지하철 재생 선로 모양, 화랑이 탭 카운터, 지도 탭 링 접기·반달 위치 확인(대표).

### LAG1107A01 · 실행·이동 중 렉 원인 (2026-11-07)
- 근거: 00:58 업로드 로그(`build/validation/LAG1107A01/`). 세션 894C0AB9는 시험 호스트(`repository: injected` 18번, 2초에 초기화 20번), 세션 E1254ADD가 그 직후 대표 실행. `devicectl device info apps`: `builtByDeveloper: true`, 290 — TestFlight가 아닌 Debug 시험 호스트가 깔려 있었다.
- 조치: 시험 뒤 Release 빌드를 같은 기기에 설치(데이터 유지). 결과는 아래 줄에 적는다.
- Release 재설치: 빌드 컴파일 중 BOKKI Cam 세션의 기기 사용 요청(아이폰 18·11 모두 사용 중)으로 중단, 설치하지 않음. 아이폰 18에는 아직 Debug 시험 호스트가 깔려 있다. 기기가 비면 Release 설치 또는 TestFlight 290 재설치.

### REV1107A01 · 11-06 이후 변경 다방면 리뷰 10건 수정 (2026-11-07)
- 수정: ①②지하철 도시 무리 순서를 첫 역 번호로 고정, 좌표 없는 역은 같은 이름 환승역 좌표로 도시를 정하고 없으면 ±1 이웃이 한 무리에만 있을 때만 붙이며 아니면 사슬에서 뺀다(1호선 24개 역이 실행마다 다른 도시에 붙던 문제). ③등록 회사·학교 안 일반 업무·수업은 `.company`("회사에서 업무")·`.school`("학교에서 학습"). ④애플 지도 화랑이 탭도 검색 결과를 닫는다. ⑤⑥상세 묶기는 같은 대분류·맞닿음(틈 0분)만, 등록 지점 걷기 상세 ID를 구간으로 고정. ⑦선로 생성이 노선 이름이 붙은 선로를 우선(다른 노선 ×1.5) — 696개 중 61개 모양 변경. ⑧선로 끼우기 결과를 64개까지 담아 둠. ⑨분류 추가 한도 안내 문구(12개 언어). ⑩화랑이 탭 주석 갱신.
- 시험(시뮬레이터 BOKKI-iPhone11 — 아이폰 18·11은 BOKKI Cam 세션이 사용 중, with-device-lock, 병렬 끔): 관련 9개 클래스 1,270건 통과·건너뜀 10·실패 0(`build/validation/REV1107A01/unit.xcresult`). 새 시험 3건 통과. 구조 검사 통과. 실기기 미확인.
- 구조 검사 1차 실패(`MapHomeLocationPresentation.swift` 1,206줄 > 1,200) → `placed`를 `MapHomeAnnotationPolicies.swift` 확장으로 옮김(1,194줄), 검사 통과. 옮긴 뒤 `MapHomeStickmanTests`·`MapHomeLiveMapTests` 177건 통과·건너뜀 5(`unit2.xcresult`, 시뮬레이터).

### REV1107A02 · 리뷰 퇴행 수정, 넓은 화면 메뉴 한 열, 아이패드 달력 한 열 (2026-11-07)
- 지하철: 생성 스크립트가 OSM 역 노드(`railway=station|halt`) 이름으로 좌표 없는 역 264개 중 169개를 채워 `SubwayTrackData.stationFill`에 넣고(같은 노선·같은 도시 무리, ±1 이웃 6km 안, 한 무리에서만), 앱이 역 목록을 읽을 때 보탠다. 역 쌍 872, 선로 858. 좌표 있는 역이 없는 노선은 다시 한 사슬(대경선). 사슬에서 빠지는 역 80 → 17(1,103개 중). 선로 노선 토큰은 별칭표('철도'·'라인'·'중앙' 제외).
- 메뉴: 넓은 화면에서 두 열(`.columns`)을 쓰지 않고 늘 한 열 스크롤, 한 열이 높이에 모자라면 촘촘한 줄. 쓰지 않게 된 상수 3개 삭제.
- 달력: 넓은 패널(680pt, 화면 1050pt 이상)에서도 한 열, 지표 단추 6개씩.
- 시험(시뮬레이터 BOKKI-iPhone11 — 실기기는 BOKKI Cam 사용 중): `FeatureEngineTests`·`MapHomeWideLayoutPolicyTests`·`RouteTimelineDataTests`·`RailRideLikelihoodTests`·`RawSensorReplayTests`·`MapHomeLiveMapTests`·`NLETrackTests` 1,008건 통과·건너뜀 5(`build/validation/REV1107A02/unit.xcresult`). 새 시험 `testEveryLineKeepsItsStationChain`·`testMenuStaysOneColumnOnEveryWideScreen`·`testWideMenuUsesCompactRowsOnlyWhenOneColumnDoesNotFit`. 구조 검사 통과.
- 화면: 아이패드 11 시뮬레이터 세로에서 달력 한 열·지표 3개씩 확인. 가로(넓은 패널)는 시뮬레이터 창이 약 670pt로만 그려져 확인하지 못함. 듀오 화면 미확인.

### SRC1107A01 · 남은 항목 묶음: 지도 검색, 시작 재계산, 작은 정리, 화면 결함 (2026-11-07)
- 지도 검색: 검색 단추는 결과 목록(최대 8, 하나면 바로 이동)을 보여 고르게 함. 범위는 보고 있는 지도 가운데·최소 0.25°(지도 위치를 모르면 현재 위치). 결과 없음(`MKError.placemarkNotFound`)·실패를 목록 자리에 알림. 입력 중 등록 장소·지하철역 이름 일치를 Apple 추천 위에 보여 줌(`MapHomeSearchPolicy`, 새 파일). 번역 4문구 × 12개 언어.
- 시작 재계산(LAG1107A01 부수): 예상 경로 갱신 묶음 대기 0.1초 → 0.3초.
- 정리: `SubwayRoutePrecedence`(RouteEngine)와 시험 줄 삭제(CLN1101A01). 집 성장 시험 도구가 정식 빌드에서 기본으로 보였다 → Debug 빌드에서만, 기본 닫힘(GRW1021C01). 알림 판정 단위 시험 3건(ALM1021A01). 복원 카드 비밀번호 칸은 이미 있음(REV1102A01).
- 화면: 재생 `.stay` 프레임도 그 시각 상세 장면을 씀(RIG1103A02). 듀오 메뉴 넘침은 한 열 메뉴로 바뀌어 재확인 필요. 구글 아이콘 말풍선(SBN1102A01)·애플 지도 카운터 흔들림(CTR1103A02)은 코드만으로 원인을 못 찾아 실기기 재현이 필요.
- 하지 않음: UI 시험 고정 sleep 18곳(REV1026A01), 지도 가림 시 GPS 끄기(PRF1101A01), 발자국 레이어 패치(OPT1102A01).
- 시험(시뮬레이터 BOKKI-iPhone11, with-device-lock, 병렬 끔): `swift test` TaptionRouteEngine 51건 통과. 앱 6개 클래스 906건 중 1건 실패(알림 시험이 10분 칸 경계를 골랐음) → 시각 조정 후 알림·검색 시험 5건 통과(`build/validation/SRC1107A01/unit2.xcresult`). 구조 검사 통과.

### PSP1109A01·VID1109A01 (2026-11-09)

- 앞선 변경(PLB1109A02) 전체 단위 시험: 2,287개 실행, 22개 건너뜀, 실패 0. 여권·영상 코드를 넣기 전 결과다. `build/validation/PLB1109A02/unit-full-6.log`
- PSP1109A01: 장소 도감 아래 여권. 언어별 표지 14종(국장 자리는 실제 화랑이 얼굴 좌표의 금박 문장), 속지, 2×3칸 안 임의 배치. 변경 후 InkWashThemeTests·MapHomeLiveMapTests 통과(새 여권 시험 3개 포함), Debug 빌드 성공, 구조 지표 통과, 번역 점검 실패 0(긴 문구 3).
- 시뮬레이터 BOKKI-iPhone11 화면 확인: `-passportPreview`로 표지 14종·속지, `-passportBook`으로 표지와 책장 말림 시작. 실제 방문 기록과 메뉴 진입은 화면으로 확인하지 않음. `build/validation/PSP1109A01/`
- VID1109A01: 지도·하단 링 조회에만 영상 포함, 썸네일 재생 표시, 전체 화면에서 누르면 재생. 빌드 성공. 위치 메타데이터를 넣은 시험 영상을 시뮬레이터에 넣었으나 지도 핀과 링이 나타나지 않아 표시·재생은 미확인이며, 원인(시험 영상의 위치·날짜 인식 여부 또는 코드)도 가려내지 못함. 사진 보관함 조회를 직접 검증하는 단위 시험은 없음. 실기기 확인 필요.
- PSP1109A01 추가(대표 지시): 표지 문장을 눈동자 없는 웃는 눈으로, 속지 가운데를 쪽마다 화랑이 장면 아이콘이 순서대로 나오게 변경. 왼쪽 위 여행 모드 아이콘을 비행기로 변경. 첫 빌드에서 아이콘 그림이 없어 + 모양으로 나와 비행기 그림을 추가함(build-7, airplane-icon-2.png). InkWashThemeTests·MapHomeLiveMapTests 통과(unit-3, 아이콘 추가 전), 표지·속지는 시뮬레이터 화면 확인.
- PSP1109A01·VID1109A01 설치: 작업 트리의 Release(번호 304, 앱·위젯·Watch·Watch 위젯 일치)를 iPhone 11 Pro와 iPhone 18 Pro Max에 `devicectl`로 설치 성공(`release-1.log`). 설치 결과일 뿐 기기 기능 통과가 아니며, 실기기 동작은 대표 확인 대기.
- PSP1109A01 추가(2026-11-10): 여권이 드라이브길 계산을 기다리다 안 열리던 문제를 먼저 열고 나중에 더하도록 수정(실기기 재현·해결 미확인, 대표가 말한 "무한 로딩"을 여권으로 추정). 아이콘은 현실=집·여행=비행기로 교체, 여행 모드 하단은 가운데 추가만, 링 가운데 영상 무음 반복 재생, 도감 도장 1개+빨간 숫자 원. Debug 빌드(build-8)·단위(unit-4)·시뮬레이터 여행 모드 화면 확인. 링 영상 재생·도감 숫자 원은 화면 미확인.
- PSP1109A01 추가(2026-11-10): 재생이 끝나 자리를 못 찾을 때 오늘은 현재 위치, 지난날은 마지막 기록 자리로 대체(원인은 코드 추적으로 추정, 실기기 재현 전). 새 단위 시험 포함 unit-6(unit-5는 시험 코드 컴파일 오류로 실패 후 수정), Release(304)를 iPhone 18 Pro Max에 설치(release-3). iPhone 11 Pro는 잠겨 있어 설치 실패. 실기기 동작은 대표 확인 대기.

### KKO1110A01·VIS1110A01 (2026-11-10)

- KKO1110A01: 국내에서 검색 단추를 누를 때 카카오 결과를 합침. 저장은 300m 안 같은 장소의 Apple 좌표로만, 없으면 길게 눌러 추가 안내. 키는 공개 저장소 밖. 응답 해석·합치기 단위 시험 통과. 키가 없어 실제 호출은 미확인. 타자 중 추천은 Apple 그대로.
- VIS1110A01: 지하철·기차와 절반 이상 겹치거나, 양쪽 10분 안에 철도가 있는 30분 미만 체류, 한쪽만 붙은 10분 미만 체류는 방문 제외. 공항·해외는 20분 이상만. 합성 단위 시험 통과, 대표의 실제 기록으로 재계산은 미확인(기록에서 지하철 구간이 인식되지 않은 날은 걸러지지 않음).
- PSP1109A01 추가: 여권 국내 도장을 도감 그림으로, 도장 누르면 그 날짜로 이동(가장자리 탭 넘김 끔), 여행 모드 진입 팝업 제거. 도장 그림과 도장 누르기(쪽 번호·날짜 전달)는 시험 방문 Debug 화면에서 확인. 실제 날짜 이동과 돋보기 왼쪽 돌아가기 단추는 화면 미확인, 단위 시험 unit-4 통과.
- KKO1110A01 키 입력 뒤: 카카오 키워드 검색 직접 호출 HTTP 200·결과 확인(키 값은 기록하지 않음). 키가 든 Release(304, 네 제품 일치)를 iPhone 11 Pro·18 Pro Max에 설치(`release-2.log`). 첫 빌드는 디스크 여유 119MB로 실패해 미완성 산출물을 지우고 재시도. 앱 안 검색 동작은 대표 확인 대기.

### LDG1110A01 (2026-11-10)

- 원인: 열 때마다 머문 기록×명소 777곳 전수 비교, 머문 기록×철도 구간 비교를 화면 갱신 때마다 메인에서 수행, 드라이브길은 이동 구간 원본을 처음부터 재조회.
- 해결: 명소 격자 색인과 정렬 이진 탐색으로 방문 장부를 actor에서 만들고 snapshotContentRevision으로 재사용, 메뉴를 열 때 미리 계산. 드라이브길은 처리한 시각 이후만 읽어 Caches의 파생 파일에 이어 저장. 여권 표지는 자료를 기다리지 않고 장부가 오면 지금 쪽을 다시 그림.
- 측정(시뮬레이터 Debug, 머문 기록 2만·철도 5천, `bench-2.log`): 전수 비교 15.67초 → 장부 0.119초, 철도 판정 0.023초, 두 방식 결과 일치. 처음 측정(`bench.log`)은 겹침 탐색이 매번 배열을 새로 만들어 장부 4.69초였고 고친 뒤 재측정. 실기기·실데이터 체감은 미확인.
- KKO1110A01 추가: 국내 입력 중 추천을 카카오(250ms 멈춤 뒤 1회 호출)로, 검색 단추는 카카오만 쓰고 비면 Apple. InkWashThemeTests·MapHomeLiveMapTests 통과(`KKO1110A01/unit-5.log`).
- LDG1110A01·KKO1110A01 설치: Release(304, 네 제품 일치, 카카오 키 포함)를 iPhone 11 Pro·18 Pro Max에 설치(`LDG1110A01/release-1.log`). 카카오 지도 추가는 대표 결정으로 보류.
- KKO1110A01 해외 검색 수정: 카카오 추천이 비면 Apple 추천, 검색 단추는 넓혀도 없으면 지역 제한 없이 한 번 더. 단위 시험 통과(unit-6), 시뮬레이터는 글자 입력이 안 돼 화면 미확인. Release(304)를 iPhone 18 Pro Max에 설치(release-3). iPhone 11 Pro는 잠겨 있어 설치 실패. 대표 확인: 여권·도감 바로 열림.

### SHT1110A01 (2026-11-10)

- 원인: 위치 추가 팝업 높이가 540pt로 고정인데 대중교통 위치 줄이 붙으면서 내용이 더 길어져 제목이 위로 잘림(대표 스크린샷).
- 해결: 팝업 높이를 내용 높이에 맞추고, 화면보다 길면 스크롤. Debug 빌드 성공(build-1), Release(304)를 iPhone 18 Pro Max에 설치(release-1), iPhone 11 Pro는 잠겨 있어 실패. 시뮬레이터는 글자 입력이 안 돼 팝업 화면 미확인, 대표 확인 대기.

### TRP1110A01 1차 (2026-11-10)

- 구현: 여행 JSON 형식·읽기(코드 울타리·앞뒤 설명 무시, 버전 확인, 현지 시차·시간대, 빈 좌표 허용), 레퍼런스 프롬프트(`TripImportPrompt.swift`, docs/TRIP_IMPORT.md와 같은 원문), 여행 모드 → 추가 → 「직접 입력 / AI로 만들기」, AI로 만들기 화면(ChatGPT는 주소로 프롬프트 채움, Claude·Gemini는 복사 후 열기, 붙여넣기 버튼·직접 입력, 미리보기 현지 시각·이동 시간·구글 지도 링크, 빈 좌표는 Apple 검색으로 채움, 같은 tripId면 추가·변경·삭제 수), 반영(같은 여행 지우고 시간 일정+여행 장소 생성, 장소에 tripID·itemID). `TravelPlanStop`에 선택 필드 tripID·itemID 추가(예전 기록 디코드 시험 통과).
- 버그 수정: 여행 모드 「추가」 선택 창이 하단 바 안에 붙어 뜨지 않던 것을 화면 단위로 옮김.
- 검증: 단위 시험(JSON 읽기·시간대·현지 날짜·예전 기록·프롬프트) 통과(unit-1~3). 시뮬레이터 Debug에서 시험 방콕 JSON으로 선택 창 → AI로 만들기 → 미리보기(현지 시각, 야시장 좌표 자동 검색) → 반영 → 12월 1일로 이동·지도 핀 확인(`import-preview.png`). 시뮬레이터 클립보드(`simctl pbcopy`)가 이 맥에서 동작하지 않아 Debug 전용 환경 변수로 시험 JSON을 읽음. 실제 ChatGPT·Claude 앱 열기·붙여넣기 버튼은 실기기 미확인.
- 아직: 시간 막대(사이드바)에 가져온 일정 표시, 좌표 비교 경고(Q2), Apple 길찾기 이동 시간 경고(Q8), 클립보드 자동 감지(Q4), 공유 시트로 돌아오기, 재생 시 화랑이 일정 이동(Q7).
- Release(304)를 iPhone 11 Pro에 설치, iPhone 18 Pro Max는 연결 끊김으로 실패.
- TRP1110A01 2차: 프롬프트에 기상·취침 시간 질문, 카페·사진 명소·가볼 만한 곳·호텔 활동(수영·스파·휴식)·밤마다 sleep 항목, 항공편 끝 시각은 도착지 시간대. JSON 종류에 cafe·photo·activity·rest·sleep 추가. 미리보기 항공편 도착은 도착지 시각.
- 여행 모드 시간 막대: 가져온 여행이 있는 날은 기록 대신 여행 일정을 각 일정의 현지 벽시계 시각으로 그림(항공편 09:05 한국 출발~13:05 방콕 도착, 이후 방콕 시각, 잠은 자정 넘어 다음 날로 이어짐). 설정에 `travelTripItems`(선택, 비어 있으면 저장 안 함) 추가.
- 검증: 단위 시험(현지 벽시계 막대, 예전 설정 디코드) 통과(unit-5). 시뮬레이터에서 시험 JSON 반영 뒤 시간 막대 확인(`travel-rail-day1.png`).
- 저장소 패키지 시험: TaptionDataSnapshotCompatibilityTests 2건 실패. 기준 JSON에 `travelPlanStops`가 없는데 지난 커밋(815e6823)부터 설정이 `travelPlanStops: []`를 항상 저장해 생긴 기존 실패로 판단(이번 `travelTripItems`는 비어 있으면 저장하지 않음). 별도 수정 필요.
- Release(304)를 iPhone 11 Pro에 설치(release-2), iPhone 18 Pro Max는 연결 끊김으로 실패.

### SLP1110A01 (2026-11-10)

- 원인(베타 build 303 로그·원본, 개인 기록은 build/validation에만 둠): 11/8 18시~11/10 10시 위치 꺼짐으로 GPS·화면·충전 표본이 없어 휴대폰 수면 판정이 `no_readings`로 끝남. iOS 동작 기록의 정지 구간이 위치 근거 없이 「머무름·장소 문맥 근거 부족」 활동으로 채워짐.
- 해결: `PhoneSleepScore`(분류 엔진) — 밤(전날 18시~당일 12시) 안에서 깨어 있던 근거(걷기·차·운동·앱 사용·화면 켜짐·걸음, 휴대폰을 집어 동작 기록이 바뀐 순간)로 자른 3시간 이상 조용한 구간을 모두 점수 매겨(길이·평소 수면 시간대·이동 없음·동작 정지·집·충전·화면 꺼짐, 근거 없는 항목은 0점) 60점 이상이면 수면. 평소 수면 시간대는 지난 30일 워치·HealthKit 수면 3밤 이상에서 배움. 워치·HealthKit 수면이나 기존 휴대폰 수면이 있는 밤은 쓰지 않음. 밤 구간 동작 기록을 따로 읽어 넘김. 위치 기록이 없는 정지 구간은 머무름을 만들지 않아 미확인으로 남음.
- 검증: 분류 엔진 PhoneSleepScoreTests 6건 통과(패키지 전체 34건 중 2건 실패는 기존 분류표 버전 시험, 버전 3 기대 vs 5). 베타 재생(`TEST_RUNNER_TAPTION_SLEEP_SCORE_REPLAY`, 자료는 저장소 밖): 11/9 01:54~07:38 점수 75, 11/10 00:46~07:30 점수 80으로 수면. 앱 단위 시험 전체 2,307건 통과(병렬 끔, `unit-full-2.log`). 정지 문맥 시험 2건은 새 규칙(위치 기록 있을 때만 머무름)에 맞게 수정.
- 참고: 범위 없이 돌린 첫 전체 실행(`unit-full.log`)은 UI 시험 42건이 함께 돌아 UI 23건·단위 다수 실패. 단위 실패는 병렬 복제·부하 환경 문제로 확인(백업 47건·결제 시험 재실행 통과). UI 시험은 이전 기준이 없어 따로 확인 필요(`testMenuGPSIntervalSlider`는 11/9 메뉴 삭제로 이미 맞지 않는 시험).

### TRP1110A03·A04 (2026-11-10)

- A03: 프롬프트를 복사한 뒤 6시간 안에 클립보드가 바뀌었으면 앱으로 돌아왔을 때 「AI에서 복사한 여행 계획을 가져올까요?」 배너(내용은 읽지 않음, 시스템 붙여넣기 버튼). 단위 시험 통과. 화면 확인은 시뮬레이터 클립보드 문제로 못 함.
- A04: Cloudflare 중계(`server/trip-relay`, Worker 시험 4건 통과)를 대표 계정에 배포(KV 생성·배포는 대표 요청으로 진행, 계정 주소·KV id는 저장소 밖 로컬 설정에만). 실호출: POST 201·키 없음 401·쓰고 약 2초 뒤 GET 200·DELETE 204. 앱: 연동 키 발급(키체인), 키가 있으면 프롬프트에 전달 안내 추가, 앱을 열 때 가져와 바로 지우고 미리보기. 시뮬레이터 끝까지 시험: 앱에서 키 생성 → 프롬프트 복사 → 그 키로 POST → 앱 재실행 시 미리보기 자동 표시, 서버는 204(삭제). Release(304)를 iPhone 11 Pro에 설치, iPhone 18은 연결 끊김으로 실패.

### AIR1110A01·TRP1110A07·SEC1110A01 (2026-11-10)

- 요청 변경: 메모·일정 받은편지함(AIR1110A01)과 `/today`(TRP1110A06)는 대표 결정으로 `/activity`(하루 기록)·`/command`(명령 자동 반영) 하나로 대체. 두 갈래를 남기지 않음. 이어서 KV 저장 암호화(SEC1110A01).
- 서버(`server/trip-relay`): `npm test` 21건 모두 통과(`build/validation/AIR1110A01/server-npm-test.log`). 인증 401, 동작별 422, 보관 1·7·30일 TTL, 날마다 저장·최근 7일 목록, 접두어 목록으로 전부 지우기(목록 쪽 나눔 포함), 명령 큐 교체·50개 제한·삭제, 결과 저장, 속도 제한 429, 저장 값에 평문 없음, 변조 값 204·삭제, 다른 이름으로 옮긴 값 풀리지 않음(AAD), 예전 평문 계획 읽기. 배포·실서버 호출은 하지 않음(메인 세션 몫).
- 앱: `xcodebuild build-for-testing … -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO -derivedDataPath build/DerivedData-AIR` 성공(앱·시험 대상 모두 컴파일, `build-for-testing.log`, 새 파일 경고 없음). 단위 시험 `AssistantRelayTests`(12건)는 쓸 수 있는 기기가 없어 **실행하지 않음** — 통과로 보지 않는다.
- 구조 지표 `--check` 통과(`architecture-check.log`).
- 실기기·화면 확인 없음: 메뉴 「AI 비서」, 명령 반영 알림, 백그라운드 업로드는 미확인.


### RMN1114A25 · 전체 회귀 확인 (2026-11-14 밤, 시뮬레이터)
- 전체 단위 시험(`TaptionPlanTests`, 병렬 끔, `full-unit-1.log`): 2,874건 실행, 25건 건너뜀, 2건 실패. 실패 2건은 `AssistantAppControlTests`의 화면 목록·설정 문구 기대값이 341에서 늘어난 목록을 따라가지 않은 것이라 기대값을 고쳤고, 그 묶음 재실행 72건 통과(`fix-1.log`). TRP1109A01의 전체 시험 결과 줄은 이 실행으로 채운다.
- 서버 `npm test`: 여행 공유 서버를 합친 뒤 193건, 3회 연속 통과.
- UI 시험(`TaptionPlanUITests`, 51건) 1차(`ui-1.log`): 통과 14, 실패 30, 건너뜀 7. 밤에 뜨는 「미확인 시간이 있어요」 질문이 홈을 가려 메뉴·날짜 배지를 못 누른 것이 다수(스크린샷 `home-now.png`).
- Debug 전용 인자 `-noLaunchPrompts`와 `launchWithoutPrompts()`를 넣고 2차(`ui-2.log`): 통과 30, 실패 14, 건너뜀 7. 남은 실패: 첫 실행 튜토리얼 5(새 설치 상태에서만 통과 — 11월 초 기록과 같은 사유), 클립 롤 4·편집기 도구 2(편집기는 열리나 시험이 기다리는 제목 글자 「클립 편집」이 11-05쯤 화면에서 빠짐), 할 일 목록 1·덮어쓰기 1·용돈 1(원인 확인 중). 이번 작업의 회귀로 확인된 것은 없다. 낡은 시험 수정은 따로 진행 중이며 결과는 이어서 적는다.
- 실기기 확인 없음.

### TSH1114A26 · 여행 공유 앱 0단계 합친 뒤 (2026-11-15 아침, 시뮬레이터)

- 시험 러너 멈춤(「The test runner hung before establishing connection」)은 간헐 증상이었다. 01:54의 탐침은 18건 통과했고, 그 뒤 대기는 내가 죽인 셸이 남긴 빌드 잠금 때문이었다(잠금 제거). 원인은 특정하지 못함 — 다시 나면 한 번 더 돌린다.
- 0단계 가지를 main에 합침(fast-forward). 구조 지표 기준선·import 경계 통과.
- 전체 단위 시험(`-only-testing:TaptionPlanTests`, 병렬 끔): 2,890건, 건너뜀 25, 실패 1. 로그 `build/validation/TSH1114A26/stage0-full-unit.log`.
  - 실패 1건은 `TripShareFoundationTests.testStoreOpensARoomOnTheFakeServerAndForgetsIt` — 시험이 세션이 `live`가 되기 전에 써서 `readOnly(.notStarted)`. 앱 코드가 아니라 시험 결함이라 `live`를 기다리게 고침.
  - 고친 뒤 `TripShareFoundationTests` 14건 통과(`stage0-foundation-2.log`). 전체 묶음은 고친 뒤 다시 돌리지 않음(세 묶음 합친 뒤 돌릴 예정).
- 실기기 확인 없음.

### TSH1114A26 · 여행 공유 앱 묶음 A·B·C 합친 뒤 (2026-11-15 오전, 시뮬레이터)

- 합침: 묶음 C(가계부·정산·공지) → A(방 만들기·입장·참여자·수명) → B(계획 공동 편집). 충돌 없음. 구조 지표 기준선·import 경계 통과.
- 묶음별 시험(가짜 서버 `ShareFakeServer`): 토대 14, A `TripShareRoomTests` 12, B `TripSharePlanTests` 7, C `TripShareLedgerTests` 9.
  - A는 자기 작업 공간에서 최종 코드로 시험을 끝까지 돌리지 못했고(러너 멈춤·시뮬레이터 실행 실패), main에 합친 뒤 A·C·토대 35건 통과로 확인(`build/validation/TSH1114A26/ac-test-1.log`).
- 번역: 새 문구 142개 × 12개 언어. `check.py` 실패 0(긴 문구 3건은 기존 지명), `generate.py` 실행.
- 전체 단위 시험(A·B·C 합친 main, 번역 생성 전 빌드): 2,918건, 건너뜀 25, 실패 0, 397초. 로그 `build/validation/TSH1114A26/abc-full-unit-1.log`.
- 하지 않은 것: 실기기, 실제 서버(WebSocket 왕복), 공유 화면의 눈 확인(시트·띠·배지·알림 중복), 아이폰 11에서 키 유도 60만 회 시간.
- 묶음들이 남긴 알려진 한계: 일상 시간표에서 공유 일정을 직접 고치는 경로는 막지 않음(다음 방 변경 때 방 값으로 돌아오나 지운 것은 안 돌아옴); 앱이 꺼진 동안 방에서 지워진 공동 지출이 로컬에 남을 수 있음; `LedgerBook.syncTrip`이 동시에 두 번 돌면 예산 이체 짝 기록이 겹칠 수 있음(호출 횟수만 줄임); 가계부에서 연 방은 여행 화면을 거치지 않으면 닫히지 않음; 끌어 옮기기는 서버 왕복 동안 블록이 원래 자리로 잠깐 돌아감.

### TSH1114A26 · 344 올리기 전 최종 확인 (2026-11-15 오전, 시뮬레이터)

- 번역 생성 뒤 다시 빌드한 main 기준. 로그 `build/validation/TSH1114A26/`.
- UI 시험(`-only-testing:TaptionPlanUITests`): 51건, 건너뜀 8, 실패 0, 1,867초(`final-ui-1.log`).
- Release 빌드(서명 없이, generic iOS): 성공(`release-build.log`).
- 서버 `npm test` 3회: 193/193 × 3. 패키지 `swift test`: TaptionTripShare 62건 통과, TaptionAssistant 통과.
- 전체 단위 시험은 번역 생성 전 빌드에서 2,918건 통과(위 항목). 번역 생성 뒤에는 다시 돌리지 않음(바뀐 것은 문자열 카탈로그뿐).
- 실기기 확인 없음.

### TFB1114A344 · 서버 배포와 TestFlight 344 (2026-11-15)

- 서버: 대표 객관식 답 「Claude가 넣고 배포」에 따라 로컬 배포 설정(커밋 안 됨)에 `SHARE_ROOM` 바인딩과 `v2-share-room` 이전을 덧붙여 배포. 배포 출력에 `env.SHARE_ROOM (ShareRoom)` 확인, 없는 방 조회가 503이 아니라 404로 답함. 실제 방 만들기·WebSocket 왕복은 확인하지 않음.
- TestFlight: `release.sh --yes --request-id TFB1114A344` 종료 코드 0. 빌드 344, 처리 상태 VALID, 내부 그룹 연결·테스터 노출 확인. 보고서 `build/validation/TFB1114A344/testflight-report.json`.
- 설치·실기기 확인 없음(아이폰 11에서 볼 것: 여행 공유 만들기·입장·함께 고치기·정산·공지, 두 기기 필요).

### TSF1115A01 · 여행 공유의 알려진 한계 셋 (2026-11-15 낮, 시뮬레이터)

- 고친 것: (1) 일상 시간표·AI·홈 지도 도구·위젯 명령 경로에서 공유 여행에 묶인 계획의 수정·삭제를 모델 한 곳에서 막음(방 투영과 여행 화면 편집은 통과). (2) 방을 끝까지 받은 뒤(`.caughtUp`)에만, 곁 파일에 적어 둔 「방에서 온 지출」 중 방에 없는 것을 정리. (3) `LedgerBook.syncTrip`을 여행별로 차례로 돌려 예산 이체 짝 기록이 겹치지 않게 함. 스키마·저장 형식 변경 없음, 새 문구 없음.
- 합친 main: 구조 지표·import 경계 통과, 번역 `check.py` 실패 0.
- 전체 단위 시험: 2,922건, 건너뜀 25, 실패 0, 348초(`build/validation/TSF1115A01/full-unit-1.log`). 패키지 TaptionTripShare 62건 통과.
- 새 시험 4건 + 단언 추가 1곳: 일상 경로 막힘/투영 통과, 꺼진 동안 지워진 지출 정리, 덜 받은 상태에서 안 지움, `syncTrip` 6번 동시 호출에 짝 하나. 고치기 전 코드에서 실패하는지 되돌려 확인하지는 않음.
- 남은 한계: 위젯 확장이 저장소에 직접 반영한 미루기는 못 막음(다음 방 변경 때 되돌아감); 이 빌드 전에 이미 남은 고아 공동 지출과 이미 겹친 짝 기록은 정리하지 않음; 일상 편집 되돌리기(undo)와 방 투영이 얽히는 경우는 보지 않음.
- UI 시험·실기기 확인 없음. 빌드 344에는 들어 있지 않음(다음 빌드).

### TFB1115A345 · TestFlight 345 (2026-11-15)

- `release.sh --yes --request-id TFB1115A345` 종료 코드 0. 빌드 345, 처리 상태 VALID, 내부 그룹 연결·테스터 노출 확인. 보고서 `build/validation/TFB1115A345/testflight-report.json`.
- 344와 다른 점: TSF1115A01(여행 공유 한계 셋 수정). 서버는 다시 배포하지 않음(서버 코드 변경 없음).
- 올리기 전 확인은 전체 단위 시험 2,922건 통과까지. UI 시험은 344 직전 것(51건 통과) 뒤로 다시 돌리지 않음. 설치·실기기 확인 없음.

### LGS1115A01 · 가계부 스크롤 멈칫 — 측정과 1차 수정 (2026-11-15 낮, 시뮬레이터 Debug)

측정 도구: Debug 전용 `-autoBenchLedgerScroll`(기록 300건을 넣고 가계부를 열어 초당 1,800pt로 4초씩 굴린 뒤 넣은 기록을 지움, `MapHomeInteractionMonitor`로 프레임 간격·메인 스레드 CPU 기록), `sample`로 메인 스레드 스택. 로그 `build/validation/LGS1115A01/`. 시뮬레이터는 60Hz·Mac CPU라 절대값이 아니라 비교용.

- 가만히 있을 때(위치 변화 없음): 가계부만 열어 둠 4초에 메인 스레드 51~69ms. 굴리면 4초에 670~740ms, 프레임당 최대 8~10ms, 40ms 넘는 프레임 0(첫 굴림에만 가끔 1~2개). 표본의 약 98%가 SwiftUI `List`의 셀 만들기·크기 재기, 앱 코드는 약 2%(대부분 통행료 판별).
  - 행을 글자 한 줄로 바꿔도 690→580ms, `LazyVStack`으로 바꾸면 754~836ms로 오히려 늘어남. 12배 느리게 굴려도 380~500ms → 행이 아니라 스크롤 위치가 바뀔 때마다 드는 프레임당 비용. 가계부 화면 구조를 바꿔 얻을 것이 작아 바꾸지 않음.
- 이동 중일 때(`simctl location`으로 초당 한 번 위치 변화): 가계부를 굴리지 않아도 4초에 메인 스레드 1,458~1,843ms, 40ms 넘는 프레임 23~24개, 최대 프레임 128~216ms. 굴리면 1,925~2,283ms, 40ms 넘는 프레임 35~46개. 표본에서 메인 스레드의 72%가 바쁨: 가계부 아래의 `MapHomeView`가 위치·시계 갱신마다 다시 그려짐(SwiftUI 그래프 갱신·배치), 카운터 시계 `TimelineView`, 날씨 사이드바 구간 재계산, 경로 투영 갱신, 화랑이 장면. → **멈칫의 원인은 가계부가 아니라 아래 깔린 홈 화면.**
  - 홈의 앞쪽 요소를 측정 스위치(`-benchHide=…`)로 모두 숨기면 가만히 731ms, 굴릴 때 1,303~1,352ms, 최대 프레임 53~75ms로 절반쯤 줄지만 남음(지도·`MapHomeView` 본문).
- 1차 수정: 날씨 사이드바가 그릴 때마다 하던 구간 묶기(`persistentSpans`)에 한 칸 캐시(`cachedPersistentSpans`, 날·시간대·기준·날씨 값이 같으면 재사용). 한 표본에서 이 계산이 18초 중 약 290ms였음(날씨 값이 있을 때). 결과 동일성 시험 추가.
- 시험: `MapHomeLiveMapTests`·`TimeScaleTests`·`LedgerTests` 등 616건 통과(`test-cache.log`), 구조 지표 통과.
- 하지 않은 것: 홈 화면을 가계부가 덮는 동안 멈추는 본 수정(방식은 대표 결정 대기), 실기기 측정, Release 빌드 수치.

### SCG1115A01 · 단축어 추가 안내의 하단 단추 통일 (2026-11-15, 시뮬레이터)

- `BokkiGuideActions`(큰 단추 + 「이전 · 다음」 줄)를 문자용·알림용 추가 팝업(`BokkiPaymentAddPopup`)과 알림 따라 하기 창(`BokkiPaymentAutomationSetup`)이 함께 쓴다. 1쪽에서도 「이전」(비활성)·「다음」이 보이고, 큰 단추는 모든 쪽에서 강조 모양. 새 문구 없음.
- Debug 빌드 성공, 구조 지표 통과, 번역 `check.py` 실패 0.
- 화면 눈 확인은 못 함: 시뮬레이터 탭 조작이 불안정했고, 시험에서 그려 본 그림은 빈 화면으로 나옴. 대표 기기 확인 필요.

### ASM1115A01 · UIF1115A01 · AI 연결 화면 정리와 설정 목록 글자 통일 (2026-11-15 오후, 시뮬레이터)

- ASM1115A01: AI 연결 화면에서 「기록 공유」·「서버 보관 기간」·연동 키 구역을 없앰. 공유 수준은 저장된 값 그대로(AI 요청·승인 경로 유지). 30일로 둔 기기는 한 번 7일로 내리고 서버의 날들을 지워 다시 올림(`AssistantRetention.retireMonth`, 하루 기록 동기화 시작 때). 「새 키로 바꾸기」는 데이터 보호 화면 맨 아래 「AI 서버 기록 모두 지우기」로 옮김. 새 문구 4개 × 12개 언어, `check.py` 실패 0.
- UIF1115A01: AI가 할 수 있는 일·AI가 한 일·AI 규칙·단축어·Siri·받은 문자 화면에 다른 설정 목록과 같은 `.font(.taptionStyle(.subheadline))`(AI 규칙은 `tpListStyle`·줄 배경도), 「되돌리기」는 footnote 굵게.
- 시험: `AssistantRetentionRetireTests` 2건 등 Assistant 관련 70건 통과(`build/validation/SCG1115A01/test-asm2.log`). 전체 단위 시험 2,925건 중 1건 실패 — `MapHomeVectorRouteRenderingTests.testRoutesRemainVisibleAcrossZoomAndOffscreenRoundTrip`(66초 걸려 지도 스타일 재로딩을 못 봄). 그 묶음만 다시 돌리니 0.7초에 통과(`test-uif-route.log`) → 간헐 실패로 보고 이번 변경과 무관(지도 코드 안 건드림).
- 구조 지표 통과. 화면 눈 확인은 대표 기기 몫.

### LGS1115A01 · 가계부가 덮는 동안 홈 갱신 멈추기 (2026-11-15 오후, 시뮬레이터 Debug)

- 해결: `MapHomeLiveGate`(덮개 묶음, 지금은 가계부만)로 `isHomeLive`를 두고, 홈이 읽던 `latestSensorReading`·`liveRouteState` 45곳을 접근자로 바꿔 덮인 동안은 덮이기 직전 값을 읽게 함(관찰 무효화 끊김). 화면용 갱신 가드·카운터 시계·시간 레일·화랑이·하늘 그림·Apple 지도 내 위치 점을 덮인 동안 멈춤. 닫으면 `applyHomeVisibility`가 한 번에 따라잡음(경로 준비·투영·예상 경로·성장·초점). 곁 원인 둘: 위치마다 화면 밝기를 같은 값으로 다시 저장하던 것, 집 성장 기록을 매번 다시 쓰던 것 → 값이 바뀔 때만 씀. 센서 원본 저장은 계속(덮인 동안 `gps_fix` 25건 확인).
- 전후(이동 중, `simctl location` 초당 1회, `-autoBenchLedgerScroll`): 가만히 4초 CPU 1,458~1,843ms → 29~42ms, 40ms 넘는 프레임 23~24 → 0, 최대 128~216ms → 17ms. 굴릴 때 CPU 1,925~2,283ms → 626~692ms, 40ms 넘는 프레임 35~46 → 0~2. 위치 변화 없을 때 굴림 670~740ms → 590~612ms. 로그 `build/validation/LGS1115A01/gate4-*.log`(작업 가지에서 잼).
- 닫은 뒤: 5초 안에 경로 준비 9·예상 경로 8·카메라 5건이 돌고, 스크린샷에서 화랑이·경로·카운터가 최신 위치(`gate4-m3-after-close.png`). 닫은 뒤 1초 안의 따라잡기 프레임(최대 180~298ms)은 줄이지 않음.
- 새 시험 `MapHomeLiveGateTests` 5건. main에 합친 뒤 전체 단위 시험 2,930건, 건너뜀 25, 실패 0(`merged-unit-1.log`). 구조 지표·import 경계 통과.
- 닫혀 있을 때 바뀔 수 있는 곳: 나침반 모드에서 가계부를 열면 방향 센서가 멈췄다 닫으면 다시 켜짐, 재생은 가계부를 열면 멈춤.
- 하지 않은 것: 실기기 체감·측정, Release 수치, UI 시험. 다른 전체 화면 덮개(여행 홈 등)는 아직 연결하지 않음.

### LGS1115A01 · 아이폰 11 Pro 실기기 확인 (2026-11-15 오후, 대표 지시 「아이폰11로 검증」)

- 같은 측정 모드(`-autoBenchLedgerScroll`, 기록 300건을 넣고 가계부를 열어 4초씩 굴린 뒤 지움)를 고치기 전 판(`cdfbdc95`)과 고친 판(`543452d3`)을 Debug로 차례로 설치해 2회씩 잼. 기기는 집에 놓여 있어 이동 없음. 아이폰 11은 60Hz라 4초 = 240프레임. 로그 `build/validation/LGS1115A01/device/bench-*.log`.
  - 굴릴 때(3구간 × 2회): 고치기 전 그려진 프레임 129~220, 20ms 넘는 프레임 17~101, 40ms 넘는 프레임 2~36, 최대 55~93ms. 고친 뒤 238~239, 20ms 넘는 프레임 **0**, 최대 17~18ms(6구간 모두).
  - 가만히 열어 둠 4초: 메인 스레드 CPU 고치기 전 1,346~1,451ms → 고친 뒤 88·387ms(2회째는 시작 직후 한 프레임 277ms).
  - 닫은 뒤 5초: 20ms 넘는 프레임 9~12, 최대 84~102ms(따라잡기 비용, 줄이지 않음).
- 기기 단위 시험(`LedgerTests`·`LedgerDayGroupingTests`·`MapHomeLiveGateTests`·`MapHomeLiveMapTests`·`AssistantRetentionRetireTests`·`AssistantRelayTests`·`TripShareLedgerTests`·`TripShareFoundationTests`): 185건, 실패 0(`device/unit.log`).
- 아이폰 11에는 지금 HEAD의 Debug 판이 깔려 있음(이전 TestFlight 판 위에 덮음). 이동 중 측정·눈 확인(단축어 안내·AI 연결·글자 통일)은 하지 않음.

### TPY1115A01 · 이체·입금 기록에 보낸 사람·받는 사람 이름 (2026-11-15 저녁, 시뮬레이터)

- 변경: `LedgerMessageParser.transferParty`(`TaptionPlan/Core/LedgerCapture.swift`)가 「○○님이 보냈어요」·「○○님에게」·「○○ → 내 통장」·은행 문자의 이름 조각(문장형 안내문은 제외)에서 상대 이름을 읽음. 가게 칸이 없는 문자 규칙(AI가 보탠 은행 입금 규칙 등)과 「확인 필요」로 가는 이체에서 은행 이름 대신 그 이름을 제목으로(`LedgerIntents.swift`). 지출·수입으로 넣을지 판단과 저장 형식은 그대로. 이미 들어간 기록은 바꾸지 않음.
- 단위 시험(지정 시뮬레이터, Debug): `LedgerReviewTests`·`LedgerMessageAccuracyTests`·`LedgerTests` 59건 통과(`build/validation/TPY1115A01/unit-3.log`). 첫 실행에서 안내문 「고객님이 요청하신 이체…」의 「요청하신」을 이름으로 읽어 1건 실패(`unit-1.log`) → 문장형 글은 조각으로 찾지 않게 고침. 두 번째 실행은 시뮬레이터 앱 실행 오류로 시험 전 중단(`unit-2.log`), 세 번째 통과.
- 구조 지표·import 경계 통과. 새 화면 문구 없음.
- 확인하지 못한 것: 실제 은행 문자 형식(견본은 흔한 꼴을 지어낸 것), 대표 기기에서 새 입금 문자가 이름으로 들어오는지.
- 디스크: 시작 때 남은 공간 117MB로 명령이 돌지 않아 대표 승인(객관식 「중간 산출물만 지우기」)으로 Xcode DerivedData, `build/*-archive-dd`, `build/validation/LGS1115A01/device/dd-*`, `build/validation/TSH1114A26/reldd`, 모든 `.xcresult`를 지움 → 약 32GB 남음. 로그·보고서·xcarchive는 남김.

### TFB1115A346 · TestFlight 346 (2026-11-15 저녁)

- 담긴 것: LGS1115A01(가계부 스크롤 멈칫), SCG1115A01(단축어 안내 하단), ASM1115A01(AI 연결 화면 정리), UIF1115A01(설정 목록 글자 통일), TPY1115A01(이체 상대 이름).
- `release.sh --yes --request-id TFB1115A346` 종료 코드 0: 처리 상태 VALID, 「TP Taption Plan 내부 테스트」 그룹 연결 확인, 테스터 1명(`build/validation/TFB1115A346/testflight-report.json`). 서버 변경 없음.
- 기기 설치·화면 확인은 하지 않음.

### TPY1115A01 · 아이폰 11 Pro 기기 시험 (2026-11-15 저녁)

- 기기: 아이폰 11 Pro(실기기, 잠금 `/tmp/bokki-device-…lock` 잡고 시험 뒤 풂). 코드: `ee3b93ca`(빌드 346과 같은 코드)의 Debug.
- 단위 시험 66건 통과, 실패 0(`build/validation/TPY1115A01/device/unit-iphone11.log`): `LedgerReviewTests` 8(이체 상대 이름 포함)·`LedgerMessageAccuracyTests` 17·`LedgerTests` 34·`MapHomeLiveGateTests` 5·`AssistantRetentionRetireTests` 2.
- 시험 때문에 기기의 앱이 Debug 판으로 바뀜(TestFlight 346이 깔려 있었다면 그 위에 덮어씀). 실제 은행 문자 수신·화면 눈 확인은 하지 않음. 기기용 중간 빌드 폴더는 디스크 때문에 지움.

### TPY1115A01 · 이미 들어간 이체·입금 제목 고치기 (2026-11-15 저녁, 시뮬레이터)

- 대표 지시 「이미 들어간 카카오뱅크 입금도 이름으로 바꿔줘」. `LedgerTransferRename`(`LedgerReview.swift`): 앱이 앞으로 올 때마다(통행료·요금 맞추기와 같은 자리) 받은 문자함(7일)의 「넣음」 글에서 상대 이름을 읽고, 같은 금액·10분 안에 만들어진 결제 문자 기록 가운데 제목이 은행·규칙 이름(제목=메모, 카드사 이름, ~은행·뱅크·페이·금고)인 것만 그 이름으로 바꿈. 은행 이름은 메모에 남김.
- 단위 시험 60건 통과(`build/validation/TPY1115A01/unit-4.log`): 새 시험은 은행 이름 입금만 고치고 가게 기록·시각이 먼 글·이미 고친 기록은 두는지.
- 제한: 받은 문자함은 7일만 남으므로 11-15 14:24 입금은 11-22 전에 새 빌드가 대표 기기에 깔려야 고쳐짐. 그 원문에 이름이 없거나 못 읽는 꼴이면 바뀌지 않음(원문은 기기에만 있어 확인 못 함).

### TFB1115A347 · TestFlight 347 (2026-11-15 저녁)

- 담긴 것: 346 + TPY1115A01 이미 들어간 이체·입금 제목 고치기(`LedgerTransferRename`).
- `release.sh --yes --request-id TFB1115A347` 종료 코드 0: VALID, 「TP Taption Plan 내부 테스트」 그룹 연결, 테스터 1명(`build/validation/TFB1115A347/testflight-report.json`). 서버 변경 없음. 아카이브용 중간 폴더는 디스크 때문에 지움.
- 대표 기기 설치·기존 입금 제목 변경 확인은 하지 않음(받은 문자함 7일 안, 11-22 전에 깔아야 함).

### HUX1116A01 · 메인 홈 화면 UI·UX 검토와 시안 (2026-11-16)

- 만든 것: `docs/HOME_UX_REVIEW.md`(지금 구조·기존 진단 대조·참고 앱·제안 8개·물음 초안), `design/HUX1116A01/preview.html`(제안별 「지금 → 바꾼 뒤」 9쌍, 한 파일, 외부 자원 없음), `AGENTS.md` 문서 위치 한 줄. 앱 Swift 코드는 바꾸지 않음.
- 근거: 커밋 `b5e79263`의 홈 코드를 읽어 정리. 핵심 몇 곳(여행 단추 그림, 날짜 배지 동작, 달력 날짜 누르기, 홈 배치 고정, 아래 메뉴 글자, 메뉴 상태 문구)은 해당 줄을 직접 다시 확인. 나머지 크기·개수는 조사 결과를 옮긴 것이고 줄마다 다시 세지는 않음.
- 시안 확인: 앱 안 브라우저로 열어 9개 구역·그림 19장이 그려지고 콘솔 오류 없음, 밝은·어두운 화면 전환을 눈으로 확인.
- 하지 않은 것: 앱 빌드·시뮬레이터·기기 확인(요청 범위 밖). 시안은 코드를 읽고 그린 그림이라 실제 화면과 세부가 다를 수 있음. 어두운 화면 색은 시안용으로 지어낸 값. 참고 앱은 직접 써 보지 않고 공개 자료 기준. 좁은 폭(휴대폰)에서 시안 페이지 배치는 확인하지 않음.

### HUX1116A02 — 홈 제안 1·2·3 (터치 영역·집 이름표·기록 없는 날/권한 띠)
- 단위 시험: `MapHomeLiveMapTests` 96개 실행, 실패 0, `** TEST SUCCEEDED **` (시뮬레이터 99AC6F35, 병렬 끔). 시험 빌드(Debug)가 같은 실행에서 통과. 로그 `build/validation/HUX1116A02/unit-1.log`.
- 첫 실행은 `MapHomeView+Support3.swift`의 옵셔널 폭 오류로 실패해 고친 뒤 다시 통과.
- l10n `check.py` 실패 0, 구조 검사 통과.
- 제한: 실기기·눈으로 본 확인은 아직 없음. 아래 막대 글자 최소 배율, 「가장 가까운 기록 날로 가기」는 달력 열기로 단순화.

### HUX1116A03 — 홈 제안 4 (달력 날짜 고르면 시트 낮춤, 「날짜 줄 늘 펼치기」 시험 옵션)
- 단위 시험: `MapHomeLiveMapTests` 96개 실행, 실패 0, `** TEST SUCCEEDED **` (시뮬레이터 99AC6F35, 병렬 끔). 같은 실행에서 Debug 시험 빌드 통과. 로그 `build/validation/HUX1116A03/unit-1.log`.
- 구조 지표 통과, l10n `check.py` 실패 0.
- 제한: 시트 낮춤·뒤 지도 만지기·「오늘」 칸은 화면 시험·기기 눈 확인을 하지 않음. 새 동작 전용 단위 시험 없음(보기 코드만 바뀜).

### HUX1116A04 — 홈 제안 5 (할 일 판 탭 개수)
- 단위 시험: `MapHomeLiveMapTests` 96개 + `LedgerTests` 34개, 합 130개 실패 0, `** TEST SUCCEEDED **` (시뮬레이터 99AC6F35, 병렬 끔). 같은 실행에서 Debug 시험 빌드 통과. 로그 `build/validation/HUX1116A04/unit-1.log`.
- 구조 지표 통과, l10n `check.py` 실패 0.
- 제한: 탭 줄 모양·긴 언어 잘림 여부는 눈으로 보지 않음(기기·화면 시험 없음). 「AI」 탭 개수는 넣지 않음.

### HUX1116A05 — 홈 제안 6·7 (홈 사용법·첫 세 번 길잡이·₩ ＋·메뉴 찾기·최근·시트 전 메뉴 닫기)
- 단위 시험: `MapHomeLiveGateTests` 10 + `MapHomeLiveMapTests` 96 + `LedgerTests` 34 = 140개 실패 0, `** TEST SUCCEEDED **` (시뮬레이터 99AC6F35, 병렬 끔, 파생 데이터는 워크트리 `build/dd-hux`). 같은 실행에서 Debug 시험 빌드 통과. 로그 `build/validation/HUX1116A05/unit-4.log`.
- 앞선 실행: unit-1(LiveMap·Ledger 130개 통과, LiveGate 빠짐), unit-2(LiveGate 10개 중 메뉴 찾기 1개 실패 — 「·」 기호를 거르지 않음 → 글자·숫자·₩만 비교하게 고침), unit-3(외장 볼륨 공간 없음으로 결과 저장 실패, 시험 결과 아님).
- 바로잡음: HUX1116A02~A04 기록의 단위 시험에는 `MapHomeLiveGateTests`(안내 띠 시험 2개 포함)가 빠져 있었음. 이번 unit-4에서 그 2개를 포함해 통과.
- 구조 지표 통과, l10n `check.py` 실패 0.
- 제한: 화면·기기 눈 확인 없음(찾기 칸·최근 줄·사용법 시트·₩ ＋·길잡이 띠 모두 보지 않음).

### HUX1116A06 — 홈 제안 8 (하루 요약 띠, 시험 옵션·기본 끔)
- 단위 시험: `MapHomeLiveGateTests` 11 + `MapHomeLiveMapTests` 96 + `LedgerTests` 34 = 141개 실패 0, `** TEST SUCCEEDED **` (시뮬레이터 99AC6F35, 병렬 끔, 파생 데이터 `build/dd-hux`). 같은 실행에서 Debug 시험 빌드 통과. 로그 `build/validation/HUX1116A06/unit-2.log`.
- 첫 실행(unit-1)은 `LedgerMoney.text`를 MainActor 밖에서 불러 컴파일 오류 → 정책에 `@MainActor`를 붙여 고침.
- 구조 지표 통과, l10n `check.py` 실패 0.
- 제한: 띠를 켠 화면·사진 반달과의 겹침·하루 요약 열림은 눈으로 보지 않음(기기·화면 시험 없음).

### TVY1116B01 · 여행 모드 B안 「지도 + 날짜 보드」 (2026-11-16 새벽, 시뮬레이터)

- 넣은 것: ① 코스 줄을 길게 눌러 일차 칩에 놓으면 그 날 코스 끝으로 옮김(`TravelDayBoard.swift`), 편집기 「⋯」 메뉴에 「다른 날로…」(날짜 목록) ② 그날 코스의 「동선 정리」 단추(`TravelCourseSort.swift`, 가장 가까운 이웃 + 2-opt, 직선 거리) ③ 여행 시작일을 바꾸면 일정이 함께 옮겨지는 것은 이미 `TravelNewTripSheet.create` → `shiftTravelTrip`이 묻지 않고 함(공유 여행은 막음). 대표 객관식 답(2026-11-16) 「지금처럼 묻지 않기」라 코드는 그대로 두고 세부 계획까지 따라가는지 보는 시험만 더함. 예약·잠을 다른 날로 옮길 때는 대표 답 「시각 그대로, 날만 바꾸기」. 저장 형식은 바꾸지 않음.
- 단위 시험: `TravelDayBoardTests` 14건 통과·실패 0(`build/validation/TVY1116B01/tests-2.log`, 지정 시뮬레이터 99AC6F35, `-parallel-testing-enabled NO`). 정렬(가까운 순서·첫 곳 유지), 예약·숙소·잠·이동·항공·캘린더 고정·핀 없는 곳 제자리, 고정된 곳을 넘지 않음, 이미 가까운 순서면 nil, 시각 다시 잡기, 무작위 40판에서 길어지지 않음, 다른 날로 옮길 분(끝에 붙이기·빈 날 09:00·예약과 잠은 시각 유지), 저장소까지 세부 동반과 되돌리기 한 걸음, 동선 정리 적용·되돌리기, 날짜 통째 옮기기에 세부 동반. 다른 시험 묶음(전체 단위 시험·화면 시험)은 돌리지 않음.
- 앱 Debug 빌드: 위 시험의 시뮬레이터용 Debug 빌드 성공(오류 0). 기기용(generic iOS) 빌드는 하지 않음.
- 시뮬레이터 화면(`build/validation/TVY1116B01/1~8-*.png`, 이미 있던 시험 여행 「후쿠오카 2박 3일」): 1일차 「규슈 국립박물관」을 길게 눌러 「2일차」 칩에 놓음 → 1일차에서 빠지고 2일차 저녁 뒤 20:15(잠 앞)에 35분 그대로 붙음, 되돌리기 줄 「→ 2일차 11/21 규슈 국립박물관」, 되돌리기로 원래 자리 복귀. 목록 안에서 끌어 순서 바꾸기도 전처럼 됨(끌기와 함께 동작). 「동선 정리」를 누르면 「이동 거리 약 16.9 km → 16.8 km (직선 거리 기준)…」 창과 취소·바꾸기. 편집기 「⋯」에 「다른 날로…」 줄. 시험 여행은 모두 되돌려 원래 순서로 둠.
- 화면에서 하지 않은 것: 「바꾸기」를 눌러 동선을 실제로 반영, 「다른 날로…」에서 날을 골라 옮기기, 「이미 가까운 순서입니다」 창, 공유 여행(방에 쓰기·잠금), 영어·12개 언어 화면, 넓은 화면·가로, 실기기. 앞의 둘은 단위 시험이 저장소까지 확인함.
- 번역: `scripts/l10n/check.py` 실패 0(새 문구 5개 × 12개 언어). `extract.py`가 만든 `source.json`은 다른 갈래와 충돌을 피하려고 커밋하지 않음 → 합친 뒤 메인 세션이 `extract.py` → `check.py` → `generate.py`.
- 겪은 일: 빌드 잠금을 02:59까지 다른 세션들이 쥐었고 맥 여유가 6.6GB까지 줄어 빌드를 미룸. 대표 지시(공지)로 외장 작업 볼륨 `/Volumes/TaptionPlanWork/dd/TVY1116B01`에 빌드했고 끝난 뒤 그 폴더와 `sim/TVY1116B01`을 지움(약 2.6GB). HFS+ 볼륨에서는 Xcode 컴파일 캐시(`CompilationCache.noindex`)가 37GB를 통째로 잡아 40GB짜리 전용 볼륨이 꽉 찼음 → `COMPILATION_CACHE_ENABLE_CACHING=NO`로 돌리니 2.6GB.
- 알고 둘 것: 일차가 많아 칩이 화면 밖에 있으면 끌어서는 닿지 않음(메뉴로), 옮긴 일정이 길면 자정을 넘을 수 있음(길이를 줄이지 않음), 동선은 직선 거리이고 예약·숙소·잠·이동·항공을 넘어 바꾸지 않아 줄어드는 폭이 작을 수 있음, 핀 없는 곳은 순서만 제자리(시각은 밀릴 수 있음), 공유 여행에서는 옮겨도 되돌리기 줄이 없음(기존 결정).

### HUX1116A02~A06 — main(3697d4b3) 합친 뒤 재시험
- 합침 커밋 `ef62e5fc`. 충돌: l10n 번역 12개(양쪽 문구 모두 살림, `extract.py` 다시 돌림)·`temp.md`·`test.md`(양쪽 기록 유지).
- 단위 시험: `MapHomeLiveGateTests` 11 + `MapHomeLiveMapTests` 96 + `LedgerTests` 34 = 141개 실패 0, `** TEST SUCCEEDED **`, 같은 실행에서 Debug 시험 빌드 통과(시뮬레이터 99AC6F35). 로그 `build/validation/HUX1116A06/merge-1.log`.
- l10n `check.py` 실패 0. 구조 지표 「총 줄 수 +10% 초과」 실패는 main 단독에서도 같음(248,597줄) — 이 브랜치 몫 아님.
- 실기기 시험 없음.

### SRCH1121A01 — 도시 팩 Algolia 검색(1순위) 서버·앱
- 서버: `src/algolia.js`(색인 레코드·배치 색인·이전 버전 삭제·설정·동의어·Secured Key·키 발급 한도), 라우트 `/search/packs/key`(검색 키)·`/search/packs/index`·`/search/packs/settings`(주인 키). `test/algolia.test.mjs` 9건, 서버 전체 349건 통과. 키 원문은 어디에도 없고 가짜 값만 씀.
- 앱: `TripPackSearch.swift`(Algolia 우선, 오프라인·키 없음·시간 초과·빈 결과는 기기 팩 검색으로 폴백, 디바운스 400ms·캐시 10분·하루 60회 상한, 처방 경로 제외, 병원·약국 오래된 정보 표시, 거리 정렬은 기기에서). `TripPackSearchTests` 9건 + `TripPackTests` 통과(새 시뮬레이터 SRCH-STL, `** TEST SUCCEEDED **`). 좌표·위치는 보내지 않음.
- 미완: 여행 팩 검색 화면(UI 연결)은 도시 팩 목록·일정 칸 화면(ARCH 2단계)이 생긴 뒤. 배포·키 등록·Algolia 인덱스 초기 설정은 대표 승인 후.

### TFB1121A02 — TestFlight 빌드 361
- 로컬 전체 단위 시험 3,316건 실패 0(`** TEST SUCCEEDED **`, 첫 실행의 `SensorDayStoreTests` 30일 부하 p95 속도 시험 1건은 부하로 흔들려 단독·재실행에서 통과). CI는 `eef70c8c`까지 전부 성공.
- 사전 점검 → 아카이브 → 업로드 → 처리 상태 VALID → 내부 그룹 연결 확인. 보고서 `build/validation/TFB1121A02/testflight-report.json`(git 제외).
- 담긴 것: CI 컴파일·시험 환경 수정, 도시 팩 Algolia 검색 서비스(화면 연결 전), AI 대화 화면(서버 Bedrock 배포 전이라 안내 문구만), 앱 스타일 고르기 시트, AI 화면 번역 12개 언어, 새 알림 단축어 링크, **PostHog 키 포함**(로그 업로드 켜짐).
- 실기기 시험 없음.
