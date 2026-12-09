(() => {
  "use strict";

  const strings = {
    "zh-Hans": {
      switch: "译文", translation: "译文", easy: "简明日语", original: "日语原文",
      loading: "正在翻译…", needsDownload: "需要下载系统翻译语言。", download: "下载语言",
      unavailable: "使用系统翻译需要 macOS 15 或更新版本。",
      unsupported: "此 Mac 暂不支持翻译成当前界面语言。", tooLarge: "文章太长，无法一次翻译。",
      error: "暂时无法完成翻译。", retry: "重试",
    },
    "zh-Hant": {
      switch: "譯文", translation: "譯文", easy: "簡明日語", original: "日語原文",
      loading: "正在翻譯⋯", needsDownload: "需要下載系統翻譯語言。", download: "下載語言",
      unavailable: "使用系統翻譯需要 macOS 15 或更新版本。",
      unsupported: "此 Mac 暫不支援翻譯成目前的介面語言。", tooLarge: "文章太長，無法一次翻譯。",
      error: "暫時無法完成翻譯。", retry: "重試",
    },
    en: {
      switch: "Translation", translation: "Translation", easy: "Easy Japanese", original: "Original Japanese",
      loading: "Translating…", needsDownload: "A system language download is required.", download: "Download languages",
      unavailable: "System translation requires macOS 15 or later.",
      unsupported: "This Mac cannot translate into the current interface language.", tooLarge: "This article is too long to translate at once.",
      error: "Translation is temporarily unavailable.", retry: "Try again",
    },
    ja: {
      switch: "訳文", translation: "訳文", easy: "やさしい日本語", original: "日本語の原文",
      loading: "翻訳中…", needsDownload: "システムの翻訳言語のダウンロードが必要です。", download: "言語をダウンロード",
      unavailable: "システム翻訳にはmacOS 15以降が必要です。",
      unsupported: "このMacでは現在の表示言語に翻訳できません。", tooLarge: "記事が長すぎるため、一度に翻訳できません。",
      error: "翻訳できませんでした。", retry: "再試行",
    },
  };

  const session = Date.now().toString(36) + Math.random().toString(36).slice(2);
  const cache = new Map();
  let nextRequest = 0;
  let catalog = {};
  let enabled = false;
  let send = () => {};
  let onChange = () => {};
  let control = null;
  let controlLabel = null;
  let columns = null;
  let panel = null;
  let article = null;
  let locale = "zh-Hans";
  let input = [];
  let lyrics = false;
  let key = null;
  let pending = null;
  let result = null;
  let rendered = null;

  function chooseLocale(value) {
    const normalized = String(value || "").replaceAll("_", "-").toLowerCase();
    if (/^zh(?:$|-)/.test(normalized)) {
      return /(?:-hant|-tw|-hk|-mo)(?:$|-)/.test(normalized) ? "zh-Hant" : "zh-Hans";
    }
    if (/^ja(?:$|-)/.test(normalized)) return "ja";
    if (/^en(?:$|-)/.test(normalized)) return "en";
    return "zh-Hans";
  }

  function configure(options = {}) {
    send = options.send || send;
    onChange = options.onChange || onChange;
    const nextControl = document.getElementById("translation-toggle");
    if (nextControl !== control) {
      control?.removeEventListener("click", toggle);
      nextControl?.addEventListener("click", toggle);
      control = nextControl;
    }
    controlLabel = control?.querySelector("[data-translation-label]") || document.getElementById("translation-label");
    columns = document.getElementById("reading-columns");
    panel = document.getElementById("translation-panel") || document.getElementById("translation-pane");
    if (control && panel) control.setAttribute("aria-controls", panel.id);
    panel?.setAttribute("aria-live", "polite");
    draw();
  }

  function initialize(options = {}) {
    if (options.translations && typeof options.translations === "object") catalog = options.translations;
    if (typeof options.enabled === "boolean") enabled = options.enabled;
    refresh();
  }

  function update({ article: nextArticle, locale: nextLocale } = {}) {
    article = nextArticle || null;
    if (nextLocale) locale = chooseLocale(nextLocale);
    refresh();
  }

  function toggle() {
    enabled = !enabled;
    onChange(enabled);
    refresh();
  }

  function cancel() {
    if (pending) {
      pending = null;
      send("cancelTranslation");
    }
  }

  function refresh() {
    const song = article?.category === "songs" || (article?.category === "import" &&
      (article.libraryCategory === "songs" || Boolean(article.importedScore)));
    const separator = song ? "\n" : "";
    const nextInput = article?.paragraphs.map((paragraph) =>
      paragraph.map((sentence) => window.Reading.plainText(sentence)).join(separator).trim()
    ).filter(Boolean) || [];
    const nextKey = enabled && article && nextInput.length
      ? JSON.stringify([article.id, locale, song, nextInput]) : null;

    if (nextKey !== key) {
      cancel();
      key = nextKey;
      input = nextInput;
      lyrics = song;
      result = null;
      if (key !== null) {
        const entry = Object.hasOwn(catalog, article.id) ? catalog[article.id] : null;
        const matching = Array.isArray(entry?.source) && entry.source.length === input.length
          && entry.source.every((paragraph, index) => paragraph === input[index]);
        if (matching && Array.isArray(entry[locale])) {
          result = { status: "success", paragraphs: entry[locale] };
        } else if (locale === "ja") {
          result = { status: "original", paragraphs: input };
        } else if (cache.has(key)) {
          result = cache.get(key);
        } else {
          request(false);
        }
      }
    }
    draw();
  }

  function request(allowDownload) {
    if (!key) return;
    pending = `${session}-${++nextRequest}`;
    result = { status: "loading" };
    draw();
    const paragraphs = lyrics ? input.flatMap(verse => verse.split("\n")) : input;
    send("translate", { requestID: pending, locale, paragraphs, allowDownload });
  }

  function receive(event) {
    if (!pending || event.requestID !== pending) return;
    pending = null;
    const states = ["success", "needsDownload", "unavailable", "unsupported", "tooLarge", "error"];
    let status = states.includes(event.status) ? event.status : "error";
    const lengths = lyrics ? input.map(verse => verse.split("\n").length) : input.map(() => 1);
    if (status === "success"
      && !(Array.isArray(event.paragraphs) && event.paragraphs.length === lengths.reduce((sum, length) => sum + length, 0)
        && event.paragraphs.every((paragraph) => typeof paragraph === "string" && paragraph.trim()))) {
      status = "error";
    }
    result = { status };
    if (status === "success") {
      let index = 0;
      result.paragraphs = lengths.map(length => {
        const group = event.paragraphs.slice(index, index + length);
        index += length;
        return group.join("\n");
      });
      cache.set(key, result);
      if (cache.size > 8) cache.delete(cache.keys().next().value);
    }
    draw();
  }

  function element(tag, className, contents) {
    const node = document.createElement(tag);
    node.className = className;
    node.textContent = contents;
    return node;
  }

  function draw() {
    const words = strings[locale];
    if (controlLabel) controlLabel.textContent = words.switch;
    if (control) control.title = words.switch;
    control?.setAttribute("aria-checked", String(enabled));
    if (!panel || !columns) return;

    const visible = key !== null;
    panel.hidden = !visible;
    columns.classList.toggle("with-translation", visible);
    document.body.classList.toggle("reader-translation-open", visible);
    if (!visible) {
      panel.replaceChildren();
      rendered = null;
      return;
    }
    if (rendered?.panel === panel && rendered.key === key && rendered.result === result) return;
    rendered = { panel, key, result };
    const keepFocus = panel.contains(document.activeElement);
    panel.lang = locale;
    panel.setAttribute("aria-labelledby", "translation-heading");
    const caption = result?.status === "original" ? words.original : locale === "ja" ? words.easy : words.translation;
    const heading = element("h2", "translation-heading", caption);
    heading.id = "translation-heading";
    heading.tabIndex = -1;
    const content = document.createElement("div");
    content.className = "translation-content";
    if (result?.status === "success" || result?.status === "original") {
      for (const paragraph of result.paragraphs) content.append(element("p", "", paragraph));
    } else {
      const state = result?.status || "loading";
      const status = element("p", "translation-status", words[state]);
      status.tabIndex = -1;
      content.append(status);
      if (state === "needsDownload" || state === "error") {
        const button = element("button", "review-button translation-action", state === "needsDownload" ? words.download : words.retry);
        button.type = "button";
        button.addEventListener("click", () => {
          request(state === "needsDownload");
          panel.querySelector(".translation-status")?.focus();
        });
        content.append(button);
      }
    }
    panel.replaceChildren(heading, content);
    if (keepFocus) (content.querySelector(".translation-status") || heading).focus();
  }

  window.ReaderTranslation = Object.freeze({ configure, initialize, update, receive, toggle });
})();
