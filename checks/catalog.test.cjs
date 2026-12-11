const assert = require("node:assert/strict");
const fs = require("node:fs");

global.window = globalThis;
require("../Resources/Web/reading.js");
require("../Resources/Web/songs.js");

const load = name => JSON.parse(fs.readFileSync(`Resources/${name}.json`, "utf8"));
const originals = load("articles");
const classics = load("classics");
const songs = load("songs");
const songTranslations = load("song-translations");
const { bundledContent, checkTranslations } = require("../scripts/prepare-content.cjs");
const { auditContent, auditNewArticles } = require("../scripts/review-ruby.cjs");
const rubyLegacy = require("./ruby-legacy-articles.json");
const articleTranslations = { ...load("translations"), ...load("specialty-translations") };
const locales = Object.keys(load("localizations"));
const catalog = [...originals, ...classics, ...songs];
assert.equal(new Set(catalog.map(item => item.id)).size, catalog.length);
assert(classics.length >= 320);
assert.equal(new Set(classics.map(item => Reading.plainText(item.title))).size, classics.length);
for (const item of classics) {
  const { textURL, publication, authorDeath, edition } = item.provenance;
  const years = publication.match(/\b(?:1[6-9]|20)\d{2}\b/g);
  assert(years?.length && years.every(year => Number(year) <= 1930), item.id);
  assert(Number(authorDeath.slice(0, 4)) <= 1948, item.id);
  assert.equal(new URL(textURL).hostname, "www.aozora.gr.jp");
  assert(edition && /^https:\/\/www\.aozora\.gr\.jp\/cards\//.test(item.sourceURL), item.id);
  const body = item.paragraphs.flat();
  const plain = body.map(Reading.plainText).join("");
  assert([...plain].length >= 115 && [...plain].length <= 520, item.id);
  assert(!/[\ufffd〔〕《》]/u.test(plain), item.id);
  assert(body.some(sentence => Reading.tokens(sentence).some(part => part.showRuby)), item.id);
}

for (const [file, entries] of [["Resources/articles.json", originals], ["Resources/classics.json", classics]]) {
  const result = auditNewArticles(entries, file, rubyLegacy);
  assert.deepEqual(result.issues, [], `Article ruby requires review in ${file}:\n${result.issues.join("\n")}`);
}
assert(auditNewArticles([{ id: "new", title: "新語《しんご》", paragraphs: [] }], "Resources/articles.json", rubyLegacy).issues.length);
const songRuby = auditContent(songs);
assert.deepEqual(songRuby.issues, [], `Song ruby requires review:\n${songRuby.issues.join("\n")}`);
assert(auditContent([{ id: "new", title: "新語《しんご》", paragraphs: [] }]).issues.some(issue => issue.includes("新語|しんご")));

assert(songs.length >= 12);
assert.equal(new Set(songs.map(song => Reading.plainText(song.title).normalize("NFKC"))).size, songs.length);
const addedShoka = songs.filter(song => song.id.startsWith("song-shoka-"));
assert.equal(addedShoka.length, 13);
const starter = bundledContent();
assert.equal(starter.articles.length, 5);
checkTranslations(originals, articleTranslations);
checkTranslations(songs, songTranslations, "\n");

const monthlyFiles = fs.readdirSync("library").filter(name => /^Yomigoyomi-Library-20\d{2}-(0[1-9]|1[0-2])\.json$/u.test(name));
assert(monthlyFiles.length > 0, "monthly catalog is empty");
for (const file of monthlyFiles) {
  const issue = JSON.parse(fs.readFileSync(`library/${file}`, "utf8"));
  assert.equal(issue.format, "yomigoyomi-monthly");
  assert.equal(issue.version, 1);
  const ruby = auditNewArticles(issue.articles, `library/${file}`, rubyLegacy);
  assert.deepEqual(ruby.issues, [], `Monthly ruby requires review in ${file}:\n${ruby.issues.join("\n")}`);
  assert.equal(`Yomigoyomi-Library-${issue.issue}.json`, file);
  assert(Number.isInteger(issue.revision) && issue.revision >= 1);
  assert(issue.articles.length >= 1 && issue.articles.length <= 120);
  const issues = new Set(issue.articles.map(article => article.id));
  assert.equal(issues.size, issue.articles.length);
  assert(starter.articles.every(article => !issues.has(article.id)));
  checkTranslations(issue.articles, Object.fromEntries(issue.articles.map(article => [article.id, article.passageTranslation])));
}

for (const song of songs) {
  const score = ReaderSongs.scoreFor(song);
  assert(score, song.id);
  assert.equal(new URL(song.sourceURL).protocol, "https:");
  assert.equal(new URL(score.scoreURL).protocol, "https:");
  assert(song.paragraphs.flat().every(line => Reading.plainText(line).length > 0));
  if (addedShoka.includes(song)) {
    assert.equal(new URL(song.sourceURL).hostname, "tmdlang.github.io", song.id);
    assert.equal(song.scoreLicense.name, "MIT", song.id);
    assert.equal(new URL(song.scoreLicense.url).pathname, "/TMDLang/reshoka", song.id);
  }
}
const sample = songs[0];
assert.equal(ReaderSongs.scoreFor({ ...sample, paragraphs: [["a"]] }), null);
assert.equal(ReaderSongs.scoreFor({ ...sample, song: { ...sample.song, phrases: [[[-200, 1]]] } }), null);

const partial = Reading.replaceRubyRange("回転数《かいてんすう》", { start: 0, end: 2 }, "回転", "かいてん");
assert.equal(partial, "〔回転｜かいてん〕〔数｜すう〕");
assert.equal(Reading.spokenText(partial), "かいてんすう");

console.log(`Catalog passed: ${classics.length} source-verified excerpts and ${songs.length} synchronized songs. Offline translations verified for the starter readings, bundled songs, and ${monthlyFiles.length} monthly issues.`);
