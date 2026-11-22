#!/usr/bin/env node
// 야간 학습을 한 번 돌린다(AIG1122A01 Step 5). 크론·launchd에서 매일 밤 부르면 된다. --dry-run이면 후보를 올리지 않는다.
// 다음 시작점(since)은 tools/admin-console/ai-learning.state.json(git 제외)에 둔다. 풀린 기록은 어디에도 쓰지 않는다.
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { runNightly } from "./ai-learning.mjs";
import { readStore } from "./keys.mjs";
import { loadConfig } from "./server.mjs";

const STATE = join(dirname(fileURLToPath(import.meta.url)), "ai-learning.state.json");
const dryRun = process.argv.includes("--dry-run");
const state = existsSync(STATE) ? JSON.parse(readFileSync(STATE, "utf8")) : { since: 0 };
const result = await runNightly({ config: loadConfig(), store: readStore(), since: state.since ?? 0, cursors: state.cursors ?? null, dryRun, log: (line) => console.log(line) });
if (!result.ok) { console.error(result.message); process.exit(1); }
if (!dryRun) writeFileSync(STATE, JSON.stringify({ since: result.since, cursors: result.cursors, at: new Date().toISOString() }) + "\n", { mode: 0o600 });
console.log(JSON.stringify({ since: result.since, candidates: result.candidates.length, uploaded: result.uploaded, execution: result.summary.execution }));
