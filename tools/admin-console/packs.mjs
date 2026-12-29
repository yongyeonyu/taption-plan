// 운영 화면과 같은 원본·검사·게시 절차를 쓰는 로컬 명령. 기본 동작은 검사만 한다.
import { parseArgs } from "node:util";
import { fileURLToPath } from "node:url";
import { catalogHash, checkSchedule, createPackClient, loadConfig, withSchedule } from "./server.mjs";

const help = `node tools/admin-console/packs.mjs list
node tools/admin-console/packs.mjs city <도시 코드> [다른 도시 코드 ...]
node tools/admin-console/packs.mjs event <팩 ID> <버전> --from YYYY-MM-DD --until YYYY-MM-DD
node tools/admin-console/packs.mjs period <팩 ID> <운영 버전> --from YYYY-MM-DD --until YYYY-MM-DD

한국 시간 00시 기준으로 종료일은 포함하지 않습니다. 날짜 대신 --manifest로 기본 기간을 적용합니다.
이미 올라간 팩은 period로 기간만 바꿉니다. 공개 중지는 period --pause를 사용합니다.
검사 결과를 확인한 뒤 승인된 작업에만 같은 명령 뒤에 --publish <확인값>을 붙입니다.`;

function period(options, command) {
  const { from, until, manifest, pause } = options;
  if (manifest && !pause && from === undefined && until === undefined) return null;
  if (command === "period" && pause && !manifest && from === undefined && until === undefined) return [];
  if (!from || !until || manifest || pause) throw new Error("시작일과 종료일 또는 공개 방식을 하나만 지정하세요.");
  const spans = [{ from: from + "T00:00:00+09:00", to: until + "T00:00:00+09:00" }];
  const errors = checkSchedule(spans);
  if (errors.length) throw new Error(errors.join(" "));
  return spans;
}

function summary({ local, packs }) {
  return {
    local: local.map(({ id, city, version, error }) => ({ id: id ?? city, version, error: error ? "원본 확인 필요" : undefined })),
    live: packs.map(({ id, city, version, schedule }) => ({ id: id ?? city, version, schedule })),
  };
}

export async function runPacks(args, api = createPackClient()) {
  const { positionals: [cmd, ...ids], values, tokens } = parseArgs({ args, allowPositionals: true, tokens: true, options: {
    from: { type: "string" }, until: { type: "string" }, manifest: { type: "boolean" },
    pause: { type: "boolean" }, publish: { type: "string" },
  } });
  const flags = tokens.filter(t => t.kind === "option");
  if (flags.length !== Object.keys(values).length) throw new Error("같은 옵션을 여러 번 쓸 수 없습니다.");
  if (cmd === "list" && !ids.length && !flags.length) {
    const event = await api("packs");
    return { events: summary({ ...event, packs: event.catalog.packs }), cities: summary(await api("trip-packs")) };
  }
  const { publish, ...options } = values;
  const target = loadConfig();
  let plan, commit;
  if (cmd === "city" && ids.length && !Object.keys(options).length) {
    const built = await api("trip-packs/build", { cities: ids });
    if (!built.changes.length) return { status: "변경 없음" };
    plan = { cmd, baseline: built.baseCatalogHash, changes: built.changes, filesHash: built.filesHash };
    commit = () => api("trip-packs/publish", { buildId: built.buildId, confirm: true });
  } else if (["event", "period"].includes(cmd) && ids.length === 2 && /^[1-9]\d*$/.test(ids[1])) {
    const [id, v] = ids;
    const version = Number(v);
    const schedule = period(options, cmd);
    const { local, catalog, catalogHash: baseCatalogHash } = await api("packs");
    const current = catalog.packs.find(p => p.id === id);
    plan = { cmd, id, version, schedule, baseline: baseCatalogHash };
    if (cmd === "period") {
      if (current?.version !== version) throw new Error("운영 중인 팩과 버전이 일치하지 않습니다.");
      if (catalogHash(withSchedule(catalog, id, schedule)) === baseCatalogHash) return { status: "변경 없음" };
      commit = () => api("packs/schedule", { id, schedule, baseCatalogHash });
    } else {
      const pack = local.find(p => p.id === id && p.version === version && !p.error);
      if (!pack) throw new Error("이 Mac에서 해당 ID와 버전의 팩을 찾을 수 없습니다.");
      const built = await api("packs/build", { dir: pack.dir, schedule, baseCatalogHash });
      plan.archive = built.entry.archive;
      plan.windows = built.entry.windows;
      plan.requiresAppBuild = built.entry.requiresAppBuild;
      commit = () => api("packs/publish", { buildId: built.buildId });
    }
  } else throw new Error(help);
  const approval = catalogHash({ target, plan });
  if (publish === undefined) return { status: "검사 완료", plan, approval };
  if (publish !== approval || catalogHash(loadConfig()) !== catalogHash(target)) {
    throw new Error("검사 결과가 달라졌거나 확인값이 맞지 않습니다. 다시 검사하세요.");
  }
  const receipt = await commit();
  if (receipt.dryRun) return { status: "연습 완료" };
  const latest = await api(cmd === "city" ? "trip-packs" : "packs");
  if (!receipt.catalogHash || latest.catalogHash !== receipt.catalogHash) {
    throw new Error("전송 후 서버 목록이 다릅니다. list로 확인하세요.");
  }
  if (receipt.check && !receipt.check.ok) throw new Error("목록 반영 후 파일 이어받기 확인이 실패했습니다.");
  return { status: "배포됨", plan, catalogHash: latest.catalogHash };
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const args = process.argv.slice(2);
  if (!args.length || args.includes("--help")) console.log(help);
  else try {
    console.log(JSON.stringify(await runPacks(args), null, 2));
  } catch (error) {
    console.error(error.message.replace(/https?:\/\/\S+/g, "운영 서버").replace(/\/\S+\/(?:[^ ]+)/g, "로컬 경로"));
    process.exitCode = 1;
  }
}
