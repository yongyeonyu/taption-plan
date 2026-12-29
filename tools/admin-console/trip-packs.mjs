import { createHash } from "node:crypto";
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

export const catalogKey = "packs/trip/index.json";
const hash = bytes => createHash("sha256").update(bytes).digest("hex");
const check = (valid, message) => {
  if (!valid) throw Object.assign(new Error(message), { status: 422 });
};

export function tripEntries(catalog) {
  check(catalog?.format === "bokki-trip-packs" && catalog.schema === 1 &&
    Array.isArray(catalog.packs) && catalog.packs.length > 0 && catalog.packs.length <= 200,
    "도시 팩 목록을 확인하세요.");
  const cities = new Map();
  for (const pack of catalog.packs) {
    const { city, version, nameKo, count, archive } = pack ?? {};
    check(typeof city === "string" && /^[a-z0-9][a-z0-9-]{1,39}$/.test(city) && !cities.has(city) &&
      Number.isInteger(version) && version > 0 && version <= 2147483647 &&
      typeof nameKo === "string" && nameKo.trim() && [...nameKo].length <= 80 &&
      Number.isInteger(count) && count > 0 && count <= 40000 &&
      archive?.key === `packs/trip/${city}/${version}/items.json` &&
      Number.isInteger(archive.bytes) && archive.bytes > 0 && archive.bytes <= 4000000 &&
      typeof archive.sha256 === "string" && /^[a-f0-9]{64}$/.test(archive.sha256), "도시 팩 항목이 잘못되었거나 중복입니다.");
    cities.set(city, pack);
  }
  return cities;
}

export function inspectTripPacks(dir) {
  const files = [];
  function read(key, city) {
    const file = join(dir, key);
    const data = readFileSync(file);
    files.push({ key, file, city, digest: hash(data) });
    return data;
  }
  const raw = read(catalogKey);
  check(raw.length <= 256 * 1024, "목록 크기 제한을 넘었습니다.");
  const catalog = JSON.parse(raw);
  for (const { city, version, count, nameKo, archive } of tripEntries(catalog).values()) {
    const body = read(archive.key, city);
    check(body.length === archive.bytes && hash(body) === archive.sha256, "장소 파일이 변경되었습니다.");
    const pack = JSON.parse(body);
    const index = JSON.parse(read(`packs/trip/${city}/${version}/index.json`, city));
    check([pack, index].every(x => x.format === "bokki-trip-pack" && x.schema === 1 && x.city === city && x.version === version) &&
      Array.isArray(pack.items) && pack.items.length === count && index.nameKo === nameKo && index.count === count &&
      index.archive?.key === archive.key && index.sha256 === archive.sha256 && index.bytes === archive.bytes &&
      index.archive.sha256 === archive.sha256 && index.archive.bytes === archive.bytes, "도시별 색인과 목록이 일치하지 않습니다.");
  }
  files.push(files.shift());
  return { catalog, files };
}

function changedCities(catalog, live) {
  const cities = tripEntries(catalog);
  if (live !== null) {
    for (const old of tripEntries(live).values()) {
      const next = cities.get(old.city);
      check(next && next.version >= old.version, "기존 도시가 빠졌거나 버전이 낮습니다.");
      if (next.version === old.version) {
        check(next.archive.sha256 === old.archive.sha256 && next.nameKo === old.nameKo &&
          next.count === old.count && next.archive.bytes === old.archive.bytes, "변경한 도시의 버전을 올려 주세요.");
        cities.delete(old.city);
      }
    }
  }
  return cities;
}

// 선택하지 않은 도시는 운영 항목을 그대로 둔다. 파일 검사와 업로드는 새로 묶은 도시에만 적용한다.
export function prepareTripPacks(build, live, selected) {
  const local = tripEntries(build.catalog);
  check(selected.length === local.size && selected.every(id => local.has(id)), "폴더 이름과 도시 코드가 다릅니다.");
  const previous = live === null ? new Map() : tripEntries(live);
  const merged = new Map(previous);
  for (const [id, pack] of local) merged.set(id, pack);
  const catalog = { ...(live ?? build.catalog), packs: [...merged.values()].sort((a, b) => a.city.localeCompare(b.city, "en")) };
  const changed = changedCities(catalog, live);
  // 같은 판은 서버의 추가 필드까지 보존한다.
  catalog.packs = catalog.packs.map(p => changed.has(p.city) ? p : previous.get(p.city));
  const changes = [...changed.values()];
  const raw = Buffer.from(JSON.stringify(catalog) + "\n");
  check(raw.length <= 256 * 1024, "목록 크기 제한을 넘었습니다.");
  const index = build.files.at(-1);
  check(index.key === catalogKey, "도시 팩 목록 파일을 확인하세요.");
  writeFileSync(index.file, raw);
  index.digest = hash(raw);
  return { ...build, catalog, changes, baseline: JSON.stringify(live) };
}

export async function publishTripPacks(build, readLive, put) {
  const live = await readLive();
  check(build.baseline === undefined || build.baseline === JSON.stringify(live), "서버 목록이 변경되었습니다. 다시 확인하세요.");
  const cities = changedCities(build.catalog, live);
  if (!cities.size) return 0;
  const files = build.files.filter(f => !f.city || cities.has(f.city));
  function verify(file) {
    check(hash(readFileSync(file.file)) === file.digest, "미리보기 이후 파일이 변경되었습니다. 다시 만들어 주세요.");
  }
  files.forEach(verify);
  for (const file of files) {
    if (file.key === catalogKey) {
      check(JSON.stringify(await readLive()) === JSON.stringify(live), "서버 목록이 변경되었습니다. 다시 확인하세요.");
    }
    verify(file);
    await put(file);
  }
  return cities.size;
}
