(() => {
  "use strict";

  const strings = {
    "zh-Hans": {
      translation: "译文",
      easy: "简明日语",
      loading: "正在翻译…",
      error: "暂时无法完成翻译。",
      retry: "重试",
      tooLarge: "文章太长，无法一次翻译。",
      unsupported: "暂不支持此语言。",
      sourceBuiltIn: "内置译文",
      translateLocal: "本地翻译",
      downloading: "正在下载翻译模型…",
      downloadFailed: "翻译模型下载失败，请重试。",
      sourceLocal: "本地机器译文",
      ready: "可在本机翻译。首次约需下载 75 MB。",
      sourceMachine: "内置学习译文 · 机器翻译",
    },
    "zh-Hant": {
      translation: "譯文",
      easy: "簡明日語",
      loading: "正在翻譯⋯",
      error: "暫時無法完成翻譯。",
      retry: "重試",
      tooLarge: "文章太長，無法一次翻譯。",
      unsupported: "暫不支援此語言。",
      sourceBuiltIn: "內建譯文",
      translateLocal: "本機翻譯",
      downloading: "正在下載翻譯模型⋯",
      downloadFailed: "翻譯模型下載失敗，請重試。",
      sourceLocal: "本機機器譯文",
      ready: "可在本機翻譯。首次約需下載 75 MB。",
      sourceMachine: "內建學習譯文 · 機器翻譯",
    },
    "en": {
      translation: "Translation",
      easy: "Easy Japanese",
      loading: "Translating…",
      error: "Translation is temporarily unavailable.",
      retry: "Try Again",
      tooLarge: "This text is too long to translate at once.",
      unsupported: "This language is currently unsupported.",
      sourceBuiltIn: "Built-in translation",
      translateLocal: "Translate on This Mac",
      downloading: "Downloading translation models…",
      downloadFailed: "Couldn’t download the translation models. Try again.",
      sourceLocal: "On-device machine translation",
      ready: "Translate on this Mac. The first download is about 38 MB.",
      sourceMachine: "Built-in machine translation",
    },
    "ja": {
      translation: "訳文",
      easy: "やさしい日本語",
      loading: "翻訳中…",
      error: "翻訳できませんでした。",
      retry: "再試行",
      tooLarge: "文章が長すぎるため、一度に翻訳できません。",
      unsupported: "この言語には対応していません。",
      sourceBuiltIn: "内蔵の訳文",
      translateLocal: "このMacで英語に翻訳",
      english: "英訳",
      downloading: "翻訳モデルをダウンロード中…",
      downloadFailed: "翻訳モデルをダウンロードできませんでした。もう一度お試しください。",
      sourceLocal: "ローカル機械翻訳",
      ready: "このMacで英語に翻訳できます。初回は約 38 MB のダウンロードが必要です。",
      sourceMachine: "内蔵の機械翻訳",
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
    const entry = article?.passageTranslation ?? (Object.hasOwn(catalog, article?.id) ? catalog[article.id] : null);
    const nextKey = enabled && article && nextInput.length
      ? JSON.stringify([article.id, locale, song, nextInput, entry?.[locale]]) : null;

    if (nextKey !== key) {
      cancel();
      key = nextKey;
      input = nextInput;
      lyrics = song;
      result = null;
      if (key !== null) {
        const matching = Array.isArray(entry?.source) && entry.source.length === input.length
          && entry.source.every((paragraph, index) => paragraph === input[index]);
        if (matching && Array.isArray(entry[locale])) {
          result = { status: "success", paragraphs: entry[locale], source: entry.machine === true ? "sourceMachine" : "sourceBuiltIn" };
        } else if (cache.has(key)) {
          result = cache.get(key);
        } else {
          result = { status: "ready" };
        }
      }
    }
    draw();
  }

  function request() {
    if (!key || pending) return;
    pending = `${session}-${++nextRequest}`;
    result = { status: "loading" };
    draw();
    const paragraphs = lyrics ? input.flatMap(verse => verse.split("\n")) : input;
    send("translate", { requestID: pending, locale, paragraphs, lyrics, allowLocal: true });
  }

  function receive(event) {
    if (!pending || event.requestID !== pending) return;
    if (event.status === "downloading" || event.status === "loading") {
      result = { status: event.status };
      draw();
      return;
    }
    pending = null;
    const states = ["success", "downloadFailed", "unsupported", "tooLarge", "error"];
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
      result.source = "sourceLocal";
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
    if (controlLabel) controlLabel.textContent = words.translation;
    if (control) control.title = words.translation;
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
    const localEnglish = locale === "ja" && result?.source === "sourceLocal";
    panel.lang = localEnglish ? "en" : locale;
    panel.setAttribute("aria-labelledby", "translation-heading");
    const caption = localEnglish ? words.english : locale === "ja" ? words.easy : words.translation;
    const heading = element("h2", "translation-heading", caption);
    heading.id = "translation-heading";
    heading.lang = locale;
    heading.tabIndex = -1;
    const content = document.createElement("div");
    content.className = "translation-content";
    if (result?.status === "success") {
      for (const paragraph of result.paragraphs) content.append(element("p", "", paragraph));
    } else {
      const state = result?.status || "loading";
      const status = element("p", "translation-status", words[state]);
      status.tabIndex = -1;
      content.append(status);
      if (state === "ready" || state === "downloadFailed" || state === "error") {
        const action = element("button", "review-button translation-action", state === "ready" ? words.translateLocal : words.retry);
        action.type = "button";
        action.addEventListener("click", request);
        content.append(action);
      }
    }
    panel.replaceChildren(heading, content);
    if (result?.source) {
      const source = element("p", "translation-source", words[result.source]);
      source.lang = locale;
      panel.append(source);
    }
    if (keepFocus) (content.querySelector(".translation-status") || heading).focus();
  }

  window.ReaderTranslation = Object.freeze({ configure, initialize, update, receive, toggle });
})();
