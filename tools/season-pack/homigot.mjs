// 새해 4판. 포항 호미곶 상생의 손을 작은 지도 표식용 벡터로 그린다.
// 저장소 루트에서 node tools/season-pack/homigot.mjs 로 생성한다.
import { createHash } from "node:crypto";
import { execFileSync } from "node:child_process";
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const root = "Packages/SeasonPackKit/Sources/SeasonPackKit/Resources/seed/newyear";
const previous = join(root, "3"), folder = join(root, "4");
const work = mkdtempSync(join(tmpdir(), "homigot-"));
const pack = JSON.parse(readFileSync(join(previous, "manifest.json"), "utf8"));

function gradient(id, ...colors) {
  return `<linearGradient id="${id}" x2="0%" y2="100%">${colors.map((color,i) =>
    `<stop offset="${i/(colors.length-1)}" stop-color="#${color}"/>`).join("")}</linearGradient>`;
}

// 해안에서 올려다보이는 오목한 손바닥과 굽은 손가락, 넓어지는 손목을 하나의 윤곽으로 연결한다.
function hand(x, y, scale, right) {
  return `<g transform="translate(${x} ${y}) scale(${right ? -scale : scale} ${scale})">
    <path d="M-52 143Q-37 86 -35 26Q-36 15 -56 -2Q-85 -28 -96 -63L-100 -93
      C-104 -122 -82 -122 -78 -98L-72 -75L-73 -94Q-72 -103 -55 -124
      C-42 -143 -26 -130 -35 -111L-45 -91L-44 -63L-40 -62L-39 -92
      L-25 -121C-15 -139 3 -127 -3 -109L-10 -88L-4 -57L1 -55
      L3 -81L12 -105C20 -123 36 -116 35 -97L31 -73L36 -37
      Q44 -33 54 -34L51 -53C46 -82 67 -91 77 -64L87 -42
      Q96 -6 70 7Q53 16 51 30Q44 88 53 143Q1 156 -52 143Z"
      stroke="#1b2935" stroke-width="7" fill="url(#patina)"/>
    <path d="M-48 141Q-34 81 -32 23Q-34 13 -54 -6Q-89 -36 -94 -82L-74 -57
      C-43 -53 -3 -27 20 -3Q-1 20 -4 42L-14 144Z" fill="#182f42" opacity=".74"/>
    <path d="M-91 -71Q-92 -83 -96 -98Q-96 -117 -86 -108L-81 -89L-76 -67
      M-68 -88L-69 -97L-52 -123Q-43 -134 -39 -122L-52 -94L-50 -65
      M-33 -78L-35 -93L-20 -120Q-8 -131 -8 -114L-18 -88L-13 -66
      M7 -60L8 -81L17 -105Q25 -117 30 -103L22 -81L26 -55
      M58 -39L56 -62Q58 -79 69 -67L74 -55L76 -42Z" fill="#7eb4a6" opacity=".68"/>
    <path d="M-72 -66Q-46 -62 -32 -50M-41 -61Q-17 -56 -4 -42M1 -52Q19 -49 32 -35
      M-76 -51C-32 -51 -8 -15 17 -6M48 -33Q22 -30 18 8M-26 31Q7 27 34 34"
      stroke="#152d39" stroke-width="5" fill="none"/>
    <path d="M-70 -47Q-40 -39 -20 -16L-28 -19M-27 18Q-6 9 17 17M-12 38L-20 90
      M-34 91L-38 123M18 129L28 58M39 82L43 130" stroke="#68938b" stroke-width="4" fill="none"/>
    <path d="M-94 -96Q-93 -110 -88 -106M-66 -101L-53 -122Q-47 -129 -42 -124
      M-33 -99L-21 -120Q-17 -125 -12 -122M12 -92L18 -106Q22 -111 26 -107
      M56 -62Q58 -74 65 -70M-71 -56Q-39 -50 -17 -31M-5 -45L7 -40M51 -28Q29 -24 26 -10"
      stroke="#ffd38b" stroke-width="4" fill="none"/>
    <path d="M71 -63Q86 -34 83 -21Q79 -7 67 -5M48 14Q32 41 38 99L41 133"
      fill="none" stroke="#91c1aa" stroke-width="6"/>
    <path d="M-59 -91L-54 -88M-30 -89L-21 -86M12 -78L21 -77M-62 -75L-56 -75M-27 -72L-18 -72"
      stroke="#254856" stroke-width="4" fill="none"/>
  </g>`;
}

function gull(x,y,flip) {
  return `<g transform="translate(${x} ${y}) scale(${flip ? -1 : 1} 1)">
    <path d="M-2 -7V1M3 -7V1" stroke="#6d442d" stroke-width="2"/>
    <path d="M-15 -13Q-10 -11 -5 -13C-4 -24 8 -22 8 -15C10 -3 -4 -1 -15 -13Z" stroke="#2f2934" stroke-width="2" fill="#fff8e4"/>
    <path d="M-15 -13L-4 -13L1 -9L-9 -9Z" fill="#557084"/>
    <circle cx="4" cy="-16" r="1.4" fill="#232535"/><path d="M8 -17L15 -15L8 -13Z" fill="#f79132"/>
  </g>`;
}

function badge(night, icon) {
  const size = icon ? 144 : 512;
  const sky = night ? ["141941","683573","e25e52"] : ["4cbbd3","ffda88","ff935b"];
  const ocean = night ? ["39658a","222451","182146"] : ["56cfc5","217e9e","19496b"];
  const rays = Array.from({length:11}, (_,i) =>
    `<path transform="rotate(${i*16-80} 256 159)" d="M256 59v-13" stroke="#ffefad" stroke-width="5"/>`).join("");
  const reflections = Array.from({length:12},(_,i) => {
    const cx = 256+(i%2 ? 12 : -6), w=104-6*i;
    return `<path d="M${cx-w} ${251+i*17}h${w*2}" stroke="${i%2 ? "#ffe38c" : "#fff9d9"}" stroke-width="${i%3+4}"/>`;
  }).join("");
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="0 0 512 512" stroke-linecap="round" stroke-linejoin="round">
    <defs>
      ${gradient("sky",...sky)}${gradient("sea",...ocean)}
      ${gradient("rim","fffce6","ffd478","bd6b40")}${gradient("sun",...(night?["fffef1","ffefb8","ffcd73"]:["fffddc","ffc442","ff693b"]))}
      ${gradient("patina",...(night?["588a87","27495c","14273a"]:["569788","356568","19374a"]))}
      <clipPath id="inside"><circle cx="256" cy="249" r="218"/></clipPath>
    </defs>
    <circle cx="256" cy="249" r="235" fill="url(#rim)" stroke="#382633" stroke-width="9"/>
    <g clip-path="url(#inside)">
      <rect x="0" y="12" width="512" height="238" fill="url(#sky)"/>
      <circle cx="256" cy="159" r="115" fill="#ffe69a" opacity=".18"/>
      ${night ? '<path d="M211 51l3 9 8 3-8 3-3 9-3-9-8-3 8-3ZM290 45l3 7 7 3-7 3-3 7-3-7-7-3 7-3Z" fill="#fff4bb"/><circle cx="253" cy="50" r="3" fill="#fff"/>' : rays}
      <circle cx="256" cy="159" r="84" fill="url(#sun)" stroke="#fff3ae" stroke-width="5"/>
      <path d="M147 171h218M115 189h131M262 189h116M99 210h315" stroke="#fff5c4" stroke-width="5"/>
      <path d="M0 177L99 196L165 224L243 237L314 235L394 208L503 185V258H0Z" fill="${night?"#484579":"#6394a4"}"/>
      <path d="M0 206L116 222L190 242H365L485 215L512 243H0Z" fill="#204964"/>
      <rect x="0" y="242" width="512" height="250" fill="url(#sea)"/>
      <path d="M8 246H500M19 295h93m238 -24h80M60 317h56m297 0h66M130 417h51m171 -12h41" stroke="#b2e2cf" stroke-width="4"/>
      ${reflections}
    </g>
    ${icon ? hand(252,219,1.35,true) + gull(275,45,false) + '<path d="M129 415Q186 400 256 414T378 409" fill="none" stroke="#fdd87b" stroke-width="14"/>' : scene(night)}
  </svg>`;
}

function scene(night) {
  const window = night ? "#ffe171" : "#a1e8ec";
  return `<path d="M174 214v112h164V214L256 154Z" stroke="#3a2433" stroke-width="7" fill="url(#rim)"/>
    <path d="M294 181V144H320V195Z" stroke="#392838" stroke-width="7" fill="#d75240"/>
    <path d="M150 216L256 129L362 216L341 234L256 166L171 234Z" fill="#ca413d" stroke="#382233" stroke-width="8"/>
    <path d="M158 211L256 132L351 211" fill="none" stroke="#fff7dc" stroke-width="8"/>
    ${[220,292].map(x=>`<g transform="translate(${x} 238)"><rect x="-21" y="-21" width="42" height="42" rx="5" stroke="#43273b" stroke-width="6" fill="${window}"/><path d="M-20 0H20M0 -20V20" stroke="#503239" stroke-width="4"/></g>`).join("")}
    <rect x="150" y="265" width="212" height="88" rx="18" fill="url(#rim)" stroke="#372335" stroke-width="7"/>
    <rect x="159" y="274" width="194" height="68" rx="12" fill="#212b49" stroke="#9c572d" stroke-width="2"/>
    ${hand(100,220,.80,false)}
    ${hand(412,220,.80,true)}
    ${gull(86,116,false)}${gull(426,116,true)}
    <path d="M30 332L57 325Q93 334 132 325L157 336L140 363L46 359Z" fill="#735448" stroke="#352535" stroke-width="6"/>
    <path d="M40 334L69 336L86 350L130 334L144 338" stroke="#ddaa6a" stroke-width="7" fill="none"/>
    <path d="M345 347Q367 330 388 341T427 339T486 336L474 356Q412 375 346 366Z" fill="#207a92" stroke="#153b55" stroke-width="6"/>
    <path d="M352 344Q375 333 391 342T431 340T485 337M381 357Q410 365 436 356M400 374H433" stroke="#e0fff0" stroke-width="6" fill="none"/>
    <path d="M146 82Q167 78 177 92Q182 74 200 69M304 87Q319 83 326 92Q333 78 349 77" fill="none" stroke="${night?"#fff1c5":"#333349"}" stroke-width="5"/>
    <path d="M178 388h51m49 11h47M229 423h57" stroke="#ffe4a2" stroke-width="6"/>
    <path d="M109 389q13 0 16 -19q4 19 16 19q-12 3 -16 19q-3 -16 -16 -19M351 405q12 0 15 -18q3 18 15 18q-12 3 -15 17q-3 -14 -15 -17" fill="#fff2b8"/>`;
}

mkdirSync(folder,{recursive:true});
for (const asset of pack.assets) {
  const output = join(folder,asset.path);
  if (["house.day","house.night","icon.bell"].includes(asset.id)) {
    const svg = join(work,asset.path + ".svg");
    writeFileSync(svg,badge(asset.id === "house.night",asset.id === "icon.bell"));
    execFileSync("sips",["-s","format","png",svg,"--out",output]);
    if (asset.id === "icon.bell") asset.id = "icon.homigot";
  } else {
    copyFileSync(join(previous,asset.path),output);
  }
  const data = readFileSync(output);
  asset.bytes=data.length;
  asset.sha256=createHash("sha256").update(data).digest("hex");
}
pack.version=4;
pack.menuIcons[0].icon="icon.homigot";
const intro=pack.menuIcons[0].menu.sections[0].items.find(item=>item.id==="intro");
intro.text.ko="포항 호미곶 상생의 손 사이로 새해 첫 해가 떠올라요. 밤에 집을 누르면 제야의 종이 울려요. 소원등도 톡 눌러 보세요.";
intro.text.en="The sun rises between the Hands of Harmony at Homigot in Pohang. Tap the house at night to ring the bell. Tap the lantern for stars.";
pack.slots.bubbles.pool[0]={ko:"포항 호미곶에 새해가 밝았어요 ☀️",en:"A new year dawns at Homigot, Pohang!"};
pack.slots.house.bulbs.points = [[220,238],[292,238],[164,82],[327,90],[125,389],[366,405]].map(([x,y],i)=>({
  x:Number((x/512).toFixed(4)), y:Number((y/512).toFixed(4)),color:["FFCD58","FFF0CA","FFA657"][i%3],group:i%3
}));
writeFileSync(join(folder,"manifest.json"),JSON.stringify(pack,null,2)+"\n");
