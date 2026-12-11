const assert = require("node:assert/strict");
const fs = require("node:fs");

global.window = globalThis;
require("../Resources/Web/reading.js");
const articles = JSON.parse(fs.readFileSync("Resources/articles.json", "utf8"));

assert.equal(new Set(articles.map(article => article.id)).size, articles.length);
for (const article of articles) {
  assert.equal(new URL(article.sourceURL).protocol, "https:");
  for (const text of [article.title, ...article.paragraphs.flat()]) {
    assert(Reading.plainText(text));
    assert(!/[《》〔〕{}]/.test(Reading.plainText(text)), text);
    assert(Reading.spokenText(text));
  }
}

const state = Reading.restore(null);
const firstDay = "2026-12-08";
assert.equal(Reading.assignArticle(state, firstDay, articles).article.id, "tebukuro");
state.days[firstDay] = { articleId: "tebukuro", score: 4, completed: true };
const restored = Reading.restore(JSON.parse(JSON.stringify(state)));
assert.equal(Reading.assignArticle(restored, firstDay, articles).changed, false);
assert.equal(restored.days[firstDay].scorePercent, 80);
assert.equal(restored.days[firstDay].completed, true);
restored.days[firstDay].scorePercent = 0;
assert.equal(Reading.restore(JSON.parse(JSON.stringify(restored))).days[firstDay].scorePercent, 0);
assert.notEqual(Reading.assignArticle(restored, "2026-12-09", articles).article.id, "tebukuro");
assert.equal(Reading.shiftedDay("2026-12-31", 1), "2027-01-01");

const sample = "手袋《てぶくろ》を買《か》{い}に〔読み方｜よみかた〕";
assert.equal(Reading.plainText(sample), "手袋を買いに読み方");
assert.equal(Reading.spokenText(sample), "てぶくろをかいによみかた");
assert.deepEqual(Reading.rubyParts(Reading.tokens("御歩《おある》{き}")[0]), [["御", "お"], ["歩", "ある"]]);
assert.deepEqual(Reading.rubyParts(Reading.tokens("御釈迦様《おしゃかさま》")[0]), [["御", "お"], ["釈迦", "しゃか"], ["様", "さま"]]);
assert.deepEqual(Reading.rubyParts(Reading.tokens("人一倍《ひといちばい》")[0]), [["人", "ひと"], ["一", "いち"], ["倍", "ばい"]]);
assert.deepEqual(Reading.rubyParts(Reading.tokens("日本一《にっぽんいち》")[0]), [["日", "にっ"], ["本", "ぽん"], ["一", "いち"]]);
assert.deepEqual(Reading.rubyParts(Reading.tokens("日本一《にほんいち》")[0]), [["日", "に"], ["本", "ほん"], ["一", "いち"]]);
assert.deepEqual(Reading.rubyParts(Reading.tokens("着物《きもの》")[0]), [["着", "き"], ["物", "もの"]]);
assert.equal(Reading.spokenText("着物《きもの》"), "きもの");
assert.deepEqual(Reading.rubyParts(Reading.tokens("夜長《よなが》")[0]), [["夜", "よ"], ["長", "なが"]]);
assert.equal(Reading.spokenText("秋《あき》の夜長《よなが》"), "あきのよなが");
assert.deepEqual(Reading.rubyParts(Reading.tokens("山紅葉《やまもみじ》")[0]), [["山", "やま"], ["紅葉", "もみじ"]]);
assert.deepEqual(Reading.rubyParts(Reading.tokens("裾模様《すそもよう》")[0]), [["裾", "すそ"], ["模", "も"], ["様", "よう"]]);
assert.equal(Reading.spokenText("山紅葉《やまもみじ》と裾模様《すそもよう》"), "やまもみじとすそもよう");
assert.equal(Reading.spokenText("富士《ふじ》は日本一《にっぽんいち》の山《やま》。"), "ふじはにっぽんいちのやま。");
assert.deepEqual(Reading.rubyParts(Reading.tokens("〔食べ物｜たべもの〕")[0]), [["食", "た"], ["べ", ""], ["物", "もの"]]);
assert.deepEqual(Reading.rubyParts(Reading.tokens("今日《きょう》")[0]), [["今日", "きょう"]]);
const longSentence = "御釈迦様《おしゃかさま》は極楽《ごくらく》の蓮池《はすいけ》のふちを、独《ひと》{り}でぶらぶら御歩《おある》{きになっていらっしゃいました}。";
const phrases = Reading.phraseParts(longSentence);
const phraseText = part => part.map(({part}) => (part.reading || part.base) + (part.suffix ?? "")).join("");
assert(phrases.length > 1);
assert.equal(phrases.map(phraseText).join(""), Reading.spokenText(longSentence));
assert(phrases[0].some(({part}) => part.mark && part.reading === "おしゃかさま"));
assert.equal(Reading.phraseParts("こんにちは。").length, 1);
assert.equal(Reading.phraseParts(articles[0].paragraphs[0][0]).length, 2);
const samplePhrases = Reading.phraseParts(articles[0].paragraphs[1][0]).map(group =>
  group.map(({part}) => part.base + (part.suffix ?? "")).join(""));
assert.deepEqual(samplePhrases, ["或朝洞穴から", "子供の狐が出ようとしましたが、", "「あっ」と叫んで眼を抑えながら", "母さん狐のところへころげて来ました。"]);
assert(samplePhrases.every(phrase => phrase.length <= 20));
assert(!samplePhrases.some(phrase => /^来ました/u.test(phrase)));
assert(!Reading.phraseParts(articles[0].paragraphs[0][0]).some(group =>
  /^も/u.test(group.map(({part}) => part.base + (part.suffix ?? "")).join(""))));
assert.equal(Reading.restore({version: 1, shortPhrases: true}).shortPhrases, true);
const card = { word: "手袋", reading: "てぶくろ", context: "手袋を買いに", meaning: "手套", article: "手袋を買いに" };
assert(Reading.addWord(restored, card, firstDay));
assert(!Reading.addWord(restored, card, firstDay));
assert(!Reading.addWord(restored, { ...card, reading: "テブクロ" }, firstDay));
assert(!Reading.addWord(restored, { ...card, reading: "ﾃﾌﾞｸﾛ" }, firstDay));
const olderCards = Reading.restore({ version: 1, words: [
  { ...card, reading: "てぶくろ", level: 3, due: "2027-01-08" },
  { ...card, reading: "テブクロ", level: 1, due: "2026-12-10" },
] });
assert.equal(olderCards.words.length, 2);
assert(!Reading.addWord(olderCards, { ...card, reading: "ﾃﾌﾞｸﾛ" }, firstDay));
assert.deepEqual(olderCards.words.map(({ reading, level, due }) => ({ reading, level, due })), [
  { reading: "てぶくろ", level: 3, due: "2027-01-08" },
  { reading: "テブクロ", level: 1, due: "2026-12-10" },
]);
assert(Reading.addWord(restored, { ...card, reading: "べつ" }, firstDay));
restored.words.shift();
assert.equal(Reading.dueWords(restored, firstDay).length, 1);
const beforeInvalidReview = { ...restored.words[0] };
Reading.review(restored.words[0], "unknown", firstDay);
assert.deepEqual(restored.words[0], beforeInvalidReview);
Reading.review(restored.words[0], "again", firstDay);
assert.equal(Reading.dueWords(restored, firstDay).length, 1);
Reading.review(restored.words[0], "good", firstDay);
assert.equal(Reading.dueWords(restored, firstDay).length, 0);
assert.equal(Reading.dueWords(restored, "2026-12-09").length, 1);
console.log("Article rotation, ruby rendering, scoring, and vocabulary review passed.");

const catalogs = ["Resources/translations.json", "Resources/specialty-translations.json"]
  .map(path => JSON.parse(fs.readFileSync(path, "utf8")));
const translations = Object.assign({}, ...catalogs);
for (const article of articles) {
  const source = article.paragraphs.map(group => group.map(Reading.plainText).join(""));
  assert.deepEqual(translations[article.id].source, source, article.id);
  for (const locale of ["zh-Hans", "zh-Hant", "en", "ja"]) {
    const target = translations[article.id][locale];
    assert.equal(target.length, source.length, `${article.id} ${locale}`);
    assert(target.every(paragraph => typeof paragraph === "string" && paragraph.trim()));
  }
}
const locales = JSON.parse(fs.readFileSync("Resources/localizations.json", "utf8"));
for (const strings of Object.values(locales)) {
  assert.deepEqual(Object.keys(strings).sort(), Object.keys(locales.en).sort());
  assert(Object.values(strings).every(value => value.length > 0));
  for (const [key, value] of Object.entries(strings)) {
    assert.deepEqual((value.match(/\{\d+\}/g) ?? []).sort(), (locales.en[key].match(/\{\d+\}/g) ?? []).sort(), key);
  }
}
assert.equal(Reading.monthDays(2026, 11, 1).slice(0, 3).join(), ",2026-12-01,2026-12-02");
assert.equal(Reading.monthDays(2026, 11, 0).slice(0, 3).join(), ",,2026-12-01");
restored.days[firstDay].completed = true;
restored.days["2026-12-09"].completed = true;
assert.equal(Reading.activeStreak(restored, "2026-12-10"), 2);
assert.equal(Reading.activeStreak(Reading.restore(restored), "2026-12-10"), 2);
assert.equal(Reading.preferences(Reading.restore({ version: 1, fontSize: 34 })).fontSize, 34);
console.log("Calendar, four interface locales and translations match the catalog.");

const mozu = articles.find(article => article.id === "gons-fox").paragraphs.flat()
  .find(sentence => sentence.includes("百舌鳥"));
assert(Reading.spokenText(mozu).includes("もずのこえ"));
assert(!Reading.spokenText(mozu).includes("百舌鳥"));
assert.equal(Reading.spokenText("私《わたし》は学校《がっこう》へ本《ほん》を持《も》{って}行《い》{く}。"),
  "わたしはがっこうへほんをもっていく。");
