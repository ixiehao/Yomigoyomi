(() => {
  "use strict";
  const $ = id => document.getElementById(id);
  const recommended = [
    { title: "NHK NEWS", description: "feedPresetNHK", url: "https://news.web.nhk/n-data/conf/na/rss/cat0.xml",
      aliases: ["https://www3.nhk.or.jp/rss/news/cat0.xml", "https://www.nhk.or.jp/rss/news/cat0.xml"] },
    { title: "ITmedia NEWS", description: "feedPresetITmedia", url: "https://rss.itmedia.co.jp/rss/2.0/news_bursts.xml" },
    { title: "GIGAZINE", description: "feedPresetGigazine", url: "https://gigazine.net/news/rss_atom/" },
  ];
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
    $("feed-recommended").innerHTML = recommended.map((preset, index) => {
      const subscribed = feeds.some(feed => feed.url === preset.url || preset.aliases?.includes(feed.url));
      return `<li><div><strong>${escape(preset.title)}</strong><p>${escape(t(preset.description))}</p></div>
        <button class="review-button" type="button" data-feed-preset="${index}"${fetching || subscribed ? " disabled" : ""}>${escape(t(subscribed ? "feedSubscribed" : "feedAdd"))}</button></li>`;
    }).join("");
    $("feed-controls").hidden = !feeds.length;
    $("feed-select").innerHTML = feeds.map(feed =>
      `<option value="${escape(feed.url)}">${escape(feed.title)}</option>`).join("");
    $("feed-select").value = address;
    $("feed-status").textContent = status ? t(status) : loaded === address && address ? (entries.length ? "" : t("feedEmpty")) : t(feeds.length ? "feedHint" : "feedStartHint");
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
  $("feed-recommended").addEventListener("click", event => {
    const button = event.target.closest("[data-feed-preset]");
    if (!button || button.disabled || fetching) return;
    const preset = recommended[Number(button.dataset.feedPreset)];
    if (preset) options.send("addFeed", { url: preset.url });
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
