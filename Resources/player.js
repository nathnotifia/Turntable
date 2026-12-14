// Evaluated only in YouTube Music. Return plain data, even when Safari's tab is in the background.
(request => {
  if (location.origin !== "https://music.youtube.com") return "";
  const bar = document.querySelector("ytmusic-player-bar");
  const text = el => el?.textContent?.trim() || "";
  const find = sel => bar?.querySelector(sel);
  const title = text(find(".title"));
  if (!title && !document.querySelector("ytmusic-search-box input#input")) return "";
  const artist = text(find(".byline a")) || text(find(".byline")).split(" • ")[0];
  const art = find("img#image, img.image, img")?.src || "";
  const media = document.querySelector("#movie_player video, ytmusic-player video, video");
  const play = find("#play-pause-button button, button#play-pause-button");
  const playing = media ? !media.paused && !media.ended :
    /pause/i.test(play?.getAttribute("aria-label") || find("#play-pause-button")?.title || "");
  const rating = find("ytmusic-like-button-renderer")?.getAttribute("like-status");
  const thumb = which => find(`#button-shape-${which} button, ytmusic-like-button-renderer .${which} button, #${which}-button button`);
  const pressed = name => thumb(name)?.getAttribute("aria-pressed") === "true";
  const track = JSON.stringify([title, artist, art]);
  const duration = Number.isFinite(media?.duration) && media.duration > 0 ? media.duration : 0;
  const position = Number.isFinite(media?.currentTime) ? media.currentTime : 0;
  const speed = playing && !media?.seeking && media?.readyState >= 3 ? media.playbackRate : 0;
  const receiptKey = Symbol.for("Turntable.playlistReceipt");
  document[receiptKey]?.check?.();
  // A page-local id keeps the native cache scoped to this tab. Rotate it if
  // the visible account avatar changes. No account or image URL leaves the page.
  const pickerKey = Symbol.for("Turntable.picker");
  const avatar = document.querySelector("ytmusic-nav-bar ytmusic-settings-button img")?.src || "";
  if (document[pickerKey]?.avatar !== avatar)
    document[pickerKey] = {avatar, scope:crypto.randomUUID()};
  const scope = document[pickerKey].scope;
  const state = {title, artist, art, track, playing, duration, position, speed, scope,
    receipt: document[receiptKey]?.result,
    liked: rating === "LIKE" || pressed("like"), disliked: rating === "DISLIKE" || pressed("dislike")};
  // Missing controls while a new track loads are not evidence of an unlike.
  state.likeOff = !state.liked && (thumb("like")?.getAttribute("aria-pressed") === "false" ||
    rating === "INDIFFERENT" || rating === "DISLIKE");
  // A browsed playlist alone says nothing about where playback came from.
  const guideId = el => {
    const data = el?.data;
    const endpoint = data?.playNavigationEndpoint || el?.querySelector?.("ytmusic-play-button-renderer")?.data?.playNavigationEndpoint;
    return endpoint?.watchPlaylistEndpoint?.playlistId || endpoint?.watchEndpoint?.playlistId ||
      data?.navigationEndpoint?.browseEndpoint?.browseId?.replace(/^VL/, "");
  };
  const libraryID = row => row?.data?.navigationEndpoint?.browseEndpoint?.browseId?.replace(/^VL/, "") || guideId(row);
  const removalAction = item => {
    const edit = item?.serviceEndpoint?.playlistEditEndpoint;
    const action = edit?.actions?.length === 1 && edit.actions[0];
    if (action?.action === "ACTION_REMOVE_VIDEO" && action.setVideoId)
      return {id:edit.playlistId, entry:action.setVideoId, video:action.removedVideoId};
  };
  const sourceRow = () => {
    if (!playing || !title) return;
    const movie = document.querySelector("#movie_player");
    if (!movie || movie.classList?.contains("ad-showing")) return;
    const current = movie.getVideoData?.();
    const video = current?.video_id || current?.videoId;
    if (!/^[\w-]{11}$/.test(video || "")) return;
    const queue = document.querySelector("ytmusic-player-queue #contents ytmusic-player-queue-item[selected]");
    const raw = queue?.data;
    const selected = raw?.playlistPanelVideoRenderer || raw?.content?.playlistPanelVideoRenderer || raw;
    const watch = selected?.navigationEndpoint?.watchEndpoint;
    if ((selected?.videoId && selected.videoId !== video) || (watch?.videoId && watch.videoId !== video)) return;
    if (document.querySelector("ytmusic-player-queue #automix-contents ytmusic-player-queue-item[selected]")) return;
    const active = [...document.querySelectorAll('ytmusic-guide-entry-renderer[play-button-state="playing"]')];
    if (active.length > 1) return;
    const guide = active[0];
    const link = location.pathname === "/watch" ? new URLSearchParams(location.search) : null;
    const guideSource = guideId(guide) || (guide?.hasAttribute?.("active") && location.pathname === "/playlist"
      ? new URLSearchParams(location.search).get("list") : null);
    const sources = [watch?.playlistId, current?.playlistId, movie.getPlaylistId?.(), guideSource,
      link?.get("v") === video ? link.get("list") : null].filter(Boolean);
    const id = sources[0];
    if (!/^PL[\w-]{10,100}$/.test(id || "") || sources.some(x=>x !== id)) return;

    // Match the actual playlist entry, including its per-copy ID for duplicates.
    const entry = watch?.playlistSetVideoId || selected?.playlistSetVideoId;
    const rows = document.querySelectorAll('ytmusic-playlist-shelf-renderer .title a[href*="v='+video+'"]');
    const found = [];
    for (const anchor of rows) {
      const url = new URL(anchor.getAttribute("href"),location.origin);
      if (url.searchParams.get("v") !== video || url.searchParams.get("list") !== id || text(anchor) !== title) continue;
      const row = anchor.closest("ytmusic-responsive-list-item-renderer");
      // Popup dialogs can mark the page aria-hidden while the menu is open.
      if (!row || row.closest("[hidden]")) continue;
      const data = row.data;
      const details = data?.playlistItemData;
      if (details?.videoId && details.videoId !== video) continue;
      const actions = data?.menu?.menuRenderer?.items || row.querySelector("ytmusic-menu-renderer")?.data?.items || [];
      const remove = actions.map(x=>removalAction(x.menuServiceItemRenderer)).find(a=>a?.id === id);
      if (!remove || (remove.video && remove.video !== video) || (entry && entry !== remove.entry) ||
          (details?.playlistSetVideoId && details.playlistSetVideoId !== remove.entry)) continue;
      const button = row.querySelector('ytmusic-menu-renderer button[aria-label="Action menu"]');
      if (button && !button.disabled) found.push({row,button,entry:remove.entry});
    }
    if (found.length !== 1) return;
    const hit = found[0];
    const header = hit.row.closest("ytmusic-browse-response, ytmusic-section-list-renderer")?.querySelector("ytmusic-responsive-header-renderer h1, ytmusic-detail-header-renderer .title");
    const onPlaylist = location.pathname === "/playlist" && new URLSearchParams(location.search).get("list") === id;
    const name = (guideSource === id && text(guide?.querySelector(".title"))) || text(header) ||
      (onPlaylist && text(document.querySelector("ytmusic-responsive-header-renderer h1, ytmusic-detail-header-renderer .title")));
    if (!name || document[pickerKey].removed === hit.entry + ":" + id) return;
    return {...hit, info:{name,playlistID:id,video,entry:hit.entry,scope,track}};
  };
  let source;
  try { source = sourceRow(); } catch { /* A partially loaded player has no verified playlist. */ }
  state.source = source?.info;
  const reply = extra => JSON.stringify({...state, ...extra});
  if (!request) {
    // The guide is already loaded, even when the popup has never been opened.
    // It can also contain read-only playlists. Names here are suggestions only.
    const picker = document[pickerKey];
    if (!picker.suggestions?.length || Date.now() - picker.updated > 15000) {
      const entries = document.querySelectorAll("ytmusic-guide-entry-renderer[play-button-state]");
      const named = [...entries].filter(el => text(el.querySelector(".title")));
      picker.suggestions = named.map(el => text(el.querySelector(".title")));
      picker.libraryIDs = named.map(el => libraryID(el) || "");
      // Build the catalog from this tab. Keep mixes when the user leaves
      // Home, and drop them with the rest of the picker on profile change.
      const artwork = row => {
        const src = row.querySelector("img")?.src;
        return src?.startsWith("https://") && src.length <= 2048 ? src : "";
      };
      const library = named.map((row,i)=>({
        id:picker.libraryIDs[i], name:picker.suggestions[i], art:artwork(row)
      })).filter(entry=>entry.id);
      const mixes = new Map();
      for (const tile of document.querySelectorAll("ytmusic-two-row-item-renderer")) {
        const link = tile.querySelector?.('a[href*="playlist?list="]');
        const href = link?.getAttribute("href");
        if (!href) continue;
        let url;
        try { url = new URL(href,location.origin); } catch { continue; }
        const id = url.searchParams.get("list");
        const name = text(tile.querySelector(".title")) || text(link);
        if (url.origin === location.origin && url.pathname === "/playlist" && name &&
            /^RDTMAK[\w-]{12,110}$/.test(id || "")) {
          mixes.set(id,{id,name,art:artwork(tile)});
        }
      }
      picker.collections = {library,mixes:mixes.size ? [...mixes.values()].slice(0,50) :
        (picker.collections?.mixes || [])};
      picker.updated = Date.now();
    }
    return (!title ? "I" : playing ? "P" : "S") + reply({suggestions:picker.suggestions,libraryIDs:picker.libraryIDs,collections:picker.collections});
  }
  if (request.scope && request.scope !== scope) return reply({error:"YouTube Music tab changed"});
  const trackList = ["queue","playQueued","openTracks","tracks","moreTracks","playListed"].includes(request.cmd);
  const browsing = trackList || ["searchMusic","matches","clearSearch","playResult","playCatalog","playCollection","playMix","waitMix"].includes(request.cmd);
  if (!browsing && (!title || request.track !== track)) return reply({error:"Track changed"});
  if (request.cmd === "seek") {
    if (!duration || !Number.isFinite(request.seconds)) return reply({error:"Seeking unavailable"});
    const seconds = Math.min(Math.max(0, duration - 0.1), Math.max(0, request.seconds));
    try {
      media.currentTime = seconds;
      return reply({position:media.currentTime});
    } catch {
      return reply({error:"Couldn’t seek in Safari"});
    }
  }
  const click = el => {
    if (!el || el.disabled || el.getAttribute("aria-disabled") === "true") return false;
    el.click();
    return true;
  };
  const cmd = request.cmd;
  if (browsing) {
    const picker = document[pickerKey];
    const box = document.querySelector("ytmusic-search-box");
    const input = box?.querySelector("input#input");
    const change = value => {
      input.value = value;
      input.dispatchEvent(new Event("input", {bubbles:true, composed:true}));
    };
    const cleanup = () => {
      const owned = picker.search;
      delete picker.search;
      if (!owned || !input || input.value !== owned.query) return;
      if (owned.original !== input.value) change(owned.original);
      input.blur();
    };
    if (cmd === "clearSearch") {
      cleanup();
      return reply();
    }
    const playItem = (control, row) => {
      if (control?.getAttribute("state") === "playing" || row?.getAttribute("play-button-state") === "playing")
        return reply({phase:"started"});
      if (!click(control?.querySelector?.(".content-wrapper") || control)) return reply({error:"Play button unavailable"});
      return reply({phase:"started"});
    };
    // Use the existing queue and playlist controls. Do not navigate the tab
    // on a poll, and never identify a play target by title or position alone.
    if (trackList) {
      const inQueue = cmd === "queue" || cmd === "playQueued";
      const choose = cmd === "playQueued" || cmd === "playListed";
      const changed = () => reply({error:inQueue ? "Queue changed. Refresh to try again." : "Playlist changed. Reopen it."});
      const waiting = () => choose ? changed() : reply({phase:"loadingTracks"});
      if (!request.scope) return changed();
      const picture = (el, data) => {
        const img = el.querySelector("yt-img-shadow img, img#img, img");
        const src = img?.currentSrc || img?.src;
        if (src?.startsWith("https://")) return src;
        const thumbs = data?.thumbnail?.thumbnails || data?.thumbnail?.musicThumbnailRenderer?.thumbnail?.thumbnails;
        return thumbs?.find(t=>t.width >= 60)?.url || thumbs?.[0]?.url;
      };
      const items = [];
      let more = false;
      if (inQueue) {
        const queue = document.querySelector("ytmusic-player-queue");
        if (!queue || !title || (choose && request.track !== track)) return waiting();
        const movie = document.querySelector("#movie_player");
        if (movie?.classList?.contains("ad-showing")) return waiting();
        const currentVideo = movie?.getVideoData?.();
        const actual = currentVideo?.video_id || currentVideo?.videoId;
        const rows = [...queue.querySelectorAll("ytmusic-player-queue-item")];
        const unpack = item => {
          const raw = item?.playlistPanelVideoWrapperRenderer?.primaryRenderer ||
            item?.automixPreviewVideoRenderer?.content || item?.content || item;
          return raw?.playlistPanelVideoRenderer || raw?.automixPlaylistVideoRenderer || raw;
        };
        const video = data => data?.videoId || data?.navigationEndpoint?.watchEndpoint?.videoId;
        const label = value => (typeof value === "string" ? value :
          value?.simpleText || value?.runs?.map(run=>run.text).join("") || "").trim();
        const rowInfo = row => unpack(row?.data);
        const selected = rows.filter(row=>row.hasAttribute("selected"));
        const current = selected.length === 1 ? selected[0] : rows.find(row=>row.getAttribute("play-button-state") === "playing");
        const start = rows.indexOf(current);
        const rowTitle = row => text(row?.querySelector(".song-title, .title")) || label(rowInfo(row)?.title);
        const valid = data => data?.isPlayable !== false && data?.unplayableText == null;
        const disabled = row => row?.hasAttribute("disabled") || row?.getAttribute("aria-disabled") === "true";
        const isAuto = row => !!row?.closest?.("#automix-contents");
        const toggle = queue.querySelector?.('tp-yt-paper-toggle-button[aria-checked], [role="switch"][aria-checked]');
        const autoContainer = queue.querySelector?.("#automix-contents");
        let model;
        try { model = queue.getState?.()?.queue; } catch { /* Rendered rows are a fallback. */ }
        const autoOff = model?.isAutoplayEnabled === false || toggle?.getAttribute("aria-checked") === "false" ||
          (model?.isAutoplayEnabled !== true && autoContainer?.hidden === true);
        const add = (data,row,kind,index,anchor) => {
          if (!valid(data) || disabled(row)) return;
          const name = label(data?.title) || rowTitle(row);
          if (!name) return;
          const artist = label(data?.shortBylineText) || label(data?.longBylineText) || text(row?.querySelector(".byline"));
          const duration = label(data?.lengthText) || text(row?.querySelector(".duration"));
          const key = video(data), entry = data?.playlistSetVideoId || data?.navigationEndpoint?.watchEndpoint?.playlistSetVideoId;
          const id = JSON.stringify([kind,anchor,index,key,entry,name,artist,duration]);
          const art = row ? picture(row,data) : data?.thumbnail?.thumbnails?.find(t=>t.width >= 60)?.url;
          items.push({row,kind,index,item:{id,name,artist,duration,art,video:key}});
        };

        // The panel only draws part of the queue in a background tab.
        // Read ordered player entries first, including paired song/video rows.
        const list = model?.items;
        const index = model?.selectedItemIndex;
        const hasModel = Array.isArray(list) && Number.isInteger(index) && index >= 0 && index < list.length;
        let endKnown = false;
        if (hasModel) {
          const live = unpack(list[index]);
          const ids = [video(live),...(list[index]?.playlistPanelVideoWrapperRenderer?.counterpart || [])
            .map(x=>video(unpack(x.counterpartRenderer)))].filter(Boolean);
          const aligned = actual && ids.length ? ids.includes(actual) : label(live?.title) === title;
          if (!aligned) return waiting();
          const anchor = [index,actual || video(live)];
          const rendered = new Map();
          for (const row of rows.slice(start+1)) {
            const key = video(rowInfo(row));
            if (key) {
              const group = (isAuto(row) ? "auto:" : "main:")+key;
              rendered.set(group, rendered.has(group) ? null : row);
            }
          }
          const addFromModel = (raw,i,kind) => {
            const data = unpack(raw);
            const key = video(data);
            if (!key || !valid(data)) return;
            const row = rendered.get(kind+":"+key);
            add(data,row,kind,i,anchor);
          };
          for (let i=index+1; i<list.length && items.length<100; i++) addFromModel(list[i],i,"main");
          const auto = Array.isArray(model.automixItems) ? model.automixItems : [];
          if (!autoOff) {
            for (let i=0; i<auto.length && items.length<100; i++) addFromModel(auto[i],i,"auto");
          }
          endKnown = index === list.length-1 && (autoOff || !auto.length) &&
            !model.isLoading && !model.isLoadingMore && !model.continuation && !model.continuations?.length;
        }
        // Older Music layouts may only expose the queue's rendered controls.
        // Check the selected row before treating anything after it as upcoming.
        const now = video(rowInfo(current));
        const anchored = start >= 0 && (now && actual ? now === actual : rowTitle(current) === title);
        if (!items.length && anchored) {
          for (let i=start+1; i<rows.length && items.length<100; i++) {
            const row = rows[i];
            if (row.hasAttribute("hidden") || (isAuto(row) && autoOff)) continue;
            add(rowInfo(row),row,"row",i,[start,now || actual]);
          }
        }

        if (!items.length) {
          if (choose) return changed();
          const next = find(".next-button button, button.next-button");
          const noNext = next?.disabled || next?.getAttribute("aria-disabled") === "true";
          const more = !autoOff && !!model?.automixItems?.length;
          const loading = model?.isLoading || model?.isLoadingMore || queue.getAttribute?.("aria-busy") === "true";
          const partial = model?.items?.length && !hasModel;
          if (loading || more || partial || (hasModel ? !endKnown : !(anchored && noNext)) ||
              (next && !noNext)) {
            delete picker.queueEnd;
            return waiting();
          }
          // Guard the short gap while a search result or mix is starting.
          const key = JSON.stringify([request.ticket,track,actual,index]);
          if (picker.queueEnd?.key !== key) picker.queueEnd = {key,at:Date.now()};
          if (Date.now()-picker.queueEnd.at < 1100) return waiting();
          return reply({phase:"trackList",songs:[],queueEnded:true});
        }
        delete picker.queueEnd;
        if (choose) {
          const target = items.find(x=>x.item.id === request.resultID && x.item.name === request.query);
          if (!target) return changed();
          if (target.kind === "main" && typeof queue.dispatch === "function") {
            // The index comes from this synchronized read, never the cache.
            try {
              queue.dispatch({type:"SET_INDEX",payload:target.index});
              return reply({phase:"started"});
            } catch { return reply({error:"Couldn’t select that track"}); }
          }
          if (!target.row) return reply({error:"Track hasn’t loaded yet"});
        }
      } else {
        const page = () => location.pathname === "/playlist" && new URLSearchParams(location.search).get("list");
        if (cmd === "openTracks") {
          const guide = [...document.querySelectorAll("ytmusic-guide-entry-renderer[play-button-state]")].filter(el => text(el.querySelector(".title")));
          const row = guide[request.index];
          if (!row || !request.name || text(row.querySelector(".title")) !== request.name || !request.ticket) {
            picker.updated = 0;
            return changed();
          }
          const id = libraryID(row);
          if (id && request.playlistID && id !== request.playlistID) {
            picker.updated = 0;
            return changed();
          }
          picker.listPage = {ticket:request.ticket,name:request.name,id:id || request.playlistID};
          if (!(id && page() === id) && !(row.hasAttribute("active") && page())) {
            const link = row.querySelector("tp-yt-paper-item#item, [role=link], .title");
            if (!click(link)) return reply({error:"Playlist unavailable"});
            return waiting();
          }
        }
        const list = picker.listPage;
        if (!list || request.ticket !== list.ticket || request.name !== list.name) return changed();
        const current = page();
        if (!current || (list.id && current !== list.id)) return waiting();
        const header = document.querySelector("ytmusic-responsive-header-renderer h1, ytmusic-detail-header-renderer .title");
        if (text(header) !== list.name) return waiting();
        list.id = current;
        const shelf = document.querySelector("ytmusic-playlist-shelf-renderer");
        if (!shelf) return waiting();
        const rows = [...shelf.querySelectorAll("ytmusic-responsive-list-item-renderer")];
        if (!rows.length && !shelf.querySelector("ytmusic-message-renderer")) return waiting();
        for (const [i,row] of rows.entries()) {
          const link = row.querySelector(".title a[href*='watch?']");
          if (!link || row.getAttribute("aria-disabled") === "true") continue;
          const url = new URL(link.getAttribute("href"),location.origin);
          const video = url.searchParams.get("v");
          if (url.origin !== location.origin || url.pathname !== "/watch" || url.searchParams.get("list") !== current || !video) continue;
          const name = text(link);
          if (!name) continue;
          const artist = text(row.querySelector("a[href*='channel/'], a[href*='browse/UC']")) ||
            text(row.querySelector(".secondary-flex-columns yt-formatted-string, yt-formatted-string.flex-column:not(.title)")).split(" • ")[0];
          const duration = text(row.querySelector(".fixed-columns yt-formatted-string, .duration"));
          const entry = row.data?.playlistItemData?.playlistSetVideoId;
          const id = JSON.stringify([current, i, video, entry]);
          items.push({row,link,item:{id,name,artist,video,entry,duration,art:picture(row,row.data)}});
        }
        if (rows.length && !items.length) return waiting();
        const continuation = shelf.querySelector("ytmusic-continuation-item-renderer, ytmusic-continuation-renderer, #continuations > *");
        more = !!continuation || !!shelf.data?.continuations?.length || (rows.length > 0 && rows.length % 100 === 0);
        if (cmd === "moreTracks" && items.length <= request.count && more) {
          (continuation || rows.at(-1))?.scrollIntoView?.({block:"end",behavior:"instant"});
          return waiting();
        }
      }
      if (!choose) return reply({phase:"trackList",songs:items.map(x=>x.item),more,listID:inQueue ? undefined : picker.listPage.id});
      const hit = items.find(x=>x.item.id === request.resultID && x.item.name === request.query);
      if (!hit) return changed();
      const control = hit.row.querySelector("ytmusic-play-button-renderer, #play-button");
      return playItem(control || hit.link || hit.row.querySelector(".song-title") || hit.row,hit.row);
    }
    if (cmd === "playMix" || cmd === "waitMix") {
      const id = request.playlistID;
      if (!/^RDTMAK[\w-]{12,110}$/.test(id || "")) return reply({error:"Mix unavailable"});
      const onPage = location.pathname === "/playlist" && new URLSearchParams(location.search).get("list") === id;
      if (onPage) {
        const header = document.querySelector("ytmusic-responsive-header-renderer, ytmusic-detail-header-renderer");
        const button = header?.querySelector("ytmusic-play-button-renderer");
        if (!button || !text(header.querySelector("h1, .title"))) return reply({phase:"loadingMix"});
        if (text(header.querySelector("h1, .title")) !== request.name &&
            !document.querySelector('ytmusic-responsive-list-item-renderer a[href*="list='+id+'"]'))
          return reply({phase:"loadingMix"});
        return playItem(button,header);
      }
      // Polls only act on the requested playlist page, never a different tab.
      if (cmd === "waitMix") return reply({phase:"loadingMix"});
      const cards = [...document.querySelectorAll("ytmusic-two-row-item-renderer")];
      const tile = cards.find(el => {
        const href = el.querySelector('a[href*="playlist?list="]')?.getAttribute("href");
        return href && new URL(href,location.origin).searchParams.get("list") === id;
      });
      const direct = tile?.querySelector("ytmusic-play-button-renderer");
      if (direct) return playItem(direct,tile);
      // A mix outside the currently rendered shelf must be opened in this
      // same YouTube Music tab. No new window and no Safari activation.
      location.assign("/playlist?list="+encodeURIComponent(id));
      return reply({phase:"loadingMix"});
    }
    if (cmd === "playCollection") {
      const guide = [...document.querySelectorAll("ytmusic-guide-entry-renderer[play-button-state]")].filter(el => text(el.querySelector(".title")));
      const row = guide[request.index];
      if (!row || text(row.querySelector(".title")) !== request.name) {
        picker.updated = 0;
        return reply({error:"Playlists changed. Pick again."});
      }
      cleanup();
      const result = playItem(row.querySelector("ytmusic-play-button-renderer#play-button"), row);
      // Open the sidebar entry via Music’s own in-page navigation so the
      // playlist rows (and their edit controls) are available during playback.
      if (JSON.parse(result).phase === "started" && /^PL[\w-]{10,100}$/.test(guideId(row) || request.playlistID || "") &&
          !row.hasAttribute?.("active")) row.querySelector("tp-yt-paper-item#item")?.click();
      return result;
    }
    // Direct search results were selected in Turntable. Navigation is a
    // single explicit play action and does not depend on Safari autocomplete.
    if (cmd === "playCatalog") {
      const id = request.resultID;
      if (!request.ticket || picker.lastPlay === request.ticket || request.scope !== scope ||
          !/^[\w-]{11}$/.test(id || "") || !request.name || !request.query?.trim())
        return reply({error:"Search changed. Try again."});
      picker.lastPlay = request.ticket;
      location.assign("/watch?v="+id);
      return reply({phase:"opening"});
    }

    // The public results page was unavailable. Try the signed-in Music tab,
    // accepting rows only from /search for this query, never the suggestion box.
    if (!input) return reply({error:"Music search unavailable"});
    const query = request.query?.trim();
    if (!query) return reply({error:"Type a song or artist"});
    const normalized = value => (value || "").normalize("NFKC").trim().replace(/\s+/g," ").toLowerCase();
    const onSearch = () => location.pathname === "/search" &&
      normalized(new URLSearchParams(location.search).get("q")) === normalized(query);
    const searchPage = () => document.querySelector("ytmusic-search-page, ytmusic-tabbed-search-results-renderer, ytmusic-search-response") ||
      (onSearch() ? document.querySelector("ytmusic-section-list-renderer") : null);
    const results = root => {
      const list = [];
      if (!root) return list;
      const selector = "ytmusic-card-shelf-renderer, ytmusic-responsive-list-item-renderer, ytmusic-two-row-item-renderer";
      for (const el of root.querySelectorAll(selector)) {
        if (el.closest?.("[hidden], ytmusic-playlist-shelf-renderer, ytmusic-search-box, ytmusic-player-queue")) continue;
        const link = el.querySelector(".title a[href*='watch?']");
        if (link?.closest && link.closest(selector) !== el) continue;
        const control = el.querySelector("ytmusic-play-button-renderer");
        const id = link?.getAttribute("href")?.match(/[?&]v=([\w-]+)/)?.[1] ||
          (control && (el.data?.playlistItemData?.videoId || control.data?.playNavigationEndpoint?.watchEndpoint?.videoId));
        const name = text(link) || text(el.querySelector(".title"));
        if (!id || !name || list.some(x=>x.item.id === id)) continue;
        const sub = text(el.querySelector("yt-formatted-string:not(.title), .subtitle, .byline"));
        const parts = sub.split("•").map(s=>s.trim());
        const artist = text(el.querySelector("a[href*='channel/'], a[href*='browse/UC']")) ||
          (/^(song|video|single)$/i.test(parts[0]) ? parts[1] : parts[0]) || "";
        const duration = (text(el.querySelector(".fixed-columns, .duration, .length")) || sub)
          .match(/(?:^|\s)(\d{1,3}:\d\d(?::\d\d)?)$/)?.[1];
        list.push({item:{id,name,artist,duration}, el, link, control});
      }
      return list;
    };
    const signature = list => list.map(x=>x.item.id).join();
    if (cmd === "searchMusic") {
      const old = picker.search;
      if ((old && input.value !== old.query) || (!old && document.activeElement === input && input.value && box.hasAttribute("opened"))) {
        delete picker.search;
        return reply({error:"Search is in use"});
      }
      const before = results(searchPage());
      picker.search = {original:old?.original ?? input.value,query,
        samePage:onSearch(), previous:signature(before), first:before[0]?.el};
      input.focus({preventScroll:true});
      change(query);
      const enter = {key:"Enter",code:"Enter",keyCode:13,which:13,bubbles:true,cancelable:true,composed:true};
      const unhandled = input.dispatchEvent(new KeyboardEvent("keydown",enter));
      if (unhandled && !onSearch()) input.dispatchEvent(new KeyboardEvent("keypress",enter));
      if (!onSearch()) input.dispatchEvent(new KeyboardEvent("keyup",enter));
      return reply({phase:"searching"});
    }
    const owned = picker.search;
    if (query !== owned?.query || input.value !== query)
      return reply({error:"Search changed. Try again."});
    const root = onSearch() ? searchPage() : null;
    const found = results(root);
    const fresh = root && (owned.samePage || signature(found) !== owned.previous || found[0]?.el !== owned.first);
    if (cmd === "matches") {
      if (fresh && found.length)
        return reply({phase:"results",results:found.slice(0,60).map(x=>x.item)});
      if (root?.querySelector("ytmusic-message-renderer") && !found.length)
        return reply({phase:"results",results:[]});
      return reply({phase:"searching"});
    }
    const hit = fresh && found.find(x=>x.item.id === request.resultID && x.item.name === request.name);
    if (!hit) return reply({error:"Results changed. Search again."});
    const outcome = playItem(hit.control || hit.link, hit.el);
    cleanup();
    return outcome;
  }
  if (cmd === "like") {
    // Use the state from this tab at click time, even if the Mac hasn't yet
    // polled since the last click. The reply describes the pre-click state.
    if (!state.liked && !state.likeOff) return reply({error:"Can’t verify like status"});
    const phase = state.liked ? "removingLike" : "addingLike";
    if (!click(thumb("like"))) return reply({error:"Control unavailable in Safari"});
    return reply({phase});
  }
  if (["toggle","previous","next","dislike"].includes(cmd)) {
    const controls = {
      toggle: play,
      previous: find(".previous-button button, button.previous-button"),
      next: find(".next-button button, button.next-button"),
      dislike: thumb("dislike")
    };
    return click(controls[cmd]) ? reply() : reply({error:"Control unavailable in Safari"});
  }
  const visible = el => el && el.getClientRects().length > 0 && getComputedStyle(el).visibility !== "hidden";
  // Safari can suspend layout and animations in an inactive tab. YouTube Music
  // leaves closed menus in the document, so DOM presence alone isn't enough.
  const openPopup = el => {
    const host = el.closest?.("tp-yt-paper-dialog, tp-yt-iron-dropdown, [role=dialog]");
    if (!host) return visible(el);
    if (document.hidden && host.opened === true && !el.hidden) return true;
    const hidden = node => node.hidden || node.getAttribute("aria-hidden") === "true" ||
      node.style?.display === "none" || getComputedStyle(node).display === "none";
    return !hidden(host) && !hidden(el);
  };
  const container = document.querySelector("ytmusic-popup-container");
  if (document.hidden && ["menu","list","resume","removeMenu"].includes(cmd)) {
    // Complete short popup transitions if WebKit has stopped painting them.
    for (const animation of container?.getAnimations?.({subtree:true}) || []) {
      const target = animation.effect?.target;
      if (target?.closest?.("tp-yt-iron-dropdown, tp-yt-paper-dialog") &&
          animation.playState === "running" && animation.effect.getComputedTiming().endTime < 1000) {
        try { animation.finish(); } catch {}
      }
    }
  }
  const dialog = [...document.querySelectorAll("ytmusic-add-to-playlist-renderer")].find(openPopup);
  const options = () => {
    if (!dialog) return [];
    const all = [...dialog.querySelectorAll("#playlists ytmusic-playlist-add-to-option-renderer")];
    return all.length ? all : [...dialog.querySelectorAll("ytmusic-playlist-add-to-option-renderer")];
  };
  const item = row => {
    const id = row.getAttribute?.("playlist-id") || row.data?.playlistId ||
      row.data?.serviceEndpoint?.playlistEditEndpoint?.playlistId;
    return {name:text(row.querySelector("#title, .title")), detail:text(row.querySelector(".byline")),
      playlistID: typeof id === "string" && id ? id : undefined};
  };
  const close = () => click(dialog?.querySelector('.close-icon button, button[aria-label="Dismiss"]'));
  const menus = [...document.querySelectorAll("ytmusic-menu-popup-renderer [role=menuitem], ytmusic-menu-navigation-item-renderer")].filter(openPopup);
  const listReply = () => {
    if (!dialog) return reply({phase:"list"});
    const rows = options().map(item);
    return rows.length && rows.every(r => r.name) ? reply({phase:"ready", rows}) : reply({phase:"list"});
  };
  const dismissMenu = () => click(document.querySelector('ytmusic-menu-popup-renderer button[aria-label="Close menu"]'));
  if (cmd === "openList" || cmd === "reset" || (cmd === "resume" && !dialog && !menus.length)) {
    if (dialog || menus.length) {
      // Never reuse a picker left over from a previous song.
      if (cmd === "openList") {
        if (dialog) close(); else dismissMenu();
      }
      return reply({phase:"reset"});
    }
    return click(find("ytmusic-menu-renderer button")) ? reply({phase:"menu"}) : reply({error:"Menu unavailable"});
  }
  if (cmd === "menu" || cmd === "resume") {
    if (dialog) return listReply();
    if (!menus.length) return reply({phase:"menu"});
    const label = el => (el.getAttribute("aria-label") || text(el.querySelector?.(".text")) || text(el)).trim().replace(/\s+/g, " ");
    const save = menus.find(el => /^(save|add) to playlist$|^guardar en (una )?lista de reproducci[oó]n$|^添加到播放列表$|^保存到播放列表$|^儲存至播放清單$/i.test(label(el)));
    if (!save) return reply({phase:"menu"});
    const target = save.querySelector?.("a#navigation-endpoint") || save;
    return click(target) ? reply({phase:"list"}) : reply({error:"Playlist menu unavailable"});
  }
  if (cmd === "list") return listReply();
  function watchClick(button,removing) {
    // A click alone proves nothing. Watch for a new YouTube Music notification
    // tied to this selection. Never confirm from a stale toast or a closed picker.
    if (!request.ticket) return reply({error:"Choose the playlist again"});
    const notices = () => [...document.querySelectorAll(
      "tp-yt-paper-toast,ytmusic-notification-action-renderer,yt-notification-action-renderer,ytmusic-toast-renderer,ytmusic-snackbar-renderer,yt-snackbar-action-renderer,ytmusic-popup-container [role=alert],ytmusic-popup-container [role=status],ytmusic-confirm-dialog-renderer"
    )].filter(el => visible(el) || (document.hidden &&
        !el.closest?.('[hidden], [aria-hidden="true"]') &&
        getComputedStyle(el).display !== "none"));
    const normalize = str => str.replace(/\s+/g, " ").trim().toLowerCase();
    const label = el => normalize(text(el.querySelector("#text, #message, .message, yt-formatted-string")) || el.innerText || text(el));
    const previous = new Map(notices().map(el => [el, label(el)]));
    const target = normalize(removing ? request.source.name : request.name);
    document[receiptKey]?.stop?.();
    const watch = {result:{ticket:request.ticket, status:"pending"}};
    document[receiptKey] = watch;
    const check = () => {
      for (const el of notices()) {
        const msg = label(el);
        if (!msg || previous.get(el) === msg) continue;
        let status;
        if (removing) {
          const cleaned = msg.replace(/(?:[.!]?\s+(?:undo|dismiss))?[.!]?$/, "");
          const from = cleaned.match(/^(?:(?:song|track|video|item) )?removed from (.+)$/)?.[1];
          if (from === target || from === "playlist" || from === "your playlist" ||
              from?.replace(/^playlist[: ]+/, "").replace(/^["“‘']|["”’']$/g,"") === target ||
              /^(song|track|video) removed$/.test(cleaned)) status = "removed";
          else if (/couldn.t remove|failed to remove|error removing|unable to remove/.test(msg)) status = "failed";
        } else if (/already (?:in|added|exists)|duplicate|add again/.test(msg)) status = "duplicate";
        else if (/couldn.t (?:add|save)|failed to (?:save|add)|error adding|unable to (?:add|save)/.test(msg)) status = "failed";
        else {
          const cleaned = msg.replace(/(?:[.!]?\s+(?:undo|view playlist|dismiss))?[.!]?$/, "");
          const match = cleaned.match(/^(?:(?:song|track|video|item) )?(?:added|saved) to (.+)$/);
          const destination = match?.[1].replace(/^playlist[: ]+/, "").replace(/^["“‘']|["”’']$/g,"");
          if (match && (destination === target || match[1] === target || match[1] === "playlist" ||
                        match[1] === "your playlist") || /^(song|track|video) (added|saved)$/.test(cleaned))
            status = "saved";
        }
        if (status) {
          if (status === "removed") document[pickerKey].removed = request.source.entry + ":" + request.source.playlistID;
          watch.result.status = status;
          watch.stop();
          return;
        }
      }
    };
    const observer = new MutationObserver(check);
    watch.check = check;
    const timeout = setTimeout(() => {
      watch.result.status = "unconfirmed";
      watch.stop();
    }, 7500);
    watch.stop = () => {
      clearTimeout(timeout);
      observer.disconnect();
      delete watch.stop;
      delete watch.check;
    };
    observer.observe(document.querySelector("ytmusic-popup-container") || document.body,
      {childList:true,subtree:true,characterData:true,attributes:true,attributeFilter:["aria-hidden","class","opened"]});
    if (!click(button)) {
      watch.result.status = "failed";
      watch.stop();
      return reply({error:removing ? "Couldn’t remove song" : "Couldn’t select playlist"});
    }
    check();
    return reply({phase:removing ? "removing" : "selected", receipt:watch.result});
  }
  if (cmd === "remove" || cmd === "removeMenu") {
    const picker = document[pickerKey];
    const live = source?.info;
    const target = request.source;
    const same = live && target && request.ticket && request.scope === scope &&
      Object.keys(live).every(key=>live[key] === target[key]);
    if (!same) {
      if (picker.removal?.ticket === request.ticket) delete picker.removal;
      return reply({error:"Song or playlist changed"});
    }
    if (cmd === "remove") {
      if (dialog || menus.length || document[receiptKey]?.result?.status === "pending")
        return reply({error:"Another menu is open"});
      picker.removal = {ticket:request.ticket,row:source.row,deadline:Date.now()+3500};
      return click(source.button) ? reply({phase:"removeMenu"}) : reply({error:"Menu unavailable"});
    }
    const pending = picker.removal;
    if (pending?.ticket !== request.ticket || pending.row !== source.row || Date.now() > pending.deadline || dialog)
      return reply({error:"Couldn’t verify playlist"});
    if (!menus.length) return reply({phase:"removeMenu"});
    const matching = menus.filter(el=>{
      const action = removalAction(el.data);
      return action && action.id === live.playlistID && action.entry === live.entry &&
        (!action.video || action.video === live.video) && /^remove from playlist$/i.test(text(el));
    });
    if (!matching.length) return reply({phase:"removeMenu"});
    if (matching.length !== 1) return reply({error:"Ambiguous playlist item"});
    delete picker.removal;
    return watchClick(matching[0],true);
  }
  if (cmd === "choose") {
    const row = dialog && options()[request.index];
    const live = row && item(row);
    if (!live || live.name !== request.name || live.detail !== request.detail ||
        live.playlistID !== request.playlistID)
      return reply({error:"Playlist changed. Try again."});
    return watchClick(row.querySelector("button"),false);
  }
  if (cmd === "cancel") {
    if (dialog) close();
    else if (menus.length) dismissMenu();
    return reply();
  }
  return reply({error:"Unknown control"});
})(__REQUEST__)
