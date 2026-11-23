-- VYG1124A01: 의미 검색(Voyage AI) 토큰 계정. 날짜·모델·종류별 합계만 둔다.
-- 보낸 글·벡터·사용자 식별자는 이 표에도, 다른 어디에도 두지 않는다. 하루·누적 상한 판정은 이 표의 합계로 한다.
CREATE TABLE IF NOT EXISTS voyage_usage (
  day TEXT NOT NULL,                        -- YYYY-MM-DD(UTC)
  model TEXT NOT NULL,
  kind TEXT NOT NULL CHECK (kind IN ('embed', 'rerank')),
  tokens INTEGER NOT NULL DEFAULT 0,
  requests INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (day, model, kind)
);
