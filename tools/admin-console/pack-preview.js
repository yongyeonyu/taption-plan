// 이벤트팩을 열 때만 그림을 읽는다. 선택 상태는 각 미리보기 안에서만 유지한다.
function attachPackPreview(row, versions) {
  const packs = versions.filter(pack => pack.preview);
  if (!packs.length) return;
  row.querySelector(".pack-name")?.append(el("span", { class: "sp-hint", textContent: "미리보기" }));
  let mounted = false;
  row.addEventListener("toggle", () => {
    if (!row.open || mounted) return;
    mounted = true;
    const panel = el("section", { class: "season-preview" });
    const body = row.querySelector(".card-body");
    if (body) body.prepend(panel);
    else row.append(panel);
    seasonPreview(panel, packs);
    row.addEventListener("toggle", () => {
      if (!row.open) panel.querySelector("audio")?.pause();
    });
  });
}

function seasonPreview(panel, packs) {
  const names = { white: "화랑", calico: "춘향", mackerel: "윤복" };
  const poses = { Walk: "걷기", Run: "달리기", Rest: "잠자기" };
  let pack = packs[0], selected = "white", pose = "Walk", night = false;
  const tag = (cls, ...children) => el("div", { class: cls }, ...children);
  const icon = name => el("img", { src: "/preview/" + name + ".svg", alt: "" });
  const version = el("select", {},
    packs.map(p => el("option", { value: String(p.version), textContent: "v" + p.version + (p === packs[0] ? " 최신" : "") })));
  version.setAttribute("aria-label", "미리보기 버전");
  version.addEventListener("change", () => {
    pack = packs[version.selectedIndex];
    refresh();
  });

  function choices(items, label, initial, action) {
    const group = tag("sp-choices");
    group.setAttribute("role", "group");
    group.setAttribute("aria-label", label);
    for (const [key, title] of Object.entries(items)) {
      const button = el("button", { type: "button", textContent: title });
      button.setAttribute("aria-pressed", String(initial === key));
      button.onclick = () => {
        if (button.getAttribute("aria-pressed") === "true") return;
        for (const other of group.children) other.setAttribute("aria-pressed", String(other === button));
        action(key);
      };
      group.append(button);
    }
    return group;
  }

  const figures = tag("sp-cats");
  const message = el("span", { class: "sp-message" });
  message.setAttribute("role", "status");
  const stage = tag("sp-scene");
  const backdrop = tag("sp-backdrop");
  const device = tag("sp-device", backdrop, stage);
  device.setAttribute("role", "img");
  const lighting = choices({ day: "낮", night: "밤" }, "지도 시간대", "day", key => {
    night = key === "night";
    renderMap();
  });
  const movements = choices(poses, "캐릭터 동작", pose, key => {
    pose = key;
    renderCats();
  });
  const note = el("p", { class: "sp-note" });
  const experience = tag("sp-experience");
  let phase, showWish = false, wishButton;
  function prepareExperience() {
    const { phases = [], wish } = pack.preview;
    phase = phases.at(-1);
    showWish = false;
    wishButton = null;
    experience.querySelector("audio")?.pause();
    experience.replaceChildren();
    if (phase) {
      const labels = phases.map(p => p.steps.toLocaleString("ko-KR") + "보");
      experience.append(el("strong", { textContent: "걸음 수에 따른 개화 예시" }),
        choices(labels, "걸음 수 예시", String(phases.length - 1), index => {
          phase = phases[index];
          renderMap();
        }));
    }
    if (wish) {
      const toggle = el("button", { type: "button", textContent: "달님에게 빈 소원 보기" });
      wishButton = toggle;
      toggle.setAttribute("aria-pressed", "false");
      toggle.onclick = () => {
        showWish = !showWish;
        toggle.setAttribute("aria-pressed", String(showWish));
        toggle.textContent = showWish ? "소원 접기" : "달님에게 빈 소원 보기";
        renderMap();
      };
      experience.append(toggle);
      const sound = pack.audio?.[0];
      if (sound?.asset) {
        const player = el("audio", { controls: true, preload: "none", src: asset(sound.asset) });
        player.setAttribute("aria-label", sound.title);
        experience.append(el("span", { textContent: sound.title }), player);
      }
    }
    if (pack.preview.stamp) {
      const stamp = picture(asset(pack.preview.stamp), "sp-award", pack.title + " 기념 도장");
      experience.append(tag("sp-stamp", stamp, phase ? "만개 기념 도장" : "보름달 기념 도장"));
    }
    if (phase || wish) experience.append(el("small", { textContent: "가상 기록으로 보는 효과 예시예요." }));
  }
  const pane = tag("sp-left",
    tag("sp-heading", el("strong", { textContent: "캐릭터 미리보기" }), version),
    figures, movements, experience, note, message);
  const expand = el("button", { class: "sp-expand", type: "button", textContent: "크게 보기" });
  const screen = tag("sp-right", tag("sp-heading", el("strong", { textContent: "앱 화면 예시" }), lighting), device, expand);
  expand.onclick = () => {
    const close = el("button", { textContent: "닫기", type: "button" });
    const modal = el("dialog", { class: "sp-zoom" },
      tag("sp-heading", el("strong", { textContent: pack.title + " · " + names[selected] }), close),
      device, lighting);
    modal.setAttribute("aria-label", "앱 화면 크게 보기");
    panel.append(modal);
    close.onclick = () => modal.close();
    modal.addEventListener("close", () => {
      screen.insertBefore(device, expand);
      screen.firstChild.append(lighting);
      modal.remove();
      expand.focus();
    });
    modal.showModal();
  };
  panel.append(pane, screen);

  let cache = new Map();
  function load(src) {
    if (!cache.has(src)) {
      const img = new Image();
      img.src = src;
      cache.set(src, img.decode().then(() => img).catch(() => null));
    }
    return cache.get(src);
  }
  function asset(path) { return path ? fileUrl(pack, path) : null; }
  function picture(src, cls, alt = "") {
    const img = el("img", { src, class: cls, alt });
    img.onerror = () => {
      if (img.isConnected) { img.hidden = true; message.textContent = "일부 그림을 불러오지 못했어요."; }
    };
    return img;
  }

  const buttons = {};
  for (const [key, name] of Object.entries(names)) {
    const b = el("button", { type: "button", class: "sp-cat", onclick: () => {
      selected = key;
      showSelection();
    } }, el("canvas", { width: 390, height: 330 }), name);
    buttons[key] = b;
    figures.append(b);
  }
  function showSelection() {
    for (const [key, button] of Object.entries(buttons)) button.setAttribute("aria-pressed", String(key === selected));
    device.setAttribute("aria-label", [pack.title, "v" + pack.version, night ? "밤" : "낮", names[selected], poses[pose], "지도 예시"].join(" "));
    const marker = stage.querySelector("canvas");
    if (marker) {
      const ctx = marker.getContext("2d");
      ctx.clearRect(0, 0, marker.width, marker.height);
      ctx.drawImage(buttons[selected].firstChild, 0, 0);
    }
  }

  let renderId = 0;
  async function renderCats() {
    const request = ++renderId;
    panel.setAttribute("aria-busy", "true");
    const { costume, cats } = pack.preview;
    const rows = await Promise.all(cats.map(async cat => {
      const src = ["/preview/" + cat.id + "-" + pose + ".png",
        asset(cat.hat), asset(cat.body), asset(cat.scarf), asset(cat.ribbon)];
      const images = await Promise.all(src.map(path => path ? load(path) : null));
      return { cat, src, images };
    }));
    if (request !== renderId) return;
    for (const { cat, src, images } of rows) {
      if (src.some((path, i) => path && !images[i])) message.textContent = "일부 그림을 불러오지 못했어요.";
      drawSeasonCat(buttons[cat.id].firstChild, pose, cat, costume, images);
    }
    showSelection();
    panel.setAttribute("aria-busy", "false");
  }

  function renderMap() {
    const p = pack.preview;
    const award = experience.querySelector(".sp-stamp");
    if (award) award.hidden = phase ? phase !== p.phases.at(-1) : !showWish;
    device.classList.toggle("spring", Boolean(phase || p.wish));
    device.classList.toggle("night", night);
    const from = pack.windows?.[0]?.from;
    const year = pack.windows?.[0]?.year ?? new Date().getFullYear();
    const date = from?.month === 12 && pack.windows[0].to?.month === 1
      ? new Date(year + 1, 0, 1) : new Date(year, (from?.month ?? 1) - 1, from?.day ?? 1);
    const dateChip = tag("sp-date", el("span", { textContent: "일월화수목금토"[date.getDay()] }), String(date.getDate()));
    const toolbar = tag("sp-toolbar", tag("sp-menu", tag("sp-expense", icon("Wallet"), "지출"),
      ...["Walk", "Check", "Calendar", "Note", "Inbox", "Buddy"].map(icon)),
      tag("sp-glass"), pack.cover && picture(asset(pack.cover), "sp-pack"), dateChip);
    const hours = night ? [18,19,20,21,22,23,0] : [9,10,11,12,13,14,15];
    const clock = tag("sp-clock", ...hours.map(h => el("span", { textContent: String(h) })));
    const home = tag("sp-house");
    if (p.wish) {
      home.title = "달님에게 빈 소원 보기";
      home.onclick = () => wishButton.click();
    }
    const house = phase ?? p;
    const base = night && house.night || house.day;
    if (base) {
      if (night && p.glow) home.append(picture(asset(p.glow), "sp-glow"));
      home.append(picture(asset(base), "sp-home"));
      if (p.year?.rect?.length === 4) {
        const [x, y, w, h] = p.year.rect;
        const label = el("b", { textContent: String(date.getFullYear()) });
        Object.assign(label.style, { left: x*100 + "%", top: y*100 + "%", width: w*100 + "%", height: h*100 + "%",
          color: p.year.color });
        home.append(label);
      }
      if (night) for (const pt of p.bulbs.slice(0, 64)) {
        const bulb = el("i");
        Object.assign(bulb.style, { left: pt.x*100 + "%", top: pt.y*100 + "%", color: "#" + pt.color });
        home.append(bulb);
      }
    }
    const marker = el("canvas", { class: "sp-marker", width: 390, height: 330 });
    const degrees = phase ? (night ? "9°" : "17°") : (night ? "−4°" : "2°");
    stage.replaceChildren(home, marker, toolbar, clock, tag("sp-weather", icon(night ? "Cloud" : "Sun"), degrees));
    const phrase = showWish ? "올해는 엄마랑 바다 보러 가기 ♡" : p.phrase;
    if (phrase) stage.append(el("span", { class: "sp-bubble", textContent: phrase }));
    if (phase || p.wish) {
      const drift = tag("sp-drift");
      const count = phase ? (phase.steps ? 14 : 0) : 0;
      for (let i=0; i<count + (night ? 9 : 0); i++) {
        const part = el("i", { class: i<count ? "petal" : "glint" });
        Object.assign(part.style, { left: (i*67+11)%96+"%", top: (i*i*11+i*23+7)%94+"%", animationDelay: -i*.73+"s" });
        drift.append(part);
      }
      stage.append(drift);
    }
    if (p.actor) {
      const actor = picture(asset(p.actor), "sp-actor");
      const vertical = p.flight?.start?.[1] > 1;
      actor.classList.toggle("rising", vertical);
      if (p.burst?.length && (p.wish || phase)) {
        actor.title = "눌러서 효과 보기";
        actor.onclick = () => {
          const box = stage.getBoundingClientRect(), at = actor.getBoundingClientRect();
          stage.querySelector(".sp-burst")?.remove();
          const burst = tag("sp-burst");
          burst.style.left = (at.left + at.width/2 - box.left) + "px";
          burst.style.top = (at.top + at.height/2 - box.top) + "px";
          for (let i=0;i<10;i++) {
            const piece = picture(asset(p.burst[i%p.burst.length]), "sp-gift");
            piece.style.transform = "rotate("+i*36+"deg) translateY(-14cqw)";
            burst.append(piece);
          }
          stage.append(burst);
          setTimeout(() => burst.remove(), 950);
        };
      }
      stage.append(actor);
    }
    if (p.snow) {
      const flurry = tag("sp-snow");
      for (let n = 0; n < Math.min(p.snow, 34); n++) {
        const dot = el("i");
        Object.assign(dot.style, { left: (n*73 % 100) + "%", top: (n*31 % 100) + "%", opacity: 0.4 + n%4*0.16 });
        flurry.append(dot);
      }
      stage.append(flurry);
    }
    note.textContent = "이 Mac의 v" + pack.version + " 기준이에요. 실제 앱과 위치나 동작이 조금 다를 수 있어요.";
    showSelection();
  }
  function refresh() {
    cache = new Map();
    prepareExperience();
    message.textContent = "";
    for (const b of Object.values(buttons)) b.firstChild.getContext("2d").clearRect(0, 0, 390, 330);
    renderMap();
    renderCats();
  }
  refresh();
}

// 앱에서 뽑은 156×96 자세별로 머리·몸통·꼬리의 기준점을 맞춘다.
function drawSeasonCat(canvas, pose, cat, costume, [base, hat, body, scarf, ribbon]) {
  const ctx = canvas.getContext("2d");
  ctx.resetTransform();
  ctx.clearRect(0, 0, canvas.width, canvas.height);
  if (!base) return;
  const [x, y, cx, cy, tx, ty] = {
    Walk: [95,40,70,66,48,46],
    Run: [111,38,71,61,35,56],
    Rest: [102,55,68,70,0,0],
  }[pose];
  const tilt = cat.id === "calico" ? 0.12 : cat.id === "mackerel" ? -0.055 : 0;
  ctx.scale(2.5, 2.5);
  ctx.translate((156 - (tx || 35) - x - 31)/2, 29);
  ctx.drawImage(base, 0, 0);
  function fill(color, path) {
    ctx.fillStyle = color;
    ctx.fill(new Path2D(path));
  }
  function around(x, y, draw) {
    ctx.save(); ctx.translate(x, y); draw(); ctx.restore();
  }
  const cloth = costume?.scarf;
  around(cx, cy, () => {
    if (body) {
      // 원본 자세별 엉덩이에서 어깨까지 맞춘다. 구판은 목이 위에 있어 한 번만 돌린다.
      const [width, height, angle] = {
        Walk: [65, 57, -.045],
        Run: [76, 64, -.09],
        Rest: [72, 62, -.035],
      }[pose];
      const h = height * (cat.id === "white" ? 1 : .94);
      ctx.rotate(angle);
      if (cat.neckOnRight) ctx.drawImage(body, -width/2, -h/2, width, h);
      else {
        ctx.rotate(Math.PI/2);
        ctx.drawImage(body, -h/2, -width/2, h, width);
      }
    }
    else if (cloth && costume.cape) {
      fill("#" + cloth.shade, "M-26 7 Q-16 -23 20 -15 L20 12 Q-9 20 -26 7");
      fill("#" + cloth.base, "M-23 6 Q-15 -17 17 -14 L16 8 Q-8 16 -23 6");
      fill("#" + cloth.trim, "M-25 1 Q-7 12 18 5 L18 12 Q-7 19 -27 7Z");
    }
  });
  if (!body && (scarf || cloth)) around(x-15, y+21, () => {
    if (scarf) return ctx.drawImage(scarf, -28, -15, 56, 30);
    ctx.rotate(0.22);
    fill("#" + cloth.shade, "M-12 -3 L-29 14 L-20 19 L-5 4Z");
    fill("#" + cloth.base, "M-24 -9 Q-18 -15 19 -6 Q27 0 19 8 Q-14 12 -23 1Z");
    for (let i=-15; i<=13; i+=10) {
      ctx.fillStyle = "#" + cloth.accent;
      ctx.fillRect(i, 0, 3, 7);
    }
  });
  if (tx && (ribbon || costume?.ribbon)) around(tx, ty, () => {
    if (ribbon) return ctx.drawImage(ribbon, -12, -12, 24, 24);
    ctx.rotate(-0.3);
    fill("#" + costume.ribbon.base, "M0 0 Q-14 -13 -11 5 Q-9 8 0 2 Q14 12 11 -5 Q9 -9 0 0");
    ctx.fillStyle = "#" + costume.ribbon.accent;
    ctx.beginPath(); ctx.arc(0, 0, 3, 0, Math.PI*2); ctx.fill();
  });
  // 앞쪽 얼굴과 귀가 깃·소매를 가린다.
  ctx.save();
  ctx.beginPath(); ctx.ellipse(x, y, 34, 27, tilt, 0, Math.PI*2); ctx.clip();
  ctx.drawImage(base, 0, 0);
  ctx.restore();
  around(x, y, () => {
    ctx.rotate(tilt);
    if (costume?.redNose) {
      ctx.fillStyle = "#d83a30"; ctx.beginPath(); ctx.arc(0, 11, 4, 0, Math.PI*2); ctx.fill();
    }
    if (hat) {
      if (body) ctx.drawImage(hat, -39, -72, 78, 78);
      else {
        const height = Math.min(52, 58*hat.height/hat.width);
        ctx.drawImage(hat, -29, -12-height, 58, height);
      }
    }
  });
}
