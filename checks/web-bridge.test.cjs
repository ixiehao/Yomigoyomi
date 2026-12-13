const assert = require("node:assert/strict");
const fs = require("node:fs");

class Element {
  constructor(id = "") {
    this.id = id;
    this.hidden = true;
    this.listeners = {};
    this.attributes = new Map();
    this.childNodes = [];
    this.dataset = {};
    this.style = { setProperty: (name, value) => this.attributes.set(name, value) };
    this.classList = {
      toggle: (name, enabled) => this.attributes.set(name, enabled),
      add: name => this.attributes.set(name, true),
      remove: name => this.attributes.delete(name),
    };
    this.value = "";
    this.textContent = "";
    this.innerHTML = "";
  }
  querySelector() { return this.childNodes[0] ?? null; }
  querySelectorAll() { return this.childNodes; }
  addEventListener(event, action) { this.listeners[event] = action; }
  setAttribute(name, value) { this.attributes.set(name, value); }
  getAttribute(name) { return this.attributes.get(name); }
  removeAttribute(name) { this.attributes.delete(name); }
  click() { this.listeners.click?.({ target: this }); }
  contains(child) { return this.childNodes.includes(child); }
  replaceChildren(...nodes) { this.childNodes = nodes; }
  append(node) { this.childNodes.push(node); }
  focus() {}
  removeEventListener() {}
  showModal() { this.open = true; }
  close() { this.open = false; }
}
const html = fs.readFileSync("Resources/Web/index.html", "utf8");
const elements = Object.fromEntries([...html.matchAll(/ id="([^"]+)"/g)].map(match => [match[1], new Element(match[1])]));
elements["reading-date"].nextElementSibling = new Element();
for (const id of ["article-source", "translation-toggle", "check-in"]) elements[id].append(new Element());
for (const [name, speed] of [["slow", 0.75], ["normal", 1], ["fast", 1.25]]) {
  const button = elements[`speed-${name}`];
  button.dataset.speed = String(speed);
  elements.speed.append(button);
}
const messages = [];
global.window = globalThis;
global.document = {
  getElementById: id => elements[id] ?? null, createElement: tag => new Element(tag),
  body: new Element("body"), documentElement: new Element("html"), querySelectorAll: () => [],
  addEventListener() {},
};
global.addEventListener = () => {};
global.setInterval = () => {};
global.scrollTo = () => {};
global.getSelection = () => null;
global.innerWidth = 1040;
global.innerHeight = 800;
global.webkit = { messageHandlers: { reader: { postMessage: event => messages.push(structuredClone(event)) } } };
const load = path => JSON.parse(fs.readFileSync(`Resources/${path}.json`, "utf8"));
require("../Resources/Web/reading.js");
require("../Resources/Web/translation.js");
require("../Resources/Web/library.js");
require("../Resources/Web/feeds.js");
require("../Resources/Web/songs.js");
require("../Resources/Web/midi-lyrics.js");
require("../Resources/Web/app.js");
assert.equal(messages[0].action, "ready");
const receive = event => Yomigoyomi.receive(event);
const strings = load("localizations");
const articles = load("articles");
const translations = { ...load("translations"), ...load("specialty-translations"), ...load("song-translations") };
receive({ type: "initial", state: { version: 1, translation: true }, articles, translations, locale: "zh-Hans",
  strings: strings["zh-Hans"], nativeToolbar: true, weekStart: 2, version: "0.1.0" });
assert.equal(elements["translation-panel"].hidden, true);
assert.equal(elements["today-page"].hidden, false);
assert(elements["article-title"].innerHTML.includes("<ruby>"));
assert.match(elements["article-body"].innerHTML, /data-paragraph="3"/);
assert.doesNotMatch(elements["article-body"].innerHTML, /reading-note/);
assert.equal(document.body.attributes.get("native-toolbar"), true);
assert.equal(elements["check-in"].hidden, false);
assert.equal(elements["check-in-feedback"].innerHTML, "");
elements["font-larger"].click();
assert.equal(document.documentElement.attributes.get("--reader-size"), "28px");
assert.equal(messages.at(-1).state.fontSize, 28);
elements["font-smaller"].click();
assert.equal(messages.at(-1).state.fontSize, 26);
assert.equal(elements["speed-normal"].attributes.get("aria-checked"), "true");
elements["speed-slow"].click();
assert.deepEqual(messages.slice(-2).map(message => message.action), ["save", "setSpeed"]);
assert.equal(messages.at(-2).state.speed, 0.75);
assert.equal(messages.at(-1).speed, 0.75);
elements["speed-slow"].listeners.keydown({ key: "ArrowLeft", preventDefault() {} });
assert.equal(elements["speed-fast"].attributes.get("aria-checked"), "true");
assert.equal(elements["speed-fast"].tabIndex, 0);
assert.equal(elements["speed-slow"].tabIndex, -1);
elements["translation-toggle"].click();
assert.equal(elements["translation-panel"].hidden, false);
assert.equal(elements["translation-panel"].lang, "zh-Hans");
receive({ type: "locale", locale: "en", strings: strings.en });
assert.equal(elements["translation-panel"].lang, "en");
assert.equal(elements["play-label"].textContent, "Read aloud");
const day = Reading.dayKey();
assert.equal(messages.findLast(message => message.action === "save").state.days[day].scorePercent, null);
const todayArticle = messages.findLast(message => message.action === "save").state.days[day].articleId;
elements["rating-slider"].value = "0";
elements["rating-slider"].listeners.input({ target: elements["rating-slider"] });
assert.equal(elements["rating-value"].textContent, "0%");
assert.equal(messages.findLast(message => message.action === "save").state.days[day].scorePercent, null);
elements["rating-save"].click();
assert.equal(messages.findLast(message => message.action === "save").state.days[day].scorePercent, 0);
assert.equal(elements["rating-status"].textContent, "Saved 0%");
elements["check-in"].click();
assert.match(elements["check-in-feedback"].innerHTML, /1-day streak/);
assert(elements["check-in-feedback"].innerHTML.includes(strings.en.checkInFirstDay));
receive({ type: "locale", locale: "zh-Hans", strings: strings["zh-Hans"] });
assert.match(elements["check-in-feedback"].innerHTML, /连续打卡 1 天/);
receive({ type: "locale", locale: "en", strings: strings.en });
elements["check-in"].click();
assert.equal(elements["check-in-feedback"].innerHTML, "");
elements["check-in"].click();
receive({ type: "command", name: "calendar" });
assert.equal(elements["today-page"].hidden, true);
assert.equal(elements["calendar-page"].hidden, false);
assert.match(elements["calendar-meta"].textContent, /1 check-in/);
assert.match(elements["calendar-detail"].innerHTML, /Saved 0%/);
assert.equal(elements["translation-panel"].hidden, true);
elements["calendar-detail"].listeners.click({
  target: { closest: () => ({ dataset: { openCalendar: todayArticle } }) },
});
assert.deepEqual(messages.findLast(message => message.action === "viewChanged"), {
  action: "viewChanged", view: "preview", previewOrigin: "calendar",
});
assert.equal(elements["back-library"].textContent, strings.en.backCalendar);
assert.equal(elements["back-library"].hidden, false);
assert.equal(elements["check-in"].hidden, true);
assert.equal(elements["check-in-feedback"].innerHTML, "");
assert.equal(elements["rating-section"].hidden, true);
elements["back-library"].click();
assert.equal(elements["calendar-page"].hidden, false);
assert.match(elements["calendar-detail"].innerHTML, /Saved 0%/);
receive({ type: "command", name: "library" });
assert(elements["library-list"].innerHTML.includes("tech-regenerative-braking"));
assert(!elements["library-list"].innerHTML.includes("tech-suzuki-osamu"));
elements["library-list"].listeners.click({
  target: { closest: () => ({ dataset: { article: todayArticle } }) },
});
assert.deepEqual(messages.findLast(message => message.action === "viewChanged"), {
  action: "viewChanged", view: "preview", previewOrigin: "library",
});
assert.equal(elements["back-library"].textContent, strings.en.backLibrary);
elements["back-library"].click();
assert.equal(elements["library-page"].hidden, false);
receive({ type: "command", name: "settings" });
receive({ type: "command", name: "fontLarger" });
assert.equal(elements["settings-size"].value, "28");
const newRelease = { key: "updateAvailable", version: "v0.2.0", url: "https://github.com/ixiehao/Yomigoyomi/releases/tag/v0.2.0" };
receive({ type: "update", status: null, release: newRelease, showBanner: true });
assert.equal(elements["update-banner"].hidden, false);
assert.equal(elements["update-banner-message"].textContent, "Version v0.2.0 is available");
elements["check-updates"].click();
assert.deepEqual(messages.at(-1), { action: "checkUpdates" });
assert.equal(elements["check-updates"].disabled, true);
receive({ type: "update", status: { key: "updateOffline" }, release: newRelease, showBanner: true });
assert.equal(elements["update-version"].textContent, strings.en.updateOffline);
assert.equal(elements["update-link"].href, newRelease.url);
assert.equal(elements["check-updates"].disabled, false);
elements["update-banner-dismiss"].click();
assert.deepEqual(messages.at(-1), { action: "dismissUpdate", version: newRelease.version });
receive({ type: "update", status: { key: "updateOffline" }, release: newRelease, showBanner: false });
assert.equal(elements["update-banner"].hidden, true);
assert.equal(elements["update-link"].hidden, false);
const preferences = messages.findLast(message => message.action === "save").state;
assert.equal(preferences.translation, true);
assert.equal(preferences.fontSize, 28);
console.log("Packaged web bridge: navigation, locale, translation, reading rate, percentage, check-in, specialty shelf, and settings passed.");

receive({ type: "command", name: "library" });
elements["library-list"].listeners.click({
  target: { closest: () => ({ dataset: { article: "gons-fox" } }) },
});
elements.play.click();
let request = messages.findLast(message => message.action === "play");
assert.equal(request.source, "article");
assert(request.items.some(sentence => sentence.includes("もずのこえ")));
assert(!request.items.some(sentence => sentence.includes("百舌鳥")));
elements["short-phrases"].click();
assert.equal(elements["short-phrases"].attributes.get("aria-checked"), "true");
assert.equal(messages.findLast(message => message.action === "save").state.shortPhrases, true);
assert.match(elements["article-body"].innerHTML, /class="speech-chunk"/);
elements["short-phrases"].click();
assert.equal(elements["short-phrases"].attributes.get("aria-checked"), "false");

const sentence = { dataset: { paragraph: "0", line: "1" } };
const word = new Element();
word.dataset = { word: "百舌鳥", reading: "もず", part: "0" };
elements["article-body"].listeners.contextmenu({
  target: { closest: selector => selector === ".word" ? word : sentence },
  preventDefault() {}, clientX: 250, clientY: 350,
});
elements["word-speak"].click();
request = messages.findLast(message => message.action === "play");
assert.equal(request.source, "word");
assert.deepEqual(request.items, ["もず"]);
console.log("Article and context-menu speech both honor the verified reading of 百舌鳥.");

receive({ type: "command", name: "library" });
elements["library-list"].listeners.click({
  target: { closest: () => ({ dataset: { edit: "tech-regenerative-braking" } }) },
});
assert.equal(elements["editor-category"].value, "automotive");
elements["editor-category"].value = "mechanical";
elements["article-editor-form"].listeners.submit({ preventDefault() {} });
const edit = messages.findLast(message => message.action === "saveArticle");
assert.equal(edit.libraryCategory, "mechanical");
assert.equal(edit.bodyChanged, false);
receive({ type: "articles", edit: true, articles: articles.map(item =>
  item.id === edit.id ? { ...item, libraryCategory: edit.libraryCategory } : item),
});
const sidebar = elements["library-categories"];
sidebar.onclick({ target: { closest: () => ({ dataset: { libraryCategory: "mechanical" } }) } });
assert.match(elements["library-list"].innerHTML, /data-article="tech-regenerative-braking"/);
elements["library-list"].listeners.click({
  target: { closest: () => ({ dataset: { article: edit.id } }) },
});
assert.equal(elements.category.textContent, strings.en.mechanical);
console.log("Edited library categories remain consistent in the filter and reading heading.");

const imported = { id: "qa-test-import", title: "練習《れんしゅう》", category: "import", paragraphs: [["本《ほん》を読《よ》{む}。"]] };
const beforeImport = messages.length;
receive({ type: "articles", articles: [...articles, imported], added: 1, latest: imported.id });
assert(!messages.slice(beforeImport).some(message => message.action === "translate"));
const translationPanel = elements["translation-panel"];
const clickTranslationAction = () => translationPanel.childNodes[1].childNodes[1].click();
clickTranslationAction();
const english = messages.at(-1);
assert.equal(english.action, "translate");
assert.equal(english.allowLocal, true);
assert.equal(english.locale, "en");
assert.deepEqual(english.paragraphs, ["本を読む。"]);
const beforeLocale = messages.length;
receive({ type: "locale", locale: "zh-Hant", strings: strings["zh-Hant"] });
assert(messages.slice(beforeLocale).some(message => message.action === "cancelTranslation"));
assert(!messages.slice(beforeLocale).some(message => message.action === "translate"));
clickTranslationAction();
const unconfigured = messages.at(-1);
receive({ type: "translation", requestID: unconfigured.requestID, status: "downloading" });
assert.match(translationPanel.childNodes[1].childNodes[0].textContent, /下載/);
receive({ type: "translation", requestID: unconfigured.requestID, status: "downloadFailed" });
assert.match(translationPanel.childNodes[1].childNodes[0].textContent, /下載失敗/);
clickTranslationAction();
const traditional = messages.at(-1);
assert.notEqual(traditional.requestID, english.requestID);
assert.equal(traditional.locale, "zh-Hant");
const loading = translationPanel.childNodes[1];
receive({ type: "translation", requestID: english.requestID, status: "success", paragraphs: ["Read a book."] });
assert.equal(translationPanel.childNodes[1], loading);
receive({ type: "translation", requestID: traditional.requestID, status: "success", paragraphs: ["讀一本書。"] });
assert.deepEqual(translationPanel.childNodes[1].childNodes.map(node => node.textContent), ["讀一本書。"]);
assert.equal(translationPanel.lang, "zh-Hant");
assert.match(translationPanel.childNodes[2].textContent, /機器譯文/);
elements["translation-toggle"].click();
assert.equal(translationPanel.hidden, true);
console.log("Imported translation follows the interface locale and ignores stale replies.");

elements["import-monthly"].click();
assert.equal(messages.at(-1).action, "importMonthly");
const monthly = JSON.parse(fs.readFileSync("library/Yomigoyomi-Library-2026-12.json", "utf8")).articles.at(-1);
const beforeMonthly = messages.length;
receive({ type: "articles", articles: [...articles, monthly], added: 1, latest: monthly.id });
elements["translation-toggle"].click();
assert.deepEqual(translationPanel.childNodes[1].childNodes.map(node => node.textContent), monthly.passageTranslation["zh-Hant"]);
assert(!messages.slice(beforeMonthly).some(message => message.action === "translate"));
elements["translation-toggle"].click();


const quote = { ...imported, id: "suzuki-quote-01", facsimilePage: 1, paragraphs: [] };
receive({ type: "articles", articles: [...articles, quote], added: 1, latest: quote.id });
assert.equal(elements["reading-tools"].hidden, true);
assert.equal(messages.filter(message => message.action === "suzukiPage").length, 0);
receive({ type: "articles", articles: [...articles, { ...quote, paragraphs: imported.paragraphs }], pdfBatch: true });
assert.equal(elements["reading-tools"].hidden, false);
assert.match(elements["article-body"].innerHTML, /<rt>ほん<\/rt>/);
assert.equal(messages.filter(message => message.action === "suzukiPage").length, 0);
assert.equal(elements["suzuki-original"], undefined);
const titleWord = new Element();
titleWord.dataset = { word: "練習", reading: "れんしゅう", part: "0" };
elements["article-title"].listeners.contextmenu({
  target: { closest: selector => selector === ".word" ? titleWord : null },
  preventDefault() {}, clientX: 20, clientY: 20,
});
assert.equal(elements["word-menu"].hidden, false);
elements["word-edit"].click();
elements["ruby-input"].value = "れんしゅう";
elements["ruby-editor-form"].listeners.submit({ preventDefault() {} });
assert.deepEqual(messages.at(-1), { action: "revise", id: quote.id, title: "〔練習｜れんしゅう〕" });
elements["settings-shortcut"].click();
assert.equal(elements["settings-page"].hidden, false);
assert.equal(elements["settings-size"].value, "28");
console.log("PDF text becomes readable without opening the original. Font controls and Settings share the saved preference.");

receive({ type: "command", name: "library" });
elements["new-category"].click();
elements["category-name"].value = "旅行";
elements["category-editor-form"].listeners.submit({ preventDefault() {} });
assert.deepEqual(messages.at(-1), { action: "saveCategory", id: "", name: "旅行" });
const categoryID = "category-00000000000000000000000000000001";
const categorized = { ...imported, libraryCategory: categoryID };
receive({ type: "articles", articles: [...articles, categorized], categoryEdited: true,
  categoryChanges: [{ id: categoryID, name: "旅行", hidden: 0 }] });
assert.match(elements["library-categories"].innerHTML, /旅行/);
elements["library-categories"].onclick({ target: { closest: () => ({ dataset: { editCategory: categoryID } }) } });
assert.equal(elements["category-name"].value, "旅行");
elements["category-delete"].click();
assert.deepEqual(messages.at(-1), { action: "deleteCategory", id: categoryID });
receive({ type: "articles", articles: [...articles, categorized], categoryEdited: true,
  categoryChanges: [{ id: categoryID, name: "", hidden: 1 }] });
assert.equal(ReaderLibrary.getCategory(categorized), "import");
assert.doesNotMatch(elements["library-categories"].innerHTML, /旅行/);

receive({ type: "articles", articles: [...articles, { ...quote, title: "鈴木修語録", paragraphs: imported.paragraphs }], pdfBatch: true });
elements["library-categories"].onclick({ target: { closest: () => ({ dataset: { libraryCategory: "" } }) } });
elements["library-query"].value = "铃木修语录";
elements["library-query"].listeners.input({ target: elements["library-query"] });
elements["library-select"].click();
elements["batch-select-all"].click();
elements["batch-category"].value = "news";
elements["batch-category"].listeners.change();
elements["batch-move"].click();
assert.deepEqual(messages.at(-1), { action: "moveArticles", category: "news", ids: [quote.id] });

elements["open-feeds"].click();
assert.equal(messages.at(-1).action, "listFeeds");
assert.match(elements["feed-recommended"].innerHTML, /NHK NEWS/);
assert.match(elements["feed-recommended"].innerHTML, /ITmedia NEWS/);
assert.match(elements["feed-recommended"].innerHTML, /GIGAZINE/);
elements["feed-recommended"].listeners.click({
  target: { closest: () => ({ dataset: { feedPreset: "0" } }) },
});
const nhk = "https://news.web.nhk/n-data/conf/na/rss/cat0.xml";
assert.deepEqual(messages.at(-1), { action: "addFeed", url: nhk });
receive({ type: "feeds", feeds: [{ url: nhk, title: "NHK NEWS" }] });
assert.match(elements["feed-recommended"].innerHTML, /data-feed-preset="0" disabled/);
const url = "https://example.invalid/feed";
receive({ type: "feedEntries", url, entries: [{ id: "rss-123", title: "日本語ニュース", link: "https://example.invalid/topic" }] });
receive({ type: "feeds", feeds: [{ url, title: "Example" }] });
assert.match(elements["feed-entries"].innerHTML, /日本語ニュース/);
elements["feed-entries"].listeners.click({ target: { closest: () => ({ dataset: { feedEntry: "rss-123" } }) } });
assert.deepEqual(messages.at(-1), { action: "importFeedEntry", url, id: "rss-123" });

receive({ type: "command", name: "today" });
for (const [length, key] of [[2, "checkInKeepGoing"], [7, "checkInWeek"], [30, "checkInMonth"]]) {
  const days = Object.fromEntries(Array.from({ length: length - 1 }, (_, index) => [
    Reading.shiftedDay(day, -index - 1), { articleId: todayArticle, completed: true },
  ]));
  // A gap before the streak excludes earlier check-ins.
  days[Reading.shiftedDay(day, -length - 1)] = { articleId: todayArticle, completed: true };
  receive({ type: "initial", state: { version: 1, days }, articles, locale: "en", strings: strings.en });
  assert.equal(elements["check-in-feedback"].innerHTML, "");
  elements["check-in"].click();
  assert(elements["check-in-feedback"].innerHTML.includes(`${length}-day streak`));
  assert(elements["check-in-feedback"].innerHTML.includes(strings.en[key]));
}
receive({ type: "command", name: "settings" });
receive({ type: "voicevoxInstall", status: "downloading", percent: 23 });
receive({ type: "voices", voices: [], voicevoxReady: false, voicevoxInstalled: false });
assert(elements["voicevox-status"].textContent.includes("23"));
assert.equal(elements["voicevox-cancel-install"].hidden, false);
receive({ type: "voicevoxInstall", status: "cancelled" });
receive({ type: "voices", voicevoxReady: true, voicevoxInstalled: true,
  voices: [{ id: "voicevox:2", name: "テスト", quality: "voiceVoxQuality" }] });
assert.equal(elements["voicevox-status"].textContent, strings.en.voiceVoxChoose);
assert.equal(elements["voicevox-install"].hidden, true);
assert.equal(elements["voicevox-connect"].textContent, strings.en.voiceVoxConnected);
assert.equal(elements["voicevox-connect"].disabled, true);
receive({ type: "voices", voicevoxReady: false, voicevoxInstalled: true, voices: [] });
assert.equal(elements["voicevox-connect"].textContent, strings.en.voiceVoxConnect);
assert.equal(elements["voicevox-connect"].disabled, false);
console.log("Check-in milestones, undo, localization, and VOICEVOX status refresh passed.");

const firstSong = load("songs")[0];
receive({ type: "command", name: "today" });
receive({ type: "initial", articles: [firstSong], locale: "zh-Hans", strings: strings["zh-Hans"],
  translations, state: { version: 1, days: { [day]: { articleId: firstSong.id, completed: false } } } });
assert.equal(elements["play-label"].textContent, "演唱");
assert.equal(elements["follow-label"].textContent, "逐句跟唱");
assert.equal(elements["song-listen"].hidden, false);
assert.equal(elements["song-controls"].hidden, false);
assert.equal(elements["score-controls"].hidden, true);
const beforeSongTranslation = messages.length;
elements["translation-toggle"].click();
const panel = elements["translation-panel"];
for (const locale of ["zh-Hans", "zh-Hant", "en", "ja"]) {
  receive({ type: "locale", locale, strings: strings[locale] });
  assert.equal(panel.hidden, false);
  assert.equal(panel.lang, locale);
  assert.deepEqual(panel.childNodes[1].childNodes.map(child => child.textContent), translations[firstSong.id][locale]);
}
assert(!messages.slice(beforeSongTranslation).some(message => message.action === "translate"));
receive({ type: "locale", locale: "zh-Hans", strings: strings["zh-Hans"] });
elements["translation-toggle"].click();
const singerSelect = elements["song-voice"];
assert.equal(singerSelect.disabled, true);
const singers = [{ id: "3002", name: "四国めたん · ノーマル" }, { id: "3003", name: "ずんだもん · ノーマル" }];
receive({ type: "voices", singers, voices: [], voicevoxReady: true });
assert.equal(singerSelect.disabled, false);
assert(singerSelect.innerHTML.includes(singers[1].name));
singerSelect.value = "3003";
singerSelect.listeners.change({ target: singerSelect });
assert.equal(messages.at(-1).state.singerStyle, "3003");
const beforeSinging = messages.length;
elements.play.click();
const singRequest = messages.at(-1);
assert.equal(singRequest.action, "sing");
assert.equal(singRequest.id, firstSong.id);
assert.equal(singRequest.follow, false);
assert.equal(singRequest.singerStyle, "3003");
assert(!messages.slice(beforeSinging).some(message => message.action === "play"));
assert.equal(elements["play-label"].textContent, "取消演唱");
receive({ type: "singing", request: singRequest.request, stage: "playing", index: 0, singer: "四国めたん" });
assert.equal(elements["play-label"].textContent, strings["zh-Hans"].pause);
elements.play.click();
assert.equal(messages.at(-1).action, "pause");
receive({ type: "singing", request: singRequest.request, stage: "paused", index: 0 });
elements.play.click();
assert.equal(messages.at(-1).action, "resume");
singerSelect.value = "3002";
singerSelect.listeners.change({ target: singerSelect });
assert.equal(messages.at(-2).action, "stop");
receive({ type: "singing", request: singRequest.request, stage: "playing", index: 1 });
assert.equal(elements["play-label"].textContent, "演唱");
elements.follow.click();
assert.equal(messages.at(-1).action, "sing");
assert.equal(messages.at(-1).follow, true);
assert.equal(messages.at(-1).singerStyle, "3002");
receive({ type: "voices", singers: [], voices: [], voicevoxReady: false });
assert.equal(singerSelect.disabled, true);
receive({ type: "voices", singers, voices: [], voicevoxReady: true });
assert.equal(singerSelect.value, "3002");
console.log("Song controls route to pitched singing, pause and resume, and discard stale playback events.");

const localLyrics = { ...firstSong, id: "import-local-song", category: "import", libraryCategory: "songs" };
delete localLyrics.song;
receive({ type: "initial", articles: [localLyrics], translations,
  state: { version: 1, days: { [day]: { articleId: localLyrics.id, completed: false } } } });
assert.equal(elements["score-controls"].hidden, false);
assert.equal(elements["song-controls"].hidden, true);
elements["import-song-score"].click();
assert.deepEqual(messages.at(-1), { action: "importSongScore", id: localLyrics.id });
elements["translation-toggle"].click();
clickTranslationAction();
const localTranslation = messages.at(-1);
assert.equal(localTranslation.lyrics, true);
assert.deepEqual(localTranslation.paragraphs, localLyrics.paragraphs.flat().map(Reading.plainText));
receive({ type: "translation", status: "success", requestID: localTranslation.requestID,
  paragraphs: localTranslation.paragraphs.map((_, index) => `译文 ${index + 1}`) });
assert.equal(panel.childNodes[1].childNodes[0].textContent.split("\n").length, localLyrics.paragraphs[0].length);
const importedScore = { bpm: 120, phrases: [[[60, 1]], [[62, 1]]], vocals: [["あ", "お"]] };
receive({ type: "articles", scoreImported: localLyrics.id, articles: [{ ...localLyrics, importedScore }] });
assert.equal(elements["song-controls"].hidden, false);
assert.equal(elements["score-button-label"].textContent, strings["zh-Hans"].scoreReplace);
elements.play.click();
assert.equal(messages.at(-1).action, "sing");
assert.equal(messages.at(-1).id, localLyrics.id);
receive({ type: "singing", request: messages.at(-1).request, stage: "playing", index: 1, singer: "四国めたん" });
assert.match(elements["song-status"].textContent, /第 2 \/ 2 段/);

const alignedLyrics = { ...localLyrics, importedScore, paragraphs: [["あ", "お"]], scoreLyricLines: ["あ", "お"],
  scoreLicense: { name: "CC0 1.0", url: "https://example.org/license", scope: "scoreEditionLicense" } };
const lyricLines = Array.from({ length: 2 }, () => new Element());
for (const line of lyricLines) line.getBoundingClientRect = () => ({ top: 100, bottom: 140 });
elements["article-body"].childNodes = lyricLines;
receive({ type: "articles", articles: [alignedLyrics] });
assert.equal(elements["score-license"].hidden, false);
assert.equal(elements["score-license"].href, alignedLyrics.scoreLicense.url);
assert.match(elements["score-license"].textContent, /CC0 1.0/u);
elements.follow.click();
receive({ type: "singing", request: messages.at(-1).request, stage: "follow", index: 1 });
assert.equal(lyricLines[1].attributes.get("song-your-turn"), true);
elements["article-body"].childNodes = [];
console.log("Preview songs retain offline translations where available. Imported lyrics highlight only when they align with the attached score.");

const clickLyric = (index, action) => {
  const row = new Element();
  row.dataset.lyricIndex = String(index);
  const button = new Element();
  button.dataset.lyricAction = action;
  button.closest = () => row;
  elements["article-body"].listeners.click({ target: { closest: () => button } });
};
assert.match(elements["article-body"].innerHTML, /data-lyric-index="1"/u);
clickLyric(1, "play");
const lineSinging = messages.at(-1);
assert.equal(lineSinging.action, "sing");
assert.equal(lineSinging.line, 1);
assert.equal(lineSinging.follow, false);
receive({ type: "singing", request: lineSinging.request, stage: "playing", index: 1 });
clickLyric(1, "pause");
assert.equal(messages.at(-1).action, "pause");
receive({ type: "singing", request: lineSinging.request, stage: "paused", index: 1 });
clickLyric(1, "play");
assert.equal(messages.at(-1).action, "resume");
receive({ type: "singing", request: lineSinging.request, stage: "idle", index: -1 });
clickLyric(1, "play");
assert.equal(messages.at(-1).line, 1);
assert.notEqual(messages.at(-1).request, lineSinging.request);
receive({ type: "singing", request: messages.at(-1).request, stage: "idle", error: "songEngineRequired" });
assert.equal(messages.at(-1).source, "lyricLine");
assert.deepEqual(messages.at(-1).items, ["お"]);

const localGurenge = { ...localLyrics, title: "〔红蓮华｜ぐれんげ〕" };
receive({ type: "initial", articles: [localGurenge, firstSong], translations, locale: "zh-Hans", strings: strings["zh-Hans"],
  state: { version: 1, days: { [day]: { articleId: localGurenge.id, completed: false } } } });
elements["find-song-score"].click();
assert.equal(elements["score-query"].value, "红蓮华");
assert.doesNotMatch(elements["score-results"].innerHTML, /yamahamusicdata|sheetmusic\.jp/u);
assert.match(elements["score-results"].innerHTML, /musescore\.com/u);
elements["score-query"].value = "さくらさくら";
elements["score-query-form"].listeners.submit({ preventDefault() {} });
assert.match(elements["score-results"].innerHTML, /data-use-score="song-sakura"/u);
elements["score-results"].listeners.click({ target: { closest: () => ({ dataset: { useScore: firstSong.id } }) } });
assert.deepEqual(messages.at(-1), { action: "useBundledScore", id: localGurenge.id, source: firstSong.id });
elements["score-link"].value = "https://example.invalid/score.musicxml";
elements["score-link-form"].listeners.submit({ preventDefault() {} });
assert.deepEqual(messages.at(-1), { action: "downloadSongScore", id: localGurenge.id, url: "https://example.invalid/score.musicxml" });
receive({ type: "scoreError", id: localGurenge.id, key: "scoreDownloadFailed" });
assert.equal(elements["score-link-import"].disabled, false);
assert.equal(elements["score-search-status"].textContent, strings["zh-Hans"].scoreDownloadFailed);
elements["score-search-close"].click();
elements["score-search"].listeners.close();
console.log("Score search recognizes the imported title and routes offline scores and direct links to the correct song.");

receive({ type: "scoreScan", id: localGurenge.id, running: true });
assert.equal(elements["import-song-score"].disabled, true);
assert.equal(elements["score-help"].textContent, strings["zh-Hans"].scoreScanning);
receive({ type: "articles", articles: [{ ...localGurenge, scoreMIDI: "TVRoZA==" }, firstSong],
  scoreImported: localGurenge.id, scoreAccompaniment: true });
receive({ type: "scoreScan", id: localGurenge.id, running: false });
assert.equal(elements["listen-score-accompaniment"].hidden, false);
assert.equal(elements["song-controls"].hidden, true);
elements["listen-score-accompaniment"].click();
const scoreRequest = messages.at(-1);
assert.equal(scoreRequest.action, "midiOpenScore");
assert.equal(scoreRequest.id, localGurenge.id);
receive({ type: "midiReady", request: scoreRequest.request, title: "红蓮华", duration: 4, lines: [] });
assert.equal(elements["midi-status"].textContent, strings["zh-Hans"].scoreNoSync);
elements["midi-close"].click();

const timedSong = { ...localGurenge, paragraphs: [["そら", "くも"]], scoreMIDI: "TVRoZA==",
  scoreTiming: { times: [1, 4], lyrics: ["そら", "くも"] } };
receive({ type: "articles", articles: [timedSong, firstSong] });
clickLyric(0, "play");
const inlineMIDI = messages.at(-1);
assert.equal(inlineMIDI.action, "midiOpenScore");
assert.equal(elements["midi-practice"].open, false);
receive({ type: "midiReady", request: inlineMIDI.request, duration: 9, lyricCount: 2,
  lines: [{ text: "そら", seconds: 1 }, { text: "くも", seconds: 4 }] });
assert.deepEqual(messages.at(-1), { action: "midiPlayLine", request: inlineMIDI.request, seconds: 1, until: 4 });
receive({ type: "midiProgress", request: inlineMIDI.request, position: 1.4, playing: true });
clickLyric(0, "pause");
assert.equal(messages.at(-1).action, "midiPause");
receive({ type: "midiProgress", request: inlineMIDI.request, position: 1.5, playing: false });
clickLyric(0, "play");
assert.deepEqual(messages.at(-1), { action: "midiPlayLine", request: inlineMIDI.request, until: 4 });
receive({ type: "midiProgress", request: inlineMIDI.request, position: 4, playing: false });
assert.equal(messages.at(-1).action, "midiClose");
console.log("Lyric row controls play, pause, resume, and replay a single vocal or timed accompaniment line.");

elements["import-numbered-score"].click();
assert.deepEqual(messages.at(-1), { action: "importNumberedScore", id: localGurenge.id });
const numberedSong = { ...localGurenge, scoreMIDI: "TVRoZA==",
  scoreNumbered: { pages: 3, measures: 8, key: 67, tempo: 135, beats: 4, denominator: 4 } };
receive({ type: "articles", articles: [numberedSong, firstSong], scoreImported: numberedSong.id, scoreAccompaniment: true });
assert.match(elements["score-numbered-analysis"].textContent, /3 页.*8 小节.*1=G.*135 BPM.*4\/4/u);
elements["align-score-lyrics"].click();
const alignment = messages.at(-1);
assert.equal(alignment.action, "midiOpenScore");
assert.equal(alignment.align, true);
receive({ type: "midiReady", request: alignment.request, title: "練習", duration: 10, score: true, editing: true,
  lines: [{ seconds: 1, text: "空" }, { seconds: 4, text: "雲" }], lyricCount: 2 });
assert.equal(elements["midi-save-alignment"].hidden, false);
elements["midi-lines"].listeners.change({ target: { dataset: { alignmentLine: "1" }, valueAsNumber: 4.25 } });
elements["midi-save-alignment"].click();
assert.deepEqual(messages.at(-1), { action: "midiSaveAlignment", request: alignment.request, times: [1, 4.25] });
receive({ type: "midiAlignmentSaved", request: alignment.request });
assert.equal(elements["midi-practice"].open, false);
receive({ type: "articles", articles: [{ ...numberedSong, scoreTiming: { times: [1, 4.25], lyrics: ["空", "雲"] } }, firstSong],
  scoreTimingSaved: numberedSong.id });
assert.equal(elements["listen-score-accompaniment"].textContent, strings["zh-Hans"].songFollow);
elements["listen-score-accompaniment"].click();
const numberedFollow = messages.at(-1);
receive({ type: "midiReady", request: numberedFollow.request, title: "練習", duration: 10, score: true,
  lines: [{ seconds: 1, text: "空" }, { seconds: 4.25, text: "雲" }], lyricCount: 2 });
assert.equal(elements["midi-by-line"].checked, true);
elements["midi-play"].click();
assert.deepEqual(messages.at(-2), { action: "midiSeek", request: numberedFollow.request, seconds: 1 });
assert.deepEqual(messages.at(-1), { action: "midiToggle", request: numberedFollow.request, until: 4.25 });
elements["midi-close"].click();
console.log("Numbered score import, lyric timing edits, and the follow-along pause use the native bridge.");

const rainArticle = { ...imported, id: "import-rain", paragraphs: [["雨《あめ》が降る。"]], vocabulary: {} };
receive({ type: "initial", articles: [rainArticle], locale: "zh-Hans", strings: strings["zh-Hans"],
  state: { version: 1, days: { [day]: { articleId: rainArticle.id, completed: false } } } });
receive({ type: "command", name: "settings" });
const selectedVoice = "voicevox:23";
elements["settings-voice"].value = selectedVoice;
elements["settings-voice"].listeners.change({ target: elements["settings-voice"] });
receive({ type: "command", name: "today" });
const rt = { nodeType: 3, parentElement: { closest: () => true } };
global.getSelection = () => ({
  rangeCount: 1, isCollapsed: false, anchorNode: rt, focusNode: rt, getRangeAt: () => ({ startContainer: rt, endContainer: rt }),
});
const rainToken = { dataset: { word: "雨", reading: "あめ", part: "0" }, classList: { add() {}, remove() {} } };
const rainSentence = { dataset: { paragraph: "0", line: "0" }, contains: () => true };
const rightClick = () => elements["article-body"].listeners.contextmenu({
  target: { closest: selector => selector === ".word" ? rainToken : rainSentence },
  preventDefault() {}, clientX: 10, clientY: 20,
});
rightClick();
const wordRequest = messages.findLast(event => event.action === "translateWord");
assert.deepEqual(wordRequest.paragraphs, ["雨"]);
assert.equal(wordRequest.reading, "あめ");
assert.equal(wordRequest.allowLocal, false);
assert.equal(elements["word-edit"].disabled, false);
receive({ type: "wordTranslation", requestID: wordRequest.requestID, status: "success", paragraphs: ["雨；雨天"] });
assert.match(elements["word-translation"].textContent, /雨；雨天/u);
elements["word-copy"].click();
assert.deepEqual(messages.at(-1), { action: "copyText", text: "雨" });
rightClick();
elements["word-speak"].click();
assert.equal(messages.at(-1).voice, selectedVoice);
assert.deepEqual(messages.at(-1).items, ["あめ"]);
rightClick();
elements["word-add"].click();
receive({ type: "command", name: "words" });
const clickReview = review => elements["review-area"].listeners.click({ target: { closest: () => ({ dataset: { review } }) } });
assert.match(elements["review-area"].innerHTML, /class="review-word"[^]*data-review="say"/);
assert.doesNotMatch(elements["review-area"].innerHTML, /data-review="say-context"/);
clickReview("say");
assert.equal(messages.at(-1).voice, selectedVoice);
assert.deepEqual(messages.at(-1).items, ["あめ"]);
clickReview("reveal");
assert.match(elements["review-area"].innerHTML, /class="review-context"[^]*data-review="say-context"/);
clickReview("say-context");
assert.equal(messages.at(-1).voice, selectedVoice);
assert.deepEqual(messages.at(-1).items, [Reading.spokenText(rainArticle.paragraphs[0][0])]);
elements["saved-words"].listeners.click({ target: { closest: () => ({ dataset: { say: "0" } }) } });
assert.equal(messages.at(-1).voice, selectedVoice);
const reportedWords = [["不思議", "ふしぎ"], ["陰", "かげ"], ["穴", "あな"], ["百舌鳥", "もず"]];
receive({ type: "initial", articles: [rainArticle], locale: "zh-Hans", strings: strings["zh-Hans"],
  state: { version: 1, voice: selectedVoice, words: reportedWords.map(([word, reading]) =>
    ({ word, reading, context: "", meaning: "", article: "", due: day, level: -1 })) } });
for (const [index, [, reading]] of reportedWords.entries()) {
  elements["saved-words"].listeners.click({ target: { closest: () => ({ dataset: { say: String(index) } }) } });
  assert.deepEqual(messages.at(-1).items, [reading]);
  assert.equal(messages.at(-1).source, "word");
  assert.equal(messages.at(-1).voice, selectedVoice);
}
global.getSelection = () => null;
console.log("Ruby text is excluded from word selection. Vocabulary words and review examples use the chosen voice.");

const nav = html.match(/<nav [\s\S]*?<\/nav>/u)[0];
assert.deepEqual([...nav.matchAll(/id="([\w-]+)"/gu)].map(match => match[1])
  .filter(id => id.endsWith("-tab")), ["today-tab", "library-tab", "lyrics-tab", "calendar-tab", "words-tab"]);
receive({ type: "command", name: "today" });
receive({ type: "initial", articles: [firstSong, rainArticle, localGurenge], translations, locale: "zh-Hans",
  strings: strings["zh-Hans"], state: { version: 1 } });
assert.equal(messages.findLast(event => event.action === "save").state.days[day].articleId, rainArticle.id);
elements["library-tab"].click();
elements["library-query"].value = "";
elements["library-query"].listeners.input({ target: elements["library-query"] });
elements["library-categories"].onclick({ target: { closest: selector =>
  selector === "[data-library-category]" ? { dataset: { libraryCategory: "" } } : null } });
assert.match(elements["library-list"].innerHTML, /data-article="import-rain"/u);
assert.doesNotMatch(elements["library-list"].innerHTML, /song-sakura|import-local-song/u);
assert.doesNotMatch(elements["library-categories"].innerHTML, /data-library-category="songs"/u);
elements["lyrics-tab"].click();
assert.equal(elements["lyrics-page"].hidden, false);
assert.match(elements["lyrics-list"].innerHTML, /song-sakura/u);
assert.match(elements["lyrics-list"].innerHTML, /import-local-song/u);
elements["lyrics-query"].value = "红莲华";
elements["lyrics-query"].listeners.input({ target: elements["lyrics-query"] });
assert.doesNotMatch(elements["lyrics-list"].innerHTML, /song-sakura/u);
assert.match(elements["lyrics-list"].innerHTML, /import-local-song/u);
elements["lyrics-list"].listeners.click({
  target: { closest: () => ({ dataset: { article: localGurenge.id } }) },
});
assert.deepEqual(messages.findLast(event => event.action === "viewChanged"),
  { action: "viewChanged", view: "preview", previewOrigin: "lyrics" });
assert.equal(elements["lyrics-tab"].getAttribute("aria-current"), "page");
assert.equal(elements["back-library"].textContent, strings["zh-Hans"].backLyrics);
elements["back-library"].click();
assert.equal(elements["lyrics-page"].hidden, false);
elements["new-lyrics"].click();
assert.equal(elements["editor-category"].value, "songs");
elements["editor-title"].value = "試し";
elements["editor-body"].value = "あさ\nひる\n\nよる";
elements["article-editor-form"].listeners.submit({ preventDefault() {} });
assert.equal(messages.at(-1).action, "saveArticle");
assert.equal(messages.at(-1).libraryCategory, "songs");
assert.equal(messages.at(-1).body, "あさ\nひる\n\nよる");
elements["editor-cancel"].click();
elements["import-lyrics"].click();
assert.equal(messages.at(-1).action, "importLyrics");
receive({ type: "importProgress", lyrics: true, file: "test.txt", current: 1, total: 1 });
assert.equal(elements["lyrics-import-status"].hidden, false);
assert.equal(elements["import-lyrics"].disabled, true);
console.log("Dedicated Lyrics navigation keeps songs out of reading, supports title search, and routes new entries and imports.");

assert.equal(elements["open-pop-songs"], undefined);
assert.equal(elements["pop-songs"], undefined);
const chooseLyrics = key => elements["lyrics-categories"].listeners.click({
  target: { closest: () => ({ dataset: { lyricsCategory: key } }) },
});
elements["lyrics-query"].value = "";
elements["lyrics-query"].listeners.input({ target: elements["lyrics-query"] });
chooseLyrics("builtIn");
assert.match(elements["lyrics-list"].innerHTML, /song-sakura/u);
assert.doesNotMatch(elements["lyrics-list"].innerHTML, /import-local-song/u);
chooseLyrics("local");
assert.match(elements["lyrics-list"].innerHTML, /import-local-song/u);
assert.doesNotMatch(elements["lyrics-list"].innerHTML, /song-sakura/u);
chooseLyrics("midi");
assert.equal(elements["lyrics-list"].innerHTML, "");
assert.equal(elements["midi-shelf"].hidden, true);
elements["import-midi"].click();
const midiRequest = messages.at(-1);
assert.equal(midiRequest.action, "midiImport");
receive({ type: "midiReady", request: midiRequest.request + 1, lines: [] });
assert.equal(elements["midi-tools"].hidden, true);
receive({ type: "midiReady", request: midiRequest.request, title: "練習", duration: 20,
  lines: [{ seconds: 2, text: "空" }, { seconds: 4, text: "雲" }] });
assert.equal(elements["midi-tools"].hidden, false);
assert.match(elements["midi-lines"].innerHTML, /雲/u);
elements["midi-play"].click();
assert.equal(messages.at(-1).action, "midiToggle");
elements["midi-close"].click();
assert.equal(messages.at(-1).action, "midiClose");
receive({ type: "midiList", entries: [{ id: "test-midi", title: "红莲华" }] });
assert.equal(elements["midi-shelf"].hidden, false);
assert.match(elements["midi-references"].innerHTML, /test-midi/u);
console.log("Lyrics categories separate bundled songs, local lyrics, and MIDI practices. Local MIDI playback stays available.");

const fujiSong = load("songs").find(song => song.id === "song-fujisan");
assert(fujiSong);
receive({ type: "command", name: "today" });
receive({ type: "initial", articles: [fujiSong], locale: "zh-Hans", strings: strings["zh-Hans"], translations,
  state: { version: 1, days: { [day]: { articleId: fujiSong.id, completed: false } } } });
assert.match(elements["article-body"].innerHTML, /<ruby>日<rt>にっ<\/rt><\/ruby><ruby>本<rt>ぽん<\/rt><\/ruby><ruby>一<rt>いち<\/rt><\/ruby>/u);
assert.match(elements["article-body"].innerHTML, /<ruby>着<rt>き<\/rt><\/ruby><ruby>物<rt>もの<\/rt><\/ruby>/u);
console.log("Song ruby renders reviewed readings above their corresponding kanji.");
