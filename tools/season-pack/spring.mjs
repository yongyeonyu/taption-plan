// 저장소 루트에서 node tools/season-pack/spring.mjs 로 두 시즌의 운영 콘솔용 원본을 만든다.
import { catSuit } from "./cat-outfits.mjs";
import { createHash } from "node:crypto";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const work = mkdtempSync(join(tmpdir(), "spring-"));
const repeat = (n, draw) => Array.from({ length:n }, (_,i) => draw(i)).join("");
const ink = "#482e42", cream = "#fff5db", gold = "#ffcc56";
const path = (d, fill="none", stroke=ink, w=7) =>
  `<path d="${d}" fill="${fill}" stroke="${stroke}" stroke-width="${w}"/>`;
const dot = (x,y,r,c,stroke="none",w=0) =>
  `<circle cx="${x}" cy="${y}" r="${r}" fill="${c}" stroke="${stroke}" stroke-width="${w}"/>`;
const group = (x,y,s,art,angle=0) =>
  `<g transform="translate(${x} ${y}) rotate(${angle}) scale(${s})">${art}</g>`;
const grad = (name,a,b) =>
  `<linearGradient id="${name}" x2="0%" y2="100%"><stop stop-color="${a}"/><stop offset="1" stop-color="${b}"/></linearGradient>`;
const sparkle = (x,y,s) => group(x,y,s,path("M0 -24Q3 -3 19 0Q3 3 0 24Q-3 3 -19 0Q-3 -3 0 -24",cream,"none"));
function flower(x,y,s,fill="#fff1ec",edge="#c55b77",angle=0) {
  return group(x,y,s,repeat(5,i=>group(0,0,1,
    path("M-6 4Q-26 -23 -10 -32L0 -26L8 -33Q26 -25 6 4",fill,edge,3),i*72))
    +dot(0,0,10,gold,"#c75a56",3)+dot(-3,-3,3,cream),angle);
}
function butterfly() {
  return path("M1 3C-76 -123 -117 -32 -59 5C-88 50 -32 74 0 22C31 74 89 50 59 5C116 -32 77 -123 1 3Z",gold,ink,8)
    +path("M-65 -36L-24 -3M65 -36L24 -3M-43 28L-26 18M43 28L26 18","none","#ed7964",15)
    +path("M-14 -32L0 -14L14 -32M0 -14V31","none",ink,8)
    +dot(-61,-30,7,cream)+dot(61,-30,7,cream);
}
function rabbit() {
  return path("M-46 -25C-98 -121 -38 -137 -17 -37L8 -39C8 -148 76 -136 43 -25C100 23 58 68 -4 65C-84 66 -97 8 -46 -25Z","#fffcf3")
    +path("M-37 -48L-54 -90M28 -53L37 -95","none","#f89d9f",11)
    +dot(-27,8,7,ink)+dot(27,8,7,ink)+dot(-47,24,9,"#ffb0a0")+dot(47,24,9,"#ffb0a0")
    +path("M-12 24Q-4 32 0 21Q6 32 12 24M-4 17H4","none",ink,4)
    +flower(48,-28,.55);
}
function cottage(moon,night) {
  const wood = moon ? "#9e4731" : "#7e3953";
  const glass = night ? "#ffe37d" : "#95ded9";
  const roof = moon ? "#d58336" : "#33767c";
  return path("M128 281L253 211L384 281V414H128Z",cream,ink,10)
    +path("M130 382H383V414H130Z",wood,ink,7)
    +path("M148 298V387M364 298V387","none",wood,12)
    +[188,324].map(x=>group(x,343,1,path("M-22 -25H22V25H-22Z",glass,ink,7)+path("M0 -25V25M-22 0H22","none",wood,5))).join("")
    +path("M222 412V342A34 35 0 0 1 290 342V412Z",moon?"#247875":"#dc6773",ink,8)
    +path("M234 396V341Q234 317 256 317","none",cream,5)
    +dot(273,373,6,gold,ink,3)
    +path("M212 412H300L313 430H199Z","#d09a7d",ink,7)
    +path(moon?"M88 290Q113 278 126 249C175 163 339 163 386 249Q399 278 424 290Q386 309 343 295Q256 315 172 295Q130 309 88 290Z":"M102 289L251 181L407 289L389 304L252 222L121 304Z",roof,ink,10)
    +(moon ? path("M114 284Q161 229 192 218Q292 166 395 284Q301 300 114 284Z","#ffce5b","none")
      +path("M148 268Q255 238 364 268M180 287L210 217M330 286L304 217M256 204V291","none","#b36334",6)
      +path("M193 230Q222 207 260 210M155 264L167 251","none","#fff7b1",9)
      : path("M119 283L251 194L388 284","none","#9fdfbd",8)+flower(252,219,.76))
    +[132,380].map(x=>group(x,310,.7,path("M0 -10V36","none",ink,6)+dot(0,15,20,night?gold:"#ff8177",ink,6)+dot(-6,10,6,cream))).join("");
}
function tree(level,night) {
  const pink = night ? ["#b54a77","#e076a3","#ffb6cc"] : ["#eb7796","#ffa8b8","#ffdae1"];
  return path("M70 401Q112 308 64 212L84 211L110 265L128 166H153L122 307L168 255L186 269Q124 340 128 403Z","#945257",ink,8)
    +path("M98 377L110 322M111 296L101 278","none","#f5a586",7)
    +[[88,208,59],[143,156,59],[92,148,67],[162,105,61],[205,106,47],[54,172,39]].map(([x,y,r],i)=>{
      const scale = (level===2?1:level===1?.8:.62);
      return group(x,y,scale,dot(0,0,r,level?pink[0]:"#7eb59b",ink,6)+dot(0,-9,r-8,level?pink[1]:"#b4d9a0")
        +dot(-10,-17,r*.65,level?pink[2]:"#e4e8ac")
        +(level===2 || (level===1 && i%2) ? flower(-8,-13,.7,cream,"#d45876",i*32)+dot(24,10,6,cream)+dot(9,23,5,cream):dot(0,-14,16,"#fb8da0","#9a4856",5)));
    }).join("");
}
function scenery(moon,night,level=2) {
  const ground = night?"#31706b":"#98cb7a";
  const sky = night?["#202153","#975289"]:moon?["#699cd6","#ffc99b"]:["#7fd3dd","#ffefcb"];
  const stars = [[95,131],[173,87],[392,120],[421,237],[82,357],[393,372],[328,441]];
  return `<defs>${grad("sky",...sky)}${grad("moon","#fffbd2","#ffbc4b")}<clipPath id="disc"><circle cx="256" cy="260" r="220"/></clipPath></defs>`
    +dot(256,260,235,moon?"#f9cf74":"#ffedf0",ink,10)
    +`<g clip-path="url(#disc)">`
    +path("M0 0H512V512H0Z","url(#sky)","none")
    +dot(256,164,moon?132:64,"url(#moon)",cream,6)
    +path("M0 257L121 172L266 288L406 165L512 260V413H0Z",night?"#46507d":"#729aa1","none")
    +path("M0 269Q158 214 292 332L512 237V437H0Z",night?"#21465b":"#3e9584","none")
    +dot(253,657,319,ground)
    +path("M198 510L243 406H275L341 510Z","#ffd197","none")
    +path("M88 404H144M159 431H188M351 426H387M382 388H421","none","#e3e890",8)
    +"</g>"
    +(moon ? group(256,152,.97,rabbit())+path("M37 230H110Q134 228 134 208C134 185 108 177 96 196C85 145 31 167 46 201H31M479 229H398C364 228 371 183 401 200C406 156 462 154 460 201H477",cream,ink,7)
      : tree(level,night)+`<g transform="translate(512 0) scale(-1 1)">${tree(level,night)}</g>`)
    +cottage(moon,night)
    +stars.map(([x,y],i)=>moon?sparkle(x,y,i%2?.55:.84):i>3?flower(x,y,.64,i%2?cream:"#ffb0c0"): "").join("")
    +(moon?group(252,247,.52,path("M-22 -10L0 -33L23 -10L0 27Z","#e85942",ink,7)+dot(0,-5,7,gold)):group(272,108,.56,butterfly(),-18));
}

// 모자와 옷은 기존 옷장과 같은 정사각형 좌표를 사용한다.
function head(moon,cat) {
  if (!moon) {
    if(cat===0) return path("M59 134Q64 56 120 67Q178 48 192 130L204 152H44Z","#ffd580")
      +path("M75 94L162 83M66 109L178 101","none","#cf8c49",5)
      +path("M60 122Q113 130 191 112L198 136H58Z","#28b193")
      +path("M10 153Q54 123 224 132Q260 145 235 158Q125 184 20 166Q10 164 10 153Z","#ffc368")
      +flower(180,121,.76);
    if(cat===1) return path("M29 156Q127 97 222 157","none","#377665",18)
      +repeat(5,i=>flower(42+i*42,151-(4-(i-2)**2)*9,.94,i%2?cream:"#ffc0d0","#a73e66",i*11));
    return path("M45 161Q130 120 196 161","none","#106e7b",18)
      +group(148,112,.93,butterfly(),-17)+flower(77,152,.52);
  }
  if (cat===0) return path("M63 159L73 67L108 44H146L182 64L194 160Z","#254775")
    +path("M90 63H165M105 85L103 114M148 85L150 114","none","#598fae",7)
    +path("M53 122Q114 108 201 123V161Q122 146 53 161Z","#203254")
    +path("M102 132L128 108L154 132L128 154Z",gold,ink,6)+dot(128,131,8,"#ea755d");
  if (cat===1) return path("M31 158Q84 110 209 148","none","#ac3e6b",13)
    +path("M164 88Q96 71 75 57","none",gold,11)
    +path("M177 132Q193 168 189 198","none",ink,5)+dot(189,189,10,gold,ink,4)
    +flower(161,99,1.56,"#ffadc7","#893453")+flower(106,125,.89,cream);
  return path("M38 165Q64 125 87 127C-21 -12 112 -38 127 118C150 -40 274 14 164 128Q203 135 211 165Q128 146 38 165Z","#fff7f0")
    +path("M65 56L98 114M187 54L155 114","none","#ee9fa3",16)+flower(182,134,.85,"#d3bbff","#704b94");
}
// 풍경이 바람에 부딪히는 소리와 잔향을 합성한다.
function chime(dest) {
  const rate=44100, samples=rate*5;
  const wav=Buffer.alloc(44+samples*2);
  wav.write("RIFF"); wav.writeUInt32LE(wav.length-8,4); wav.write("WAVEfmt ",8);
  wav.writeUInt32LE(16,16); wav.writeUInt16LE(1,20); wav.writeUInt16LE(1,22);
  wav.writeUInt32LE(rate,24); wav.writeUInt32LE(2*rate,28); wav.writeUInt16LE(2,32); wav.writeUInt16LE(16,34);
  wav.write("data",36); wav.writeUInt32LE(samples*2,40);
  for(let i=0;i<samples;i++){
    const t=i/rate;
    let sum=0;
    for(const [delay,strength] of [[.08,1],[.41,.34],[1.9,.62]]) {
      const u=t-delay;
      if(u>=0) for(const [hz,amp,decay] of [[1235,.52,.85],[1240,.29,.7],[2867,.21,.34],[3963,.1,.15]]) {
        sum+=strength*amp*Math.sin(2*Math.PI*hz*u)*Math.exp(-u/decay)*Math.min(1,u*470);
      }
    }
    wav.writeInt16LE(Math.round(13000*sum*Math.min(1,(5-t)*6)),44+i*2);
  }
  const source=join(work,"wind.wav");
  writeFileSync(source,wav);
  execFileSync("afconvert",[source,join(work,"chime.m4a"),"-f","m4af","-d","aac","-b","96000","-c","1"]);
  writeFileSync(dest,readFileSync(join(work,"chime.m4a")));
}
const text = (ko,en) => ({ko,en});
function make(moon) {
  const id = moon ? "daeboreum" : "blossom";
  const title = moon ? text("정월대보름","First Full Moon") : text("벚꽃","Cherry Blossoms");
  const dir=join("seed/season",id,"1");
  mkdirSync(dir,{recursive:true});
  const assets=[];
  function asset(key,file,kind="image") {
    const data=readFileSync(join(dir,file));
    assets.push({id:key,path:file,kind,bytes:data.length,sha256:createHash("sha256").update(data).digest("hex")});
    return key;
  }
  function draw(name,art,size=256,view=256) {
    const svg=join(work,name+".svg"), file=name+".png";
    writeFileSync(svg,`<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="0 0 ${view} ${view}" stroke-linejoin="round" stroke-linecap="round">${art}</svg>`);
    execFileSync("sips",["-s","format","png",svg,"--out",join(dir,file)]);
    return asset(name,file);
  }
  const phases = [];
  for(const night of [false,true]) {
    const variant=night?"night":"day";
    draw(variant,scenery(moon,night),512,512);
    if(!moon) for(const [i,phase] of ["bud","bloom"].entries()) {
      draw(phase+"-"+variant,scenery(false,night,i),384,512);
    }
  }
  if(!moon) for(const [i,phase] of ["bud","bloom",""].entries()) {
    const prefix=phase?phase+"-":"";
    phases.push({steps:[0,3000,6000][i],day:prefix+"day",night:prefix+"night"});
  }
  const icon=draw("icon",dot(128,128,121,moon?"#34355f":"#44877d",ink,8)
    +dot(128,128,109,moon?gold:"#ffe0df",cream,5)
    +(moon?group(128,156,1.16,rabbit()):flower(128,133,2.91,cream,"#dd6985",15)+group(178,88,.64,butterfly(),22)),144);
  const accent=moon?"#655aa3":"#cc5379";
  const stamp=draw("stamp",path("M81 144L44 247L86 232L107 251L128 179L152 251L175 232L213 247L175 144Z",accent,ink,5)
    +repeat(18,i=>group(128,111,1,dot(0,-88,22,gold,ink,4),i*20))
    +dot(128,111,99,gold)+dot(128,111,85,accent,cream,8)
    +repeat(12,i=>group(128,111,1,dot(0,-74,4,cream),i*30))
    +(moon?group(128,125,.65,rabbit()):flower(128,112,1.76,"#ffdbe5",cream,16)),192);
  const wardrobe={};
  for(const [i,cat] of ["white","calico","mackerel"].entries()) {
    wardrobe[cat]={hat:draw("hat-"+cat,head(moon,i),192),body:draw("body-"+cat,catSuit(id,i),192),neckEdge:"right"};
  }
  const flying=moon? "lantern":"butterfly";
  const actor=draw(flying,moon?
    `<defs>${grad("fire","#ec4b53","#ffdb65")}</defs>`+path("M48 39Q128 2 208 39L184 189Q128 211 72 189Z","url(#fire)",ink,9)
    +path("M77 50L94 177M179 50L162 177","none","#ffbd72",7)
    +path("M95 210Q128 173 161 210Q135 247 95 210Z",gold)
    +sparkle(128,99,1.64)+path("M110 151H146","none",cream,7):group(128,131,1.34,butterfly(),-16));
  const burst=[draw("spark",dot(128,128,80,gold)+sparkle(128,128,5),96),
    draw("petal",moon?group(128,160,1.25,rabbit()):flower(128,128,3.3,"#ffcee0","#ce557e"),96)];
  const audio=[];
  const actions=[{kind:"blink",seconds:5}];
  if(moon) {
    chime(join(dir,"chime.m4a"));
    audio.push({id:"chime",asset:asset("wind","chime.m4a","audio"),durationMs:5000,loop:false,
      license:{title:"달밤의 풍경 소리",creator:"BOKKI Plan",license:"Original synthesis",source:"BOKKI Plan"}});
    actions.push({kind:"playAudio",audio:"chime"});
  }
  const pool=moon?[text("달님께 빌었던 소원, 기억해요?","Remember your wish?"),text("오늘은 달토끼랑 보름달 보러 가요","Let’s watch the moon together!")]:
    [text("오늘도 우리 꽃길만 걷자!","Let’s walk under the blossoms!"),text("어깨 위에 꽃잎이 앉았어요","A petal landed on your shoulder.")];
  const intro=moon?text("달토끼가 소원을 들으러 왔어요. 풍등을 톡 누르면 별이 쏟아져요.","Tap the lantern for a shower of stars."):
    text("나비를 톡 눌러 봐요. 꽃잎이 팔랑팔랑 날아와요.","Tap the butterfly to scatter petals.");
  const points=[[131,325],[380,325],[188,343],[324,343],[92,357],[393,372]];
  const cloth={base:moon?"8060B6":"F68CA2",shade:moon?"553887":"BD4B69",accent:"FFCD65",trim:"FFF4CD",pattern:"dots"};
  const manifest={format:"bokki-season-pack",schema:1,id,version:1,requiresAppBuild:1,priority:10,
    event:{id,kind:"holiday",title,windows:[{year:2027,from:moon?{month:2,day:21}:{month:3,day:20},to:moon?{month:2,day:21}:{month:4,day:18}}]},
    assets,slots:{house:{base:"day",lit:"night",lights:{on:"sunset",off:"sunrise",blink:{periodMs:1800,fastPeriodMs:420}},
      bulbs:{groups:3,stepMs:500,points:points.map(([x,y],i)=>({x:x/512,y:y/512,color:["FFF2AC","FFBB71","FFECAC"][i%3],group:i%3}))}},
      accessory:{wardrobe},costume:{scarf:cloth,ribbon:cloth},shareCard:{house:"day",outfit:true},bubbles:{pool}},
    menuIcons:[{id:id+".card",icon,label:title,anchor:{dx:46,dy:-30},priority:10,menu:{title,sections:[{title,items:[
      {id:"intro",kind:"text",text:intro},{id:"memo",kind:"memo",label:moon?text("달님에게 한마디","A note to the moon"):text("봄날의 한 줄","A spring memory"),maxLength:200}]}]}}],
    actors:[{id:flying,image:actor,flight:moon?{seconds:14,start:[.2,1.2],end:[.72,-.2]}:{seconds:10,start:[-.2,.37],end:[1.2,.16]},
      intervalSeconds:[180,300],tap:{burst:{images:burst,count:14}}}],
    audio,interactions:[{id:"house.tap",target:"house",on:"tap",actions}],
    preview:moon?{wish:true,stamp}:{phases,stamp}};
  writeFileSync(join(dir,"manifest.json"),JSON.stringify(manifest,null,2)+"\n");
}
make(true);
make(false);
