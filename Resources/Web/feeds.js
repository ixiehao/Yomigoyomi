(() => {
  "use strict";
  const $ = id => document.getElementById(id);
  let feeds = [];
  let options;
  let address = "";
  let loaded = "";
  let entries = [];
  let status = "";
  let fetching = false;
  const saving = new Set();

  function render(config) {
    options = config;
    const { t, escape, articleIDs } = options;
    if (!feeds.some(feed => feed.url === address)) address = feeds[0]?.url ?? "";
    $("feed-controls").hidden = !feeds.length;
    $("feed-select").innerHTML = feeds.map(feed =>
      `<option value="${escape(feed.url)}">${escape(feed.title)}</option>`).join("");
    $("feed-select").value = address;
    $("feed-status").textContent = status ? t(status) : loaded === address && address ? (entries.length ? "" : t("feedEmpty")) : t("feedHint");
    for (const id of ["feed-add", "feed-refresh", "feed-remove", "feed-select"]) $(id).disabled = fetching;
    $("feed-entries").innerHTML = (loaded === address ? entries : []).map(entry => {
      const saved = articleIDs.has(entry.id);
      const pending = saving.has(entry.id);
      const title = escape(entry.title);
      const link = entry.link ? `<a href="${escape(entry.link)}" rel="noreferrer">${title}</a>` : `<span>${title}</span>`;
      return `<li>${link}<button class="review-button" type="button" data-feed-entry="${escape(entry.id)}"${saved || pending ? " disabled" : ""}>${escape(t(saved ? "feedSaved" : pending ? "feedSaving" : "feedSave"))}</button></li>`;
    }).join("");
  }

  function receive(event, config) {
    switch (event.type) {
    case "feeds": feeds = event.feeds; break;
    case "feedLoading": fetching = true; status = "feedLoading"; break;
    case "feedEntries":
      fetching = false;
      status = "";
      address = loaded = event.url;
      entries = event.entries;
      $("feed-url").value = "";
      break;
    case "feedRemoved":
      if (loaded === event.url) { loaded = ""; entries = []; }
      fetching = false;
      status = "";
      break;
    case "feedError":
      if (event.id) saving.delete(event.id);
      else fetching = false;
      status = event.key;
      break;
    case "feedSaved":
      saving.delete(event.id);
      status = event.added ? "feedSaved" : "feedAlreadySaved";
      break;
    }
    render(config);
  }

  $("feed-add-form").addEventListener("submit", event => {
    event.preventDefault();
    if (!fetching) options.send("addFeed", { url: $("feed-url").value.trim() });
  });
  $("feed-select").addEventListener("change", event => { address = event.target.value; status = ""; render(options); });
  $("feed-refresh").addEventListener("click", () => { if (address && !fetching) options.send("refreshFeed", { url: address }); });
  $("feed-remove").addEventListener("click", () => { if (address && !fetching) options.send("removeFeed", { url: address }); });
  $("feed-entries").addEventListener("click", event => {
    const id = event.target.closest("[data-feed-entry]")?.dataset.feedEntry;
    if (!id || saving.has(id)) return;
    saving.add(id);
    render(options);
    options.send("importFeedEntry", { url: address, id });
  });
  $("close-feeds").addEventListener("click", () => $("feeds-dialog").close());

  window.ReaderFeeds = Object.freeze({ render, receive });
})();
