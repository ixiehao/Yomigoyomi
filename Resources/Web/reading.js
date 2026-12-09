(() => {
  "use strict";

  const dayFormat = /^\d{4}-\d{2}-\d{2}$/;
  const annotation = /([\p{Script=Han}々ヶヵ]+)《([ぁ-ゖァ-ヺー・]+)》(\{([ぁ-ゖァ-ヺー]*)\})?|〔([^〕｜]+)(?:｜([ぁ-ゖァ-ヺー・]+))?〕/gu;
  const speeds = Object.freeze([0.75, 1, 1.25]);
  const intervals = {
    relaxed: [2, 5, 10, 21, 45, 90],
    standard: [1, 3, 7, 14, 30, 60],
    intensive: [1, 2, 4, 7, 14, 30],
  };

  function dayKey(date = new Date()) {
    return [date.getFullYear(), date.getMonth() + 1, date.getDate()]
      .map((number, index) => String(number).padStart(index === 0 ? 4 : 2, "0"))
      .join("-");
  }

  function dayNumber(key) {
    const [year, month, day] = key.split("-").map(Number);
    return Date.UTC(year, month - 1, day) / 86400000;
  }

  function shiftedDay(key, days) {
    return new Date((dayNumber(key) + days) * 86400000).toISOString().slice(0, 10);
  }

  function newState() {
    return {
      version: 1,
      firstDay: null,
      ruby: true,
      speed: 1,
      fontSize: 26,
      language: "system",
      voice: "",
      singerStyle: "",
      frequency: "standard",
      translation: false,
      days: Object.create(null),
      words: [],
    };
  }

  function restore(saved) {
    const state = newState();
    if (saved?.version !== 1) return state;
    if (dayFormat.test(saved.firstDay)) state.firstDay = saved.firstDay;
    if (["system", "en", "zh-Hans", "zh-Hant", "ja"].includes(saved.language)) state.language = saved.language;
    if (typeof saved.voice === "string") state.voice = saved.voice.slice(0, 350);
    if (typeof saved.singerStyle === "string" && /^(0|[1-9]\d{0,15})$/.test(saved.singerStyle)) {
      state.singerStyle = saved.singerStyle;
    }
    if (Object.hasOwn(intervals, saved.frequency)) state.frequency = saved.frequency;
    if (typeof saved.translation === "boolean") state.translation = saved.translation;
    if (typeof saved.ruby === "boolean") state.ruby = saved.ruby;
    if (speeds.includes(saved.speed)) state.speed = saved.speed;
    if (Number.isInteger(saved.fontSize) && saved.fontSize >= 18 && saved.fontSize <= 38) state.fontSize = saved.fontSize;
    for (const [key, entry] of Object.entries(saved.days ?? {})) {
      if (!dayFormat.test(key) || typeof entry?.articleId !== "string") continue;
      state.days[key] = {
        articleId: entry.articleId,
        scorePercent: isScorePercent(entry.scorePercent) ? entry.scorePercent :
          [1, 2, 3, 4, 5].includes(entry.score) ? entry.score * 20 : null,
        completed: entry.completed === true,
      };
    }
    if (Array.isArray(saved.words)) {
      state.words = saved.words.filter(word =>
        typeof word?.word === "string" && typeof word.reading === "string"
        && typeof word.context === "string" && typeof word.meaning === "string"
        && typeof word.article === "string" && dayFormat.test(word.due)
        && Number.isInteger(word.level) && word.level >= -1 && word.level < intervals.standard.length
      );
    }
    return state;
  }

  function isScorePercent(value) {
    return Number.isInteger(value) && value >= 0 && value <= 100;
  }

  function assignArticle(state, today, articles) {
    const existing = articles.find(article => article.id === state.days[today]?.articleId);
    if (existing) return { article: existing, changed: false };
    if (!articles.length) return { article: null, changed: false };

    state.firstDay ??= today;
    const offset = Math.max(0, dayNumber(today) - dayNumber(state.firstDay));
    let index = offset % articles.length;
    const previousId = state.days[shiftedDay(today, -1)]?.articleId;
    if (articles.length > 1 && articles[index].id === previousId) {
      index = (index + 1) % articles.length;
    }
    const article = articles[index];
    state.days[today] = { articleId: article.id, scorePercent: null, completed: false };
    return { article, changed: true };
  }

  function tokens(text) {
    const parts = [];
    let cursor = 0;
    for (const match of text.matchAll(annotation)) {
      if (match.index > cursor) parts.push({ base: text.slice(cursor, match.index) });
      const [, base, reading, , suffix = "", surface, wholeReading] = match;
      const location = { start: match.index, end: match.index + match[0].length };
      parts.push(surface ? {
        base: surface, reading: wholeReading ?? (/^[ぁ-ゖァ-ヺー]+$/.test(surface) ? surface : ""),
        mark: true, showRuby: Boolean(wholeReading), ...location,
      } : { base, reading, suffix, mark: true, showRuby: true, ...location });
      cursor = match.index + match[0].length;
    }
    if (cursor < text.length) parts.push({ base: text.slice(cursor) });
    return parts;
  }

  const plainText = text => tokens(text).map(part => part.base + (part.suffix ?? "")).join("");
  const spokenText = text => tokens(text).map(part => (part.reading || part.base) + (part.suffix ?? "")).join("");

  function markedRange(text, index) {
    const parts = tokens(text);
    const token = parts[index];
    if (!token?.mark) return null;
    const start = parts.slice(0, index).reduce((length, part) => length + part.base.length + (part.suffix?.length ?? 0), 0);
    return { start, end: start + token.base.length + (token.suffix?.length ?? 0) };
  }

  function replaceRubyRange(text, range, word, reading) {
    if (!range || !word || /[〔〕｜]/u.test(word) || plainText(text).slice(range.start, range.end) !== word) return null;
    const ruby = (value, kana) => `〔${value}${kana ? `｜${kana}` : ""}〕`;
    let result = "";
    let offset = 0;
    let sourceOffset = 0;
    for (const part of tokens(text)) {
      const surface = part.base + (part.suffix ?? "");
      const end = offset + surface.length;
      const sourceEnd = part.end ?? sourceOffset + surface.length;
      if (end <= range.start || offset >= range.end) {
        result += text.slice(sourceOffset, sourceEnd);
      } else {
        const first = Math.max(0, range.start - offset);
        const last = Math.min(surface.length, range.end - offset);
        const leading = surface.slice(0, first);
        const trailing = surface.slice(last);
        const kana = part.reading ? part.reading + (part.suffix ?? "") : "";
        const samePart = reading && part.mark && offset <= range.start && range.end <= end;
        if (samePart && leading && !trailing && kana.endsWith(reading) && kana.length > reading.length) {
          result += ruby(leading, kana.slice(0, -reading.length));
        } else result += leading;
        if (offset <= range.start) result += ruby(word, reading);
        if (samePart && trailing && !leading && kana.startsWith(reading) && kana.length > reading.length) {
          result += ruby(trailing, kana.slice(reading.length));
        } else result += trailing;
      }
      offset = end;
      sourceOffset = sourceEnd;
    }
    return result;
  }

  function addWord(state, card, today) {
    const word = card.word.normalize("NFC").trim();
    const reading = card.reading.normalize("NFC").trim();
    // Dictionary readings may be supplied in either kana script. Keep the
    // entered form for display while comparing equivalent normalized readings.
    const kana = value => value.normalize("NFKC").replace(/[ァ-ヶ]/gu,
      character => String.fromCodePoint(character.codePointAt(0) - 0x60));
    const exists = state.words.some(item =>
      item.word.normalize("NFKC") === word.normalize("NFKC") && kana(item.reading) === kana(reading));
    if (!word || exists) return false;
    state.words.unshift({ ...card, word, reading, due: today, level: -1 });
    return true;
  }

  function dueWords(state, today) {
    return state.words.filter(word => word.due <= today);
  }

  function review(word, choice, today, frequency = "standard") {
    if (!["again", "good", "easy"].includes(choice)) return;
    const reviewDays = intervals[frequency] ?? intervals.standard;
    if (choice === "again") {
      word.level = -1;
      word.due = today;
      return;
    }
    word.level = Math.min(reviewDays.length - 1, word.level + (choice === "easy" ? 2 : 1));
    word.due = shiftedDay(today, reviewDays[word.level]);
  }

  function monthDays(year, month, weekStart = 1) {
    const start = new Date(Date.UTC(year, month, 1));
    const count = new Date(Date.UTC(year, month + 1, 0)).getUTCDate();
    const leading = (start.getUTCDay() + 7 - weekStart) % 7;
    return [...Array(leading).fill(""), ...Array.from({ length: count }, (_, index) =>
      new Date(Date.UTC(year, month, index + 1)).toISOString().slice(0, 10))];
  }

  function activeStreak(state, today) {
    let count = 0;
    let day = state.days[today]?.completed ? today : shiftedDay(today, -1);
    while (state.days[day]?.completed) {
      count++;
      day = shiftedDay(day, -1);
    }
    return count;
  }

  function preferences(state) {
    const { ruby, speed, language, voice, singerStyle, frequency, translation, fontSize } = state;
    return { ruby, speed, language, voice, singerStyle, frequency, translation, fontSize };
  }

  window.Reading = Object.freeze({
    dayKey, shiftedDay, restore, assignArticle, tokens, plainText, spokenText, markedRange, replaceRubyRange, addWord, dueWords, review,
    monthDays, activeStreak, preferences, speeds, isScorePercent,
  });
})();
