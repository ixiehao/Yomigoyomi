(() => {
  "use strict";

  const defaults = ["classic", "songs", "news", "automotive", "mechanical", "medical", "technology"];
  let categories = [...defaults, "import"];
  let names = new Map();
  let selected = "";
  let current;
  let query = "";
  let visible = [];
  let selecting = false;
  let busy = false;
  const checked = new Set();
  const byID = id => document.getElementById(id);

  function label(category, t) {
    return names.get(category) ?? t(({ "": "allArticles", import: "uncategorized" })[category] ?? category);
  }

  function configure(changes) {
    const active = changes.filter(item => !item.hidden);
    const removed = new Set(changes.filter(item => item.hidden).map(item => item.id));
    categories = [...defaults.filter(id => !removed.has(id)), ...active.map(item => item.id).filter(id => !defaults.includes(id)), "import"];
    names = new Map(active.map(item => [item.id, item.name]));
    if (selected && !categories.includes(selected)) selected = "";
  }

  function getCategory(article) {
    const category = article?.libraryCategory || article?.topic || (article?.category === "technical" ? "technology" : article?.category);
    return categories.includes(category) ? category : "import";
  }

  function recentImported(articles) {
    const groups = new Map();
    for (const article of articles) {
      const key = article.pdfGroup ?? (article.facsimilePage ? "legacy-suzuki" : article.id);
      if (!groups.has(key)) groups.set(key, []);
      groups.get(key).push(article);
    }
    return Array.from(groups.values()).reverse().flatMap(group => group.sort((first, second) =>
      (first.pdfPage ?? first.facsimilePage ?? 0) - (second.pdfPage ?? second.facsimilePage ?? 0)));
  }

  function select(event) {
    const edit = event.target.closest("[data-edit-category]");
    if (edit?.dataset.editCategory) {
      current.editCategory(edit.dataset.editCategory);
      return;
    }
    const button = event.target.closest("[data-library-category]");
    if (!button) return;
    show(button.dataset.libraryCategory);
  }

  function show(category) {
    if (category === selected || (category && !categories.includes(category))) return;
    selected = category;
    checked.clear();
    render(current);
  }

  function normalize(text) {
    return text.normalize("NFKC").toLowerCase()
      .replace(/[鈴語録紅蓮華]/g, value => ({ 鈴: "铃", 語: "语", 録: "录", 紅: "红", 蓮: "莲", 華: "华" })[value]);
  }

  function filter(items, query, { source, plainText }, readings = null) {
    const terms = normalize(query.trim()).split(/\s+/).filter(Boolean);
    if (!terms.length) return items;
    return items.filter(item => {
      const text = normalize([plainText(item.title), readings?.(item.title), item.author, source(item)].filter(Boolean).join(" "));
      return terms.every(term => text.includes(term));
    });
  }

  function search(input) {
    query = input.trim();
    checked.clear();
    render(current);
  }

  function toggleBatch() {
    if (busy) return;
    selecting = !selecting;
    checked.clear();
    render(current);
  }

  function selectAll() {
    if (busy) return;
    if (checked.size === visible.length) checked.clear();
    else for (const item of visible) checked.add(item.id);
    render(current);
  }

  function updateBatch() {
    const { t } = current;
    byID("library-select").setAttribute("aria-pressed", String(selecting));
    byID("library-select").textContent = t(selecting ? "batchDone" : "batchSelect");
    byID("library-batch").hidden = !selecting;
    byID("batch-count").textContent = t("batchSelected", checked.size);
    byID("batch-select-all").textContent = t(visible.length > 0 && checked.size === visible.length ? "batchClear" : "batchSelectAll");
    byID("batch-select-all").disabled = busy || !visible.length;
    byID("batch-category").disabled = busy || !checked.size;
    byID("batch-move").disabled = busy || !checked.size || !byID("batch-category").value;
    byID("batch-delete").disabled = busy || !checked.size;
  }

  function check(id, value) {
    if (busy || !visible.some(item => item.id === id)) return;
    if (value) checked.add(id);
    else checked.delete(id);
    updateBatch();
  }

  function working(value, finish = false) {
    busy = value;
    if (finish) checked.clear();
    render(current);
  }

  function render(options) {
    current = options;
    const { articles, t, escape, icon } = options;
    const sidebar = document.getElementById("library-categories");
    const list = document.getElementById("library-list");
    if (!sidebar || !list) return;
    if (sidebar.onclick !== select) sidebar.onclick = select;

    const readingCategories = categories.filter(category => category !== "songs");
    if (selected === "songs") selected = "";
    const byCategory = new Map(readingCategories.map(category => [category, []]));
    const otherArticles = [];
    for (const item of articles) {
      const category = getCategory(item);
      byCategory.get(category).push(item);
      if (category !== "import") otherArticles.push(item);
    }
    const filtered = selected
      ? (selected === "import" ? recentImported(byCategory.get("import")) : byCategory.get(selected))
      : recentImported(byCategory.get("import")).concat(otherArticles);
    visible = filter(filtered, query, options);
    const visibleIDs = new Set(visible.map(item => item.id));
    for (const id of checked) if (!visibleIDs.has(id)) checked.delete(id);
    const format = new Intl.NumberFormat(document.documentElement.lang || undefined).format;
    const focus = sidebar.contains(document.activeElement) ? document.activeElement?.dataset.libraryCategory : null;

    sidebar.innerHTML = ["", ...readingCategories].map(category => {
      const count = category ? byCategory.get(category).length : articles.length;
      const title = escape(label(category, t));
      const pencil = !category || category === "import" ? "" : `<button type="button" class="icon-button category-pencil" data-edit-category="${category}" aria-label="${escape(t("editCategoryNamed", label(category, t)))}" title="${escape(t("editCategory"))}">${icon("edit")}</button>`;
      return `<div class="category-row"${selected === category ? ' data-active="true"' : ""}><button type="button" class="category-filter" data-library-category="${category}"${selected === category ? ' aria-current="true"' : ""}>
        <span>${title}</span><span class="library-category-count">${escape(format(count))}</span>
      </button>${pencil}</div>`;
    }).join("");
    if (focus != null) sidebar.querySelector(`[data-library-category="${focus}"]`)?.focus({ preventScroll: true });

    document.getElementById("library-results-title").textContent = label(selected, t);
    document.getElementById("library-results-count").textContent =
      t(visible.length === 1 ? "libraryResultCountOne" : "libraryResultCount", format(visible.length));
    const empty = document.getElementById("library-empty");
    empty.hidden = visible.length > 0;
    empty.textContent = t(query ? "libraryNoMatch" : "libraryEmptyCategory");

    const move = byID("batch-category");
    const target = move.value;
    const destinations = [...new Set([...categories, "songs"])];
    move.innerHTML = `<option value="">${escape(t("batchTarget"))}</option>` + destinations.map(category =>
      `<option value="${category}">${escape(label(category, t))}</option>`).join("");
    move.value = destinations.includes(target) ? target : "";
    updateBatch();

    list.innerHTML = rows(visible, options, "library", selected ? null : item => label(getCategory(item), t), selecting);
  }

  function rows(items, options, scope, badgeFor, batch = false) {
    const { t, escape, icon, source, plainText } = options;
    const editLabel = escape(t(scope === "lyrics" ? "editLyrics" : "editArticle"));
    const deleteLabel = escape(t(scope === "lyrics" ? "deleteLyrics" : "deleteArticle"));
    return items.map((item, index) => {
      const id = escape(item.id);
      const titleID = `${scope}-entry-title-${index}`;
      const byline = [item.author, source(item)].filter(Boolean).join(" · ");
      const topic = badgeFor?.(item);
      const badge = topic ? `<span class="library-topic" title="${escape(topic)}">${escape(topic)}</span>` : "";
      return `<li class="library-row${batch ? " library-row-selectable" : ""}">
        ${batch ? `<input type="checkbox" data-select-article="${id}" aria-labelledby="${titleID}"${checked.has(item.id) ? " checked" : ""}${busy ? " disabled" : ""}>` : ""}
        <button class="article-open" type="button" data-article="${id}">
          <span class="library-entry-copy">
            <strong id="${titleID}" lang="ja">${escape(plainText(item.title))}</strong>
            ${byline ? `<small>${escape(byline)}</small>` : ""}
          </span>
          ${badge}${icon("chevron-right")}
        </button>
        <div class="library-entry-actions">
          <button class="icon-button" type="button" data-edit="${id}" aria-label="${editLabel}" aria-describedby="${titleID}" title="${editLabel}">${icon("edit")}</button>
          <button class="icon-button" type="button" data-delete="${id}" aria-label="${deleteLabel}" aria-describedby="${titleID}" title="${deleteLabel}">${icon("trash")}</button>
        </div>
      </li>`;
    }).join("");
  }

  window.ReaderLibrary = Object.freeze({ get categories() { return categories; }, configure, label, getCategory, render, show, filter, rows,
    search, toggleBatch, selectAll, updateBatch, check, working, selection: () => Array.from(checked), selected: () => selected });
})();
