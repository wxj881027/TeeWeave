(() => {
  "use strict";
  const get = id => document.getElementById(id);
  const all = selectors => Array.from(document.querySelectorAll(selectors));
  const menu = get("menu");
  function navigation(open) {
    menu.setAttribute("aria-expanded", String(open));
    get("contents").classList.toggle("expanded", open);
  }
  menu.addEventListener("click", () => navigation(menu.getAttribute("aria-expanded") !== "true"));
  document.addEventListener("click", event => {
    if (!event.target.closest("#menu,#contents")) navigation(false);
  });

  let resetNotice;
  function notify(text) {
    clearTimeout(resetNotice);
    get("notice").textContent = text;
    resetNotice = setTimeout(() => { get("notice").textContent = ""; }, 2500);
  }

  async function copy(text) {
    try {
      await navigator.clipboard.writeText(text);
    } catch {
      const input = document.createElement("textarea");
      const active = document.activeElement;
      input.className = "clipboard";
      input.value = text;
      document.body.append(input);
      input.select();
      let ok = false;
      try { ok = document.execCommand("copy"); }
      finally { input.remove(); active.focus({preventScroll: true}); }
      if (!ok) { notify("请展开代码，手动选择并复制"); return; }
    }
    notify("已复制完整内容");
  }
  // file:// 下浏览器可能将相邻的示例视为跨来源。用页面上同一段代码创建下载。
  function download(text, name) {
    const url = URL.createObjectURL(new Blob([text], {type: "text/plain;charset=utf-8"}));
    const link = document.createElement("a");
    link.download = name;
    link.href = url;
    link.click();
    setTimeout(() => URL.revokeObjectURL(url), 5000);
  }
  all(".code-bar a[download]").forEach(anchor => {
    anchor.addEventListener("click", event => {
      event.preventDefault();
      download(anchor.closest(".snippet").querySelector("code").textContent, anchor.getAttribute("href").split("/").pop());
    });
  });
  all(".copy").forEach(button => {
    button.addEventListener("click", () => copy(button.closest(".snippet").querySelector("code").textContent));
  });

  const search = get("search");
  const results = get("results");
  const query = get("query");
  let selected = 0;
  function selectResult(next) {
    const items = Array.from(results.querySelectorAll("a"));
    if (!items.length) return;
    selected = (next + items.length) % items.length;
    items.forEach((item, n) => item.classList.toggle("selected", n === selected));
    items[selected].scrollIntoView({block: "nearest"});
  }
  function showResults() {
    const value = query.value.trim().toLowerCase();
    // 支持带 weave. 的完整函数和不带前缀的接口。
    const words = value.replace(/\bweave\.(?=[a-z])/g, "").replace(/\(\)$/, "").split(/\s+/);
    const hits = [];
    for (const [url, title, heading, text] of window.TW_INDEX) {
      const topic = (title + " " + heading).toLowerCase();
      const body = text.toLowerCase();
      if (!words.every(word => topic.includes(word) || body.includes(word))) continue;
      const offset = Math.max(0, body.indexOf(words[0]) - 20);
      const excerpt = (offset > 0 ? "…" : "") + text.slice(offset, offset + 95);
      const rank = words.reduce((total, word) => total + (topic.includes(word) ? 5 : 0) +
          (url.startsWith("reference") && word.includes(".") ? 3 : 0), 0);
      hits.push({url, title, heading, excerpt, rank});
    }
    results.replaceChildren();
    for (const hit of hits.sort((a, b) => b.rank - a.rank).slice(0, 24)) {
      const a = document.createElement("a");
      a.href = hit.url;
      const title = document.createElement("strong");
      title.textContent = hit.title + (hit.heading ? "　/　" + hit.heading : "");
      const p = document.createElement("span");
      p.textContent = hit.excerpt;
      a.append(title, p);
      a.addEventListener("click", () => {
        search.close();
        if (get("filter")) { get("filter").value = ""; filterAPI(); }
      });
      results.append(a);
    }
    if (!hits.length) results.textContent = "没有找到相关内容，试试「参数」「授权」或函数名。";
    else selectResult(0);
  }
  function openSearch() {
    navigation(false);
    if (!search.open) search.showModal();
    query.select();
    showResults();
  }
  get("find").addEventListener("click", openSearch);
  query.addEventListener("input", showResults);
  query.addEventListener("keydown", event => {
    if (event.key === "Enter") results.querySelector("a.selected")?.click();
    if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      event.preventDefault();
      selectResult(selected + (event.key === "ArrowDown" ? 1 : -1));
    }
  });
  document.addEventListener("keydown", event => {
    if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === "k") {
      event.preventDefault(); openSearch();
    }
    if (event.key === "Escape") navigation(false);
  });
  search.addEventListener("click", event => {
    if (event.target !== search) return;
    const rect = search.getBoundingClientRect();
    if (event.clientX < rect.left || event.clientX > rect.right ||
        event.clientY < rect.top || event.clientY > rect.bottom) search.close();
  });

  function filterAPI() {
    const terms = get("filter").value.trim().toLowerCase().replace(/\bweave\.(?=[a-z])/g, "").replace(/\(\)$/, "").split(/\s+/);
    let count = 0;
    all("article .wide").forEach(table => {
      let matches = 0;
      table.querySelectorAll("tbody tr").forEach(row => {
        const cell = row.textContent;
        row.hidden = !terms.every(term => cell.toLowerCase().includes(term));
        if (!row.hidden) matches++;
      });
      table.hidden = matches === 0;
      count += matches;
    });
    get("matches").textContent = count + " 条";
  }
  if (get("filter")) {
    get("filter").addEventListener("input", filterAPI);
    filterAPI();
  }
  const headings = all("article h2");
  const toc = all("aside nav a");
  if (toc.length) {
    function mark() {
      let index = 0;
      for (const [i, item] of headings.entries()) {
        if (item.getBoundingClientRect().top <= 145) index = i;
      }
      if (window.innerHeight + window.scrollY >= document.documentElement.scrollHeight - 2) index = toc.length - 1;
      toc.forEach((a, n) => a.classList.toggle("reading", n === index));
    }
    document.addEventListener("scroll", mark, {passive: true});
    mark();
  }

  all(".shot-buttons button").forEach(button => button.addEventListener("click", () => {
    const file = "media/" + button.dataset.image + ".png";
    get("shot").src = file;
    get("shot").alt = button.dataset.alt;
    document.querySelector(".enlarge").href = file;
    all(".shot-buttons button").forEach(b => b.setAttribute("aria-pressed", String(b === button)));
  }));

  if (!get("designer")) return;
  const sliders = all(".sliders input");
  const themes = all(".tones button");
  const code = get("current-code");
  const template = code.textContent;
  const badge = get("badge");
  let theme = 1;
  function update() {
    const values = {theme};
    for (const slider of sliders) {
      values[slider.id] = Number(slider.value);
      slider.parentElement.querySelector("output").value = slider.value;
    }
    themes.forEach(b => b.setAttribute("aria-pressed", String(Number(b.dataset.themeIndex) === theme)));
    code.textContent = template.replace(/(options\.(?:slider|choice)\("(\w+)", "[^"]+", )(\d+)/g,
        (match, prefix, key) => prefix + values[key]);
    const {height, width} = badge.parentElement.getBoundingClientRect();
    const u = height / 300;
    const style = badge.style;
    style.fontSize = values.font * u + "px";
    style.padding = 5 * u + "px " + 8 * u + "px";
    style.color = ["#8ef2d7", "#ffd580", "#ffffff"][theme - 1];
    style.backgroundColor = "rgba(18,49,58," + values.opacity / 100 + ")";
    style.borderRadius = 5 * u + "px";
    style.left = Math.max(0, Math.min(width - badge.offsetWidth, values.left * u)) + "px";
    style.top = Math.max(0, Math.min(height - badge.offsetHeight, values.top * u)) + "px";
  }
  get("reset-mod").addEventListener("click", () => {
    for (const slider of sliders) slider.value = slider.defaultValue;
    theme = 1; update();
  });
  get("copy-mod").addEventListener("click", () => copy(code.textContent));
  get("save-mod").addEventListener("click", () => {
    download(code.textContent, "my_speed.luau");
    notify("把 my_speed.luau 放到 TeeWeave/mods，再执行 tw_scan");
  });
  themes.forEach(b => b.addEventListener("click", () => {theme = Number(b.dataset.themeIndex); update();}));
  sliders.forEach(slider => slider.addEventListener("input", update));
  new ResizeObserver(update).observe(badge.parentElement);
  update();
})();
