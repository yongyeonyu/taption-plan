// 저장소 루트에서 node tools/season-pack/dress.mjs 실행. 공개한 겨울 원본은 읽기만 한다.
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync, copyFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { tmpdir } from "node:os";
import { catSuit, winterHat } from "./cat-outfits.mjs";

const work = mkdtempSync(join(tmpdir(), "cat-suit-"));
const seed = "Packages/SeasonPackKit/Sources/SeasonPackKit/Resources/seed";
const local = "seed/season";
const cats = ["white","calico","mackerel"];

for (const [id, version] of [["christmas",3],["newyear",5],["seollal",3],["daeboreum",1],["blossom",1]]) {
  const folder = join(local,id,String(version));
  const from = version === 1 ? folder : join(seed,id,String(version-1));
  const pack = JSON.parse(readFileSync(join(from,"manifest.json")));
  if (pack.id!==id || pack.version!==(version===1?1:version-1)) throw Error("원본 버전을 확인하세요.");
  pack.version = version;
  const accessory = pack.slots.accessory;
  accessory.wardrobe ??= {};
  function layer(key,filename,art) {
    const item = pack.assets.find(a=>a.id===key) ?? {id:key,kind:"image",path:filename};
    const svg=join(work,filename+".svg"), file=join(folder,item.path);
    writeFileSync(svg,`<svg xmlns="http://www.w3.org/2000/svg" width="192" height="192" viewBox="0 0 256 256" stroke-linecap="round" stroke-linejoin="round">${art}</svg>`);
    execFileSync("sips",["-s","format","png",svg,"--out",file]);
    const data=readFileSync(file);
    item.bytes=data.length;
    item.sha256=createHash("sha256").update(data).digest("hex");
    if(!pack.assets.includes(item)) pack.assets.push(item);
    return key;
  }
  mkdirSync(folder,{recursive:true});
  if (from!==folder) {
    const replace = new Set(Object.values(accessory.wardrobe).map(g=>g.body));
    for(const a of pack.assets) {
      if (replace.has(a.id)) continue;
      const file=join(folder,a.path);
      mkdirSync(dirname(file),{recursive:true});
      copyFileSync(join(from,a.path),file);
    }
  }
  for(const [i,cat] of cats.entries()){
    const old = accessory.wardrobe[cat];
    const hat = old?.hat ?? layer("hat."+cat,"hat-"+cat+".png",winterHat(id,i));
    const body = layer(old?.body ?? "body."+cat,"body-"+cat+".png",catSuit(id,i));
    accessory.wardrobe[cat]={hat,body,neckEdge:"right"};
  }
  writeFileSync(join(folder,"manifest.json"),JSON.stringify(pack,null,2)+"\n");
}
