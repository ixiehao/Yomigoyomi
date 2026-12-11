(() => {
  "use strict";

  const $ = id => document.getElementById(id);
  const escape = value => String(value ?? "").replace(/[&<>"']/g, character =>
    ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[character]);
  const pages = ["today", "library", "lyrics", "calendar", "words", "settings"];
  const languages = [["system", "system"], ["en", "English"], ["zh-Hans", "简体中文"], ["zh-Hant", "繁體中文"], ["ja", "日本語"]];
  const t = (key, ...args) => (strings[key] ?? key).replace(/\{(\d+)\}/g, (_, index) => args[Number(index)] ?? "");
  const et = (key, ...args) => escape(t(key, ...args));
  const speedButtons = Array.from($("speed").querySelectorAll("button"));
  const idle = { stage: "idle", index: -1, source: "article" };
  const send = (action, info = {}) => window.webkit?.messageHandlers?.reader?.postMessage({ action, ...info });
  const icon = name => `<img class="icon" src="icons/${name}.svg" alt="">`;
  const vocabulary = () => {
    const item = activeArticle();
    return item?.vocabularyTranslations?.[locale] ?? (locale === "zh-Hans" ? item?.vocabulary : null) ?? {};
  };
  const articleSource = item => {
    if (item.provenance?.textURL && item.category === "classic") return t("aozoraExcerpt");
    if (item.category === "songs" || item.scoreLicense || (locale === "zh-Hans" && item.sourceType !== "manual")) return item.sourceTitle;
    if (item.category === "classic") return t("aozora");
    if (item.category === "news" || item.category === "technical") return t("newsSource");
    const kind = ({ "图片 OCR": "imageOCR", "文本": "plainText", "手动创建": "manual", manual: "manual" })[item.sourceType];
    return [t("imported"), kind ? t(kind) : item.sourceType].filter(Boolean).join(" · ");
  };
  const visibleReader = () => view === "today" || view === "preview";

  let state = Reading.restore(null);
  let locale = "zh-Hans";
  let dateLocale = locale;
  let percentFormat = new Intl.NumberFormat(locale, { style: "percent" });
  let strings = {};
  let weekStart = 1;
  let monthCursor = null;
  let selectedCalendarDay = "";
  let previewOrigin = "library";
  let voices = [];
  let singers = [];
  let voiceVoxStatus = "";
  let voiceVoxInstalled = false;
  let voiceVoxInstall = null;
  let version = "";
  let update = null;
  let availableRelease = null;
  let showUpdateBanner = false;
  let storageIssue = "";
  let edited = null;
  let editedCategory = "";
  let deletion = null;
  let articles = [];
  let articlesByID = new Map();
  let readingItems = [];
  let lyricItems = [];
  let lyricsQuery = "";
  let lyricsCategory = "all";
  let day = "";
  let ratingDraft = null;
  let article = null;
  let preview = "";
  let legacyPDFProgress = null;
  let view = "today";
  let audio = idle;
  let follow = false;
  let songProgress = null;
  let singing = null;
  let singingRequest = 0;
  let lyricPlayback = null;
  let melodyFallback = false;
  let scoreSearch = null;
  let scanningScoreID = null;
  let scanningScorePages = 0;

  const currentScore = () => window.ReaderSongs?.scoreFor(activeArticle());
  const isSong = item => item?.category === "songs" || (item?.libraryCategory || item?.topic) === "songs" || Boolean(item?.importedScore);
  const isLocalSong = item => item?.category === "import" && isSong(item);
  const songPlayer = window.ReaderSongs?.createPlayer(progress => {
    songProgress = progress;
    renderSong();
  });
  let menuEntry = null;
  let menuWord = null;
  let nextWordTranslation = 0;
  const wordTranslations = new Map();
  const savedWordsLookedUp = new Set();
  const wordKey = (word, reading) => JSON.stringify([locale, word, reading || ""]);
  let editingWord = null;
  let reviewWord = null;
  let reviewRevealed = false;
  let toastTimer = 0;

  function activeArticle() {
    return view === "preview" ? articlesByID.get(preview) : article;
  }

  function replaceArticles(items) {
    articles = items;
    articlesByID = new Map(items.map(item => [item.id, item]));
    const songs = items.filter(isSong);
    lyricItems = songs.filter(item => item.category === "import").reverse()
      .concat(songs.filter(item => item.category !== "import"));
    readingItems = items.filter(item => !isSong(item));
  }

  function save() {
    send("save", { state });
  }

  function refreshDay() {
    const today = Reading.dayKey();
    if (today === day) return;
    day = today;
    ratingDraft = null;
    const previous = articlesByID.get(state.days[today]?.articleId);
    if (state.days[today] && !previous) {
      article = null;
      renderView();
      return;
    }
    const assigned = Reading.assignArticle(state, today, previous ? [previous] : readingItems);
    article = assigned.article;
    if (assigned.changed) save();
    if (view === "today") {
      stopAudio();
      if (currentScore()) send("refreshVoices");
    }
    renderView();
  }

  function setView(page, itemId = "") {
    stopAudio();
    midiLyrics.close();
    closeMenu();
    if ($("score-search").open) $("score-search").close();
    preview = itemId;
    view = page;
    reviewWord = null;
    reviewRevealed = false;
    if (page === "calendar" && !monthCursor) resetCalendar();
    if (page === "settings" || (visibleReader() && currentScore())) send("refreshVoices");
    send("viewChanged", { view: page, ...(page === "preview" ? { previewOrigin } : {}) });
    renderView();
    window.scrollTo(0, 0);
  }

  function renderView() {
    const activeTab = view === "preview" ? previewOrigin : view;
    for (const page of pages) {
      const tab = $(`${page}-tab`);
      if (tab) {
        if (activeTab === page) tab.setAttribute("aria-current", "page");
        else tab.removeAttribute("aria-current");
      }
      $(`${page}-page`).hidden = page === "today" ? !visibleReader() : view !== page;
    }

    renderCount();
    if (visibleReader()) renderArticle();
    if (view === "library") renderLibrary();
    if (view === "lyrics") renderLyrics();
    if (view === "calendar") renderCalendar();
    if (view === "words") renderWords();
    if (view === "settings") renderSettings();
    renderUpdateBanner();
    const readable = visibleReader() ? activeArticle() : null;
    window.ReaderTranslation?.update({ article: readable?.paragraphs.length ? readable : null, locale });
  }

  function syncLanguage(event) {
    locale = event.locale ?? locale;
    strings = event.strings ?? strings;
    dateLocale = /^[A-Z]{2}$/.test(event.region ?? "") ? new Intl.Locale(locale, { region: event.region }).toString() : locale;
    percentFormat = new Intl.NumberFormat(dateLocale, { style: "percent" });
    if (Number.isInteger(event.weekStart)) weekStart = (event.weekStart + 6) % 7;
    document.documentElement.lang = locale;
    document.title = `読みごよみ · ${t("subtitle")}`;
    for (const element of document.querySelectorAll("[data-i18n]")) element.textContent = t(element.dataset.i18n);
    for (const [suffix, attribute] of [["Label", "aria-label"], ["Title", "title"], ["Placeholder", "placeholder"], ["Alt", "alt"]]) {
      const lookup = `i18n${suffix}`;
      for (const element of document.querySelectorAll(`[data-i18n-${suffix.toLowerCase()}]`)) {
        element.setAttribute(attribute, t(element.dataset[lookup]));
      }
    }
    storageError(storageIssue);
  }

  function usePalette(palette) {
    if (!palette) return;
    for (const [role, variable] of Object.entries({
      background: "page", surface: "surface", text: "ink", secondaryText: "muted",
      separator: "line", accent: "action",
    })) {
      if (palette[role]) document.documentElement.style.setProperty(`--${variable}`, palette[role]);
    }
    document.documentElement.style.setProperty("--tint", "color-mix(in srgb, var(--action) 13%, var(--surface))");
    const rgb = palette.accent?.match(/[\d.]+/g)?.slice(0, 3).map(Number);
    if (rgb?.length === 3) {
      const brightness = rgb.reduce((sum, part, index) => {
        const component = part / 255;
        return sum + [0.2126, 0.7152, 0.0722][index] *
          (component <= 0.04045 ? component / 12.92 : ((component + 0.055) / 1.055) ** 2.4);
      }, 0);
      document.documentElement.style.setProperty("--action-ink", brightness > 0.179 ? "#111" : "#fff");
    }
  }

  function renderCount() {
    $("word-count").textContent = state.words.length;
    $("word-count").hidden = state.words.length === 0;
  }

  function markupParts(parts, interactive = false) {
    return parts.map(({part, index}) => {
      const base = escape(part.base);
      if (!part.mark) return base;
      const suffix = escape(part.suffix);
      const content = part.showRuby ? Reading.rubyParts(part).map(([surface, reading]) => reading
        ? `<ruby>${escape(surface)}<rt>${escape(reading)}</rt></ruby>` : escape(surface)).join("") + suffix : base + suffix;
      const word = escape(part.base + (part.suffix ?? ""));
      const reading = part.reading ? escape(part.reading + (part.suffix ?? "")) : "";
      return interactive ?
        `<span class="word" data-part="${index}" data-word="${word}" data-reading="${reading}">${content}</span>` :
        content;
    }).join("");
  }

  function markup(text, interactive = false) {
    return markupParts(Reading.tokens(text).map((part, index) => ({part, index})), interactive);
  }

  function renderArticle() {
    const item = activeArticle();
    const empty = !item;
    const isToday = view === "today";
    for (const id of ["reading-tools", "article-source", "reading-columns", "speech-status"]) $(id).hidden = empty;
    const score = currentScore();
    const localSong = isLocalSong(item);
    $("song-listen").hidden = !score;
    $("song-controls").hidden = !score;
    if (score) renderSingerPicker();
    $("score-controls").hidden = !localSong;
    renderScoreAttachment(item, score);
    $("article-body").classList.toggle("lyrics", isSong(item));
    renderCheckIn(!empty && isToday);
    renderLegacyPDFStatus(item);
    $("today-empty").hidden = !empty;
    $("today-empty").textContent = t("todayEmpty");
    if (empty) {
      $("article-title").textContent = t("today");
      $("article-byline").textContent = "";
      $("category").textContent = "";
      $("reading-date").hidden = true;
      $("reading-date").nextElementSibling.hidden = true;
      $("rating-section").hidden = true;
      return;
    }
    $("back-library").hidden = isToday;
    $("back-library").textContent = t({ calendar: "backCalendar", lyrics: "backLyrics" }[previewOrigin] ?? "backLibrary");
    $("reading-date").hidden = !isToday;
    $("reading-date").dateTime = day;
    const date = new Date(`${day}T12:00:00`);
    $("reading-date").textContent = new Intl.DateTimeFormat(dateLocale, {
      month: "long", day: "numeric", weekday: "short",
    }).format(date);
    $("category").textContent = ReaderLibrary.label(ReaderLibrary.getCategory(item), t);
    $("reading-date").nextElementSibling.hidden = !isToday;
    $("article-title").innerHTML = markup(item.title, true);
    $("article-byline").textContent = [item.author, articleSource(item)].filter(Boolean).join(" · ");
    $("source-link").hidden = !item.sourceURL;
    $("source-link").href = item.sourceURL || "#";
    $("source-caption").textContent = t(item.facsimilePage ? "suzukiPDFLink" : item.category === "classic" ? "original" : "source");
    const license = item.scoreLicense;
    const licenseLink = $("score-license");
    const licenseURL = typeof license?.url === "string" && license.url.startsWith("https://") ? license.url : "";
    licenseLink.hidden = !licenseURL || !license.name;
    licenseLink.href = licenseURL || "#";
    licenseLink.textContent = licenseLink.hidden ? "" : t(license.scope === "scoreEditionLicense" ? "scoreEditionLicense" : "scoreLicense", license.name);
    if (item.facsimilePage && !item.paragraphs.length) {
      for (const id of ["reading-tools", "reading-columns", "speech-status"]) $(id).hidden = true;
    }
    $("article-source").querySelector("[data-i18n=rightClick]").hidden = state.words.length > 0;
    $("article-source").hidden = !item.sourceURL && licenseLink.hidden && state.words.length > 0;
    let lyricIndex = 0;
    $("short-phrases").hidden = isSong(item);
    $("short-phrases").setAttribute("aria-checked", String(state.shortPhrases));
    $("article-body").innerHTML = item.paragraphs.map((paragraph, paragraphIndex) => {
      const sentences = paragraph.map((sentence, lineIndex) => {
        const chunks = !isSong(item) && state.shortPhrases ? Reading.phraseParts(sentence).map(parts => {
          const spoken = parts.map(({part}) => (part.reading || part.base) + (part.suffix ?? "")).join("");
          return `<span class="speech-chunk" data-spoken="${escape(spoken)}">${markupParts(parts, true)}</span>`;
        }).join("") : markup(sentence, true);
        const content = `<span class="sentence" data-paragraph="${paragraphIndex}" data-line="${lineIndex}">${chunks}</span>`;
        return isSong(item) ? lyricRow(content, lyricIndex++) : content;
      }).join("");
      return `<p>${sentences}</p>`;
    }).join("");
    $("rating-section").hidden = !isToday;
    applyFont();
    updateRuby();
    renderSpeed();
    renderRating();
    renderAudio();
  }

  function lyricRow(content, index) {
    return `<span class="lyric-row" data-lyric-index="${index}">${content}<span class="lyric-row-actions">
      <button class="icon-button" type="button" data-lyric-action="play" aria-label="${et("lyricPlayLine", index + 1)}">${icon("player-play")}</button>
      <button class="icon-button" type="button" data-lyric-action="pause" aria-label="${et("lyricPauseLine", index + 1)}">${icon("player-pause")}</button>
      </span></span>`;
  }

  function formatPercent(score) {
    return percentFormat.format(score / 100);
  }

  function renderRating() {
    const saved = state.days[day]?.scorePercent ?? null;
    const value = ratingDraft ?? saved ?? 50;
    const formatted = formatPercent(value);
    const slider = $("rating-slider");
    slider.value = String(value);
    slider.setAttribute("aria-valuetext", formatted);
    $("rating-value").textContent = formatted;
    $("rating-status").textContent = saved === null || value !== saved ? t("ratingHelp") : t("ratingSaved", formatted);
    $("rating-save").disabled = saved === value;
  }

  function renderScoreAttachment(item, score) {
    const accompaniment = typeof item?.scoreMIDI === "string" && item.scoreMIDI.length > 0;
    const timed = accompaniment && item.scoreTiming?.times?.length > 0;
    $("listen-score-accompaniment").hidden = !accompaniment;
    $("listen-score-accompaniment").textContent = t(timed ? "songFollow" : "scoreListenAccompaniment");
    $("align-score-lyrics").hidden = !accompaniment;
    $("align-score-lyrics").textContent = t(timed ? "scoreAlignEdit" : "scoreAlignLyrics");
    $("import-song-score").disabled = scanningScoreID !== null;
    $("import-numbered-score").disabled = scanningScoreID !== null;
    $("score-button-label").textContent = t(score || accompaniment ? "scoreReplace" : "scoreImport");
    $("score-help").textContent = scanningScoreID && scanningScoreID === item?.id
      ? t(scanningScorePages > 1 ? "scoreScanningPages" : "scoreScanning", scanningScorePages)
      : score || timed ? "" : accompaniment ? t("scoreAlignAvailable") : t("scorePrompt");
    const notation = item?.scoreNumbered;
    const analysis = $("score-numbered-analysis");
    analysis.hidden = !notation;
    const tonic = notation && ["C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "A♭", "A", "B♭", "B"][notation.key % 12];
    analysis.textContent = tonic ? t("scoreNumberedResult",
      notation.pages, notation.measures, tonic, notation.tempo, notation.beats, notation.denominator) : "";
  }

  function renderCheckIn(visible) {
    const checked = visible && state.days[day]?.completed === true;
    const button = $("check-in");
    button.hidden = !visible;
    button.setAttribute("aria-pressed", String(checked));
    button.title = t(checked ? "undoCheckIn" : "checkIn");
    button.querySelector("span").textContent = t(checked ? "checked" : "checkIn");
    const feedback = $("check-in-feedback");
    if (!checked) {
      feedback.innerHTML = "";
      return;
    }
    const streak = Reading.activeStreak(state, day);
    const encouragement = ({ 1: "checkInFirstDay", 7: "checkInWeek", 30: "checkInMonth" })[streak] ?? "checkInKeepGoing";
    feedback.innerHTML = `<strong>${et("todayStreak", new Intl.NumberFormat(dateLocale).format(streak))}</strong> <span>${et(encouragement)}</span>`;
  }

  function renderSpeed() {
    for (const button of speedButtons) {
      const selected = Number(button.dataset.speed) === state.speed;
      button.setAttribute("aria-checked", String(selected));
      button.tabIndex = selected ? 0 : -1;
    }
  }

  function chooseSpeed(speed) {
    if (!Reading.speeds.includes(speed) || speed === state.speed) return;
    state.speed = speed;
    renderSpeed();
    save();
    send("setSpeed", { speed });
    midiLyrics.setScoreLineRate(speed);
  }

  function updateRuby() {
    document.body.classList.toggle("no-ruby", !state.ruby);
    $("ruby").setAttribute("aria-checked", String(state.ruby));
  }

  function toggleRuby() {
    state.ruby = !state.ruby;
    updateRuby();
    save();
  }

  function stopSong() {
    songPlayer?.stop();
    songProgress = null;
    singing = null;
    melodyFallback = false;
    lyricPlayback = null;
    midiLyrics.stopScoreLine();
  }

  function lyricsMatchScore(item) {
    const archivedLines = item?.scoreLyricLines;
    if (!Array.isArray(archivedLines) || !archivedLines.length) return false;
    const lines = item.paragraphs.flat();
    return lines.length === archivedLines.length && lines.every((line, index) => Reading.plainText(line) === archivedLines[index]);
  }

  function playLyricLine(index) {
    const item = activeArticle();
    const raw = item?.paragraphs.flat()[index];
    if (!isSong(item) || !raw) return;
    stopAudio();
    const playback = lyricPlayback = { index, request: ++singingRequest, stage: "preparing", text: Reading.spokenText(raw) };
    if (currentScore() && (!item.importedScore || lyricsMatchScore(item))) {
      playback.mode = "sing";
      send("sing", { id: item.id, request: playback.request, line: index, speed: state.speed,
        follow: false, singerStyle: state.singerStyle });
    } else {
      const text = Reading.plainText(raw).trim();
      const midiIndex = item.paragraphs.flat().slice(0, index + 1)
        .filter(line => /\p{L}/u.test(Reading.plainText(line))).length - 1;
      if (item.scoreMIDI && /\p{L}/u.test(text) && item.scoreTiming?.lyrics?.[midiIndex] === text) {
        playback.mode = "midi";
        midiLyrics.playScoreLine(item.id, midiIndex, text, stage => {
          if (lyricPlayback !== playback) return;
          if (stage === "unavailable") readLyricLine(playback);
          else updateLyricPlayback(stage);
        });
      } else {
        readLyricLine(playback);
      }
    }
    renderLyricPlayback();
  }

  function readLyricLine(playback) {
    playback.mode = "speech";
    playWithReadingVoice([playback.text], { source: "lyricLine", request: playback.request });
  }

  function updateLyricPlayback(stage, error) {
    if (stage === "idle") lyricPlayback = null;
    else lyricPlayback.stage = stage;
    if (error) showToast(t(error));
    renderLyricPlayback();
  }

  function renderLyricPlayback() {
    for (const row of $("article-body").querySelectorAll(".lyric-row")) {
      const index = Number(row.dataset.lyricIndex);
      const stage = index === lyricPlayback?.index ? lyricPlayback.stage : "idle";
      row.dataset.lyricStage = stage;
      const play = row.querySelector('[data-lyric-action="play"]');
      const pause = row.querySelector('[data-lyric-action="pause"]');
      if (!play || !pause) continue;
      const label = t(stage === "paused" ? "lyricResumeLine" : "lyricPlayLine", index + 1);
      play.setAttribute("aria-label", label);
      play.title = label;
      pause.title = t("lyricPauseLine", index + 1);
      play.setAttribute("aria-disabled", String(stage !== "idle" && stage !== "paused"));
      pause.setAttribute("aria-disabled", String(stage !== "playing"));
    }
  }

  function playMelody() {
    const score = currentScore();
    if (!score) return;
    const toggledOff = songProgress?.phase === "listen" && !songProgress.follow;
    stopAudio();
    if (!toggledOff) songPlayer.play(score, activeArticle().paragraphs.length, state.speed, false);
  }

  function startSinging(followLyrics) {
    const item = activeArticle();
    const score = currentScore();
    if (!item || !score) return;
    if (followLyrics && (singing?.follow && singing.stage !== "idle" || songProgress?.follow)) {
      stopAudio();
      return;
    }
    stopAudio();
    singing = { request: ++singingRequest, stage: "preparing", index: -1, follow: followLyrics };
    renderSong();
    if (!singers.length) send("refreshVoices");
    send("sing", { id: item.id, request: singing.request, speed: state.speed, follow: followLyrics,
      singerStyle: state.singerStyle });
  }

  function renderSingerPicker() {
    const select = $("song-voice");
    select.disabled = !singers.length;
    select.innerHTML = `<option value="">${et(singers.length ? "songVoiceAuto" : "songVoiceUnavailable")}</option>` +
      singers.map(voice => `<option value="${escape(voice.id)}" lang="ja">${escape(voice.name)}</option>`).join("");
    select.value = singers.some(voice => voice.id === state.singerStyle) ? state.singerStyle : "";
  }

  function scoreQueryKey(value) {
    return value.normalize("NFKC").toLowerCase().replaceAll("红", "紅").replaceAll("华", "華").replace(/\s+/g, "");
  }

  function renderScoreSearch() {
    const query = scoreSearch.query.trim();
    const key = scoreQueryKey(query);
    const available = articles.filter(item => item.category === "songs" && item.song && [
      Reading.plainText(item.title), Reading.spokenText(item.title),
    ].some(title => scoreQueryKey(title).includes(key))).slice(0, 8);
    const museScore = new URL("https://musescore.com/sheetmusic");
    museScore.searchParams.set("text", query);
    const entries = available.map(item => `<li><span lang="ja">${escape(Reading.plainText(item.title))}</span>
      <button class="review-button" type="button" data-use-score="${escape(item.id)}">${et("scoreUseBuiltIn")}</button></li>`);
    entries.push(`<li><a href="${escape(museScore.href)}">${et("scoreMuseScore")}</a></li>`);
    $("score-results").innerHTML = `<ul>${entries.join("")}</ul>`;
    $("score-link-import").disabled = scoreSearch.busy;
    $("score-search-status").textContent = scoreSearch.status ? t(scoreSearch.status) : "";
  }

  function receiveSinging(event) {
    if (lyricPlayback?.mode === "sing" && lyricPlayback.request === event.request) {
      if (event.error === "songEngineRequired") {
        showToast(t("lyricSpeechFallback"));
        readLyricLine(lyricPlayback);
      } else {
        updateLyricPlayback(event.stage, event.error);
      }
      return;
    }
    if (singing?.request !== event.request) return;
    const practice = singing.follow && event.error;
    if (event.error === "songEngineRequired" && singers.length) send("refreshVoices");
    singing = { ...singing, ...event };
    const score = currentScore();
    if (practice && score) {
      singing = null;
      melodyFallback = true;
      songPlayer.play(score, activeArticle().paragraphs.length, state.speed, true);
    }
    renderSong();
  }

  function renderSong() {
    const progress = songProgress;
    const active = Boolean(singing && singing.stage !== "idle");
    const performance = active && !singing.follow;
    const melody = progress?.phase != null;
    const paused = performance && singing.stage === "paused";
    const preparing = performance && singing.stage === "preparing";
    $("play").title = $("play-label").textContent = t(preparing ? "songCancel" : paused ? "resume" : performance ? "pause" : "songPerform");
    $("play").dataset.playing = String(performance && !preparing && !paused);
    $("play").dataset.preparing = String(preparing);
    $("follow").title = $("follow-label").textContent = t("songFollow");
    $("follow").setAttribute("aria-pressed", String(Boolean(active && singing.follow || melody && progress.follow)));
    $("song-listen").setAttribute("aria-pressed", String(melody && !progress.follow));
    $("stop").hidden = preparing || (!active && !melody);
    const item = activeArticle();
    const localScore = item?.importedScore;
    const aligned = lyricsMatchScore(item);
    const lines = Array.from($("article-body").querySelectorAll(".sentence"));
    const index = active ? singing.index : progress?.index;
    const current = localScore && !aligned ? null : lines[index];
    const yourTurn = active ? singing.stage === "follow" : progress?.phase === "sing";
    for (const line of lines) {
      line.classList.remove("active");
      line.classList.toggle("song-active", line === current);
      line.classList.toggle("song-your-turn", line === current && yourTurn);
    }
    let message = "";
    if (singing?.error) message = t(singing.error);
    else if (singing?.stage === "preparing") message = t("songPreparing");
    else if (singing?.stage === "paused") message = t("paused");
    else if (progress?.error) message = t("songUnavailable");
    else if (current || (localScore && Number.isInteger(index) && index >= 0)) {
      const count = localScore ? localScore.phrases.length * localScore.vocals.length : lines.length;
      message = yourTurn ? t(localScore ? "scoreYourTurn" : "songYourTurn", index + 1, count)
        : active ? t(localScore ? "scoreSinging" : "songSingingLine", index + 1, count, singing.singer)
        : t(localScore ? "scorePlaying" : "songPlaying", index + 1, count);
    }
    if (melodyFallback && !progress?.error) message = [t("songMelodyFallback"), message].filter(Boolean).join(" ");
    $("song-status").textContent = message;
    $("speech-status").textContent = "";
    const bounds = current?.getBoundingClientRect();
    if (bounds && (bounds.top < 28 || bounds.bottom > window.innerHeight - 18)) {
      current.scrollIntoView({ block: "center" });
    }
  }

  function stopAudio() {
    stopSong();
    audio = idle;
    follow = false;
    send("stop");
    renderAudio();
  }

  function playArticle(start = 0) {
    stopSong();
    const item = activeArticle();
    if (!item) return;
    const sentences = state.shortPhrases && !isSong(item)
      ? Array.from($("article-body").querySelectorAll(".speech-chunk"), chunk => chunk.dataset.spoken)
      : item.paragraphs.flat().map(Reading.spokenText);
    if (!sentences.length) return;
    playWithReadingVoice(sentences, { start, follow, source: "article" });
  }

  function playWithReadingVoice(items, { start = 0, follow = false, source, request }) {
    send("play", { items, start, speed: state.speed, voice: state.voice, follow, source, ...(request == null ? {} : { request }) });
  }

  function renderAudio() {
    renderLyricPlayback();
    if (currentScore()) {
      renderSong();
      return;
    }
    $("follow").title = $("follow-label").textContent = t("follow");
    const active = audio.stage !== "idle" && audio.source === "article";
    const paused = active && audio.stage.startsWith("paused");
    $("play").title = $("play-label").textContent = t(paused ? "resume" : active ? "pause" : "play");
    $("play").dataset.playing = String(active && !paused);
    $("play").dataset.preparing = "false";
    $("follow").setAttribute("aria-pressed", String(follow));
    $("stop").hidden = !active;
    const sentences = Array.from($("article-body").querySelectorAll(state.shortPhrases && !isSong(activeArticle()) ? ".speech-chunk" : ".sentence"));
    const highlighted = active ? sentences[audio.index] : null;
    for (const sentence of sentences) sentence.classList.toggle("active", sentence === highlighted);
    if (active) {
      const action = t(paused ? "paused" : audio.stage === "follow" ? "followPrompt" : "speaking");
      $("speech-status").textContent = t("speechLine", action, audio.index + 1, sentences.length);
      const bounds = highlighted?.getBoundingClientRect();
      if (bounds && visibleReader() && (bounds.top < 28 || bounds.bottom > window.innerHeight - 18)) {
        highlighted.scrollIntoView({ block: "center" });
      }
    } else {
      $("speech-status").textContent = audio.error && audio.source === "article" ? t(audio.error) : "";
    }
  }

  function storageError(text) {
    storageIssue = text ?? "";
    $("storage-error").textContent = text ? t(text) : "";
    $("storage-error").hidden = !text;
  }

  function showToast(text) {
    clearTimeout(toastTimer);
    $("toast").textContent = text;
    $("toast").hidden = false;
    toastTimer = window.setTimeout(() => { $("toast").hidden = true; }, 2300);
  }

  const listPresentation = () => ({ t, escape, icon, source: articleSource, plainText: Reading.plainText });

  function renderLibrary() {
    const imports = readingItems.filter(item => item.category === "import");
    $("library-meta").textContent = t("libraryCount", readingItems.length, imports.length);
    window.ReaderLibrary?.render({ ...listPresentation(), articles: readingItems,
      editCategory: openCategoryEditor });
  }

  function renderLyrics() {
    const builtIn = lyricItems.filter(item => item.category === "songs");
    const local = lyricItems.filter(item => item.category !== "songs");
    const midiMatches = midiLyrics.renderReferences(lyricsQuery, lyricsCategory === "all" || lyricsCategory === "midi");
    const categories = {
      all: { label: "lyricsAll", items: lyricItems, count: lyricItems.length + midiMatches.total },
      builtIn: { label: "lyricsBuiltIn", items: builtIn, count: builtIn.length },
      local: { label: "lyricsLocal", items: local, count: local.length },
      midi: { label: "midiShelf", items: [], count: midiMatches.total },
    };
    const number = new Intl.NumberFormat(dateLocale);
    const sidebar = $("lyrics-categories");
    const focused = sidebar.contains(document.activeElement) ? document.activeElement?.dataset.lyricsCategory : null;
    sidebar.innerHTML = Object.entries(categories).map(([key, { label, count }]) =>
      `<div class="category-row"><button type="button" class="category-filter" data-lyrics-category="${key}"${lyricsCategory === key ? ' aria-current="true"' : ""}>
        <span>${et(label)}</span><span class="library-category-count">${escape(number.format(count))}</span>
      </button></div>`).join("");
    if (focused) sidebar.querySelector(`[data-lyrics-category="${focused}"]`)?.focus({ preventScroll: true });

    const selected = categories[lyricsCategory];
    const options = listPresentation();
    const matches = ReaderLibrary.filter(selected.items, lyricsQuery, options, Reading.spokenText);
    const matchCount = matches.length + midiMatches.matched;
    $("lyrics-count").textContent = t("lyricsCount", number.format(categories.all.count));
    $("lyrics-results-title").textContent = t(selected.label);
    $("lyrics-results-count").textContent = t(matchCount === 1 ? "lyricsResultOne" : "lyricsResultCount", number.format(matchCount));
    $("midi-shelf-title").hidden = lyricsCategory === "midi";
    $("lyrics-list").innerHTML = ReaderLibrary.rows(matches, options, "lyrics",
      item => ReaderSongs.scoreFor(item) ? t("lyricsCanSing") : "");
    $("lyrics-empty").hidden = matchCount > 0;
    const empty = lyricsCategory === "midi" ? "lyricsMIDIEmpty" : "lyricsEmpty";
    $("lyrics-empty").textContent = t(lyricsQuery ? "libraryNoMatch" : empty);
  }

  function renderLegacyPDFStatus(item) {
    const label = $("legacy-pdf-status");
    label.hidden = !item?.facsimilePage || item.paragraphs.length > 0;
    label.textContent = label.hidden ? "" : legacyPDFProgress
      ? t("pdfConverting", legacyPDFProgress.current, legacyPDFProgress.total) : t("suzukiTextMissing");
  }

  function resetCalendar() {
    const date = new Date(`${day}T12:00:00`);
    monthCursor = new Date(date.getFullYear(), date.getMonth(), 1, 12);
    selectedCalendarDay = day;
  }

  function renderCalendar() {
    if (!monthCursor) resetCalendar();
    const year = monthCursor.getFullYear();
    const month = monthCursor.getMonth();
    const dates = Reading.monthDays(year, month, weekStart);
    const checkIns = dates.filter(date => state.days[date]?.completed).length;
    $("calendar-meta").textContent = [t(checkIns === 1 ? "checksMonthOne" : "checksMonth", checkIns), t("streak", Reading.activeStreak(state, day))].join(" · ");
    $("calendar-month").textContent = new Intl.DateTimeFormat(dateLocale, { year: "numeric", month: "long" }).format(monthCursor);
    const dayNames = Array.from({ length: 7 }, (_, index) => new Intl.DateTimeFormat(dateLocale, { weekday: "short", timeZone: "UTC" })
      .format(new Date(Date.UTC(2026, 0, 4 + (weekStart + index) % 7))));
    $("calendar-grid").innerHTML = dayNames.map(name => `<span class="weekday">${escape(name)}</span>`).join("") +
      dates.map(key => {
        if (!key) return "<span></span>";
        const record = state.days[key];
        const date = new Date(`${key}T12:00:00`);
        const accessible = new Intl.DateTimeFormat(dateLocale, { dateStyle: "full" }).format(date);
        return `<button type="button" data-day="${key}" aria-label="${escape(accessible)}${record?.completed ? " · " + et("checkedDay") : ""}"
          aria-pressed="${key === selectedCalendarDay}" ${key === day ? 'aria-current="date"' : ""} ${key > day ? "disabled" : ""}>
          <span>${new Intl.NumberFormat(dateLocale).format(date.getDate())}</span>
          ${record?.completed ? icon("check") : '<span class="calendar-spacer"></span>'}</button>`;
      }).join("");
    $("calendar-next").disabled = Reading.dayKey(monthCursor).slice(0, 7) >= day.slice(0, 7);
    const record = state.days[selectedCalendarDay];
    const item = articles.find(candidate => candidate.id === record?.articleId);
    const selectedDate = new Intl.DateTimeFormat(dateLocale, { dateStyle: "long" }).format(new Date(`${selectedCalendarDay}T12:00:00`));
    const rating = Reading.isScorePercent(record?.scorePercent) ? ` · ${et("ratingSaved", formatPercent(record.scorePercent))}` : "";
    $("calendar-detail").innerHTML = `<div><strong>${escape(selectedDate)}</strong><p>${et(record?.completed ? "checkedDay" : "unchecked")}${rating}</p>${item ? `<p lang="ja">${escape(Reading.plainText(item.title))}</p>` : ""}</div>
      ${item ? `<button type="button" class="review-button" data-open-calendar="${escape(item.id)}">${et("openArticle")}</button>` : ""}`;
  }

  function moveMonth(offset) {
    monthCursor = new Date(monthCursor.getFullYear(), monthCursor.getMonth() + offset, 1, 12);
    const first = Reading.dayKey(monthCursor);
    selectedCalendarDay = first.slice(0, 7) === day.slice(0, 7) ? day : first;
    renderCalendar();
  }

  function applyFont() {
    const size = state.fontSize ?? 26;
    document.documentElement.style.setProperty("--reader-size", `${size}px`);
    $("font-size-label").textContent = `${size} pt`;
    $("font-smaller").disabled = size <= 18;
    $("font-larger").disabled = size >= 38;
  }

  function changeFont(size) {
    state.fontSize = Math.max(18, Math.min(38, size));
    applyFont();
    if (view === "settings") $("settings-size").value = String(state.fontSize);
    save();
  }

  function renderSettings() {
    $("settings-language").innerHTML = languages.map(([code, label]) =>
      `<option value="${code}">${code === "system" ? et("system") : escape(label)}</option>`).join("");
    $("settings-language").value = state.language;
    const available = voices.some(voice => voice.id === state.voice);
    const savedVoice = !available && state.voice.startsWith("voicevox:")
      ? `<option value="${escape(state.voice)}">${et("voiceVoxQuality")}</option>` : "";
    $("settings-voice").innerHTML = `<option value="">${et("voiceAuto")}</option>` + savedVoice + voices.map(voice =>
      `<option value="${escape(voice.id)}">${escape(voice.name)} · ${et(voice.quality)}</option>`).join("");
    $("settings-voice").value = available || savedVoice ? state.voice : "";
    renderVoiceVox();
    $("settings-frequency").value = state.frequency;
    $("settings-size").value = String(state.fontSize ?? 26);
    renderUpdateSettings();
  }

  function renderUpdateSettings() {
    const status = update ?? availableRelease;
    $("update-version").textContent = status ? t(status.key, status.version ?? "") : (version ? `v${version}` : "");
    $("check-updates").disabled = update?.key === "updateWorking";
    setReleaseLink($("update-link"));
  }

  function setReleaseLink(link) {
    link.hidden = !availableRelease?.url;
    if (availableRelease?.url) link.href = availableRelease.url;
    else link.removeAttribute("href");
  }

  function renderUpdateBanner() {
    $("update-banner").hidden = !showUpdateBanner || !availableRelease;
    $("update-banner-message").textContent = availableRelease ? t("updateAvailable", availableRelease.version) : "";
    setReleaseLink($("update-banner-link"));
  }

  function renderVoiceVox() {
    const downloading = voiceVoxInstall?.status === "downloading";
    const connecting = voiceVoxStatus === "voiceVoxConnecting";
    const status = ({ downloading: "voiceVoxDownloading", opened: "voiceVoxInstallerOpened", failed: "voiceVoxInstallFailed" })[voiceVoxInstall?.status];
    $("voicevox-status").textContent = status ? t(status, voiceVoxInstall.percent) : voiceVoxStatus ? t(voiceVoxStatus) : "";
    $("voicevox-install").hidden = voiceVoxInstalled;
    $("voicevox-install").disabled = downloading || connecting;
    const connect = $("voicevox-connect");
    const connected = voiceVoxStatus === "voiceVoxChoose";
    connect.textContent = t(connected ? "voiceVoxConnected" : connecting ? "voiceVoxConnecting" : "voiceVoxConnect");
    connect.disabled = downloading || connecting || connected;
    connect.dataset.connected = String(connected);
    $("voicevox-cancel-install").hidden = !downloading;
    $("voicevox-release").hidden = !voiceVoxInstall?.release;
    if (voiceVoxInstall?.release) $("voicevox-release").href = voiceVoxInstall.release;
  }

  function editArticle(item = null, category = null) {
    stopAudio();
    const lyrics = category === "songs" || isSong(item);
    const title = item ? Reading.plainText(item.title) : "";
    const body = item ? item.paragraphs.map(group => group.map(Reading.plainText).join(lyrics ? "\n" : "")).join("\n\n") : "";
    edited = { id: item?.id ?? "", title, body, facsimile: Boolean(item?.facsimilePage && !body) };
    $("editor-heading").textContent = t(lyrics ? item ? "editLyrics" : "newLyrics" : item ? "editArticle" : "newArticle");
    $("editor-body-label").textContent = t(lyrics ? "lyrics" : "articleBody");
    $("editor-title").value = title;
    $("editor-body").value = body;
    $("editor-body").hidden = edited.facsimile;
    $("editor-body").required = !edited.facsimile;
    $("editor-body-label").hidden = edited.facsimile;
    $("editor-lyrics-help").hidden = !lyrics || edited.facsimile;
    $("editor-category").innerHTML = [...new Set([...ReaderLibrary.categories, "songs"])].map(value =>
      `<option value="${value}">${escape(ReaderLibrary.label(value, t))}</option>`).join("");
    $("editor-category").value = category ?? (item ? ReaderLibrary.getCategory(item) : ReaderLibrary.selected() || "import");
    $("editor-save").disabled = false;
    $("editor-error").hidden = true;
    if (!$("article-editor").open) $("article-editor").showModal();
    $("editor-title").focus();
  }

  function importStatus(text, pending = false, lyrics = false) {
    const status = $(lyrics ? "lyrics-import-status" : "import-status");
    status.textContent = text;
    status.hidden = !text;
    $("import-file").disabled = pending;
    $("import-lyrics").disabled = pending;
  }

  function categoryError(key) {
    $("category-error").textContent = t(key);
    $("category-error").hidden = false;
    $("category-save").disabled = false;
    $("category-delete").disabled = false;
  }

  function openCategoryEditor(id = "") {
    editedCategory = id;
    $("category-editor-heading").textContent = t(id ? "editCategory" : "newCategory");
    $("category-name-label").textContent = t(id ? "renameCategory" : "categoryName");
    $("category-name").value = id ? ReaderLibrary.label(id, t) : "";
    $("category-delete").hidden = !id;
    $("category-help").hidden = !id;
    $("category-error").hidden = true;
    $("category-save").disabled = false;
    $("category-delete").disabled = false;
    $("category-editor").showModal();
    $("category-name").focus();
  }

  const feedUI = () => ({ t, escape, send, articleIDs: new Set(articles.map(item => item.id)) });

  function meaningFor(word) {
    const source = articles.find(item => item.id === word.articleID);
    const glossary = source?.vocabularyTranslations?.[locale] ?? (locale === "zh-Hans" ? source?.vocabulary : null);
    if (glossary && Object.hasOwn(glossary, word.word)) return glossary[word.word];
    if ((word.meaningLocale ?? "zh-Hans") === locale && word.meaning) return word.meaning;
    return wordTranslations.get(wordKey(word.word, word.reading)) ?? "";
  }

  function renderWords() {
    const unchecked = state.words.filter(word => word.word.length <= 40 && word.reading.length <= 60 &&
      !meaningFor(word) && !savedWordsLookedUp.has(wordKey(word.word, word.reading)));
    for (let offset = 0; offset < unchecked.length; offset += 64) {
      const words = unchecked.slice(offset, offset + 64).map(({ word, reading }) => ({ word, reading }));
      for (const entry of words) savedWordsLookedUp.add(wordKey(entry.word, entry.reading));
      send("lookupSavedWords", { locale, words });
    }
    const due = Reading.dueWords(state, day);
    if (!due.length) {
      reviewWord = null;
    } else if (!due.includes(reviewWord)) {
      reviewWord = due[0];
      reviewRevealed = false;
    }
    $("words-meta").textContent = t("wordCount", state.words.length, due.length);
    $("saved-area").hidden = state.words.length === 0;
    if (!reviewWord) {
      const title = et(state.words.length ? "reviewDone" : "wordsEmpty");
      const message = et(state.words.length ? "reviewSchedule" : "wordsHint");
      $("review-area").innerHTML = `<div class="review-card empty"><h2 tabindex="-1">${title}</h2><p>${message}</p></div>`;
    } else {
      const word = reviewWord;
      const context = word.context?.trim();
      $("review-area").innerHTML = `
        <div class="review-card">
          <h2>${et("reviewToday")}</h2>
          <p class="review-word"><span lang="ja">${escape(word.word)}</span>
            <button class="icon-button review-audio" type="button" data-review="say" aria-label="${et("wordSpeak")}" title="${et("wordSpeak")}">${icon("volume")}</button></p>
          ${reviewRevealed ? `<p class="review-reading" lang="ja">${escape(word.reading)}</p>
            <p class="review-meaning">${escape(meaningFor(word) || t("noMeaning"))}</p>
            ${context ? `<p class="review-context"><span lang="ja">${escape(context)}</span>
              <button class="icon-button review-audio" type="button" data-review="say-context" aria-label="${et("contextSpeak")}" title="${et("contextSpeak")}">${icon("volume")}</button></p>` : ""}
            <div class="review-actions">
              <button class="review-button" type="button" data-review="again">${et("again")}</button>
              <button class="review-button" type="button" data-review="good">${et("good")}</button>
              <button class="review-button" type="button" data-review="easy">${et("easy")}</button>
            </div>` :
            `<button class="primary" type="button" data-review="reveal">${et("reveal")}</button>`}
        </div>`;
    }
    $("saved-words").innerHTML = state.words.map((word, index) =>
      `<li><div><div class="word-name" lang="ja">${escape(word.word)}</div>
        <div class="word-note">${escape([word.reading, meaningFor(word), word.article].filter(Boolean).join(" · "))}</div></div>
        <button class="icon-button" type="button" data-say="${index}" aria-label="${et("wordSpeak")}" title="${et("wordSpeak")}">${icon("volume")}</button>
        <button class="icon-button" type="button" data-remove="${index}" aria-label="${et("wordRemove")}" title="${et("wordRemove")}">${icon("trash")}</button>
      </li>`
    ).join("");
  }

  function sayWord(word, source = "word") {
    if (!word) return;
    stopSong();
    playWithReadingVoice([word.reading || word.word], { source });
  }

  function textInRange(range) {
    const fragment = range.cloneContents();
    for (const reading of fragment.querySelectorAll("rt, rp")) reading.remove();
    return fragment.textContent;
  }

  function copyReaderSelection(event) {
    if (!event.clipboardData || event.target?.closest?.("input, textarea, [contenteditable=true]")) return;
    const selection = window.getSelection();
    if (!selection?.rangeCount || selection.isCollapsed) return;
    const range = selection.getRangeAt(0);
    const host = [$("article-title"), $("article-body")].find(
      node => node.contains(range.startContainer) && node.contains(range.endContainer)
    );
    if (!host) return;

    const fragment = range.cloneContents();
    for (const element of fragment.querySelectorAll("rt, rp, .reading-note, .lyric-row-actions")) element.remove();
    for (const line of fragment.querySelectorAll(".lyric-row")) line.append("\n");
    for (const paragraph of fragment.querySelectorAll("p")) paragraph.append("\n\n");
    const text = fragment.textContent.replace(/\n{3,}/g, "\n\n").replace(/\n+$/u, "");
    if (!text) return;
    event.clipboardData.setData("text/plain", text);
    event.preventDefault();
  }

  function offsetInSentence(sentence, range) {
    const preceding = range.cloneRange();
    preceding.selectNodeContents(sentence);
    preceding.setEnd(range.startContainer, range.startOffset);
    return textInRange(preceding).length;
  }

  function quoteSelection(sentence, context) {
    const selection = window.getSelection();
    if (!selection?.rangeCount || selection.isCollapsed) return null;
    if (!sentence.contains(selection.anchorNode) || !sentence.contains(selection.focusNode)) return null;
    const range = selection.getRangeAt(0);
    const isReading = node => (node.nodeType === 1 ? node : node.parentElement)?.closest?.("rt, rp");
    if (isReading(range.startContainer) || isReading(range.endContainer)) return null;
    const raw = textInRange(range);
    const word = raw.trim();
    if (word.length > 40 || !/[\p{Script=Han}ぁ-ゖァ-ヺ]/u.test(word)) return null;
    const start = offsetInSentence(sentence, range) + raw.length - raw.trimStart().length;
    const end = start + word.length;
    return context.slice(start, end) === word ? { word, start, end } : null;
  }

  function wordAtPoint(sentence, text, event) {
    const range = document.caretRangeFromPoint?.(event.clientX, event.clientY);
    if (!range || !sentence.contains(range.startContainer)) return null;
    const offset = offsetInSentence(sentence, range);
    const word = new Intl.Segmenter("ja", { granularity: "word" }).segment(text).containing(offset);
    return word?.isWordLike && /[\p{Script=Han}ぁ-ゖァ-ヺ]/u.test(word.segment)
      ? { word: word.segment, start: word.index, end: word.index + word.segment.length } : null;
  }

  function closeMenu() {
    if (menuEntry?.translationRequest) send("cancelWordTranslation");
    $("word-menu").hidden = true;
    menuWord?.classList.remove("menu-target");
    menuWord = null;
    menuEntry = null;
  }

  function positionWordMenu() {
    const menu = $("word-menu");
    menu.style.left = `${Math.max(8, Math.min(menuEntry.x, innerWidth - menu.offsetWidth - 8))}px`;
    menu.style.top = `${Math.max(8, Math.min(menuEntry.y, innerHeight - menu.offsetHeight - 8))}px`;
  }

  function showWordTranslation(text, action = "") {
    const row = $("word-translation");
    row.textContent = t("wordTranslation", text);
    row.dataset.translationAction = action;
    row.disabled = !action;
    positionWordMenu();
  }

  function translateWord(allowLocal = false) {
    const { card, translationKey } = menuEntry;
    const meaning = card.meaning || wordTranslations.get(translationKey);
    if (meaning) {
      card.meaning = meaning;
      showWordTranslation(meaning);
    } else {
      const requestID = `word-${Date.now()}-${++nextWordTranslation}`;
      menuEntry.translationRequest = requestID;
      showWordTranslation(t("wordTranslationLoading"));
      send("translateWord", { requestID, locale, paragraphs: [card.word], reading: card.reading, allowLocal });
    }
  }

  function receiveWordTranslation(event) {
    if (!menuEntry?.translationRequest || event.requestID !== menuEntry.translationRequest) return;
    if (event.status === "downloading" || event.status === "loading") {
      showWordTranslation(t(event.status === "downloading" ? "translationDownloading" : "wordTranslationLoading"));
      return;
    }
    menuEntry.translationRequest = null;
    const value = event.status === "success" && typeof event.paragraphs?.[0] === "string" ? event.paragraphs[0].trim() : "";
    if (value) {
      menuEntry.card.meaning = value;
      wordTranslations.set(menuEntry.translationKey, value);
      showWordTranslation(value);
    } else if (event.status === "ready") {
      showWordTranslation(t("wordTranslationLocal"), "translate");
    } else if (event.status === "downloadFailed") {
      showWordTranslation(t("translationDownloadFailed"), "translate");
    } else {
      showWordTranslation(t("wordTranslationUnavailable"), "translate");
    }
  }

  function openMenu(event, title = false) {
    const sentence = title ? $("article-title") : event.target.closest(".sentence");
    const item = activeArticle();
    if (!sentence || !item) return;
    const paragraph = Number(sentence.dataset.paragraph);
    const line = Number(sentence.dataset.line);
    const original = title ? item.title : item.paragraphs[paragraph]?.[line];
    if (!original) return;
    const context = Reading.plainText(original);
    const token = event.target.closest(".word");
    const marked = token && Reading.markedRange(original, Number(token.dataset.part));
    const selected = quoteSelection(sentence, context) || (marked && { ...marked, word: token.dataset.word }) || wordAtPoint(sentence, context, event);
    if (!selected) return;
    const text = selected.word;
    event.preventDefault();
    closeMenu();
    const reading = token?.dataset.word === text ? token.dataset.reading : (/^[ぁ-ゖァ-ヺー・]+$/u.test(text) ? text : "");
    const meaning = Object.hasOwn(vocabulary(), text) ? vocabulary()[text] : "";
    menuWord = token;
    menuWord?.classList.add("menu-target");
    menuEntry = {
      card: { word: text, reading, meaning, meaningLocale: locale, articleID: item.id,
        context, article: Reading.plainText(item.title) },
      title, paragraph, line, range: selected, translationKey: wordKey(text, reading), x: event.clientX, y: event.clientY,
    };
    $("word-add").textContent = t("wordAdd", text);
    $("word-edit").disabled = /[〔〕｜]/u.test(text) || context.slice(selected.start, selected.end) !== text;
    $("word-menu").hidden = false;
    translateWord();
    $("word-speak").focus();
  }

  function openRubyEditor() {
    if (!menuEntry) return;
    editingWord = { ...menuEntry, id: activeArticle().id };
    closeMenu();
    $("ruby-edit-word").textContent = editingWord.card.word;
    $("ruby-input").value = editingWord.card.reading;
    $("ruby-edit-error").hidden = true;
    $("ruby-editor").showModal();
    $("ruby-input").focus();
  }

  function saveRuby(event) {
    event.preventDefault();
    const answer = $("ruby-input").value.trim();
    if (answer && !/^[ぁ-ゖァ-ヺー・]+$/.test(answer)) {
      $("ruby-edit-error").hidden = false;
      return;
    }
    if (editingWord) {
      const { id, title, paragraph, line, range, card } = editingWord;
      const item = articles.find(candidate => candidate.id === id);
      const old = title ? item?.title : item?.paragraphs[paragraph]?.[line];
      const revised = old && Reading.replaceRubyRange(old, range, card.word, answer);
      if (!revised) return;
      if (title) send("revise", { id, title: revised });
      else {
        const paragraphs = item.paragraphs.map(group => group.slice());
        paragraphs[paragraph][line] = revised;
        send("revise", { id, paragraphs });
      }
    }
    $("ruby-editor").close();
    editingWord = null;
  }

  function parseHTML(html, preserveStanzas = false) {
    const template = document.createElement("template");
    template.innerHTML = html;
    const root = template.content.querySelector("article, main, [role=main]") || template.content;
    for (const element of root.querySelectorAll(
      "script, style, title, nav, header, footer, aside, form, iframe, object, embed, noscript, svg, canvas, template"
    )) element.remove();
    const block = new Set(["P", "DIV", "SECTION", "ARTICLE", "MAIN", "LI", "TR", "BLOCKQUOTE", "PRE",
      "H1", "H2", "H3", "H4", "H5", "H6"]);
    function read(node, preformatted = false) {
      if (node.nodeType === Node.TEXT_NODE) return preformatted
        ? node.textContent.replace(/\r\n?/g, "\n") : node.textContent.replace(/[\t\r\n ]+/g, " ");
      if (node.nodeName === "BR") return "\n";
      if (node.nodeName === "RUBY") {
        const copy = node.cloneNode(true);
        const reading = [...copy.querySelectorAll("rt")].map(rt => rt.textContent.trim()).join("");
        for (const extra of copy.querySelectorAll("rt, rp, rtc")) extra.remove();
        const plain = copy.textContent.trim();
        if (!plain || !/^[ぁ-ゖァ-ヺー・]+$/.test(reading)) return plain;
        return /^[\p{Script=Han}々ヶヵ]+$/u.test(plain) ? `${plain}《${reading}》` : `〔${plain}｜${reading}〕`;
      }
      const keepBreaks = preformatted || (preserveStanzas && node.nodeName === "PRE");
      const text = [...node.childNodes].map(child => read(child, keepBreaks)).join("");
      return block.has(node.nodeName) ? `\n${text.trim()}\n` : text;
    }
    const lines = read(root).split("\n").map(line => line.trim());
    return preserveStanzas ? lines.join("\n").trim().replace(/\n{3,}/g, "\n\n") : lines.filter(Boolean).join("\n");
  }

  function chooseLanguage(choice) {
    if (!languages.some(([code]) => code === choice)) return;
    state.language = choice;
    save();
  }

  function openPreview(id, origin) {
    previewOrigin = origin ?? (isSong(articlesByID.get(id)) ? "lyrics" : "library");
    setView("preview", id);
  }

  function receive(event) {
    switch (event.type) {
    case "initial":
      state = Reading.restore(event.state);
      state.translation = false;
      replaceArticles(event.articles ?? []);
      ReaderLibrary.configure(event.categoryChanges ?? []);
      midiLyrics.receive(event);
      voices = event.voices ?? [];
      version = event.version ?? "";
      document.body.classList.toggle("native-toolbar", event.nativeToolbar === true);
      syncLanguage(event);
      usePalette(event.palette);
      storageError(event.key || event.error || "");
      window.ReaderTranslation?.initialize({ translations: event.translations, enabled: state.translation });
      applyFont();
      day = "";
      refreshDay();
      break;
    case "locale":
      closeMenu();
      syncLanguage(event);
      renderView();
      if (scoreSearch && $("score-search").open) renderScoreSearch();
      if ($("feeds-dialog").open) window.ReaderFeeds?.render(feedUI());
      break;
    case "midiList":
    case "midiReady":
    case "midiError":
    case "midiProgress":
    case "midiCancelled":
    case "midiAlignmentSaved":
      midiLyrics.receive(event);
      break;
    case "palette":
      usePalette(event.palette);
      break;
    case "voices":
      voices = event.voices ?? [];
      singers = event.singers ?? [];
      if (Object.hasOwn(event, "voicevoxInstalled")) voiceVoxInstalled = event.voicevoxInstalled;
      if (Object.hasOwn(event, "voicevoxReady")) {
        const requested = voiceVoxStatus === "voiceVoxConnecting";
        voiceVoxStatus = event.voicevoxReady ? "voiceVoxChoose"
          : requested || voiceVoxInstalled ? "voiceVoxUnavailable" : "";
        if (event.voicevoxReady && voiceVoxInstall?.status === "opened") voiceVoxInstall = null;
      }
      if (view === "settings") renderSettings();
      if (visibleReader() && currentScore()) renderSingerPicker();
      break;
    case "voicevoxInstall":
      voiceVoxInstall = event;
      if (view === "settings") renderVoiceVox();
      break;
    case "saved":
      storageError(event.key || event.error);
      break;
    case "singing":
      receiveSinging(event);
      break;
    case "scoreScan":
      scanningScoreID = event.running ? event.id : null;
      scanningScorePages = event.running ? event.pages ?? 1 : 0;
      if (visibleReader()) renderScoreAttachment(activeArticle(), currentScore());
      break;
    case "scoreError":
      if (scoreSearch?.id === event.id && $("score-search").open) {
        scoreSearch.busy = false;
        scoreSearch.status = event.key;
        renderScoreSearch();
      } else showToast(t(event.key));
      break;
    case "speech":
      if (event.source === "lyricLine") {
        if (lyricPlayback?.mode === "speech" && lyricPlayback.request === event.request) {
          updateLyricPlayback(event.stage === "speaking" ? "playing" : event.stage, event.error);
        }
        break;
      }
      audio = event;
      if (audio.stage === "idle" && audio.source === "article") follow = false;
      if (audio.source !== "article" && audio.error) showToast(t(audio.error));
      renderAudio();
      break;
    case "translation":
      window.ReaderTranslation?.receive(event);
      break;
    case "wordTranslation":
      receiveWordTranslation(event);
      break;
    case "savedWordMeanings":
      if (event.locale === locale && event.meanings.length) {
        for (const { word, reading, meaning } of event.meanings) wordTranslations.set(wordKey(word, reading), meaning);
        if (view === "words") renderWords();
      }
      break;
    case "notice":
      if ($("article-editor").open) {
        $("editor-error").textContent = t(event.key);
        $("editor-error").hidden = false;
        $("editor-save").disabled = false;
      } else {
        showToast(t(event.key));
      }
      break;
    case "command":
      if (event.name === "ruby") toggleRuby();
      else if (event.name === "language") chooseLanguage(event.value);
      else if (event.name === "translation") window.ReaderTranslation?.toggle();
      else if (event.name === "fontLarger") changeFont(state.fontSize + 2);
      else if (event.name === "fontSmaller") changeFont(state.fontSize - 2);
      else if (event.name === "fontDefault") changeFont(26);
      else if (event.name === "play") { if (!visibleReader()) setView("today"); $("play").click(); }
      else if (event.name === "follow") { if (!visibleReader()) setView("today"); $("follow").click(); }
      else if (event.name === "stop") stopAudio();
      else if (event.name === "newArticle") { setView("library"); editArticle(); }
      else if (pages.includes(event.name)) setView(event.name);
      break;
    case "update":
      update = event.status;
      availableRelease = event.release;
      showUpdateBanner = event.showBanner;
      renderUpdateBanner();
      if (view === "settings") renderUpdateSettings();
      break;
    case "legacyPDFProgress":
      legacyPDFProgress = event.finished ? null : event;
      if (visibleReader()) renderLegacyPDFStatus(activeArticle());
      break;
    case "feeds": case "feedLoading": case "feedEntries": case "feedRemoved": case "feedSaved": case "feedError":
      window.ReaderFeeds?.receive(event, feedUI());
      break;
    case "settingsImported":
      Object.assign(state, Reading.preferences(Reading.restore({ version: 1, ...Reading.preferences(state), ...event.preferences })));
      window.ReaderTranslation?.initialize({ enabled: state.translation });
      applyFont();
      renderView();
      save();
      showToast(t("settingsRestored"));
      break;
    case "importProgress":
      if (event.lyrics) {
        importStatus(t("importing", event.current, event.total, event.file), true, true);
      } else {
        if (view !== "library") setView("library");
        ReaderLibrary.show("import");
        importStatus(t("importing", event.current, event.total, event.file), true);
      }
      break;
    case "pdfProgress":
      importStatus(`${event.file} · ${t("pdfConverting", event.current, event.total)}`, true);
      break;
    case "categoryError":
      categoryError(event.key);
      break;
    case "batchError":
      ReaderLibrary.working(false);
      showToast(t(event.key));
      break;
    case "importError":
      importStatus(t(event.key || event.error), false, event.lyrics);
      showToast(t(event.key || event.error));
      break;
    case "articles": {
      const needsText = activeArticle()?.paragraphs.length === 0;
      replaceArticles(event.articles);
      if (event.categoryChanges) ReaderLibrary.configure(event.categoryChanges);
      article = articlesByID.get(state.days[day]?.articleId) ?? null;
      if (!state.days[day] && articles.length) {
        day = "";
        refreshDay();
      }
      if (event.categoryEdited) {
        $("category-editor").close();
        renderView();
        break;
      }
      if (Number.isInteger(event.batchCount)) {
        ReaderLibrary.working(false, true);
        renderView();
        showToast(t(event.batchDeleted ? "batchRemoved" : "batchMoved", event.batchCount));
        break;
      }
      if (event.feedImport) {
        if (view === "library") renderLibrary();
        if (view === "lyrics") renderLyrics();
        break;
      }
      if (event.scoreImported) {
        if (scoreSearch?.id === event.scoreImported) {
          scoreSearch = null;
          $("score-search").close();
        }
        if (visibleReader() && activeArticle()?.id === event.scoreImported) {
          stopAudio();
          send("refreshVoices");
        }
        renderView();
        showToast(t(event.scoreAccompaniment ? "scoreAccompanimentSaved" : "scoreSaved"));
        break;
      }
      if (event.scoreTimingSaved) {
        if (visibleReader()) renderScoreAttachment(activeArticle(), currentScore());
        showToast(t("scoreAlignSaved"));
        break;
      }
      if (event.pdfBatch) {
        if (view === "library" || (visibleReader() && needsText && activeArticle()?.paragraphs.length)) renderView();
        break;
      }
      if (event.revised || event.edit || event.deleted) {
        if ($("article-editor").open) $("article-editor").close();
        if (event.deleted && preview === event.deleted) setView(previewOrigin);
        renderView();
        if (event.edit && event.duplicates) showToast(t("importDuplicate", event.duplicates));
        else showToast(t(event.deleted ? "libraryDeleted" : event.edit ? (event.lyrics ? "lyricsSaved" : "librarySaved") : "rubySaved"));
        break;
      }
      if (event.lyrics && (event.added || event.moved)) {
        lyricsCategory = "local";
        lyricsQuery = "";
        $("lyrics-query").value = "";
      }
      renderView();
      importStatus([
        event.added ? t(event.lyrics ? "lyricsImported" : "importSuccess", event.added) : "",
        event.moved ? t("batchMoved", event.moved) : "",
        event.duplicates ? t("importDuplicate", event.duplicates) : "",
        ...(event.issues?.length ? event.issues.map(issue => `${issue.file} · ${t(issue.key)}`) : event.errors ?? []),
      ].filter(Boolean).join("\n"), false, event.lyrics);
      if ((event.added ?? 0) + (event.moved ?? 0) === 1 && event.latest && !event.errors?.length && !event.duplicates &&
          (!event.lyrics || view === "lyrics")) {
        openPreview(event.latest);
        showToast(t(event.lyrics ? "lyricsImported" : "addedLibrary", 1));
      }
      break;
    }
    }
  }

  const midiLyrics = ReaderMIDILyrics.setup({ t, escape, send, stop: stopAudio,
    renderList: () => { if (view === "lyrics") renderLyrics(); }, getSpeed: () => state.speed });
  window.Yomigoyomi = Object.freeze({ receive, parseHTML });
  window.ReaderTranslation?.configure({ send, onChange: enabled => { state.translation = enabled; save(); } });
  for (const page of pages) {
    $(`${page}-tab`)?.addEventListener("click", () => setView(page));
  }
  $("back-library").addEventListener("click", () => setView(previewOrigin));
  $("settings-shortcut").addEventListener("click", () => setView("settings"));
  $("font-smaller").addEventListener("click", () => changeFont(state.fontSize - 2));
  $("font-larger").addEventListener("click", () => changeFont(state.fontSize + 2));
  $("import-file").addEventListener("click", () => send("import"));
  $("new-article").addEventListener("click", () => editArticle());
  $("new-lyrics").addEventListener("click", () => editArticle(null, "songs"));
  $("import-lyrics").addEventListener("click", () => send("importLyrics"));
  $("lyrics-categories").addEventListener("click", event => {
    const selected = event.target.closest("[data-lyrics-category]")?.dataset.lyricsCategory;
    if (!selected || selected === lyricsCategory) return;
    lyricsCategory = selected;
    renderLyrics();
  });
  $("lyrics-query").addEventListener("input", event => {
    lyricsQuery = event.target.value.trim();
    renderLyrics();
  });
  $("open-feeds").addEventListener("click", () => {
    window.ReaderFeeds?.render(feedUI());
    $("feeds-dialog").showModal();
    send("listFeeds");
  });
  $("import-monthly").addEventListener("click", () => send("importMonthly"));
  $("import-library").addEventListener("click", () => send("importLibrary"));
  $("export-library").addEventListener("click", () => send("exportLibrary"));
  $("new-category").addEventListener("click", () => openCategoryEditor());
  $("category-close").addEventListener("click", () => $("category-editor").close());
  $("category-editor-form").addEventListener("submit", event => {
    event.preventDefault();
    const id = editedCategory;
    const name = $("category-name").value.trim();
    if (!name) return categoryError("categoryInvalid");
    if (ReaderLibrary.categories.some(other => other !== id && ReaderLibrary.label(other, t)
      .localeCompare(name, locale, { sensitivity: "accent" }) === 0)) return categoryError("categoryDuplicate");
    $("category-save").disabled = true;
    $("category-delete").disabled = true;
    send("saveCategory", { id, name });
  });
  $("category-delete").addEventListener("click", () => {
    const id = editedCategory;
    if (!id) return;
    $("category-save").disabled = true;
    $("category-delete").disabled = true;
    send("deleteCategory", { id });
  });
  $("library-query").addEventListener("input", event => ReaderLibrary.search(event.target.value));
  $("library-select").addEventListener("click", ReaderLibrary.toggleBatch);
  $("batch-select-all").addEventListener("click", ReaderLibrary.selectAll);
  $("batch-category").addEventListener("change", ReaderLibrary.updateBatch);
  $("library-list").addEventListener("change", event => {
    if (event.target.dataset.selectArticle) ReaderLibrary.check(event.target.dataset.selectArticle, event.target.checked);
  });
  $("batch-move").addEventListener("click", () => {
    const ids = ReaderLibrary.selection();
    const category = $("batch-category").value;
    if (!ids.length || !category) return;
    ReaderLibrary.working(true);
    send("moveArticles", { ids, category });
  });
  $("batch-delete").addEventListener("click", () => {
    const ids = ReaderLibrary.selection();
    if (!ids.length) return;
    deletion = ids;
    $("delete-label").textContent = t("batchDeletePrompt", ids.length);
    $("delete-dialog").showModal();
    $("delete-cancel").focus();
  });
  function selectListEntry(event, origin) {
    const button = event.target.closest("button");
    if (!button) return;
    if (button.dataset.article) openPreview(button.dataset.article, origin);
    if (button.dataset.edit) {
      const item = articlesByID.get(button.dataset.edit);
      if (item) editArticle(item);
    }
    if (button.dataset.delete) {
      const item = articlesByID.get(button.dataset.delete);
      if (!item) return;
      deletion = button.dataset.delete;
      $("delete-label").textContent = t("deletePrompt", Reading.plainText(item.title));
      $("delete-dialog").showModal();
      $("delete-cancel").focus();
    }
  }
  $("library-list").addEventListener("click", event => selectListEntry(event, "library"));
  $("lyrics-list").addEventListener("click", event => selectListEntry(event, "lyrics"));
  $("delete-cancel").addEventListener("click", () => $("delete-dialog").close());
  $("delete-confirm").addEventListener("click", () => {
    if (Array.isArray(deletion)) {
      ReaderLibrary.working(true);
      send("deleteArticles", { ids: deletion });
    } else if (deletion) send("deleteArticle", { id: deletion });
    $("delete-dialog").close();
    deletion = null;
  });
  $("editor-cancel").addEventListener("click", () => $("article-editor").close());
  $("article-editor-form").addEventListener("submit", event => {
    event.preventDefault();
    const title = $("editor-title").value.trim();
    const body = $("editor-body").value.trim();
    if (!title || (!body && !edited?.facsimile)) return;
    $("editor-save").disabled = true;
    send("saveArticle", { id: edited?.id ?? "", title, body, titleChanged: edited?.title !== title,
      bodyChanged: edited?.body !== body, libraryCategory: $("editor-category").value });
  });
  $("check-in").addEventListener("click", () => {
    if (view !== "today" || !state.days[day]) return;
    state.days[day].completed = !state.days[day].completed;
    renderCheckIn(true);
    save();
  });
  $("calendar-previous").addEventListener("click", () => moveMonth(-1));
  $("calendar-next").addEventListener("click", () => moveMonth(1));
  $("calendar-grid").addEventListener("click", event => {
    const key = event.target.closest("[data-day]")?.dataset.day;
    if (!key) return;
    selectedCalendarDay = key;
    renderCalendar();
  });
  $("calendar-detail").addEventListener("click", event => {
    const id = event.target.closest("[data-open-calendar]")?.dataset.openCalendar;
    if (id) openPreview(id, "calendar");
  });
  $("settings-language").addEventListener("change", event => chooseLanguage(event.target.value));
  $("settings-voice").addEventListener("change", event => { state.voice = event.target.value; save(); });
  $("song-voice").addEventListener("change", event => {
    state.singerStyle = event.target.value;
    if (singing) stopAudio();
    save();
  });
  $("open-speech-settings").addEventListener("click", () => send("openSpeechSettings"));
  $("voicevox-install").addEventListener("click", () => send("installVoiceVox"));
  $("voicevox-cancel-install").addEventListener("click", () => send("cancelVoiceVoxInstall"));
  $("voicevox-connect").addEventListener("click", () => {
    voiceVoxStatus = "voiceVoxConnecting";
    voiceVoxInstall = null;
    $("voicevox-connect").disabled = true;
    renderVoiceVox();
    send("connectVoiceVox");
  });
  $("settings-frequency").addEventListener("change", event => { state.frequency = event.target.value; save(); });
  $("settings-size").addEventListener("change", event => changeFont(Number(event.target.value)));
  $("voice-preview").addEventListener("click", () => sayWord({ word: "今日は、日本語で短い物語を読んでみましょう。" }, "preview"));
  $("check-updates").addEventListener("click", () => {
    update = { key: "updateWorking" };
    renderUpdateSettings();
    send("checkUpdates");
  });
  $("update-banner-dismiss").addEventListener("click", () => {
    if (availableRelease) send("dismissUpdate", { version: availableRelease.version });
  });
  $("export-settings").addEventListener("click", () => send("exportSettings", { preferences: Reading.preferences(state) }));
  $("import-settings").addEventListener("click", () => send("importSettings"));
  $("ruby").addEventListener("click", toggleRuby);
  $("short-phrases").addEventListener("click", () => {
    stopAudio();
    state.shortPhrases = !state.shortPhrases;
    save();
    renderArticle();
  });
  $("play").addEventListener("click", () => {
    if (currentScore()) {
      if (!singing || singing.follow || singing.stage === "idle") startSinging(false);
      else if (singing.stage === "preparing") stopAudio();
      else send(singing.stage === "paused" ? "resume" : "pause");
      return;
    }
    if (audio.stage === "idle" || audio.source !== "article") playArticle();
    else send(audio.stage.startsWith("paused") ? "resume" : "pause");
  });
  $("follow").addEventListener("click", () => {
    if (currentScore()) {
      startSinging(true);
      return;
    }
    follow = !follow;
    const start = audio.source === "article" && audio.index >= 0 ? audio.index : 0;
    playArticle(start);
    renderAudio();
  });
  $("stop").addEventListener("click", stopAudio);
  $("song-listen").addEventListener("click", playMelody);
  $("listen-score-accompaniment").addEventListener("click", () => {
    const item = activeArticle();
    if (item?.scoreMIDI) midiLyrics.openScore(item.id, Reading.plainText(item.title));
  });
  $("align-score-lyrics").addEventListener("click", () => {
    const item = activeArticle();
    if (item?.scoreMIDI) midiLyrics.openScore(item.id, Reading.plainText(item.title), true);
  });
  $("import-song-score").addEventListener("click", () => {
    const item = activeArticle();
    if (isLocalSong(item)) send("importSongScore", { id: item.id });
  });
  $("import-numbered-score").addEventListener("click", () => {
    const item = activeArticle();
    if (isLocalSong(item)) send("importNumberedScore", { id: item.id });
  });
  $("find-song-score").addEventListener("click", () => {
    const song = activeArticle();
    if (!isLocalSong(song)) return;
    const title = Reading.plainText(song.title);
    scoreSearch = { id: song.id, query: title, busy: false, status: "" };
    $("score-query").value = title;
    $("score-link").value = "";
    renderScoreSearch();
    $("score-search").showModal();
    $("score-query").focus();
  });
  $("score-query-form").addEventListener("submit", event => {
    event.preventDefault();
    const query = $("score-query").value.trim();
    if (!scoreSearch || !query) return;
    scoreSearch.query = query;
    renderScoreSearch();
  });
  $("score-results").addEventListener("click", event => {
    const source = event.target.closest("[data-use-score]")?.dataset.useScore;
    if (source && scoreSearch && !scoreSearch.busy) send("useBundledScore", { id: scoreSearch.id, source });
  });
  $("score-link-form").addEventListener("submit", event => {
    event.preventDefault();
    if (!scoreSearch || scoreSearch.busy) return;
    scoreSearch.busy = true;
    scoreSearch.status = "scoreDownloading";
    renderScoreSearch();
    send("downloadSongScore", { id: scoreSearch.id, url: $("score-link").value.trim() });
  });
  $("score-search-close").addEventListener("click", () => $("score-search").close());
  $("score-search").addEventListener("close", () => {
    if (scoreSearch?.busy) send("cancelScoreDownload");
    scoreSearch = null;
  });
  for (const [index, button] of speedButtons.entries()) {
    button.addEventListener("click", () => chooseSpeed(Number(button.dataset.speed)));
    button.addEventListener("keydown", event => {
      const offsets = { ArrowDown: 1, ArrowRight: 1, ArrowUp: -1, ArrowLeft: -1 };
      if (!Object.hasOwn(offsets, event.key)) return;
      event.preventDefault();
      const next = speedButtons[(index + offsets[event.key] + speedButtons.length) % speedButtons.length];
      chooseSpeed(Number(next.dataset.speed));
      next.focus();
    });
  }
  $("rating-slider").addEventListener("input", event => {
    const score = Number(event.target.value);
    if (!Reading.isScorePercent(score)) return;
    ratingDraft = score;
    renderRating();
  });
  $("rating-save").addEventListener("click", () => {
    const score = Number($("rating-slider").value);
    if (view !== "today" || !state.days[day] || !Reading.isScorePercent(score)) return;
    state.days[day].scorePercent = score;
    ratingDraft = null;
    renderRating();
    save();
  });
  $("article-body").addEventListener("click", event => {
    const button = event.target.closest("[data-lyric-action]");
    if (!button || button.getAttribute("aria-disabled") === "true") return;
    const index = Number(button.closest(".lyric-row").dataset.lyricIndex);
    const pause = button.dataset.lyricAction === "pause";
    if (lyricPlayback?.index === index) {
      if (lyricPlayback.mode === "midi") midiLyrics.pauseScoreLine(pause);
      else send(pause ? "pause" : "resume");
    } else if (!pause) {
      playLyricLine(index);
    }
  });
  $("article-body").addEventListener("contextmenu", openMenu);
  $("article-title").addEventListener("contextmenu", event => openMenu(event, true));
  document.addEventListener("copy", copyReaderSelection);
  $("word-copy").addEventListener("click", () => {
    if (!menuEntry) return;
    send("copyText", { text: menuEntry.card.word });
    closeMenu();
  });
  $("word-speak").addEventListener("click", () => {
    if (!menuEntry) return;
    const card = menuEntry.card;
    closeMenu();
    sayWord(card);
  });
  $("word-add").addEventListener("click", () => {
    if (!menuEntry) return;
    const added = Reading.addWord(state, menuEntry.card, day);
    closeMenu();
    if (added) {
      renderCount();
      $("article-source").querySelector("[data-i18n=rightClick]").hidden = true;
      save();
    }
    showToast(t(added ? "wordAdded" : "wordDuplicate"));
  });
  $("word-edit").addEventListener("click", openRubyEditor);
  $("word-translation").addEventListener("click", () => {
    if (!menuEntry) return;
    const action = $("word-translation").dataset.translationAction;
    if (action === "translate") translateWord(true);
  });
  $("ruby-editor-form").addEventListener("submit", saveRuby);
  $("ruby-edit-cancel").addEventListener("click", () => { $("ruby-editor").close(); });
  $("review-area").addEventListener("click", event => {
    const action = event.target.closest("button")?.dataset.review;
    if (!reviewWord || !action) return;
    if (action === "say") {
      sayWord(reviewWord);
      return;
    }
    if (action === "say-context") {
      const context = reviewWord.context?.trim();
      if (reviewRevealed && context) {
        const article = articlesByID.get(reviewWord.articleID);
        const original = article && [article.title, ...article.paragraphs.flat()]
          .find(line => Reading.plainText(line).trim() === context);
        sayWord({ word: Reading.spokenText(original ?? context) });
      }
      return;
    }
    if (action === "reveal") {
      reviewRevealed = true;
    } else {
      const card = reviewWord;
      Reading.review(card, action, day, state.frequency);
      if (action === "again") {
        state.words = state.words.filter(word => word !== card);
        state.words.push(card);
      }
      reviewWord = null;
      save();
    }
    renderWords();
    const next = reviewRevealed && reviewWord ? '[data-review="again"]'
      : reviewWord ? '[data-review="reveal"]' : ".review-card h2";
    $("review-area").querySelector(next)?.focus({ preventScroll: true });
  });
  $("saved-words").addEventListener("click", event => {
    const button = event.target.closest("button");
    if (!button) return;
    if (button.dataset.say !== undefined) {
      sayWord(state.words[Number(button.dataset.say)]);
    } else if (button.dataset.remove !== undefined) {
      state.words.splice(Number(button.dataset.remove), 1);
      renderCount();
      renderWords();
      save();
      showToast(t("wordRemoved"));
    }
  });
  document.addEventListener("pointerdown", event => {
    if (!$("word-menu").contains(event.target)) closeMenu();
  });
  document.addEventListener("keydown", event => {
    if (event.key === "Escape") closeMenu();
  });
  window.addEventListener("scroll", closeMenu, { passive: true });
  window.addEventListener("resize", closeMenu);
  window.addEventListener("focus", refreshDay);
  window.setInterval(refreshDay, 15000);
  send("ready");
})();
