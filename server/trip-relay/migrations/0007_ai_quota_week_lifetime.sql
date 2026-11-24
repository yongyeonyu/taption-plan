-- QTA1124A01: 서버 AI 주 한도·평생 상한·월 지출 누적·베타 권한·라우팅 감사. 사용자 식별자는 기존 owner_hash 규칙 그대로.
-- 옛 칸(day_key·daily_cloud_count·month_key·monthly_cloud_count)은 지우지 않는다(지난 값·되돌리기 여지). 코드에서만 쓰지 않는다.
-- 7일 창은 첫 호출 기준 고정 창이다(호출마다 행을 남기지 않으려고). 시각은 모두 epoch 밀리초.
ALTER TABLE user_ai_quotas ADD COLUMN week_started_at INTEGER NOT NULL DEFAULT 0;   -- 7일 창 시작. 0이면 아직 창 없음
ALTER TABLE user_ai_quotas ADD COLUMN week_count     INTEGER NOT NULL DEFAULT 0;   -- 이번 창에서 성공한 서버 AI 호출 수
ALTER TABLE user_ai_quotas ADD COLUMN lifetime_count INTEGER NOT NULL DEFAULT 0;   -- Pro 구매 1건당 누적(무료·베타는 세지 않음)
ALTER TABLE user_ai_quotas ADD COLUMN pro_ref        TEXT;                         -- 마지막으로 인정한 구매 참조(SHA-256("pro|" + 거래 ID) 앞 32자)
ALTER TABLE user_ai_quotas ADD COLUMN spend_key      TEXT NOT NULL DEFAULT '';     -- 지출을 센 달(YYYY-MM, UTC)
ALTER TABLE user_ai_quotas ADD COLUMN spend_micros   INTEGER NOT NULL DEFAULT 0;   -- 그 달 이 사용자의 추정 지출(마이크로달러)
ALTER TABLE user_ai_quotas ADD COLUMN spend_unknown_calls INTEGER NOT NULL DEFAULT 0; -- 그 달 단가표에 없는 모델로 성공한 호출 수(0으로 채우지 않고 따로 센다)
ALTER TABLE user_ai_quotas ADD COLUMN beta_access    INTEGER NOT NULL DEFAULT 0;   -- 1이면 베타 기간 Pro 동등 권한(구매 아님)
ALTER TABLE user_ai_quotas ADD COLUMN beta_updated_at INTEGER;                     -- 베타 플래그를 마지막으로 바꾼 시각(사람 정보 없이)
ALTER TABLE user_ai_quotas ADD COLUMN beta_notice_sent TEXT NOT NULL DEFAULT '';   -- 베타 종료 예고를 보낸 날(YYYY-MM-DD, UTC). 기기당 한 번
CREATE INDEX IF NOT EXISTS user_ai_quotas_week ON user_ai_quotas (week_started_at);

-- 기기가 하루 한 번 보고하는 AI 라우팅 횟수(숫자만). 문장·내용·좌표는 두지 않는다.
-- owner_hash는 device_usage_daily와 같은 SHA-256("usage|" + 주인 키)다.
CREATE TABLE IF NOT EXISTS device_ai_route_daily (
  owner_hash TEXT NOT NULL,
  day        TEXT NOT NULL,                 -- YYYY-MM-DD(기기 현지)
  route      TEXT NOT NULL CHECK (route IN ('on_device','server_blocked')),
  reason     TEXT NOT NULL,                 -- expense·bubble·plan·classify·short_summary·parse·normalize·freeform·travel·long_context·cross_app·other
  count      INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (owner_hash, day, route, reason)
);
CREATE INDEX IF NOT EXISTS device_ai_route_daily_day ON device_ai_route_daily (day, route, reason);
