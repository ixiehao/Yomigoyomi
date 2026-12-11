#!/usr/bin/env node
// Review multi-kanji annotations in a content JSON file before publication.
const fs = require("node:fs");
const assert = require("node:assert/strict");
const { createHash } = require("node:crypto");

global.window = globalThis;
require("../Resources/Web/reading.js");
const reviewed = require("../checks/ruby-reviewed.json");

function auditContent(content) {
  const entries = Array.isArray(content) ? content : content.articles ?? [content];
  const issues = [];
  const seen = new Set();
  for (const item of entries) {
    for (const text of [item.title, ...(item.paragraphs ?? []).flat(Infinity)]) {
      if (typeof text !== "string") continue;
      for (const part of Reading.tokens(text)) {
        if (!part.showRuby || [...part.base].filter(c => /\p{Script=Han}/u.test(c)).length < 2) continue;
        const key = `${part.base}|${part.reading}`;
        if (seen.has(key)) continue;
        seen.add(key);
        const pieces = Reading.rubyParts(part);
        if (pieces.map(piece => piece[0]).join("") !== part.base ||
            pieces.map(piece => piece[1]).join("") !== part.reading) {
          issues.push(`${item.id}: ${key} — 拆分后原文或读音不一致`);
        } else if (!Object.hasOwn(reviewed, key)) {
          issues.push(`${item.id}: ${key} — 待核对逐字或整体注音`);
        } else {
          try { assert.deepEqual(pieces, reviewed[key]); }
          catch { issues.push(`${item.id}: ${key} — 显示与已审核记录不一致`); }
        }
      }
    }
  }
  return { issues, count: seen.size };
}

// Existing articles predate this review rule. Any new or changed title/body
// must pass the same review as songs; unchanged legacy content stays usable.
function auditNewArticles(entries, source, legacy) {
  const changed = entries.filter(item => {
    const digest = createHash("sha256").update(JSON.stringify([item.title, item.paragraphs])).digest("hex");
    return legacy[`${source}#${item.id}`] !== digest;
  });
  return auditContent(changed);
}

if (require.main === module) {
  const files = process.argv.slice(2);
  if (!files.length) {
    console.error("用法：node scripts/review-ruby.cjs 内容文件.json [...]");
    process.exitCode = 2;
  }
  for (const file of files) {
    const { issues, count } = auditContent(JSON.parse(fs.readFileSync(file, "utf8")));
    console.log(`${file}: ${count} 种复合注音，${issues.length} 项待处理`);
    for (const issue of issues) console.log(`  ${issue}`);
    if (issues.length) process.exitCode = 1;
  }
}
module.exports = { auditContent, auditNewArticles };
