/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Skips the parts of YouTube videos that SponsorBlock's contributors marked
 * (sponsors and whatever else the user chose). Runs in a world of its own:
 * the page can neither see nor stop it. Only the first four characters of
 * the video's SHA-256 go out, so SponsorBlock does not learn which video
 * is watched; Browser fetches the segments and keeps this video's. */
(function () {
    if (!/(^|\.)youtube(-nocookie)?\.com$/.test(location.hostname)) {
        return;
    }
    const handler = window.webkit.messageHandlers.browserSponsorSkip;
    let videoID = null;
    let segments = [];
    const skipped = new Set();

    function currentVideo() {
        const url = new URL(location.href);
        if (url.pathname === "/watch") {
            return url.searchParams.get("v");
        }
        const m = url.pathname.match(/^\/(?:shorts|embed|live)\/([A-Za-z0-9_-]{11})/);
        return m ? m[1] : null;
    }

    async function prefixOf(id) {
        const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(id));
        return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0"))
            .join("").slice(0, 4);
    }

    async function update() {
        const id = currentVideo();
        if (id === videoID) {
            return;
        }
        videoID = id;
        segments = [];
        skipped.clear();
        if (!id || !/^[A-Za-z0-9_-]{11}$/.test(id)) {
            return;
        }
        const found = await handler.postMessage({ video: id, prefix: await prefixOf(id) });
        if (id === videoID && Array.isArray(found)) {
            segments = found;
        }
    }

    function tell(text) {
        const note = document.createElement("div");
        note.textContent = text;
        note.style.cssText = "position:fixed;left:50%;bottom:72px;transform:translateX(-50%);"
            + "z-index:2147483647;background:rgba(0,0,0,0.8);color:#fff;padding:8px 14px;"
            + "border-radius:6px;font:14px sans-serif;pointer-events:none";
        document.documentElement.appendChild(note);
        setTimeout(() => note.remove(), 2500);
    }

    /* timeupdate does not bubble; captured on the document, it is seen for
     * every video in the page. Each segment is skipped once per video, so
     * going back into it on purpose plays it. */
    document.addEventListener("timeupdate", (event) => {
        const video = event.target;
        /* YouTube plays its ads in the same video element; the segments
         * are of the video itself. */
        if (!(video instanceof HTMLVideoElement) || video.closest(".ad-showing")) {
            return;
        }
        for (const s of segments) {
            if (!skipped.has(s.uuid) && video.currentTime >= s.start && video.currentTime < s.end - 0.5) {
                skipped.add(s.uuid);
                video.currentTime = s.end;
                tell("Skipped: " + s.label);
            }
        }
    }, true);

    /* YouTube changes videos without loading a new page. */
    document.addEventListener("yt-navigate-finish", update);
    addEventListener("popstate", update);
    setInterval(update, 1000);
    update();
})();
