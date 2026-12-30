// 옆에서 본 고양이. 256칸 안에서 꼬리는 왼쪽, 목은 오른쪽, 배와 앞발은 아래쪽이다.
// 등판과 밑단은 척추를 따르고, 목깃과 소매 사이에는 얼굴과 앞다리가 들어갈 여유를 둔다.
const ink = "#472e39", trim = "#fff5dc", gold = "#ffca50";
const p = (d,fill="none",stroke=ink,w=7) =>
  `<path d="${d}" fill="${fill}" stroke="${stroke}" stroke-width="${w}"/>`;
const dot = (x,y,r,fill,stroke="none",width=0) =>
  `<circle cx="${x}" cy="${y}" r="${r}" fill="${fill}" stroke="${stroke}" stroke-width="${width}"/>`;
function flower(x,y,r,color) {
  return Array.from({length:5},(_,i)=>dot(x+r*Math.sin(1.257*i),y-r*Math.cos(1.257*i),r*.82,color)).join("")
    +dot(x,y,r*.65,gold);
}
const star=(x,y,r)=>`<g transform="translate(${x} ${y}) scale(${r})">${p("M0 -19Q3 -2 15 0Q3 2 0 19Q-3 2 -15 0Q-3 -2 0 -19",trim,"none")}</g>`;

const colors={
  seollal:[["#208aab","#223f78","#ffc649"],["#ed507c","#a32463","#ffca60"],["#8956bb","#592f8a","#68e3c8"]],
  daeboreum:[["#4169ac","#273d81","#43c7b3"],["#f586ac","#ab375e","#fff4c9"],["#bb8bdc","#664191","#f8ce94"]],
  newyear:[["#166892","#133967","#ff984c"],["#ff7063","#ac3656","#ffce52"],["#1ba19a","#125975","#ffd258"]],
  christmas:[["#e44242","#9d2331","#308255"],["#cd344c","#8d1736","#33947d"],["#247957","#164e44","#ea5053"]],
  blossom:[["#50c9aa","#137d77","#ffab8c"],["#ff91ad","#c14572","#fff4ce"],["#ffce58","#d87b34","#fffbe3"]]
};

export function catSuit(id,cat) {
  const [fabric,shade,accent]=colors[id][cat];
  const skirt=cat>0 && (id==="blossom" || id==="seollal");
  const hem=skirt ? "M23 107Q25 73 84 63L126 62L137 156L64 184Q43 192 34 169Q15 172 13 152Q3 133 23 107Z" :
    "M22 115C27 69 66 53 123 61L142 151L79 180Q42 171 20 146Z";
  const back=p(hem,fabric)
    +p(skirt?"M27 150Q55 176 118 133M35 126L115 108M57 90L106 87":"M35 135Q57 155 85 161L134 145","none",shade,10)
    +p("M46 98Q62 75 89 75","none",trim,7);
  const vest=p("M94 62Q159 42 215 73Q216 105 241 131L219 190L175 185L162 155Q132 169 95 174Q73 128 94 62Z",fabric);
  const collar=p("M174 60Q205 53 225 79L244 117L220 150Q181 128 174 60Z",trim)
    +p("M193 74Q196 108 228 130","none",accent,10);
  const sleeve=p("M165 153Q152 131 173 119Q202 111 220 147L221 190Q195 202 160 186Z",accent)
    +p("M158 171Q190 182 222 174L221 194Q188 202 157 190Z",trim,ink,6);
  const tie=p("M138 120L83 152L88 130L72 125L129 108Z",shade,ink,5)
    +p("M131 119Q83 124 97 97Q112 82 133 109Q166 82 166 107Q172 130 131 119Z",accent,ink,6)
    +dot(133,113,11,gold,ink,4);
  if (id==="seollal") {
    const bands=["#e84a5c","#ffbe36","#32c599","#506bc8","#ef6ca7"];
    return back+vest
      +p("M91 61Q80 109 102 171L123 166Q103 107 115 57Z",gold)
      +p("M117 59L191 67L213 137L122 158Q104 115 117 59Z",trim)
      +bands.map((c,i)=>p(`M${124+i*15} 67l16 76`,"none",c,15)).join("")
      +collar+sleeve+tie+(cat?flower(58,123,9,trim):star(57,122,.93));
  }
  if (id==="daeboreum") {
    const charm=cat?flower(87,120,19,trim)+dot(87,120,9,accent,shade,4):
      p("M71 99L106 97Q92 112 111 134Q122 170 72 164Q45 157 60 131L76 111Z","#e74652")
      +p("M70 113H100","none",gold,10)+star(84,141,1);
    return back+vest+p("M117 62Q107 126 132 156","none",accent,14)+collar+sleeve+charm+star(145,96,.84);
  }
  if (id==="blossom") {
    if (!cat) return back+vest+collar+sleeve
      +p("M104 63L149 142L168 125L125 59Z",trim)
      +p("M51 111L119 105L117 147Q90 166 61 146Z",shade,ink,5)
      +dot(120,99,12,gold,ink,5)+flower(85,130,9,trim);
    return back+vest+collar+sleeve
      +p("M89 63Q80 122 98 173","none",shade,11)
      +flower(75,117,19,trim)+flower(137,83,8,trim)+dot(132,148,6,trim);
  }
  if(id==="newyear") {
    return back+vest+collar+sleeve
      +p("M46 163L39 135L133 134L132 161Z",shade,"none")
      +dot(86,119,34,gold,ink,5)
      +p("M43 137H131M61 153H108","none",trim,9)
      +p("M46 96L34 87M66 81L61 70M101 76L106 67M122 91L136 81","none",gold,8)
      +star(144,123,.95);
  }
  return back+vest+collar+sleeve
    +p("M25 121Q79 147 170 126","none",ink,21)
    +p("M84 122H112V149H84Z",gold,ink,4)
    +p("M28 104Q17 159 97 173Q148 162 182 162","none",ink,31)
    +p("M28 104Q17 159 97 173Q148 162 182 162","none",trim,21)
    +star(78,94,1)+star(125,92,.7);
}

export function winterHat(id,cat) {
  const [base,shade,accent]=colors[id][cat];
  if(id==="christmas") {
    return p("M41 145Q72 15 119 28Q173 25 206 82L183 91L211 149Z",base)
      +p("M71 105Q86 54 120 48","none","#ffefde",9)
      +p("M161 71L182 92L192 132","none",shade,10)
      +p("M45 128Q125 106 211 128Q247 140 224 169Q132 148 37 168Q11 151 45 128Z",trim)
      +dot(203,79,29,trim,ink,7)+dot(196,71,12,"white")
      +flower(72,144,13,accent)+dot(72,144,8,"#ee384f");
  }
  return Array.from({length:7},(_,i)=>`<g transform="rotate(${(i-3)*24} 128 130)">${p("M128 60V36","none",ink,21)+p("M128 60V36","none",gold,10)}</g>`).join("")
    +dot(128,126,63,"#ff9747",ink,7)
    +p("M38 120Q133 99 215 120Q248 128 228 166Q137 146 27 166Q11 135 38 120Z",base)
    +p("M58 131L114 126","none",accent,7)+star(148,134,1.12);
}
