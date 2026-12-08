# Bedrock 개선과 모델 비교 (BRK1208A01)

브리지 `20261208-0952-bedrock-optimization.md`. 기본 모델은 바꾸지 않았습니다. 이 문서는 ① 모델을 바꾸지 않고 넣은 개선 ② 모델 비교(A/B)를 돌리는 방법 ③ 모델을 바꿀 때 고칠 곳을 적습니다.

## 1. 모델을 바꾸지 않고 넣은 개선 (`/ai/command`)

| 항목 | 지금 동작 | 코드 |
| --- | --- | --- |
| 프롬프트 순서 | 역할·규칙·출력 형식·동작 목록(고정부)이 앞, 요청마다 바뀌는 문맥과 `Server facts`가 맨 뒤. 문맥이 달라도 앞부분은 글자 하나까지 같아 Nova의 암묵 프롬프트 캐시에 맞는다 | `ai-gateway.js` `commandPrompt` |
| 도구 호출 강제 | Converse `toolConfig` + `toolChoice: any`로 `bokki_reply`를 받는다(원래 있던 동작). 도구 호출로 읽지 못한 답은 **한 번만** 다시 받고, 또 실패하면 `502 ai_no_reply`에 `reason`(`no_tool_call`·`truncated`)과 `retried:true`를 실어 그대로 돌려준다. 글 속 JSON을 찾아 쓰지 않고, 실패는 횟수를 깎지 않는다 | `ai-gateway.js` `runCommand` |
| 계산은 서버가 | 오늘 기록 수·일정 수·메모 수, 오늘·어제 지출·수입·차액·걸음, 기록 유무(`hasTodayData`), 기기가 찾은 결과의 건수·값을 서버가 계산해 `Server facts` 한 줄로 넣는다. 숫자와 참·거짓만 담는다 | `ai-gateway.js` `computedFacts` |

- 프롬프트·응답·사용자 기록은 지금처럼 로그에 남기지 않습니다.
- `/ai/converse`(옛 대화 길)는 `toolChoice: auto`와 글 읽기 보조가 그대로입니다. 강제로 바꾸면 Nova에서 답 형식 오류(424)가 늘 수 있어 실제 호출로 견준 뒤 바꿉니다(미적용).
- 실제 응답 전후 비교(지출·일정·합계)는 자격 증명이 있는 곳에서만 할 수 있어 아직 하지 않았습니다.

## 2. 모델 비교(A/B) 돌리기

`server/trip-relay/scripts/ab-bedrock.mjs`가 운영 프롬프트·도구를 그대로 써서 가짜 문맥 20문항(유형 8가지)을 모델마다 3번씩 돌리고, 지연 중앙값·형식 준수(도구 호출로 읽힌 횟수)·토큰·추정 지출을 표로 씁니다. 정확성·한국어 점수 칸은 비워 두고 사람이 채웁니다.

```sh
cd server/trip-relay
node scripts/ab-bedrock.mjs --dry-run                 # 호출 없이 문항·모델만
AWS_ACCESS_KEY_ID=… AWS_SECRET_ACCESS_KEY=… \
  node scripts/ab-bedrock.mjs --out ../../build/validation/BRK1208A01
```

- 호출 240회(20문항 × 4모델 × 3회). 비용은 대표 AWS 계정에서 나가므로 **대표 확인 뒤** 돌립니다.
- 「Nova Lite 서울」의 모델 ID·지역(`MODELS.seoul`)은 미확인입니다. 콘솔에서 확인한 값으로 고친 뒤 돌립니다.
- 단가표(`ai-pricing.js`)에 없는 모델의 추정 지출은 「미확인」으로 나옵니다. 0으로 채우지 않습니다.
- 결과: `ab-result.md`(표), `ab-result.csv`. 가짜 문맥에 대한 답만 들어 있습니다.

## 3. 모델을 바꿀 때 고칠 곳 (대표 결정 뒤)

| 바꿀 것 | 곳 |
| --- | --- |
| 모델 ID | Worker 변수 `AWS_BEDROCK_MODEL_ID`(없으면 `bedrock.js` `DEFAULT_MODEL_ID` = Nova Lite) |
| 지역 | Worker 변수 `AWS_REGION` |
| 단가 | `ai-pricing.js` `AI_PRICING`에 새 모델 줄(없으면 월 예산에서 「확인 불가」로만 센다) |
| Nova 전용 설정 | `ai-providers/bedrock.js` `isNovaModel`(temperature 0·topK 1). Claude로 바꾸면 자동으로 빠진다 |
| 프롬프트 | `ai-gateway.js` `commandPrompt`·`AGENT_GUIDE`. 모델을 바꿔도 고정부 순서는 유지 |

- Claude는 과금 경로가 다릅니다(AWS Marketplace 3P). 크레딧 적용 여부는 콘솔 `Billing → Credits → Applicable products`에서만 확인되며 **미확인**입니다.
- 크레딧 만료일도 미확인입니다.
