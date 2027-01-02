(() => {
  "use strict";

  const CJK_RE = /[\u3040-\u30ff\u4e00-\u9fff\uac00-\ud7af]/;
  const SPACE_CJK_RE = /(?<=[\u3040-\u30ff\u4e00-\u9fff\uac00-\ud7af])\s+(?=[\u3040-\u30ff\u4e00-\u9fff\uac00-\ud7af])/g;
  const LATIN_RE = /[A-Za-z]/;
  const WORD_RE = /(?<![A-Za-z0-9])[A-Za-z]+(?![A-Za-z0-9])/g;
  const PLATE_SLOT_RE = /\[([^\]]+)\]|([^\s\[\]]+)/g;
  const TICK_SVG =
    '<svg viewBox="0 0 16 16"><path d="M3 8.5l3.2 3.2L13 4.8" fill="none" stroke="rgb(32,32,44)" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/></svg>';

  const DEFAULT_LABELS = {
    default_place: "Rafi's Garage",
    prompt_key: "D-pad right",
    offroad: "OFF-ROAD",
    road: "ROAD",
    foot_registered: "Registered: Rafi's work stays on this car.",
    foot_unregistered: "Not registered: look all you like, Sunshine cars keep parts.",
  };

  const HTML_LANG_MAP = {
    zh: "zh-Hans",
  };

  const state = {
    config: {
      enabled: true,
      show_english_sub: false,
      lang_override: "",
    },
    lang: "en",
    labels: Object.assign({}, DEFAULT_LABELS),
    // Per-language compiled dictionary cache: langCode -> compiled | null
    dictCache: new Map(),
    // Externally registered dictionaries via window.RGVIOverlayI18n.register()
    registeredDicts: new Map(),
    activeDict: null,
    pendingLoads: new Map(),
    transCache: new Map(),
    lastMsg: null,
  };

  const els = {
    fade: document.getElementById("fade-layer"),
    toastLayer: document.getElementById("toast-layer"),
    toastBox: document.getElementById("toast-box"),
    promptLayer: document.getElementById("prompt-layer"),
    promptText: document.getElementById("prompt-text"),
    promptKey: document.getElementById("prompt-key"),
    shopLayer: document.getElementById("shop-layer"),
    headerParent: document.getElementById("header-parent"),
    headerTitle: document.getElementById("header-title"),
    headerSub: document.getElementById("header-sub"),
    bankBox: document.getElementById("bank-box"),
    bankText: document.getElementById("bank-text"),
    stripWrap: document.getElementById("strip-wrap"),
    stripTab: document.getElementById("strip-tab"),
    stripColors: document.getElementById("strip-colors"),
    stripName: document.getElementById("strip-name"),
    stripRight: document.getElementById("strip-right"),
    menuWrap: document.getElementById("menu-wrap"),
    menuRows: document.getElementById("menu-rows"),
    menuScroll: document.getElementById("menu-scroll"),
    menuScrollThumb: document.getElementById("menu-scroll-thumb"),
    menuCounter: document.getElementById("menu-counter"),
    menuFootSep: document.getElementById("menu-foot-sep"),
    menuFoot: document.getElementById("menu-foot"),
    perfPanel: document.getElementById("perf-panel"),
    perfClass: document.getElementById("perf-class"),
    perfTitle: document.getElementById("perf-title"),
    perfBody: document.getElementById("perf-body"),
    perfOffLabel: document.getElementById("perf-off-label"),
    perfRoadLabel: document.getElementById("perf-road-label"),
    perfRoadVal: document.getElementById("perf-road-val"),
    perfRoadDelta: document.getElementById("perf-road-delta"),
    perfOffVal: document.getElementById("perf-off-val"),
    perfOffDelta: document.getElementById("perf-off-delta"),
    keyHints: document.getElementById("key-hints"),
  };

  // Pooled DOM rows for low-GC scrolling
  const rowPool = [];
  let perfBarEls = null;
  let lastPerfCar = null;
  let perfWasHidden = true;
  let lastKeysSig = "";
  let lastRowH = "";

  function escapeRegExp(s) {
    return s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  }

  function normalizeLang(code) {
    if (typeof code !== "string") return "en";
    const trimmed = code.trim().toLowerCase();
    if (!trimmed) return "en";
    if (!/^[a-z]{2,3}(?:-[a-z0-9]{2,8})*$/.test(trimmed)) return "en";
    return trimmed;
  }

  function baseLang(code) {
    const idx = code.indexOf("-");
    return idx > 0 ? code.slice(0, idx) : code;
  }

  function compileDict(raw, langCode) {
    if (!raw || typeof raw !== "object") return null;
    const metaIn = raw.meta && typeof raw.meta === "object" ? raw.meta : {};
    const meta = {
      lang: typeof metaIn.lang === "string" ? metaIn.lang : langCode,
      name: typeof metaIn.name === "string" ? metaIn.name : langCode,
      join_cjk: metaIn.join_cjk === true,
      strip_suffixes: Array.isArray(metaIn.strip_suffixes)
        ? metaIn.strip_suffixes.filter((s) => typeof s === "string" && s.length > 0)
        : ["s", "ed", "ing"],
    };

    const exact = Object.assign(Object.create(null), raw.exact || {});
    const exactLower = Object.create(null);
    for (const k of Object.keys(exact)) {
      exactLower[k.toLowerCase()] = exact[k];
    }

    const words = Object.create(null);
    const wordsIn = raw.words || {};
    for (const k of Object.keys(wordsIn)) {
      words[k.toLowerCase()] = wordsIn[k];
    }

    let phraseRe = null;
    const phraseMap = Object.create(null);
    const phrases = Array.isArray(raw.phrases) ? raw.phrases : [];
    if (phrases.length > 0) {
      const sorted = phrases
        .filter((pair) => Array.isArray(pair) && typeof pair[0] === "string" && pair[0].length > 0 && typeof pair[1] === "string")
        .slice()
        .sort((a, b) => b[0].length - a[0].length);
      const parts = [];
      for (let i = 0; i < sorted.length; i++) {
        phraseMap[sorted[i][0].toLowerCase()] = sorted[i][1];
        parts.push(escapeRegExp(sorted[i][0]));
      }
      if (parts.length > 0) {
        phraseRe = new RegExp(`\\b(?:${parts.join("|")})\\b`, "gi");
      }
    }

    return { meta, exact, exactLower, words, phraseRe, phraseMap };
  }

  function applyHtmlLang(langCode) {
    const htmlLang = HTML_LANG_MAP[langCode] || HTML_LANG_MAP[baseLang(langCode)] || langCode || "en";
    document.documentElement.lang = htmlLang;
  }

  function clearTransCache() {
    state.transCache.clear();
  }

  function rerenderLast() {
    if (state.lastMsg) {
      handleRgviMessage(state.lastMsg);
    }
  }

  async function loadDictForLang(langCode) {
    const norm = normalizeLang(langCode);
    if (norm === "en") return null;

    if (state.registeredDicts.has(norm)) {
      return state.registeredDicts.get(norm);
    }
    const base = baseLang(norm);
    if (base !== norm && state.registeredDicts.has(base)) {
      return state.registeredDicts.get(base);
    }
    if (state.dictCache.has(norm)) {
      return state.dictCache.get(norm);
    }
    if (state.pendingLoads.has(norm)) {
      return state.pendingLoads.get(norm);
    }

    const promise = (async () => {
      const candidates = base !== norm ? [norm, base] : [norm];
      for (const c of candidates) {
        try {
          const res = await fetch(`./lang/partnames_${c}.json`);
          if (res && res.ok) {
            const raw = await res.json();
            const compiled = compileDict(raw, c);
            if (state.registeredDicts.has(norm)) {
              return state.registeredDicts.get(norm);
            }
            state.dictCache.set(norm, compiled);
            if (c !== norm && !state.registeredDicts.has(c)) state.dictCache.set(c, compiled);
            return compiled;
          }
        } catch (_e) {
          // Missing dictionary falls back gracefully to passthrough.
        }
      }
      if (state.registeredDicts.has(norm)) {
        return state.registeredDicts.get(norm);
      }
      state.dictCache.set(norm, null);
      return null;
    })();

    state.pendingLoads.set(norm, promise);
    try {
      return await promise;
    } finally {
      state.pendingLoads.delete(norm);
    }
  }

  let langGen = 0;

  async function setLanguage(code) {
    const effective = normalizeLang(state.config.lang_override || code || "en");
    const base = baseLang(effective);
    if (effective === state.lang && (effective === "en" || state.dictCache.has(effective) || state.registeredDicts.has(effective))) {
      return;
    }
    const gen = ++langGen;
    state.lang = effective;
    applyHtmlLang(effective);
    clearTransCache();
    // Swap synchronously so renders before async fetch completes never use the previous language's dictionary.
    state.activeDict =
      state.registeredDicts.get(effective) ||
      state.registeredDicts.get(base) ||
      state.dictCache.get(effective) ||
      null;

    const dict = await loadDictForLang(effective);
    if (gen !== langGen || state.lang !== effective) return;
    state.activeDict = state.registeredDicts.get(effective) || state.registeredDicts.get(base) || dict;
    lastKeysSig = "";
    rerenderLast();
  }

  function registerLanguage(code, dictObj) {
    const norm = normalizeLang(code);
    if (norm === "en") return false;
    const compiled = compileDict(dictObj, norm);
    if (!compiled) return false;
    state.registeredDicts.set(norm, compiled);
    state.dictCache.set(norm, compiled);
    if (state.lang === norm || baseLang(state.lang) === norm) {
      state.activeDict = compiled;
      clearTransCache();
      lastKeysSig = "";
      rerenderLast();
    }
    return true;
  }

  function translateText(raw) {
    if (typeof raw !== "string" || raw.length === 0) return "";
    const dict = state.activeDict;
    if (!dict) return raw;
    if (state.transCache.has(raw)) return state.transCache.get(raw);

    if (!LATIN_RE.test(raw)) {
      if (state.transCache.size > 4000) state.transCache.clear();
      state.transCache.set(raw, raw);
      return raw;
    }

    const exact = dict.exact[raw] || dict.exactLower[raw.toLowerCase()];
    if (exact) {
      if (state.transCache.size > 4000) state.transCache.clear();
      state.transCache.set(raw, exact);
      return exact;
    }

    let out = raw;
    if (dict.phraseRe) {
      out = out.replace(dict.phraseRe, (m) => dict.phraseMap[m.toLowerCase()] || m);
    }

    const suffixes = dict.meta.strip_suffixes;
    out = out.replace(WORD_RE, (w, offset, full) => {
      const prev = offset > 0 ? full[offset - 1] : "";
      // Preserve possessive 's / 'S (e.g. "Rafi's", "Driver's")
      if (w.length === 1 && (w === "s" || w === "S") && (prev === "'" || prev === "\u2019")) {
        return w;
      }
      // Preserve standalone uppercase model/option letters (e.g. "Type A", "Model S")
      if (w.length === 1 && (w === "A" || w === "S")) {
        return w;
      }
      const lw = w.toLowerCase();
      if (lw in dict.words) return dict.words[lw];
      for (let i = 0; i < suffixes.length; i++) {
        const sfx = suffixes[i];
        if (lw.endsWith(sfx) && lw.length > sfx.length + 2) {
          const stem = lw.slice(0, -sfx.length);
          if (stem in dict.words) return dict.words[stem];
        }
      }
      return w;
    });

    if (dict.meta.join_cjk) {
      out = out.replace(SPACE_CJK_RE, "");
    } else {
      out = out.replace(/\s{2,}/g, " ");
    }
    out = out.replace(/\s+-\s+/g, " - ").trim();

    if (state.transCache.size > 4000) state.transCache.clear();
    state.transCache.set(raw, out);
    return out;
  }

  function applyLabels(labels) {
    if (labels && typeof labels === "object") {
      Object.assign(state.labels, DEFAULT_LABELS, labels);
    }
    if (els.promptKey) {
      els.promptKey.textContent = state.labels.prompt_key;
    }
    if (els.perfOffLabel) {
      els.perfOffLabel.textContent = state.labels.offroad;
    }
    if (els.perfRoadLabel) {
      els.perfRoadLabel.textContent = state.labels.road;
    }
  }

  function rgbCss(swatch) {
    if (!Array.isArray(swatch) || swatch.length < 3) return "#888";
    const r = Math.round(Math.max(0, Math.min(1, swatch[0])) * 255);
    const g = Math.round(Math.max(0, Math.min(1, swatch[1])) * 255);
    const b = Math.round(Math.max(0, Math.min(1, swatch[2])) * 255);
    return `rgb(${r},${g},${b})`;
  }

  function renderToast(toast) {
    if (!toast || !toast.text) {
      els.toastLayer.classList.add("hidden");
      return;
    }
    const alpha = Math.max(0, Math.min(1, typeof toast.a === "number" ? toast.a : 1));
    els.toastLayer.style.opacity = String(alpha);
    els.toastBox.textContent = toast.text;
    els.toastLayer.classList.remove("hidden");
  }

  function renderFade(alpha) {
    const a = Math.max(0, Math.min(1, typeof alpha === "number" ? alpha : 0));
    els.fade.style.opacity = String(a);
  }

  function renderStrip(strip) {
    if (!strip || typeof strip !== "object") {
      els.stripWrap.classList.add("hidden");
      els.menuWrap.classList.remove("with-strip");
      return;
    }
    els.stripWrap.classList.remove("hidden");
    els.menuWrap.classList.add("with-strip");
    els.stripTab.textContent = strip.tab ? translateText(strip.tab) : "";
    if (Array.isArray(strip.colors) && strip.colors.length > 0) {
      els.stripColors.classList.remove("hidden");
      els.stripColors.innerHTML = "";
      const frag = document.createDocumentFragment();
      for (let i = 0; i < strip.colors.length; i++) {
        const cell = document.createElement("div");
        cell.className = "strip-swatch" + (i + 1 === strip.at ? " active" : "");
        if (strip.colors[i]) {
          cell.style.background = rgbCss(strip.colors[i]);
        }
        frag.appendChild(cell);
      }
      els.stripColors.appendChild(frag);
    } else {
      els.stripColors.classList.add("hidden");
    }
    els.stripName.textContent = strip.name ? `<  ${translateText(strip.name)}  >` : "";
    els.stripRight.textContent = strip.right ? translateText(strip.right) : "";
  }

  function ensurePerfBars(count) {
    if (perfBarEls && perfBarEls.length === count) return;
    els.perfBody.innerHTML = "";
    perfBarEls = [];
    for (let i = 0; i < count; i++) {
      const row = document.createElement("div");
      row.className = "perf-bar-row";

      const top = document.createElement("div");
      top.className = "perf-bar-top";
      const name = document.createElement("span");
      name.className = "perf-bar-name";
      const nums = document.createElement("span");
      nums.className = "perf-bar-nums";
      const delta = document.createElement("span");
      delta.className = "perf-delta hidden";
      const val = document.createElement("span");
      val.className = "perf-num";
      nums.append(delta, val);
      top.append(name, nums);

      const track = document.createElement("div");
      track.className = "perf-track";
      const fillBase = document.createElement("div");
      fillBase.className = "perf-fill-base";
      const fillDiff = document.createElement("div");
      fillDiff.className = "perf-fill-diff";
      const stockMark = document.createElement("div");
      stockMark.className = "perf-stock-mark hidden";
      track.append(fillBase, fillDiff, stockMark);

      row.append(top, track);
      els.perfBody.appendChild(row);
      perfBarEls.push({ name, delta, val, fillBase, fillDiff, stockMark });
    }
  }

  function setDeltaBadge(el, change, digits) {
    if (!change || Math.abs(change) < 1e-6) {
      el.classList.add("hidden");
      el.textContent = "";
      return;
    }
    const better = change > 0;
    el.classList.remove("hidden", "better", "worse");
    el.classList.add(better ? "better" : "worse");
    el.textContent = (better ? "\u25B2 " : "\u25BC ") + Math.abs(change).toFixed(digits);
  }

  function renderPerf(panel) {
    if (!panel || !Array.isArray(panel.bars)) {
      els.perfPanel.classList.add("hidden");
      perfWasHidden = true;
      return;
    }
    els.perfPanel.classList.remove("hidden");
    const cls = panel.class ? translateText(panel.class) : "";
    els.perfClass.textContent = cls;
    els.perfClass.classList.toggle("hidden", !cls);
    els.perfTitle.textContent = translateText(panel.title || "");

    ensurePerfBars(panel.bars.length);
    const snap = perfWasHidden || lastPerfCar !== panel.car;
    lastPerfCar = panel.car;
    perfWasHidden = false;

    for (let i = 0; i < panel.bars.length; i++) {
      const b = panel.bars[i];
      const ui = perfBarEls[i];
      ui.name.textContent = translateText(b.name || "");
      const v = Math.max(0, Math.min(10, Number(b.value) || 0));
      const ch = Number(b.change) || 0;
      const own = Math.max(0, Math.min(10, v - ch));
      ui.val.textContent = v.toFixed(1);
      setDeltaBadge(ui.delta, ch, 1);

      const basePct = Math.min(own, v) * 10;
      const diffPct = Math.abs(v - own) * 10;
      if (snap) {
        ui.fillBase.style.transition = "none";
        ui.fillDiff.style.transition = "none";
      } else {
        ui.fillBase.style.transition = "";
        ui.fillDiff.style.transition = "";
      }
      ui.fillBase.style.transform = `scaleX(${basePct / 100})`;
      if (diffPct > 0.2) {
        ui.fillDiff.className = "perf-fill-diff " + (v > own ? "better" : "worse");
        ui.fillDiff.style.transform = `translateX(${basePct}%) scaleX(${diffPct / 100})`;
      } else {
        ui.fillDiff.style.transform = "scaleX(0)";
      }
      if (typeof b.stock === "number") {
        const sp = Math.max(0, Math.min(10, b.stock)) * 10;
        ui.stockMark.style.left = `${sp}%`;
        ui.stockMark.classList.remove("hidden");
      } else {
        ui.stockMark.classList.add("hidden");
      }
    }

    els.perfRoadVal.textContent = String(Math.round(Number(panel.road) || 0));
    setDeltaBadge(els.perfRoadDelta, Number(panel.road_change) || 0, 0);
    els.perfOffVal.textContent = String(Math.round(Number(panel.off) || 0));
    setDeltaBadge(els.perfOffDelta, Number(panel.off_change) || 0, 0);
  }

  function buttonLabel(code) {
    switch (code) {
      case "btn_a": return { text: "A", pill: false };
      case "btn_b": return { text: "B", pill: false };
      case "btn_x": return { text: "X", pill: false };
      case "btn_y": return { text: "Y", pill: false };
      case "btn_rs": return { text: "RS", pill: false };
      case "btn_ls": return { text: "LS", pill: false };
      case "btn_lt": return { text: "LT", pill: true };
      case "btn_rt": return { text: "RT", pill: true };
      case "btn_lb": return { text: "LB", pill: true };
      case "btn_rb": return { text: "RB", pill: true };
      default: return { text: code.replace(/^btn_/, "").toUpperCase(), pill: true };
    }
  }

  function renderKeys(keys, backProgress) {
    const bp = typeof backProgress === "number" && backProgress > 0.05 ? Math.round(backProgress * 100) : 0;
    const sig = (Array.isArray(keys) ? keys.map((k) => `${k.label}:${(k.btns || []).join(",")}`).join("|") : "") + `#${bp}#${state.lang}`;
    if (sig === lastKeysSig) return;
    lastKeysSig = sig;

    els.keyHints.innerHTML = "";
    if (!Array.isArray(keys)) return;
    const frag = document.createDocumentFragment();
    for (let i = 0; i < keys.length; i++) {
      const k = keys[i];
      const item = document.createElement("div");
      item.className = "hint-item";

      const word = document.createElement("span");
      word.className = "hint-word";
      word.textContent = k.label || "";
      item.appendChild(word);

      const btns = Array.isArray(k.btns) ? k.btns : [];
      for (const b of btns) {
        const meta = buttonLabel(b);
        const chip = document.createElement("span");
        chip.className = "hint-btn" + (meta.pill ? " pill" : "");
        chip.textContent = meta.text;
        item.appendChild(chip);
      }

      if (btns[0] === "btn_b" && bp > 0) {
        const bar = document.createElement("div");
        bar.className = "hint-progress";
        const fill = document.createElement("div");
        fill.className = "hint-progress-fill";
        fill.style.width = `${Math.max(0, Math.min(100, bp))}%`;
        bar.appendChild(fill);
        item.appendChild(bar);
      }
      frag.appendChild(item);
    }
    els.keyHints.appendChild(frag);
  }

  function ensureRowPool(count) {
    while (rowPool.length < count) {
      const row = document.createElement("div");
      row.className = "menu-row hidden";

      const tick = document.createElement("span");
      tick.className = "row-tick hidden";
      tick.innerHTML = TICK_SVG;

      const swatch = document.createElement("span");
      swatch.className = "row-swatch hidden";

      const labelWrap = document.createElement("div");
      labelWrap.className = "row-label-wrap";
      const label = document.createElement("div");
      label.className = "row-label";
      const sub = document.createElement("div");
      sub.className = "row-sub hidden";
      labelWrap.append(label, sub);

      const right = document.createElement("span");
      right.className = "row-right hidden";

      row.append(tick, swatch, labelWrap, right);
      els.menuRows.appendChild(row);
      rowPool.push({ row, tick, swatch, label, sub, right });
    }
  }

  function renderPlateEditor(labelEl, rawText) {
    labelEl.className = "row-label plate-edit";
    labelEl.innerHTML = "";
    const frag = document.createDocumentFragment();
    PLATE_SLOT_RE.lastIndex = 0;
    let m;
    while ((m = PLATE_SLOT_RE.exec(rawText)) !== null) {
      const cell = document.createElement("span");
      const active = m[1] !== undefined;
      const ch = active ? m[1] : m[2];
      cell.className = active ? "plate-cell active" : "plate-cell";
      cell.textContent = ch === "_" ? "\u00A0" : ch;
      frag.appendChild(cell);
    }
    labelEl.appendChild(frag);
  }

  function renderShop(v) {
    if (!v || v.prompt) {
      els.shopLayer.classList.add("hidden");
      renderStrip(null);
      if (v && v.prompt && els.promptText) {
        els.promptText.textContent = v.name || state.labels.default_place;
      }
      els.promptLayer.classList.toggle("hidden", !(v && v.prompt));
      perfWasHidden = true;
      return;
    }

    els.promptLayer.classList.add("hidden");
    els.shopLayer.classList.remove("hidden");

    if (v.parent) {
      els.headerParent.textContent = translateText(v.parent) + " /";
      els.headerParent.classList.remove("hidden");
      els.headerTitle.textContent = translateText(v.title || "");
      els.headerSub.classList.add("hidden");
    } else {
      els.headerParent.classList.add("hidden");
      els.headerTitle.textContent = translateText(v.title || "");
      if (v.sub) {
        els.headerSub.textContent = translateText(v.sub);
        els.headerSub.classList.remove("hidden");
      } else {
        els.headerSub.classList.add("hidden");
      }
    }

    if (v.bank) {
      els.bankText.textContent = v.bank;
      els.bankBox.classList.remove("hidden");
    } else {
      els.bankBox.classList.add("hidden");
    }

    renderStrip(v.strip || null);

    const rows = Array.isArray(v.rows) ? v.rows : [];
    const total = Number(v.total) || rows.length;
    const shown = Math.max(1, Number(v.shown) || rows.length || 1);
    const top = Math.max(1, Number(v.top) || 1);
    const sel = Math.max(1, Number(v.sel) || 1);
    const isPlatePage = v.level === 7;
    const rowH = Math.min(62.5, 750 / Math.min(shown, Math.max(1, rows.length)));
    const rowHVal = `calc(${rowH} * var(--u))`;
    if (rowHVal !== lastRowH) {
      lastRowH = rowHVal;
      els.menuRows.style.setProperty("--row-h", rowHVal);
    }

    ensureRowPool(rows.length);
    for (let i = 0; i < rowPool.length; i++) {
      const slot = rowPool[i];
      if (i >= rows.length) {
        slot.row.className = "menu-row hidden";
        continue;
      }
      const r = rows[i];
      const absIdx = top + i;
      const isSel = absIdx === sel;
      slot.row.className = "menu-row" + (isSel ? " selected" : "") + (r.standout ? " standout" : "");

      slot.tick.classList.toggle("hidden", !r.tick);

      if (r.swatch) {
        slot.swatch.classList.remove("hidden");
        slot.swatch.style.background = rgbCss(r.swatch);
      } else {
        slot.swatch.classList.add("hidden");
      }

      const rawLabel = r.text || "";
      if (isPlatePage || r.raw) {
        if (isPlatePage) {
          renderPlateEditor(slot.label, rawLabel);
        } else {
          slot.label.className = "row-label";
          slot.label.textContent = rawLabel;
        }
        slot.sub.classList.add("hidden");
      } else {
        const displayLabel = translateText(rawLabel);
        slot.label.className = "row-label";
        slot.label.textContent = displayLabel;
        if (
          state.config.show_english_sub &&
          state.activeDict &&
          isSel &&
          rawLabel &&
          displayLabel !== rawLabel &&
          !CJK_RE.test(rawLabel)
        ) {
          slot.sub.textContent = rawLabel;
          slot.sub.classList.remove("hidden");
        } else {
          slot.sub.classList.add("hidden");
        }
      }

      if (r.right) {
        slot.right.classList.remove("hidden");
        slot.right.textContent = isPlatePage ? r.right : translateText(r.right);
      } else {
        slot.right.classList.add("hidden");
      }
    }

    if (total > shown) {
      els.menuScroll.classList.remove("hidden");
      const widthPct = Math.max(6, (shown / total) * 100);
      const maxOffset = Math.max(1, total - shown);
      const leftPct = ((top - 1) / maxOffset) * (100 - widthPct);
      els.menuScrollThumb.style.width = `${widthPct}%`;
      els.menuScrollThumb.style.left = `${leftPct}%`;
    } else {
      els.menuScroll.classList.add("hidden");
    }

    els.menuCounter.textContent = `${sel} / ${total}`;

    const foot = v.warn || (v.keeps ? state.labels.foot_registered : state.labels.foot_unregistered);
    if (foot) {
      els.menuFootSep.classList.remove("hidden");
      els.menuFoot.classList.remove("hidden");
      els.menuFoot.textContent = foot;
    } else {
      els.menuFootSep.classList.add("hidden");
      els.menuFoot.classList.add("hidden");
    }

    renderPerf(v.panel);
    renderKeys(v.keys, v.back_progress);
  }

  function handleRgviMessage(msg) {
    if (state.config.enabled === false) {
      renderFade(0);
      renderToast(null);
      renderShop(null);
      return;
    }

    state.lastMsg = msg;

    if (typeof msg.lang === "string" && msg.lang) {
      setLanguage(msg.lang);
    }
    if (msg.labels) {
      applyLabels(msg.labels);
    }

    switch (msg.t) {
      case "config":
        if (msg.config && typeof msg.config === "object") {
          Object.assign(state.config, msg.config);
          if (state.config.lang_override) {
            setLanguage(state.config.lang_override);
          }
        }
        break;
      case "hide":
        renderFade(0);
        renderToast(null);
        renderShop(null);
        break;
      case "show":
        renderFade(msg.fade || 0);
        renderToast(msg.toast || null);
        renderShop(msg.v || null);
        break;
      case "fade":
        renderFade(msg.a || 0);
        renderToast(null);
        renderShop(null);
        break;
      case "toast":
        renderFade(0);
        renderShop(null);
        renderToast({ text: msg.text, a: msg.a });
        break;
      default:
        break;
    }
  }

  // Public extensible multi-language API for community packs and runtime extensions
  window.RGVIOverlayI18n = {
    register: registerLanguage,
    setLanguage,
    getLanguage: () => state.lang,
    translate: translateText,
    clearCache: clearTransCache,
  };

  let bootDone = false;
  const earlyMessages = [];

  // Register listener synchronously before async config fetch so NavigationCompleted can never drop early frames.
  if (window.chrome && window.chrome.webview) {
    window.chrome.webview.addEventListener("message", (ev) => {
      if (ev && ev.data && typeof ev.data === "object") {
        if (bootDone) {
          handleRgviMessage(ev.data);
        } else {
          if (earlyMessages.length > 32) earlyMessages.shift();
          earlyMessages.push(ev.data);
        }
      }
    });
  }

  async function boot() {
    try {
      const cfgRes = await fetch("overlay_config.json").catch(() => null);
      if (cfgRes && cfgRes.ok) {
        const cfg = await cfgRes.json();
        if (cfg && typeof cfg === "object") {
          Object.assign(state.config, cfg);
        }
      }
      if (state.config.lang_override) {
        await setLanguage(state.config.lang_override);
      } else {
        applyHtmlLang(state.lang);
      }
    } catch (_e) {
      // Keep rendering safely even if config fetch fails.
    }

    bootDone = true;
    while (earlyMessages.length > 0) {
      handleRgviMessage(earlyMessages.shift());
    }
    if (window.chrome && window.chrome.webview) {
      window.chrome.webview.postMessage({ t: "ui_ready" });
    }
  }

  boot();
})();
