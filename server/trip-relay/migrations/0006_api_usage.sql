-- API1124A01: 기기가 보고한 API 사용 수(숫자만). 내용·좌표·식별자는 두지 않는다.
-- owner_hash는 SHA-256("usage|" + 주인 키)라 다른 표의 해시와 이어지지 않는다.
CREATE TABLE IF NOT EXISTS device_usage_daily (
  owner_hash TEXT NOT NULL,
  day   TEXT NOT NULL,              -- YYYY-MM-DD(기기 현지)
  api   TEXT NOT NULL CHECK (api IN ('algolia_search','google_map_load')),
  count INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (owner_hash, day, api)
);
CREATE INDEX IF NOT EXISTS device_usage_daily_day ON device_usage_daily (day, api);
