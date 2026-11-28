#!/usr/bin/env node
// 앱에 넣는 영업소 바닥 목록(TOL1123A03)을 만든다: Packages/TaptionLedgerRules/Sources/TaptionLedgerRules/TollUnitBundled.swift.
//   node scripts/toll-units-bundle.mjs                 # 서버 고정표(PREFIX_UNITS: 포털에 위치가 없는 영업소, 카카오 좌표)만
//   node scripts/toll-units-bundle.mjs units.json      # 서버 /ex/units 응답(JSON)을 더해 전체 목록으로
// 앱은 서버에서 받은 목록을 먼저 쓰고(같은 코드면 서버가 앞섬), 여기에만 있는 영업소를 더한다. 첫 실행·오프라인에도 판정이 된다.
// 영업소는 공공 시설 위치라 저장소에 둔다. 개인 위치는 넣지 않는다.
import { readFileSync, writeFileSync } from "node:fs";
import { PREFIX_UNITS } from "../server/trip-relay/src/ex-unit-prefix.js";

const extra = process.argv[2] ? JSON.parse(readFileSync(process.argv[2], "utf8")).units ?? [] : [];
const seen = new Set(), units = [];
for (const unit of [...extra, ...PREFIX_UNITS]) {
  const code = String(unit.code ?? "").trim(), lat = Number(unit.lat), lng = Number(unit.lng);
  if (!code || seen.has(code) || !Number.isFinite(lat) || !Number.isFinite(lng) || Math.abs(lat) > 90 || Math.abs(lng) > 180) continue;
  seen.add(code);
  units.push({ code, name: String(unit.name ?? "").trim(), route: String(unit.route ?? "").trim(), lat: Math.round(lat * 1e6) / 1e6, lng: Math.round(lng * 1e6) / 1e6 });
}
units.sort((a, b) => a.code.localeCompare(b.code));
const q = (text) => JSON.stringify(text);
const rows = units.map((u) => `        .init(code: ${q(u.code)}, name: ${q(u.name)}, route: ${q(u.route)}, lat: ${u.lat}, lng: ${u.lng}),`).join("\n");
writeFileSync(new URL("../Packages/TaptionLedgerRules/Sources/TaptionLedgerRules/TollUnitBundled.swift", import.meta.url), `// 만든 파일이다. 고치지 말고 \`node scripts/toll-units-bundle.mjs\`를 다시 돌린다(TOL1123A03).
/// 앱에 넣어 둔 영업소 바닥 목록(${units.length}곳). 서버 목록이 없을 때(첫 실행·오프라인·받기 실패)도 지난 톨게이트를 알아보게 한다.
public enum TollUnitBundled: Sendable {
    public static let units: [TollUnit] = [
${rows}
    ]
}
`);
console.log(`영업소 ${units.length}곳 (서버 응답 ${extra.length}곳, 고정표 ${PREFIX_UNITS.length}곳)`);
