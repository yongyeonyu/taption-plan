#!/usr/bin/env node
// 도시 팩 검색 색인(SRCH1121A01)을 운영자 토큰으로 돌린다. 앱 주인 키가 없어도 된다.
//   node tools/admin-console/search-index.mjs tokyo:1 osaka:1
// 먼저 /search/admin/settings(색인 설정·동의어)를 적용하고, 도시마다 /search/admin/index {city, version}을 부른다.
// 팩은 R2 `packs/trip/<city>/<version>/items.json`에 먼저 올라가 있어야 한다. 토큰은 API 키 탭의 CLASSIFIER_ADMIN_TOKEN.
import { pathToFileURL } from "node:url";
import { adminCall } from "./ai-learning.mjs";
import { readStore } from "./keys.mjs";
import { loadConfig } from "./server.mjs";

export function parseTargets(args) {
  return args.map((arg) => {
    const match = /^([a-z0-9][a-z0-9-]{0,39}):(\d{1,7})$/.exec(arg);
    if (!match) throw new Error(`도시:판 모양이 아닙니다: ${arg}`);
    return { city: match[1], version: Number(match[2]) };
  });
}

export async function runIndex({ config, store, targets, fetcher = fetch, log = console.log }) {
  const settings = await adminCall(config, store, "/search/admin/settings", { method: "POST" }, fetcher);
  if (!settings.ok) return settings;
  log("색인 설정·동의어 적용");
  const results = [];
  for (const target of targets) {
    const result = await adminCall(config, store, "/search/admin/index", { method: "POST", body: target }, fetcher);
    if (!result.ok) return { ...result, results };
    log(`${target.city} v${target.version}: ${result.data?.indexed ?? 0}개 색인`);
    results.push({ ...target, indexed: result.data?.indexed ?? 0 });
  }
  return { ok: true, results };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  let targets;
  try { targets = parseTargets(process.argv.slice(2)); } catch (error) { console.error(error.message); process.exit(2); }
  if (!targets.length) { console.error("색인할 도시를 적으세요. 예: tokyo:1 osaka:1"); process.exit(2); }
  const result = await runIndex({ config: loadConfig(), store: readStore(), targets });
  if (!result.ok) { console.error(result.message); process.exit(1); }
}
