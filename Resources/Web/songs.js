(() => {
  "use strict";

  function scoreFor(article) {
    const imported = article?.category === "import";
    const score = imported ? article.importedScore : article?.song;
    if (!score || !Number.isFinite(score.bpm) || score.bpm < 40 || score.bpm > 200
      || !Array.isArray(score.phrases) || !score.phrases.length || score.phrases.length > 160) return null;
    if (imported) {
      if (!Array.isArray(score.vocals) || !score.vocals.length || score.vocals.length > 24
        || score.vocals.length * score.phrases.length > 160
        || score.vocals.some(verse => !Array.isArray(verse) || verse.length !== score.phrases.length)) return null;
    } else if (article.category !== "songs" || !article.paragraphs?.length || article.paragraphs.length > 24
      || article.paragraphs.length * score.phrases.length > 160
      || article.paragraphs.some(verse => verse.length !== score.phrases.length)) return null;
    const validNotes = phrase => Array.isArray(phrase) && phrase.length > 0 && phrase.length <= 64
      && phrase.every(note => Array.isArray(note) && note.length === 2
        && Number.isInteger(note[0]) && (note[0] === 0 || (note[0] >= 36 && note[0] <= 96))
        && Number.isFinite(note[1]) && note[1] >= 0.0625 && note[1] <= 8)
      && phrase.reduce((beats, note) => beats + note[1], 0) <= 24;
    return score.phrases.every(validNotes) ? score : null;
  }

  function createPlayer(onChange) {
    let current = null;

    function stop() {
      if (!current) return;
      clearTimeout(current.timer);
      current.context.close().catch(() => {});
      current = null;
    }

    function scheduleTone(context, pitch, start, seconds) {
      const voice = context.createOscillator();
      const volume = context.createGain();
      const release = start + seconds * 0.96;
      voice.type = "triangle";
      voice.frequency.value = 440 * 2 ** ((pitch - 69) / 12);
      volume.gain.setValueAtTime(0.001, start);
      volume.gain.linearRampToValueAtTime(0.13, start + Math.min(0.028, seconds / 3));
      volume.gain.exponentialRampToValueAtTime(0.001, release);
      voice.connect(volume).connect(context.destination);
      voice.start(start);
      voice.stop(release);
    }

    async function play(score, verseCount, speed, follow) {
      stop();
      let session;
      try {
        const context = new AudioContext();
        session = { context, timer: 0 };
        current = session;
        await context.resume();
        if (current !== session) return;

        const secondsPerBeat = 60 / (score.bpm * speed);
      const lineCount = (score.vocals?.length ?? verseCount) * score.phrases.length;
        function next(index) {
          if (index === lineCount) {
            stop();
            onChange(null);
            return;
          }
          const phrase = score.phrases[index % score.phrases.length];
          let seconds = 0;
          const start = context.currentTime + 0.04;
          for (const [pitch, beats] of phrase) {
            const duration = secondsPerBeat * beats;
            if (pitch !== 0) scheduleTone(context, pitch, start + seconds, duration);
            seconds += duration;
          }
          onChange({ index, follow, phase: "listen" });
          session.timer = setTimeout(() => {
            if (current !== session) return;
            if (follow) {
              onChange({ index, follow, phase: "sing" });
              session.timer = setTimeout(() => {
                if (current === session) next(index + 1);
              }, (seconds + 0.55) * 1000);
            } else {
              next(index + 1);
            }
          }, (seconds + 0.04) * 1000);
        }
        next(0);
      } catch {
        if (session && current !== session) return;
        stop();
        onChange({ error: true });
      }
    }

    return { play, stop };
  }

  globalThis.ReaderSongs = { scoreFor, createPlayer };
})();
