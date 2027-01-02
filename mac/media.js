// Finds the video of a page for the video tools. Runs in every frame, in a world of its own.
(() => {
  const min = 0.25, max = 3;
  const id = crypto.getRandomValues(new Uint32Array(2)).join('-'); // Tells the frames of a page apart
  const keys = { Period: 'faster', Comma: 'slower', Digit0: 'normal', KeyP: 'float', KeyD: 'download' };
  const send = (message) => webkit.messageHandlers.media.postMessage({ id, ...message });
  const isFloating = (video) => video.webkitPresentationMode === 'picture-in-picture';
  let roots = []; // Players inside web components, as on Reddit
  let ticks = 0;
  let told = '';
  let chosen = null; // The speed for all videos of this page, once one was picked
  let loadedAt = 0;

  function findRoots(from = document) {
    const found = [];
    for (const { shadowRoot } of from.querySelectorAll('*')) if (shadowRoot) found.push(shadowRoot, ...findRoots(shadowRoot));
    return found;
  }

  function area(video) {
    const { width, height } = video.getBoundingClientRect();
    return width >= 200 && height >= 100 ? Math.round(width * height) : 0;
  }

  // Not one without anything to play, and not a silent clip that only decorates the page.
  function isReal(video) {
    if (isFloating(video)) return true;
    if (video.readyState === 0 && !video.currentSrc) return false;
    return area(video) > 0 && !(video.muted && video.loop && video.autoplay && !video.controls);
  }

  // The one that floats, then one that plays, then the largest.
  function findVideo() {
    return [document, ...roots].flatMap((root) => [...root.querySelectorAll('video')]).filter(isReal)
      .sort((a, b) => isFloating(b) - isFloating(a) || a.paused - b.paused || area(b) - area(a))[0];
  }

  // For the play button on the tab. Also music, and a video that is small or hidden. A short sound is only a signal.
  function findTrack() {
    return [document, ...roots].flatMap((root) => [...root.querySelectorAll('video, audio')])
      .filter((item) => item.readyState > 0 && !(item.muted && item.loop) && ((item instanceof HTMLVideoElement && isReal(item)) || (!item.muted && item.duration >= 30 && (item.currentTime > 0 || !item.paused))))
      .sort((a, b) => a.paused - b.paused || area(b) - area(a))[0];
  }

  // What the page does for the next key of a keyboard (see Media.swift), or else the button of YouTube, its Shorts or YouTube Music.
  const ask = () => !document.dispatchEvent(new Event('simple-browser-next-ask', { cancelable: true }));
  const findNext = () => /(^|\.)youtube\.com$/.test(location.hostname)
    && [...document.querySelectorAll('.ytp-next-button, #navigation-button-down button, ytmusic-player-bar .next-button')]
      .find((button) => button.getClientRects().length > 0 && !button.disabled && button.ariaDisabled !== 'true');

  // Where the page loaded its videos from, for sites that yt-dlp doesn't know. Lists are the ones that name the small parts of a stream.
  const address = () => location.href.split('#')[0];
  let here = address();
  let since = 0; // What was loaded before this belongs to an earlier address of the same page
  let loaded = [];
  let before = { src: '', loaded: [] };

  function checkAddress() {
    if (address() === here) return;
    here = address();
    since = performance.now() - 1000; // Some sites load the next video just before they change the address
    before = { src: findVideo()?.currentSrc, loaded };
    loaded = loaded.filter(({ time }) => time >= since);
  }

  function addLoaded(entries) {
    checkAddress();
    for (const { name, responseEnd: time } of entries) {
      const [, kind] = /^https?:[^?#]+\.(m3u8|mpd|mp4|m4v|mov|webm)(?:[?#]|$)/i.exec(name) ?? [];
      if (!kind || time < since || loaded.some(({ url }) => url === name)) continue;
      const list = /m3u8|mpd/i.test(kind);
      if (list || loaded.length < 100) loaded.push({ url: name, time, list });
    }
  }

  function tell(again) {
    const video = findVideo();
    const track = findTrack();
    const state = video ? { area: area(video), playing: !video.paused, speed: video.playbackRate, floating: isFloating(video) } : {};
    if (track) Object.assign(state, { track: track.paused ? 'paused' : 'playing', hasNext: ask() || !!findNext() });
    const now = JSON.stringify(state);
    if (now === told && !((video || track) && again === true)) return; // Listeners pass their event here
    told = now;
    send(state);
  }

  function look() {
    checkAddress();
    if (document.hidden && told) return;
    const again = ticks++ % 3 === 0; // The app forgets a frame that it doesn't hear from
    if (again) {
      const known = new Set(roots);
      roots = findRoots();
      for (const root of roots) if (!known.has(root)) watch(root);
    }
    tell(again);
  }

  // Sites set the speed back when the next video starts.
  function keepSpeed({ target }) {
    if (!(target instanceof HTMLVideoElement)) return tell();
    if (chosen !== null) {
      loadedAt = Date.now();
      if (target.playbackRate !== chosen) target.playbackRate = chosen;
    }
    tell();
  }

  // A speed picked in the site's own player wins, but not the one set while a video loads.
  function onSpeed({ target }) {
    if (!(target instanceof HTMLVideoElement)) return;
    if (chosen !== null && target.playbackRate !== chosen) {
      if (target.readyState === 0 || Date.now() - loadedAt < 1000) target.playbackRate = chosen;
      else chosen = target.playbackRate;
    }
    tell();
  }

  const watched = new WeakSet();
  function watch(root) {
    if (watched.has(root)) return;
    watched.add(root);
    for (const type of ['emptied', 'loadeddata', 'playing']) root.addEventListener(type, keepSpeed, true);
    for (const type of ['pause', 'webkitpresentationmodechanged']) root.addEventListener(type, tell, true);
    root.addEventListener('ratechange', onSpeed, true);
  }

  // Called by the app. They answer false if there is nothing to do it with.
  globalThis.setSpeed = (speed) => {
    const video = findVideo();
    if (!video) return false;
    chosen = Math.min(max, Math.max(min, speed));
    video.playbackRate = chosen;
    tell();
    return true;
  };
  globalThis.toggleFloat = () => {
    const video = findVideo();
    if (!video) return false;
    if (isFloating(video)) { video.webkitSetPresentationMode('inline'); return true; }
    video.disablePictureInPicture = false; // Some sites turn it off
    if (!video.webkitSupportsPresentationMode?.('picture-in-picture')) return false;
    video.webkitSetPresentationMode('picture-in-picture');
    return true;
  };

  globalThis.togglePlay = () => {
    const track = findTrack();
    if (track?.paused) track.play().catch(() => {});
    else track?.pause();
  };

  globalThis.replay = () => {
    const track = findTrack();
    if (!track) return;
    track.currentTime = 0;
    track.play().catch(() => {});
  };
  globalThis.playNext = () => {
    if (ask()) document.dispatchEvent(new Event('simple-browser-next'));
    else findNext()?.click();
  };

  globalThis.getSources = () => {
    const video = findVideo();
    if (!video) return null;
    addLoaded(performance.getEntriesByType('resource'));
    const src = video.currentSrc;
    // Also when only the address changed, and the video went on.
    const found = !loaded.length && src && src === before.src ? before.loaded : loaded;
    const lists = found.filter(({ list }) => list);
    const urls = (lists.length ? lists : found).map(({ url }) => url);
    if (/^https?:/.test(src)) urls.unshift(src);
    return { urls: [...new Set(urls)].slice(0, 4), page: address(), agent: navigator.userAgent };
  };

  addEventListener('keydown', (event) => {
    const key = keys[event.code];
    const target = event.composedPath()[0];
    if (!key || !event.isTrusted || !event.altKey || event.ctrlKey || event.metaKey || (event.shiftKey && !/Period|Comma/.test(event.code))) return;
    if (event.repeat && !/faster|slower/.test(key)) return;
    if (target.isContentEditable || target.matches?.('input, textarea, select')) return;
    if (findVideo()) {
      event.preventDefault();
      event.stopImmediatePropagation();
    } else if (!document.querySelector('iframe') && window === top) return; // The video can be in another frame
    send({ key });
  }, true);

  // After going back, the app can clear its list just after the page is shown.
  addEventListener('pageshow', () => { look(); setTimeout(() => tell(true), 500); });
  document.addEventListener('visibilitychange', () => { told = ''; look(); });
  document.addEventListener('simple-browser-next-changed', () => tell());
  watch(document);
  new PerformanceObserver((list) => addLoaded(list.getEntries())).observe({ type: 'resource', buffered: true });
  setInterval(look, 1000);
})();
