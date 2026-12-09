(() => {
  "use strict";

  const $ = id => document.getElementById(id);
  const key = text => text.normalize("NFKC").toLowerCase()
    .replaceAll("红", "紅").replaceAll("莲", "蓮").replaceAll("华", "華").replace(/[^\p{L}\p{N}]/gu, "");

  function setup({ t, escape, send, stop, renderList, getSpeed }) {
    let entries = [];
    let request = 0;
    let practice = null;
    let scoreLine = null;

    function renderReferences(query, visible) {
      const search = key(query);
      const matches = visible ? entries.filter(entry => key(entry.title).includes(search)) : [];
      $("midi-shelf").hidden = !matches.length;
      $("midi-references").innerHTML = matches.map(entry => `<li>
        <button class="review-button midi-open" type="button" data-midi-open="${escape(entry.id)}">${escape(entry.title)}</button>
        <button class="icon-button" type="button" data-midi-remove="${escape(entry.id)}" aria-label="${escape(t("midiRemove"))}" title="${escape(t("midiRemove"))}">
          <img class="icon" src="icons/trash.svg" alt="">
        </button>
      </li>`).join("");
      return { matched: matches.length, total: entries.length };
    }

    function open(action, id = "", options = {}) {
      if ($("midi-practice").open) $("midi-practice").close();
      stop();
      practice = { request: ++request, active: -1, position: 0, playing: false };
      $("midi-title").textContent = t("midiShelf");
      $("midi-status").textContent = t("midiLoading");
      $("midi-tools").hidden = true;
      $("midi-by-line-label").hidden = true;
      $("midi-save-alignment").hidden = true;
      $("midi-save-alignment").disabled = false;
      $("midi-lines").replaceChildren();
      $("midi-practice").showModal();
      send(action, { id, request, ...options });
    }

    function control(action, args = {}) {
      if (practice) send(action, { request: practice.request, ...args });
    }

    function close() {
      if (!practice) return;
      control("midiClose");
      practice = null;
      $("midi-lines").replaceChildren();
      if ($("midi-practice").open) $("midi-practice").close();
    }

    function updatePlayback() {
      const { playing, position, duration, lines } = practice;
      $("midi-play").textContent = t(playing ? "pause" : "midiPlay");
      const slider = $("midi-position");
      slider.value = String(position);
      const time = value => `${Math.floor(value / 60)}:${String(Math.floor(value % 60)).padStart(2, "0")}`;
      $("midi-timing").textContent = `${time(position)} / ${time(duration)}`;
      let next = practice.active;
      if (next >= 0 && lines[next].seconds > position) next = -1;
      while (next + 1 < lines.length && lines[next + 1].seconds <= position) next++;
      if (next === practice.active) return;
      const buttons = $("midi-lines").children;
      if (practice.active >= 0) buttons[practice.active].removeAttribute("aria-current");
      practice.active = next;
      if (next >= 0) {
        buttons[next].setAttribute("aria-current", "true");
        buttons[next].scrollIntoView({ block: "nearest" });
      }
    }

    function receive(event) {
      if (event.type === "midiList" || event.type === "initial") {
        entries = event.entries ?? event.midiPractices ?? [];
        if (event.type === "midiList") renderList();
        return;
      }
      if (scoreLine && event.request === scoreLine.request) {
        const line = scoreLine;
        if (event.type === "midiReady") {
          const start = event.lines[line.index];
          line.end = event.lines[line.index + 1]?.seconds ?? (event.lines.length === event.lyricCount ? event.duration : null);
          if (start?.text !== line.text || line.end == null) {
            finishScoreLine("unavailable");
            return;
          }
          send("midiRate", { request: line.request, rate: getSpeed() });
          send("midiPlayLine", { request: line.request, seconds: start.seconds, until: line.end });
        } else if (event.type === "midiProgress") {
          if (!event.playing && (!line.paused || event.position >= line.end - 0.005)) {
            finishScoreLine("idle");
          } else {
            const stage = event.playing ? "playing" : "paused";
            if (stage !== line.stage) {
              line.stage = stage;
              line.onChange(stage);
            }
          }
        } else if (event.type === "midiError" || event.type === "midiCancelled") {
          finishScoreLine("unavailable");
        }
        return;
      }
      if (!practice || event.request !== practice.request) return;
      if (event.type === "midiReady") {
        practice.lines = event.lines;
        practice.duration = event.duration;
        practice.editing = Boolean(event.editing);
        practice.byLine = Boolean(event.score && event.lines.length && !event.editing);
        $("midi-title").textContent = event.title;
        $("midi-status").textContent = event.editing
          ? t(event.lines.length < event.lyricCount ? "scoreAlignPartial" : "scoreAlignDraft", event.lines.length, event.lyricCount)
          : !event.lines.length ? t("scoreNoSync")
          : event.score && event.lines.length < event.lyricCount ? t("scoreAlignPartial", event.lines.length, event.lyricCount) : "";
        $("midi-tools").hidden = false;
        $("midi-by-line-label").hidden = !practice.byLine;
        $("midi-by-line").checked = practice.byLine;
        $("midi-save-alignment").hidden = !event.editing;
        $("midi-position").max = String(event.duration);
        $("midi-speed").value = String(getSpeed());
        $("midi-lines").innerHTML = event.lines.map((line, index) => {
          const button = `<button class="plain-button midi-line" type="button" lang="ja" data-midi-line="${index}">${escape(line.text)}</button>`;
          if (!event.editing) return button;
          return `<div class="midi-line-edit">${button}<input class="form-field" aria-label="${escape(t("scoreAlignTimeLabel", index + 1))}"
            type="number" min="0" max="${event.duration.toFixed(2)}" step="0.01" value="${line.seconds.toFixed(2)}" data-alignment-line="${index}"></div>`;
        }).join("");
        control("midiRate", { rate: getSpeed() });
        updatePlayback();
        $("midi-play").focus({ preventScroll: true });
      } else if (event.type === "midiProgress" && practice.lines) {
        practice.position = event.position;
        practice.playing = event.playing;
        updatePlayback();
      } else if (event.type === "midiError") {
        $("midi-save-alignment").disabled = false;
        $("midi-status").textContent = t(event.key);
        if (!practice.lines) $("midi-close").focus({ preventScroll: true });
      } else if (event.type === "midiCancelled" || event.type === "midiAlignmentSaved") {
        close();
      }
    }

    function stopScoreLine() {
      if (!scoreLine) return;
      const id = scoreLine.request;
      scoreLine = null;
      send("midiClose", { request: id });
    }

    function finishScoreLine(stage) {
      const onChange = scoreLine.onChange;
      stopScoreLine();
      onChange(stage);
    }

    function playScoreLine(id, index, text, onChange) {
      close();
      stopScoreLine();
      scoreLine = { request: ++request, index, text, onChange };
      send("midiOpenScore", { request: scoreLine.request, id });
    }

    function pauseScoreLine(paused) {
      if (!scoreLine || scoreLine.end == null) return;
      scoreLine.paused = paused;
      send(paused ? "midiPause" : "midiPlayLine", { request: scoreLine.request, until: scoreLine.end });
    }

    $("import-midi").addEventListener("click", () => open("midiImport"));
    $("midi-close").addEventListener("click", close);
    $("midi-practice").addEventListener("close", () => { if (!$("midi-practice").open) close(); });
    $("midi-play").addEventListener("click", () => {
      let until;
      if (practice?.byLine && !practice.playing) {
        const first = practice.lines[0].seconds;
        const restart = practice.position >= practice.duration - 0.02;
        const position = restart || practice.position < first ? first : practice.position;
        if (position !== practice.position) control("midiSeek", { seconds: position });
        until = practice.lines.find(line => line.seconds > position + 0.04)?.seconds;
      }
      control("midiToggle", until === undefined ? {} : { until });
    });
    $("midi-by-line").addEventListener("change", event => {
      if (practice) practice.byLine = event.target.checked;
    });
    $("midi-save-alignment").addEventListener("click", () => {
      if (!practice?.editing) return;
      $("midi-save-alignment").disabled = true;
      control("midiSaveAlignment", { times: practice.lines.map(line => line.seconds) });
    });
    $("midi-position").addEventListener("change", event => control("midiSeek", { seconds: Number(event.target.value) }));
    $("midi-speed").addEventListener("change", event => control("midiRate", { rate: Number(event.target.value) }));
    $("midi-lines").addEventListener("click", event => {
      const index = event.target.closest("[data-midi-line]")?.dataset.midiLine;
      if (index != null && practice?.lines?.[index]) control("midiSeek", { seconds: practice.lines[index].seconds });
    });
    $("midi-lines").addEventListener("change", event => {
      const index = Number(event.target.dataset.alignmentLine);
      const current = practice?.editing ? practice.lines[index] : null;
      if (!current) return;
      const seconds = event.target.valueAsNumber;
      const before = practice.lines[index - 1]?.seconds ?? -0.05;
      const after = practice.lines[index + 1]?.seconds ?? practice.duration + 0.05;
      if (!Number.isFinite(seconds) || seconds < 0 || seconds >= practice.duration ||
          seconds < before + 0.0499 || seconds > after - 0.0499) {
        event.target.value = current.seconds.toFixed(2);
        $("midi-status").textContent = t("scoreAlignInvalidTime");
        return;
      }
      current.seconds = seconds;
      control("midiSeek", { seconds });
    });
    $("midi-references").addEventListener("click", event => {
      const button = event.target.closest("button");
      if (button?.dataset.midiOpen) open("midiOpen", button.dataset.midiOpen);
      if (button?.dataset.midiRemove) send("midiRemove", { id: button.dataset.midiRemove });
    });
    return { receive, renderReferences, close, playScoreLine, pauseScoreLine, stopScoreLine,
      setScoreLineRate: rate => { if (scoreLine) send("midiRate", { request: scoreLine.request, rate }); },
      openScore: (id, title, align = false) =>
      open("midiOpenScore", id, align ? { title, align } : { title }) };
  }

  window.ReaderMIDILyrics = Object.freeze({ setup });
})();

