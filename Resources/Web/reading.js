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
      shortPhrases: false,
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
    if (typeof saved.shortPhrases === "boolean") state.shortPhrases = saved.shortPhrases;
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

  // Some readings are not divisible character by character. Only split a
  // compound where its reading is known, or kana makes the alignment unique.
  const knownRubyAlignments = {
      "御釈迦様|おしゃかさま": [["御", "お"], ["釈迦", "しゃか"], ["様", "さま"]],
      "御歩|おある": [["御", "お"], ["歩", "ある"]],
      "人一倍|ひといちばい": [["人", "ひと"], ["一", "いち"], ["倍", "ばい"]],
      "日本一|にっぽんいち": [["日", "にっ"], ["本", "ぽん"], ["一", "いち"]],
      "日本|にほん": [["日", "に"], ["本", "ほん"]],
      "日本一|にほんいち": [["日", "に"], ["本", "ほん"], ["一", "いち"]],
      "一度|いちど": [["一", "いち"], ["度", "ど"]],
      "一日|いちにち": [["一", "いち"], ["日", "にち"]],
      "一月一日|いちげついちじつ": [["一", "いち"], ["月", "げつ"], ["一", "いち"], ["日", "じつ"]],
      "万々歳|ばんばんざい": [["万々", "ばんばん"], ["歳", "ざい"]],
      "世界|せかい": [["世", "せ"], ["界", "かい"]],
      "乙姫様|おとひめさま": [["乙", "おと"], ["姫", "ひめ"], ["様", "さま"]],
      "人々|ひとびと": [["人", "ひと"], ["々", "びと"]],
      "仕事|しごと": [["仕", "し"], ["事", "ごと"]],
      "仲善|なかよ": [["仲", "なか"], ["善", "よ"]],
      "作鍬|さくぐわ": [["作", "さく"], ["鍬", "ぐわ"]],
      "入日|いりひ": [["入", "いり"], ["日", "ひ"]],
      "八十八夜|はちじゅうはちや": [["八", "はち"], ["十", "じゅう"], ["八", "はち"], ["夜", "や"]],
      "冬景色|ふゆげしき": [["冬", "ふゆ"], ["景色", "げしき"]],
      "分捕物|ぶんどりもの": [["分捕", "ぶんどり"], ["物", "もの"]],
      "初日|はつひ": [["初", "はつ"], ["日", "ひ"]],
      "千代|ちよ": [["千", "ち"], ["代", "よ"]],
      "名物|めいぶつ": [["名", "めい"], ["物", "ぶつ"]],
      "名高|なだか": [["名", "な"], ["高", "だか"]],
      "四季|しき": [["四", "し"], ["季", "き"]],
      "四方|しほう": [["四", "し"], ["方", "ほう"]],
      "四方|よも": [["四", "よ"], ["方", "も"]],
      "夕日|ゆうひ": [["夕", "ゆう"], ["日", "ひ"]],
      "夕月|ゆうづき": [["夕", "ゆう"], ["月", "づき"]],
      "夜半|よわ": [["夜", "よ"], ["半", "わ"]],
      "夜長|よなが": [["夜", "よ"], ["長", "なが"]],
      "大鎌|おおがま": [["大", "おお"], ["鎌", "がま"]],
      "天上|てんじょう": [["天", "てん"], ["上", "じょう"]],
      "太郎|たろう": [["太", "た"], ["郎", "ろう"]],
      "家来|けらい": [["家", "け"], ["来", "らい"]],
      "小山|こやま": [["小", "こ"], ["山", "やま"]],
      "小川|おがわ": [["小", "お"], ["川", "がわ"]],
      "小春日|こはるび": [["小", "こ"], ["春", "はる"], ["日", "び"]],
      "小路|こみち": [["小", "こ"], ["路", "みち"]],
      "小鎌|こがま": [["小", "こ"], ["鎌", "がま"]],
      "小鮒|こぶな": [["小", "こ"], ["鮒", "ぶな"]],
      "山紅葉|やまもみじ": [["山", "やま"], ["紅葉", "もみじ"]],
      "島山|しまやま": [["島", "しま"], ["山", "やま"]],
      "干網|ほしあみ": [["干", "ほし"], ["網", "あみ"]],
      "平和|へいわ": [["平", "へい"], ["和", "わ"]],
      "征伐|せいばつ": [["征", "せい"], ["伐", "ばつ"]],
      "心細|こころぼそ": [["心", "こころ"], ["細", "ぼそ"]],
      "懶惰|らんだ": [["懶", "らん"], ["惰", "だ"]],
      "日々|ひび": [["日", "ひ"], ["々", "び"]],
      "日毎|ひごと": [["日", "ひ"], ["毎", "ごと"]],
      "早寝|はやね": [["早", "はや"], ["寝", "ね"]],
      "早起|はやお": [["早", "はや"], ["起", "お"]],
      "昔々|むかしむかし": [["昔", "むかし"], ["々", "むかし"]],
      "春風|はるかぜ": [["春", "はる"], ["風", "かぜ"]],
      "暇乞|いとまご": [["暇", "いとま"], ["乞", "ご"]],
      "月日|つきひ": [["月", "つき"], ["日", "ひ"]],
      "朧月夜|おぼろづきよ": [["朧", "おぼろ"], ["月", "づき"], ["夜", "よ"]],
      "村祭|むらまつり": [["村", "むら"], ["祭", "まつり"]],
      "松原|まつばら": [["松", "まつ"], ["原", "ばら"]],
      "松竹|まつたけ": [["松", "まつ"], ["竹", "たけ"]],
      "松藻|まつも": [["松", "まつ"], ["藻", "も"]],
      "松虫|まつむし": [["松", "まつ"], ["虫", "むし"]],
      "栄枯|えいこ": [["栄", "えい"], ["枯", "こ"]],
      "桃太郎|ももたろう": [["桃", "もも"], ["太", "た"], ["郎", "ろう"]],
      "水鳥|みずとり": [["水", "みず"], ["鳥", "とり"]],
      "浦島太郎|うらしまたろう": [["浦", "うら"], ["島", "しま"], ["太", "た"], ["郎", "ろう"]],
      "浦島|うらしま": [["浦", "うら"], ["島", "しま"]],
      "浦風|うらかぜ": [["浦", "うら"], ["風", "かぜ"]],
      "湊江|みなとえ": [["湊", "みなと"], ["江", "え"]],
      "湯玉|ゆだま": [["湯", "ゆ"], ["玉", "だま"]],
      "漁火|いさりび": [["漁", "いさり"], ["火", "び"]],
      "火影|ほかげ": [["火", "ほ"], ["影", "かげ"]],
      "父母|ちちはは": [["父", "ちち"], ["母", "はは"]],
      "玉手箱|たまてばこ": [["玉", "たま"], ["手", "て"], ["箱", "ばこ"]],
      "田中|たなか": [["田", "た"], ["中", "なか"]],
      "白帆|しらほ": [["白", "しら"], ["帆", "ほ"]],
      "着物|きもの": [["着", "き"], ["物", "もの"]],
      "竜宮城|りゅうぐうじょう": [["竜", "りゅう"], ["宮", "ぐう"], ["城", "じょう"]],
      "綿帽子|わたぼうし": [["綿", "わた"], ["帽", "ぼう"], ["子", "し"]],
      "繁昌|はんじょう": [["繁", "はん"], ["昌", "じょう"]],
      "自慢|じまん": [["自", "じ"], ["慢", "まん"]],
      "花咲爺|はなさかじい": [["花", "はな"], ["咲", "さか"], ["爺", "じい"]],
      "花畠|はなばたけ": [["花", "はな"], ["畠", "ばたけ"]],
      "若葉|わかば": [["若", "わか"], ["葉", "ば"]],
      "茶摘|ちゃつみ": [["茶", "ちゃ"], ["摘", "つみ"]],
      "荒城|こうじょう": [["荒", "こう"], ["城", "じょう"]],
      "裾模様|すそもよう": [["裾", "すそ"], ["模", "も"], ["様", "よう"]],
      "貧乏|びんぼう": [["貧", "びん"], ["乏", "ぼう"]],
      "途中|とちゅう": [["途", "と"], ["中", "ちゅう"]],
      "野原|のはら": [["野", "の"], ["原", "はら"]],
      "野辺|のべ": [["野", "の"], ["辺", "べ"]],
      "鈴虫|すずむし": [["鈴", "すず"], ["虫", "むし"]],
      "鍛冶屋|かじや": [["鍛冶", "かじ"], ["屋", "や"]],
      "陣営|じんえい": [["陣", "じん"], ["営", "えい"]],
      "青空|あおぞら": [["青", "あお"], ["空", "ぞら"]],
      "面白|おもしろ": [["面", "おも"], ["白", "しろ"]],
      "馬鍬|まぐわ": [["馬", "ま"], ["鍬", "ぐわ"]],
      "高楼|こうろう": [["高", "こう"], ["楼", "ろう"]],
      "黄色|きいろ": [["黄", "き"], ["色", "いろ"]],
      "黍団子|きびだんご": [["黍", "きび"], ["団子", "だんご"]],
      "富士山|ふじさん": [["富士", "ふじ"], ["山", "さん"]],
      "灯火|ともしび": [["灯", "ともし"], ["火", "び"]],
      "馳走|ちそう": [["馳", "ち"], ["走", "そう"]],
  };

  function rubyParts(part) {
    const explicit = knownRubyAlignments[`${part.base}|${part.reading}`];
    if (explicit) return explicit;
    if (!part.reading || !/[ぁ-ゖァ-ヺー]/u.test(part.base)) return [[part.base, part.reading]];
    const runs = part.base.match(/[\p{Script=Han}々ヶヵ]+|[^\p{Script=Han}々ヶヵ]+/gu) ?? [];
    const hira = text => text.normalize("NFKC").replace(/[ァ-ヶ]/gu, c => String.fromCodePoint(c.codePointAt(0) - 0x60));
    const reading = hira(part.reading);
    const matches = [];
    function align(i, offset, pieces) {
      if (matches.length > 1) return;
      if (i === runs.length) { if (offset === reading.length) matches.push(pieces); return; }
      const run = runs[i];
      if (!/^[\p{Script=Han}々ヶヵ]+$/u.test(run)) {
        const kana = hira(run);
        if (reading.startsWith(kana, offset)) align(i + 1, offset + kana.length, [...pieces, [run, ""]]);
      } else {
        for (let end = offset + 1; end <= reading.length; end++) align(i + 1, end, [...pieces, [run, reading.slice(offset, end)]]);
      }
    }
    align(0, 0, []);
    return matches.length === 1 ? matches[0] : [[part.base, part.reading]];
  }

  // Keep ruby tokens intact while breaking long sentences at punctuation or word boundaries.
  function phraseParts(text) {
    const segmenter = new Intl.Segmenter("ja", { granularity: "word" });
    const atoms = tokens(text).flatMap((part, index) => part.mark ? [{ part, index }] :
      Array.from(segmenter.segment(part.base), item => ({ part: { base: item.segment }, index })));
    const surface = atom => atom.part.base + (atom.part.suffix ?? "");
    const groups = [];
    let start = 0;
    while (start < atoms.length) {
      const remaining = atoms.slice(start).reduce((sum, atom) => sum + surface(atom).length, 0);
      if (remaining <= 20) { groups.push(atoms.slice(start)); break; }
      let length = 0, best = null, end = start;
      for (; end < atoms.length; end++) {
        const current = surface(atoms[end]);
        const next = atoms[end + 1] ? surface(atoms[end + 1]) : "";
        length += current.length;
        if (!next) break;
        // Punctuation belongs to the preceding phrase; auxiliary verbs stay with the verb before them.
        if (/^[、。，．！？!?」』）)―…\s]/u.test(next)) continue;
        if (length > 20 && best) break;
        const auxiliary = /^(?:いる|いた|いく|ゆく|くる|きた|来|行|しまう|しまっ|おく|おい|みる|みた|ます|ました|ない|なかっ|です|ある$|あっ$|だ$|た$|て$|で$)/u.test(next);
        const linkedVerb = /(?:て|で)$/u.test(current) && auxiliary;
        let score = 0;
        if (/[、，；;：:―…]$/u.test(current)) score = 5;
        else if (/^(?:または|あるいは|しかし|けれども)$/u.test(next)) score = 4;
        else if (/(?:ながら|ので|けれど|けど|から|まで|あいだ|ころ|とき|あと|ばかり)$/u.test(current)) score = 4;
        else if (/^(?:でも|について|によって)$/u.test(current)) score = 3;
        else if (/(?:て|で)$/u.test(current) && !linkedVerb) score = 3;
        else if (/^(?:は|が|を|に|へ|で|と)$/u.test(current)) score = 2;
        const compoundParticle = /^(?:も|は|が|の)$/u.test(next) && /^(?:に|へ|で|と|から|まで)$/u.test(current);
        if (score && length >= 5 && remaining - length >= 4 && !linkedVerb && !compoundParticle) {
          const value = score * 5 - Math.abs(length - 14);
          if (!best || value > best.value) best = { end: end + 1, value };
        }
        if (length >= 20 && best) break;
        // Avoid an arbitrary cut inside a verb or its inflection. If there is no
        // grammatical boundary yet, keep searching rather than corrupting speech.
      }
      if (end >= atoms.length - 1 && !best) {
        groups.push(atoms.slice(start));
        break;
      }
      const cut = best?.end ?? end + 1;
      groups.push(atoms.slice(start, cut));
      start = cut;
    }
    return groups;
  }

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
    dayKey, shiftedDay, restore, assignArticle, tokens, plainText, spokenText, rubyParts, phraseParts, markedRange, replaceRubyRange, addWord, dueWords, review,
    monthDays, activeStreak, preferences, speeds, isScorePercent,
  });
})();
