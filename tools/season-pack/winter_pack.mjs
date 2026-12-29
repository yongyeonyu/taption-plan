// 저장소 루트에서 node tools/season-pack/winter_pack.mjs [시드 폴더].
// 기존 음원·일정과 상호작용을 유지하고 2판의 정적 그림만 다시 만든다.
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const root = process.argv[2] ?? "Packages/SeasonPackKit/Sources/SeasonPackKit/Resources/seed";
const cache = process.env.SWIFT_MODULE_CACHE_PATH;
execFileSync("xcrun", ["swift", ...(cache ? ["-module-cache-path", cache] : []),
    "tools/season-pack/winter_art.swift", root], { stdio: "inherit" });
for (const id of ["christmas", "newyear"]) {
    const dir = join(root, id, "2");
    const path = join(dir, "manifest.json");
    const manifest = JSON.parse(readFileSync(path, "utf8"));
    manifest.version = 2;
    for (const asset of manifest.assets) {
        if (asset.kind !== "image") continue;
        const data = readFileSync(join(dir, asset.path));
        asset.bytes = data.length;
        asset.sha256 = createHash("sha256").update(data).digest("hex");
    }
    writeFileSync(path, JSON.stringify(manifest, null, 2) + "\n");
}
