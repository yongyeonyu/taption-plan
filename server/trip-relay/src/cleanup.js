// CLN1124A01(리뷰 S7): 하루 한 번 cron(`scheduled`)으로 D1의 만료 행·보관 기간이 지난 행을 지운다(대표 결정 2026-11-24).
// - 지우는 기준은 이미 약속·코드에 있는 보관 기간뿐이다. 이 파일이 보관을 줄이지 않고, 만료 전 행은 지우지 않는다.
//   kv_entries: 만료 시각이 지난 행(읽기에서 이미 「없음」인 행) · misclass_samples·unknown_merchants: 1년(각 모듈의 retentionMs)
//   device_usage_daily·device_ai_route_daily: 35일(REPORT_LIMITS.keepDays, 보고할 때 지우던 것과 같은 날짜 경계)
//   ai_tasks: 마지막으로 바뀐 지 30일이 지난 줄(아래 AI_TASK_KEEP_DAYS). 끝나지 않은 줄은 선점이 살아 있으면 남긴다.
// - 지우지 않는 표: voyage_usage(누적 토큰 상한을 이 합계로 판정한다), user_ai_quotas·merchant_rules·agent_tokens·system_ai_config(현재 상태),
//   ai_learning_events·ai_feedback_logs(보관 기간이 아직 정해지지 않았다 — 대표 결정 전에는 손대지 않는다).
// - 한 번에 지우는 양을 묶는다: 표마다 batch행씩, 표당 perTable행, 전체 maxRows행까지. 남은 것은 다음 날 이어서 지운다.
//   D1 무료 하루 행 쓰기(10만) 가운데 KV_DAILY_WRITE_BUDGET(8만) 밖의 여유 안에 들도록(인덱스 쓰기 포함) 작게 잡았다.
// - 내용·식별자는 읽지도 기록하지도 않는다. 결과는 표 이름별 지운 수뿐이다.
import { DAY_MS } from "./time-units.js";
import { REPORT_LIMITS } from "./api-usage.js";
import { CLASSIFIER_LIMITS } from "./classifier.js";
import { TOMBSTONE } from "./d1kv.js";
import { MERCHANT_LIMITS } from "./merchants.js";
import { usageDay } from "./voyage.js";
import { CREDIT_KEEP_DAYS } from "./ai-usage.js";

/**
 * ai_tasks 보관(일). 약속된 기간이 없는 표라 가장 긴 쓰임보다 넉넉히 둔다: 앱 오프라인 큐의 같은 reqId 재전송(맡긴 말은 3일 뒤 지움, PRIVACY.md)과
 * 운영 통계(`/ai/admin/stats`의 7일 처리량, 외부 AI 판정의 7일 창)보다 길다.
 */
export const AI_TASK_KEEP_DAYS = 30;
export const CLEANUP_LIMITS = Object.freeze({ batch: 500, perTable: 2_000, maxRows: 6_000 });

/** 지울 일 목록. where는 rowid 부분 질의에 들어가는 조건, args는 그 인자. 순서대로 돈다. */
export function cleanupJobs(now, { legacyKv = false } = {}) {
  const usageBefore = usageDay(now - REPORT_LIMITS.keepDays * DAY_MS);
  return [
    // 옛 KV(PLANS)가 아직 묶여 있으면 만료된 「삭제 표식」과 옛 KV에 없는 미니앱 세션을 지운다(값 행을 지우면 옛 KV 값이 읽기에서 되살아날 수 있다, d1kv.js).
    legacyKv
      ? { table: "kv_entries", where: "expires_at IS NOT NULL AND expires_at <= ? AND (value = ? OR key GLOB ?)", args: [now, TOMBSTONE, "mini-session:*"] }
      : { table: "kv_entries", where: "expires_at IS NOT NULL AND expires_at <= ?", args: [now] },
    { table: "misclass_samples", where: "received_at < ?", args: [now - CLASSIFIER_LIMITS.retentionMs] },
    { table: "unknown_merchants", where: "last_at < ?", args: [now - MERCHANT_LIMITS.retentionMs] },
    { table: "device_usage_daily", where: "day < ?", args: [usageBefore] },
    { table: "device_ai_route_daily", where: "day < ?", args: [usageBefore] },
    { table: "ai_tasks", where: "updated_at < ? AND (status IN ('done', 'failed') OR claim_until IS NULL OR claim_until < ?)", args: [now - AI_TASK_KEEP_DAYS * DAY_MS, now] },
    // CRD1128A01 1-2: 사용량·스냅샷·경고는 800일(설계서 6절). 표가 아직 없으면(0008 전) 건너뛴다.
    { table: "ai_usage_daily", where: "day < ?", args: [new Date(now - CREDIT_KEEP_DAYS * DAY_MS).toISOString().slice(0, 10)] },
    { table: "credit_snapshots", where: "day < ?", args: [new Date(now - CREDIT_KEEP_DAYS * DAY_MS).toISOString().slice(0, 10)] },
    { table: "credit_alerts", where: "first_at < ?", args: [now - CREDIT_KEEP_DAYS * DAY_MS] },
  ];
}

const changesOf = (result) => Number(result?.meta?.changes ?? result?.changes ?? 0);

/**
 * 한 번 돈다. 돌려주는 값: { deleted: {표: 수}, failed: [표], total }.
 * 표가 아직 없거나(마이그레이션 전) 질의가 실패하면 그 표만 건너뛰고 다음 표로 간다.
 */
export async function runCleanup(env, now, limits = CLEANUP_LIMITS) {
  const db = env?.RELAY_DB;
  const out = { deleted: {}, failed: [], total: 0 };
  if (!db) return out;
  for (const job of cleanupJobs(now, { legacyKv: Boolean(env.PLANS) })) {
    let removed = 0;
    try {
      while (removed < limits.perTable && out.total + removed < limits.maxRows) {
        const size = Math.min(limits.batch, limits.perTable - removed, limits.maxRows - out.total - removed);
        // SQLite·D1의 DELETE에는 LIMIT이 없어 rowid 부분 질의로 묶는다.
        const result = await db.prepare(`DELETE FROM ${job.table} WHERE rowid IN (SELECT rowid FROM ${job.table} WHERE ${job.where} LIMIT ?)`)
          .bind(...job.args, size).run();
        const n = changesOf(result);
        removed += n;
        if (n < size) break;
      }
    } catch {
      out.failed.push(job.table);
    }
    out.deleted[job.table] = removed;
    out.total += removed;
    if (out.total >= limits.maxRows) break;
  }
  return out;
}
