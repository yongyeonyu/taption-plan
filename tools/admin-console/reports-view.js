// 본문은 펼칠 때만 읽고, 닫거나 다른 화면으로 이동하면 지운다.
function createReportView(openSettings) {
  const list = $("reportList"), status = $("reportStatus"), pager = $("reportPager");
  const time = new Intl.DateTimeFormat("ko-KR", {
    timeZone: "Asia/Seoul", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit", hourCycle: "h23",
  });
  let page = 0, generation = 0;
  const cursors = [];
  const button = (textContent, onclick) => el("button", { textContent, onclick });
  function clear(reset = true) {
    generation++;
    if (reset) cursors.length = 0;
    list.replaceChildren();
    pager.hidden = true;
    status.textContent = "";
  }

  function row(item) {
    const { id, kind, version, build, total, count } = item;
    const titles = { log: "진단 로그", raw: "원본 전송 요약", icon: "아이콘 요청", error: "자동 오류" };
    const info = {
      log: [item.model, `${count}/${total}조각`, count !== total || !total ? "전송 확인 필요" : ""],
      raw: [`전송 예정 ${item.samples?.toLocaleString("ko-KR")}개 · 펼쳐서 수신 확인`],
      icon: [{ new: "새 아이콘", fix: "아이콘 수정", same: "기존 아이콘" }[item.request]],
      error: [item.feature || item.screen, item.error || item.action, item.code],
    }[kind].filter(Boolean).join(" · ");
    const summaryInfo = el("span", { class: kind === "log" && (!total || total !== count) ? "bad" : "muted", textContent: info });
    const body = el("div", { class: "report-body", role: "status" });
    const entry = el("details", { class: "report-row" },
      el("summary", {}, el("strong", { textContent: titles[kind] }),
        summaryInfo,
        el("small", { textContent: [version, build && `(${build})`].filter(Boolean).join(" ") }),
        el("time", { textContent: time.format(item.at) })), body);
    let sequence = 0;
    async function expand(part = 0) {
      const request = ++sequence;
      const current = () => sequence === request && entry.open && entry.isConnected;
      body.textContent = "상세 내용을 읽고 있어요.";
      try {
        const data = await api("GET", "/api/reports?" + new URLSearchParams({ kind, id, part }));
        if (!current()) return;
        if (kind !== "log") {
          if (kind === "raw" && typeof data.complete === "boolean") {
            summaryInfo.className = data.complete ? "muted" : "bad";
            summaryInfo.textContent = data.fields[0][1];
          }
          const fields = data.fields.flatMap(([label, value]) => [
            el("dt", { textContent: label }), el("dd", { textContent: value }),
          ]);
          body.replaceChildren(fields.length ? el("dl", {}, fields) : "추가 정보가 없습니다.");
          return;
        }
        if (data.missing) {
          data.total = total;
          data.parts = Array(Math.min(8, Math.max(0, total - part))).fill(null);
        }
        const content = data.parts.map((text, i) => text ?? `\n[${part+i+1}번째 조각 누락]\n`).join("");
        body.replaceChildren(el("pre", { tabIndex: 0, textContent: content }));
        if (data.total > 8) {
          body.append(el("div", { class: "row end" },
            part > 0 && button("앞부분", () => expand(part - 8)),
            `${part + 1}–${part + data.parts.length} / ${data.total}조각`,
            part + 8 < data.total && button("뒷부분", () => expand(part + 8))));
        }
      } catch (error) {
        if (current()) body.replaceChildren(error.message, button("다시 시도", () => expand(part)));
      }
    }
    entry.ontoggle = () => {
      if (entry.open) expand();
      else { sequence++; body.replaceChildren(); }
    };
    return entry;
  }

  async function load(target = 0) {
    clear(target === 0);
    const request = generation;
    page = target;
    status.textContent = "PostHog에서 불러오는 중…";
    const params = new URLSearchParams({ kind: $("reportKind").value, days: $("reportDays").value });
    if (page) params.set("cursor", cursors[page]);
    try {
      const data = await api("GET", "/api/reports?" + params);
      if (generation !== request) return;
      if (data.state === "practice") {
        status.textContent = "연습 모드에서는 PostHog에 연결하지 않습니다.";
        return;
      }
      if (data.state === "setup") {
        const missing = [!data.projectSet && "프로젝트 번호", !data.keySet && "조회 전용 API 키(Query Read)"].filter(Boolean);
        status.textContent = "사용자가 보낸 진단 로그와 아이콘 요청, 앱에서 자동으로 보낸 오류를 모아 봅니다.";
        list.replaceChildren(el("div", { class: "report-setup" },
          el("strong", { textContent: "Plan의 PostHog 프로젝트를 연결하세요" }),
          el("p", { textContent: `이 Mac에 ${missing.join(" · ")} 항목을 저장한 뒤 이 메뉴를 다시 열어 주세요.` }),
          el("button", { class: "primary", textContent: "PostHog 연결 설정", onclick: openSettings })));
        return;
      }
      status.textContent = data.items.length
        ? "최신순 · 한국 시간 · 항목을 열면 상세 내용이 보입니다."
        : "이 기간에 해당하는 항목이 없습니다.";
      list.replaceChildren(...data.items.map(row));
      cursors.length = page + 1;
      if (data.next) cursors.push(data.next);
      pager.hidden = !page && !data.next;
      $("reportPage").textContent = `${page + 1}쪽`;
      $("reportPrev").disabled = page === 0;
      $("reportNext").disabled = !data.next;
    } catch (error) {
      if (generation !== request) return;
      status.textContent = error.message;
      list.replaceChildren(button("연결 설정", openSettings), button("다시 시도", () => load(page)));
    }
  }
  $("reportKind").onchange = $("reportDays").onchange = $("reloadReports").onclick = () => load();
  $("reportPrev").onclick = () => load(page - 1);
  $("reportNext").onclick = () => load(page + 1);
  return { load, clear };
}
