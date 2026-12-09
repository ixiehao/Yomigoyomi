const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

global.window = globalThis;
require("../Resources/Web/reading.js");

const starterIDs = ["tebukuro", "gons-fox", "spider-thread", "restaurant", "melos"];
const locales = ["zh-Hans", "zh-Hant", "en", "ja"];

function read(name) {
  return JSON.parse(fs.readFileSync(path.join(__dirname, "../Resources", name + ".json"), "utf8"));
}

function checkTranslations(articles, translations, separator = "") {
  assert.deepEqual(Object.keys(translations).sort(), articles.map(article => article.id).sort(), "translation coverage");
  for (const article of articles) {
    const entry = translations[article.id];
    const source = article.paragraphs.map(paragraph => paragraph.map(Reading.plainText).join(separator).trim());
    assert.deepEqual(entry.source, source, article.id);
    for (const locale of locales) {
      const label = article.id + " " + locale;
      const paragraphs = entry[locale];
      assert(Array.isArray(paragraphs) && paragraphs.length === article.paragraphs.length, label);
      for (const [index, paragraph] of paragraphs.entries()) {
        assert(typeof paragraph === "string" && paragraph.trim() && !paragraph.includes("\uFFFD"), label);
        if (separator) {
          const lines = paragraph.split(separator);
          assert(lines.length === article.paragraphs[index].length && lines.every(line => line.trim()), label);
        }
      }
    }
  }
}

function bundledContent() {
  const originals = read("articles");
  const fullTranslations = read("translations");
  const articles = starterIDs.map(id => originals.find(article => article.id === id && article.category === "classic"));
  assert(articles.every(Boolean), "starter classics must exist");
  const translations = Object.fromEntries(starterIDs.map(id => [id, fullTranslations[id]]));
  checkTranslations(articles, translations);
  const songs = read("songs");
  const songTranslations = read("song-translations");
  checkTranslations(songs, songTranslations, "\n");
  return { articles, translations, songs, "song-translations": songTranslations };
}

if (require.main === module) {
  const destination = process.argv[2];
  assert(destination, "pass the bundle resources directory");
  const resources = bundledContent();
  for (const [name, data] of Object.entries(resources)) {
    fs.writeFileSync(path.join(destination, name + ".json"), JSON.stringify(data) + "\n");
  }
  console.log(`Verified offline translations for ${resources.articles.length} starter readings and ${resources.songs.length} songs.`);
}

module.exports = { bundledContent, checkTranslations, read };
