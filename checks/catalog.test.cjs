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

assert(songs.length >= 12);
assert.equal(new Set(songs.map(song => Reading.plainText(song.title).normalize("NFKC"))).size, songs.length);
const addedShoka = songs.filter(song => song.id.startsWith("song-shoka-"));
assert.equal(addedShoka.length, 13);
assert.deepEqual(Object.keys(songTranslations).sort(), songs.filter(song => !addedShoka.includes(song)).map(song => song.id).sort());
for (const song of songs) {
  const score = ReaderSongs.scoreFor(song);
  assert(score, song.id);
  assert.equal(new URL(song.sourceURL).protocol, "https:");
  assert.equal(new URL(score.scoreURL).protocol, "https:");
  assert(song.paragraphs.flat().every(line => Reading.plainText(line).length > 0));
  const translation = songTranslations[song.id];
  if (addedShoka.includes(song)) {
    assert.equal(new URL(song.sourceURL).hostname, "tmdlang.github.io", song.id);
    assert.equal(song.scoreLicense.name, "MIT", song.id);
    assert.equal(new URL(song.scoreLicense.url).pathname, "/TMDLang/reshoka", song.id);
    assert.equal(translation, undefined, song.id);
    continue;
  }
  assert.deepEqual(translation.source, song.paragraphs.map(verse => verse.map(Reading.plainText).join("\n").trim()), song.id);
  for (const locale of locales) {
    const verses = translation[locale];
    assert.equal(verses.length, song.paragraphs.length, `${song.id} ${locale}`);
    for (const [index, stanza] of verses.entries()) {
      const lines = stanza.split("\n");
      assert.equal(lines.length, song.paragraphs[index].length, `${song.id} ${locale}`);
      assert(lines.every(line => line.trim() && !line.includes("\uFFFD")));
    }
  }
}
const sample = songs[0];
assert.equal(ReaderSongs.scoreFor({ ...sample, paragraphs: [["a"]] }), null);
assert.equal(ReaderSongs.scoreFor({ ...sample, song: { ...sample.song, phrases: [[[-200, 1]]] } }), null);

const partial = Reading.replaceRubyRange("回転数《かいてんすう》", { start: 0, end: 2 }, "回転", "かいてん");
assert.equal(partial, "〔回転｜かいてん〕〔数｜すう〕");
assert.equal(Reading.spokenText(partial), "かいてんすう");

console.log(`Catalog passed: ${classics.length} source-verified excerpts and ${songs.length} synchronized songs.`);
