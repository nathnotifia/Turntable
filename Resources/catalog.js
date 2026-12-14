// Read the results page itself, excluding the player, queue and autocomplete.
(query => {
  const normalize = s => s?.normalize("NFC").trim().replace(/\s+/g, " ");
  if (location.origin !== "https://music.youtube.com" || location.pathname !== "/search" ||
      normalize(new URLSearchParams(location.search).get("q")) !== normalize(query)) return "";
  const text = el => normalize(el?.textContent) || "";
  const root = document.querySelector("ytmusic-search-page, ytmusic-tabbed-search-results-renderer, ytmusic-search-response") || document;
  const rows = "ytmusic-responsive-list-item-renderer, ytmusic-card-shelf-renderer, ytmusic-two-row-item-renderer";
  const songs = new Map();
  for (const link of root.querySelectorAll('a[href*="watch?"]')) {
    const row = link.closest(rows);
    if (!row || row.closest("ytmusic-search-box, ytmusic-player-queue, ytmusic-player-bar, [hidden]")) continue;
    const url = new URL(link.getAttribute("href"),location.origin);
    const id = url.searchParams.get("v");
    if (url.origin !== location.origin || url.pathname !== "/watch" || !/^[\w-]{11}$/.test(id || "") || songs.has(id)) continue;
    const name = text(link) || text(row.querySelector(".title"));
    if (!name) continue;
    const sub = text(row.querySelector(".subtitle, .byline, yt-formatted-string:not(.title)"));
    const parts = sub.split("•").map(t=>t.trim());
    const artist = text(row.querySelector('a[href*="channel/"], a[href*="browse/UC"]')) ||
      (/^(song|video|single)$/i.test(parts[0]) ? parts[1] : parts[0]) || "";
    const duration = (text(row.querySelector(".fixed-columns, .duration, .length")) || sub)
      .match(/(?:^|\s)(\d{1,3}:\d\d(?::\d\d)?)$/)?.[1];
    songs.set(id,{id,name,artist,duration});
    if (songs.size === 60) break;
  }
  // Follow only the site's own Songs and Videos links for the same search.
  const pages = new Map();
  for (const link of root.querySelectorAll('a[href*="search?"]')) {
    const label = text(link).toLowerCase();
    if (!["songs","videos"].includes(label) || pages.has(label)) continue;
    const url = new URL(link.getAttribute("href"),location.origin);
    if (url.origin === location.origin && url.pathname === "/search" &&
        normalize(url.searchParams.get("q")) === normalize(query) && url.searchParams.has("sp"))
      pages.set(label,url.href);
  }
  const message = root.querySelector("ytmusic-message-renderer");
  const empty = !songs.size && /no (results|matches)|couldn.t find|nothing found/i.test(text(message));
  return songs.size || empty ?
    JSON.stringify({items:[...songs.values()],pages:[...pages.values()],empty}) : "";
})(__QUERY__)
