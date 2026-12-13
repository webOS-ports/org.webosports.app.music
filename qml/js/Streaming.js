/*
 * (c) 2026 Herman van Hazendonk <github.com@herrie.org>
 *
 * This program is free software: you can redistribute it and/or modify it
 * under the terms of the GNU General Public License version 3, as published
 * by the Free Software Foundation.
 *
 * This program is distributed in the hope that it will be useful, but
 * WITHOUT ANY WARRANTY; without even the implied warranties of
 * MERCHANTABILITY, SATISFACTORY QUALITY, or FITNESS FOR A PARTICULAR
 * PURPOSE.  See the GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License along
 * with this program.  If not, see <http://www.gnu.org/licenses/>.
 */

.pragma library

/*
 * Streamed tracks: the music streaming service's track objects as the
 * app's, the "<provider>:<id>" paths they play by, and which services
 * count as signed in.
 *
 * A streamed track is a track like any other - path, title, artist, album,
 * duration (ms) - with "remote" true, "provider" and "artUrl" (its cover
 * on the web). Its path is the daemon's: "youtube:<videoId>",
 * "tidal:<id>", "spotify:track:<id>"... - so it can be queued,
 * favourited and put in playlists like a file.
 */

var accountTemplatePrefix = "org.webosports.app.music.";

// Services that need no account in Accounts.
var noAccount = ["youtube"];

// Services signed in in Videos: their account there brings the server's
// music too (org.webosports.video.<id>).
var videoAccountPrefix = "org.webosports.video.";
var videoAccount = ["jellyfin", "emby", "plex"];

var _names = {
    youtube: "YouTube", spotify: "Spotify", tidal: "Tidal", deezer: "Deezer", qobuz: "Qobuz",
    apple: "Apple Music", soundcloud: "SoundCloud", jamendo: "Jamendo", archive: "Internet Archive",
    radio: "Internet Radio", fm: "FM Radio"
};

function displayName(id) {
    return _names[id] || (id ? id.charAt(0).toUpperCase() + id.substring(1) : "");
}

/* "spotify:track:abc" -> { provider: "spotify", id: "track:abc" }; null for
 * a file path. */
function split(path) {
    var m = /^([a-z][a-z0-9]*):(.+)$/.exec(String(path || ""));
    if (!m || m[1] === "file")
        return null;
    return { provider: m[1], id: m[2] };
}

/*
 * A web address a launch hands the app - a station's stream, or its .pls
 * or .m3u - as the path it plays by: the music streaming service's Internet
 * Radio plays "radio:u.<the address, base64url>", opening a station's
 * playlist file for its stream (radio.go). null for anything else.
 */
function webStreamPath(target) {
    var url = String(target === undefined || target === null ? "" : target);
    if (!/^https?:\/\/[^\s\/?#]+[^\s]*$/i.test(url))
        return null;
    return "radio:u." + _base64url(_utf8(url));
}

/* What a web stream is called when the launch gave no title: the last part
 * of its path, else its host. */
function webStreamTitle(url) {
    var m = /^[a-z]+:\/\/([^\/?#]+)([^?#]*)/i.exec(String(url || ""));
    if (!m)
        return "";
    var parts = m[2].split("/").filter(function(p) { return p !== ""; });
    var name = parts.length ? parts[parts.length - 1] : "";
    try {
        name = decodeURIComponent(name);
    } catch (e) {
        // Not percent-encoded after all.
    }
    return name || m[1];
}

function _utf8(s) {
    var bytes = [];
    var e = unescape(encodeURIComponent(s));
    for (var i = 0; i < e.length; i++)
        bytes.push(e.charCodeAt(i));
    return bytes;
}

var _b64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";

// base64url without padding, as Go's base64.RawURLEncoding.
function _base64url(bytes) {
    var out = "";
    for (var i = 0; i < bytes.length; i += 3) {
        var n = (bytes[i] << 16) | ((bytes[i + 1] || 0) << 8) | (bytes[i + 2] || 0);
        out += _b64.charAt((n >> 18) & 63) + _b64.charAt((n >> 12) & 63);
        if (i + 1 < bytes.length)
            out += _b64.charAt((n >> 6) & 63);
        if (i + 2 < bytes.length)
            out += _b64.charAt(n & 63);
    }
    return out;
}

function isRemote(path) {
    return split(path) !== null;
}

function isSpotify(path) {
    var s = split(path);
    return s !== null && s.provider === "spotify";
}

/* The daemon's providerTrack (provider.go) as the app's track. */
function track(t, providerName) {
    var provider = t.provider || (split(t.path) ? split(t.path).provider : "");
    return {
        path: t.path || (provider + ":" + t.id),
        title: t.title || "",
        artist: t.artist || providerName || displayName(provider),
        album: t.album || providerName || displayName(provider),
        albumArtist: "",
        genre: "",
        duration: t.duration_ms > 0 ? t.duration_ms : 0,
        // Its place on its album, from a service that says (Subsonic).
        track: t.track > 0 ? t.track : 0,
        disc: t.disc > 0 ? t.disc : 0,
        year: 0,
        artUrl: t.thumbnail || "",
        provider: provider,
        remote: true
    };
}

/* A streamed track's artist, "" when its service gave none: track() then
 * puts the service's name as artist and album. An artist whose album has
 * their name ("Tracy Chapman" by Tracy Chapman) is an artist.
 * providerName: the service's name as the daemon gave it, if known. */
function artistOf(t, providerName) {
    var artist = String(t && t.artist || "");
    if (!t || !t.remote || artist !== String(t.album || ""))
        return artist;
    var provider = t.provider || (split(t.path) ? split(t.path).provider : "");
    if (artist === displayName(provider) || (providerName && artist === providerName))
        return "";
    return artist;
}

/* The service a track comes from ("spotify"), or "" for a file on the device. */
function providerOf(t) {
    if (!t || !t.remote)
        return "";
    return t.provider || (split(t.path) ? split(t.path).provider : "");
}

/*
 * The line under a track's title that says where it plays from: its artist,
 * then the service's name ("The Rolling Stones · Spotify"); the name alone
 * when there is no artist apart from it (a radio station); the artist alone
 * for a file on the device. preview: the service plays only a preview of it
 * ("… · Tidal · Preview").
 */
function sourceLine(t, providerName, preview) {
    var provider = providerOf(t);
    var artist = artistOf(t, providerName);
    if (!provider)
        return artist;
    var name = providerName || displayName(provider);
    var line = artist && artist !== name ? artist + " \u00b7 " + name : name;
    return preview ? line + " \u00b7 Preview" : line;
}

/* Why a resolve's stream is only a preview of the track ({ url, preview }),
 * in the service's words; "" for the whole track. */
function previewOf(reply) {
    return reply && typeof reply.preview === "string" ? reply.preview : "";
}

/* A resolve's answer ({ url, format, formats }) as { format, formats }, the
 * format it plays in among the ones the track has; null when the service did
 * not say (it has no choice). */
function formats(reply) {
    if (!reply || typeof reply.format !== "string" || reply.format === "")
        return null;
    var all = Array.isArray(reply.formats) ? reply.formats.filter(function(f) {
        return typeof f === "string" && f !== "";
    }) : [];
    if (all.indexOf(reply.format) < 0)
        all.unshift(reply.format);
    return { format: reply.format, formats: all };
}

/*
 * The services to offer: those the daemon has whose account is in
 * Accounts (Music's own, or for a media server Videos'), plus the ones
 * that need none. accountTemplateIds null (Accounts could not be asked)
 * trusts the daemon's list. By name.
 *
 * icons, { templateId: the account's icon file }, gives each service the
 * icon of its account ("" for one without, as YouTube).
 */
function signedIn(daemonProviders, accountTemplateIds, icons) {
    var out = (daemonProviders || []).filter(function(p) {
        if (!p || !p.id)
            return false;
        if (noAccount.indexOf(p.id) >= 0 || accountTemplateIds === null || accountTemplateIds === undefined)
            return true;
        if (accountTemplateIds.indexOf(accountTemplatePrefix + p.id) >= 0)
            return true;
        return videoAccount.indexOf(p.id) >= 0 && accountTemplateIds.indexOf(videoAccountPrefix + p.id) >= 0;
    }).map(function(p) {
        return { id: p.id, name: p.name || displayName(p.id), browse: p.browse === true, download: p.download === true,
                 icon: _iconOf(p.id, icons) };
    });
    out.sort(function(a, b) { return a.name.toLowerCase() < b.name.toLowerCase() ? -1 : 1; });
    return out;
}

/*
 * What listAccounts answered, as { ids: [templateId], icons: { templateId:
 * its icon file } } of the accounts not being deleted; null when it gave no
 * list.
 */
function accountsFrom(reply) {
    if (!reply || reply.returnValue === false || !Array.isArray(reply.results))
        return null;
    var live = reply.results.filter(function(a) { return a && !a.beingDeleted; });
    var icons = {};
    live.forEach(function(a) {
        if (a.icon && typeof a.icon.loc_48x48 === "string" && !icons[a.templateId])
            icons[a.templateId] = a.icon.loc_48x48;
    });
    return { ids: live.map(function(a) { return a.templateId; }), icons: icons };
}

function _iconOf(id, icons) {
    if (!icons)
        return "";
    var file = icons[accountTemplatePrefix + id];
    if (!file && videoAccount.indexOf(id) >= 0)
        file = icons[videoAccountPrefix + id];
    return typeof file === "string" && file.charAt(0) === "/" ? "file://" + file : "";
}

/* What a playlist keeps of a track: a file's path, or a streamed track's
 * path with what is needed to show it again without asking the service. */
function stored(t) {
    if (!t || !t.remote)
        return t ? t.path : "";
    return { path: t.path, title: t.title, artist: t.artist, album: t.album, duration: t.duration,
             artUrl: t.artUrl, provider: t.provider, remote: true };
}

/*
 * A service with a library to browse (the daemon's "browse": a Subsonic
 * server): its albums and artists as the app's, so the pages that show the
 * library on the device show them too. Their tracks are fetched when one is
 * opened: "tracks" starts empty, "trackCount" is what the service says.
 */
function album(a, providerName) {
    return {
        id: String(a.id || ""),
        provider: String(a.provider || ""),
        title: a.name || "",
        artist: a.artist || providerName || "",
        artistId: String(a.artist_id || ""),
        year: a.year > 0 ? a.year : 0,
        genre: "",
        artUrl: a.thumbnail || "",
        artPath: "",
        tracks: [],
        trackCount: a.tracks > 0 ? a.tracks : 0,
        remote: true
    };
}

function artist(a) {
    return {
        id: String(a.id || ""),
        provider: String(a.provider || ""),
        name: a.name || "",
        albumCount: a.albums > 0 ? a.albums : 0,
        artUrl: a.thumbnail || "",
        remote: true
    };
}

/*
 * What a service's playlist says under its name: how many it holds, as
 * stations for radio; the one it is from when the service gives no count
 * (Radio Browser's lists, read only when opened).
 */
function playlistDetail(providerId, count, owner) {
    if (count > 0)
        return countOf(providerId, count);
    return owner || "";
}

/* "12 songs", or "12 stations" of radio. */
function countOf(providerId, n) {
    var radio = providerId === "radio";
    return n + " " + (n === 1 ? (radio ? "station" : "song") : (radio ? "stations" : "songs"));
}

/* "2024 · 12 songs", what an album of a service says of itself. */
function albumDetail(al) {
    var parts = [];
    if (al && al.year > 0)
        parts.push(String(al.year));
    if (al && al.trackCount > 0)
        parts.push(al.trackCount + (al.trackCount === 1 ? " song" : " songs"));
    return parts.join(" · ");
}

/*
 * Downloads: a track of a service that lets its music be kept (the daemon's
 * /providers says "download": the user's own servers, the Internet Archive,
 * Jamendo) becomes a file in the device's music. The daemon knows a
 * download by "<provider>:<track id>".
 */
function downloadId(t) {
    var parts = t && t.remote ? split(t.path) : null;
    return parts && !isSpotify(t.path) ? parts.provider + ":" + parts.id : "";
}

/* What /provider/<id>/download is asked with: the names the file is called
 * by - not the service's name where track() put it for an artist or album
 * the service did not give. */
function downloadRequest(t, providerName) {
    var parts = split(t.path);
    var artist = artistOf(t, providerName);
    var name = providerName || displayName(parts.provider);
    var album = String(t.album || "");
    return { trackId: parts.id, title: String(t.title || ""), artist: artist,
             album: album === name || album === displayName(parts.provider) ? "" : album,
             track: t.track > 0 ? t.track : 0, disc: t.disc > 0 ? t.disc : 0 };
}

/* The daemon's /downloads list as { id: download }. */
function downloadsById(list) {
    var out = {};
    (Array.isArray(list) ? list : []).forEach(function(d) {
        if (d && typeof d.id === "string" && d.id !== "")
            out[d.id] = d;
    });
    return out;
}

/* "none", "queued", "downloading", "done" or "failed". */
function downloadState(byId, t) {
    var d = byId ? byId[downloadId(t)] : null;
    return d && ["queued", "downloading", "done", "failed"].indexOf(d.state) >= 0 ? d.state : "none";
}

/* The downloads that finished between two lists (before, after: by id). */
function finishedDownloads(before, after) {
    var out = [];
    for (var id in after) {
        if (after[id].state === "done" && before[id] && before[id].state !== "done")
            out.push(after[id]);
    }
    return out;
}

/* The line under a download's title: its artist and how far it is. */
function downloadLine(d) {
    var how = "";
    switch (d.state) {
    case "queued": how = "Waiting"; break;
    case "downloading": how = "Downloading " + Math.round(Math.max(0, Math.min(1, d.progress || 0)) * 100) + "%"; break;
    case "failed": how = "Failed" + (d.error ? ": " + d.error : ""); break;
    }
    var who = [d.artist, d.album].filter(function(x) { return typeof x === "string" && x !== ""; }).join(" \u2014 ");
    return who && how ? who + " \u00b7 " + how : (who || how);
}

/* "3 songs", "3 songs · 1 downloading" for the Downloads row. */
function downloadsSummary(list, downloading) {
    var n = (list || []).length;
    if (n === 0)
        return "Songs kept on this device";
    var line = n === 1 ? "1 song" : n + " songs";
    return downloading > 0 ? line + " \u00b7 " + downloading + " downloading" : line;
}
