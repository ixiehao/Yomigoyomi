const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const root = path.resolve(__dirname, "..");
const file = name => path.join(root, name);
const read = name => fs.readFileSync(file(name), "utf8");
const load = name => JSON.parse(read(name));
const withoutFragment = url => url.replace(/#.*$/u, "");
const AozoraCard = /^https:\/\/www\.aozora\.gr\.jp\/cards\/\d{6}\/card\d+\.html$/;
const AozoraText = /^https:\/\/www\.aozora\.gr\.jp\/cards\/\d{6}\/files\/\d+_\d+\.html$/;
const reshokaLicense = "https://github.com/TMDLang/reshoka#專案定位與授權";

const content = read("docs/content.md");
const contentAndLearning = `${content}\n${read("docs/learning-design.md")}`;
const referenceDocs = `${contentAndLearning}\n${read("docs/dictionary.md")}`;

// Licence and attribution files that must ship with the app.
const licenseFiles = [
  "LICENSE",
  "Resources/Tabler-LICENSE.txt",
  "Resources/ReShoka-NOTICE.txt",
  "Resources/CC-BY-SA-4.0.txt",
  "Resources/word-glosses-NOTICE.txt",
  "Resources/JMdict-LICENSE.html",
  "Resources/JMdict-DOCUMENTATION.html",
  "Resources/Translation/MPL-2.0.txt",
  "Resources/Translation/NOTICE.md",
];
for (const name of licenseFiles) {
  assert(fs.statSync(file(name)).size > 0, `${name} must exist and not be empty`);
  assert(referenceDocs.includes(path.basename(name)), `${name} must be referenced in the docs`);
}

const about = read("Sources/AboutWindow.swift");
const aboutFiles = [...about.matchAll(/\("([^"]+)", "([^"]+)"\)/g)].map(match => match[2]);
assert(aboutFiles.includes("LICENSE") && aboutFiles.includes("Tabler-LICENSE.txt"), "AboutWindow must list the main licences");
for (const name of aboutFiles) {
  const bundled = path.join("Resources", name);
  assert(fs.existsSync(file(bundled)) || fs.existsSync(file(name)), `AboutWindow links missing license file: ${name}`);
}

const build = read("scripts/build-mac.sh");
assert(build.includes("LICENSE docs/content.md"), "build-mac.sh must bundle LICENSE and docs");
assert(build.includes('ditto Resources/Translation "$app/Contents/Resources/Translation"'), "build-mac.sh must bundle Translation licenses");
for (const name of licenseFiles.filter(name => name.startsWith("Resources/") && !name.startsWith("Resources/Translation/"))) {
  assert(build.includes(name), `build-mac.sh must copy ${name}`);
}

function checkText(item, label) {
  for (const field of ["id", "title", "author", "sourceTitle", "sourceURL", "category"]) {
    assert(typeof item[field] === "string" && item[field].trim(), `${label} needs ${field}`);
  }
  assert.equal(new URL(item.sourceURL).protocol, "https:", `${label} sourceURL must use https`);
}

function checkClassic(item, label) {
  checkText(item, label);
  const provenance = item.provenance;
  assert(provenance && typeof provenance === "object", `${label} needs provenance`);
  for (const field of ["authorDeath", "edition", "editionDate", "editionPublisher", "publication", "textURL", "transcribedBy"]) {
    assert(typeof provenance[field] === "string" && provenance[field].trim(), `${label} provenance needs ${field}`);
  }
  // Aozora cards without a proofreader keep the empty field.
  assert(typeof provenance.proofreadBy === "string", `${label} provenance needs proofreadBy`);
  assert(/^\d{4}-\d{2}-\d{2}$/u.test(provenance.authorDeath) && Number(provenance.authorDeath.slice(0, 4)) <= 1948, `${label} authorDeath must be on or before 1948`);
  const years = provenance.publication.match(/\b(?:1[6-9]|20)\d{2}\b/g);
  assert(years?.length && years.every(year => Number(year) <= 1930), `${label} publication must be on or before 1930`);
  assert(AozoraText.test(provenance.textURL), `${label} textURL must point to an Aozora transcript`);
  assert(AozoraCard.test(item.sourceURL), `${label} sourceURL must point to an Aozora card`);
  assert(item.category === "classic", `${label} must keep the classic category`);
  assert(/^aozora-\d{6}$/u.test(item.id), `${label} must use an Aozora id`);
}

const seen = new Set();
const articles = load("Resources/articles.json");
assert(articles.length >= 13, "bundled articles are missing");
for (const article of articles) {
  checkText(article, article.id ?? "article");
  assert(!seen.has(article.id), `duplicate bundled id: ${article.id}`);
  seen.add(article.id);
  if (article.category === "classic") {
    assert(new URL(article.sourceURL).hostname === "www.aozora.gr.jp", `${article.id} must link to Aozora Bunko`);
  } else {
    assert(["news", "technical"].includes(article.category), `${article.id} has an unknown category`);
  }
  assert(contentAndLearning.includes(withoutFragment(article.sourceURL)), `${article.id} source must be listed in docs/content.md or docs/learning-design.md`);
}

const classics = load("Resources/classics.json");
assert(classics.length >= 320, "classic excerpts are missing");
const classicIds = new Set();
for (const classic of classics) {
  checkClassic(classic, classic.id ?? "classic");
  assert(!classicIds.has(classic.id), `duplicate classic id: ${classic.id}`);
  classicIds.add(classic.id);
}

const songs = load("Resources/songs.json");
assert(songs.length >= 35, "songs are missing");
const songIds = new Set();
let licensedSongs = 0;
for (const song of songs) {
  checkText(song, song.id ?? "song");
  assert(!songIds.has(song.id), `duplicate song id: ${song.id}`);
  songIds.add(song.id);
  assert.equal(song.category, "songs", `${song.id} must keep the songs category`);
  const scoreURL = song.song?.scoreURL;
  assert(typeof scoreURL === "string" && scoreURL.startsWith("https://"), `${song.id} needs an https scoreURL`);
  if (new URL(scoreURL).hostname === "tmdlang.github.io") {
    assert.equal(song.scoreLicense?.name, "MIT", `${song.id} uses a Re:shoka score and needs an MIT scoreLicense`);
    assert.equal(song.scoreLicense?.url, reshokaLicense, `${song.id} scoreLicense must link to the Re:shoka licence`);
  }
  if (song.scoreLicense) {
    licensedSongs += 1;
    assert(typeof song.scoreLicense.name === "string" && song.scoreLicense.name.trim(), `${song.id} scoreLicense needs a name`);
    assert.equal(new URL(song.scoreLicense.url).protocol, "https:", `${song.id} scoreLicense needs an https url`);
    if (song.scoreLicense.url === reshokaLicense) assert.equal(song.scoreLicense.name, "MIT", song.id);
  }
  assert(content.includes(withoutFragment(song.sourceURL)), `${song.id} source must be listed in docs/content.md`);
  assert(content.includes(withoutFragment(scoreURL)), `${song.id} score must be listed in docs/content.md`);
}

const monthlyFiles = fs.readdirSync(file("library")).filter(name => /^Yomigoyomi-Library-20\d{2}-(0[1-9]|1[0-2])\.json$/u.test(name)).sort();
assert(monthlyFiles.length > 0, "monthly catalog is empty");
for (const name of monthlyFiles) {
  const issue = JSON.parse(fs.readFileSync(file(`library/${name}`), "utf8"));
  assert(content.includes(`library/${name}`), `${name} must be listed in docs/content.md`);
  const issueIds = new Set();
  for (const article of issue.articles) {
    checkText(article, `${name} ${article.id}`);
    assert(!issueIds.has(article.id), `duplicate id in ${name}: ${article.id}`);
    issueIds.add(article.id);
    if (article.category === "classic") checkClassic(article, `${name} ${article.id}`);
    else assert(["news", "technical"].includes(article.category), `${name} ${article.id} has an unknown category`);
  }
}

console.log(`Provenance passed: ${articles.length} articles, ${classics.length} classic excerpts, ${songs.length} songs (${licensedSongs} with scoreLicense), ${monthlyFiles.length} monthly issue and ${licenseFiles.length} license files.`);
