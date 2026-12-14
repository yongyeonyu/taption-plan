-- CRD1128A01 1-2: 크레딧·사용량 모니터링(docs/CREDITS_MONITORING_PLAN.md 6절). 새 표만 더한다. 기존 표·칸은 바꾸지 않는다.
-- 개인정보·좌표·기기 식별자 칸 없음. 크레딧 금액·만료일은 코드가 아니라 이 표의 행으로 둔다(공개 저장소에 적지 않음).

CREATE TABLE IF NOT EXISTS credit_grants (
  id TEXT PRIMARY KEY,
  service TEXT NOT NULL,
  label TEXT NOT NULL,
  kind TEXT NOT NULL CHECK (kind IN ('credit','free_quota','hard_cap')),
  amount REAL,
  unit TEXT NOT NULL,
  period TEXT NOT NULL CHECK (period IN ('total','month','day')),
  reset_zone TEXT,
  expires_on TEXT,
  verified TEXT NOT NULL CHECK (verified IN ('console','docs','code','stated','unknown')),
  zero_lock TEXT NOT NULL DEFAULT 'unknown' CHECK (zero_lock IN ('locked','open','unknown')),
  zero_lock_checked_on TEXT,
  note TEXT,
  updated_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS credit_snapshots (
  grant_id TEXT NOT NULL,
  metric TEXT NOT NULL,
  day TEXT NOT NULL,
  source TEXT NOT NULL CHECK (source IN ('server','provider','manual')),
  value REAL NOT NULL,
  unit TEXT NOT NULL,
  observed_at INTEGER NOT NULL,
  PRIMARY KEY (grant_id, metric, day, source)
);

-- 서버 AI 왕복을 날(UTC)·공급자·모델·길별로 합친다. 관문 지출(spend_month)은 그대로 정본이고 이 표는 나눠 보는 용도다.
CREATE TABLE IF NOT EXISTS ai_usage_daily (
  day TEXT NOT NULL,
  provider TEXT NOT NULL,
  model TEXT NOT NULL,
  path TEXT NOT NULL CHECK (path IN ('command','converse','fallback','ping')),
  calls INTEGER NOT NULL DEFAULT 0,
  failed INTEGER NOT NULL DEFAULT 0,
  input_tokens INTEGER NOT NULL DEFAULT 0,
  output_tokens INTEGER NOT NULL DEFAULT 0,
  micros INTEGER NOT NULL DEFAULT 0,
  unpriced_calls INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (day, provider, model, path)
);

CREATE TABLE IF NOT EXISTS credit_alerts (
  grant_id TEXT NOT NULL,
  period_key TEXT NOT NULL,
  level TEXT NOT NULL CHECK (level IN ('warn','saver','blocked','expiring')),
  first_at INTEGER NOT NULL,
  ack_at INTEGER,
  PRIMARY KEY (grant_id, period_key, level)
);
