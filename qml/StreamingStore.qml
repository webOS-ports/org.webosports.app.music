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

import QtQuick

import LuneOS.Service 1.0

import "js/Streaming.js" as Streaming

/*
 * The streaming services: the music streaming service (the
 * spotify-webos-service daemon, plain HTTP on 127.0.0.1:8730) searches them
 * and resolves their tracks to URLs this app plays itself; Spotify plays
 * through the daemon's librespot (SpotifyEngine).
 *
 * A service counts as signed in when the daemon has it and the user has
 * its account in Accounts (a Synergy account of template
 * org.webosports.app.music.<id>) - the daemon keeps a service's
 * credentials after its account is removed, so its list alone is not
 * enough. YouTube needs no account.
 */
Item {
    id: store

    property string baseUrl: "http://127.0.0.1:8730"
    property string clientName: "org.webosports.app.music"

    // [{ id, name, browse, icon }] of the signed-in services, by name.
    property var providers: []
    // "unknown", "ready" or "unavailable" (no daemon).
    property string status: "unknown"
    readonly property bool available: status === "ready" && providers.length > 0
    // { providerId: format label } the user picked, e.g. { soundcloud: "AAC 96" }:
    // a service's tracks are asked for in it (each falls back to its best
    // format when it has no such one).
    property var preferredFormats: ({})
    // The signed-in services' own playlists of the user, in the order of
    // providers: [{ provider, name, playlists: [{ id, name, owner,
    // thumbnail, tracks }] }]; a service without any is left out.
    property var servicePlaylists: []
    // The tracks kept on the device (the daemon's /downloads): the list,
    // those running first; the same by id ("<provider>:<track id>"); and
    // how many are running or waiting.
    property var downloadList: []
    property var downloads: ({})
    property int downloading: 0
    // A download is whole: download as /downloads gives it.
    signal downloadFinished(var download)

    // The services the playlists were last asked for, so an update that
    // changes nothing does not ask again; null: not asked since a refresh.
    property var _playlistsAskedFor: null

    // function(method, url, body, done(httpStatus, jsonOrNull)): the HTTP
    // calls, replaceable by the tests.
    property var transport: _xhr

    // The account template ids present, null until Accounts answered (or
    // when it cannot be asked: then every service the daemon has counts).
    property var _accountIds: null
    // { templateId: icon file } of those accounts.
    property var _accountIcons: ({})
    property var _daemonProviders: null

    function _xhr(method, url, body, done) {
        var req = new XMLHttpRequest();
        req.onreadystatechange = function() {
            if (req.readyState !== XMLHttpRequest.DONE)
                return;
            var data = null;
            try {
                data = req.responseText ? JSON.parse(req.responseText) : null;
            } catch (e) {
                data = null;
            }
            done(req.status, data);
        };
        req.open(method, url);
        if (body !== undefined && body !== null) {
            req.setRequestHeader("Content-Type", "application/json");
            req.send(JSON.stringify(body));
        } else {
            req.send();
        }
    }

    LunaService {
        id: accounts
        name: store.clientName
    }

    /* Asks the daemon and Accounts again (the app coming to the front, a
     * new account). */
    function refresh() {
        _playlistsAskedFor = null;
        transport("GET", baseUrl + "/providers", null, function(code, data) {
            if (code !== 200 || !data || !Array.isArray(data.providers)) {
                store._daemonProviders = null;
                store.status = "unavailable";
                store.providers = [];
                store.servicePlaylists = [];
                store.downloadList = [];
                store.downloads = {};
                store.downloading = 0;
                return;
            }
            store._daemonProviders = data.providers;
            store.status = "ready";
            store._update();
            store.refreshDownloads();
        });
        // Needs "accountsservice.operation".
        accounts.call("luna://com.palm.service.accounts/listAccounts", "{}", function(message) {
            var r = {};
            try {
                r = JSON.parse(message.payload);
            } catch (e) {
                r = {};
            }
            var got = Streaming.accountsFrom(r);
            store._accountIds = got ? got.ids : null;
            store._accountIcons = got ? got.icons : {};
            store._update();
        }, function() {
            store._accountIds = null;
            store._update();
        });
    }

    function _update() {
        if (!_daemonProviders)
            return;
        providers = Streaming.signedIn(_daemonProviders, _accountIds, _accountIcons);
        _loadPlaylists();
    }

    function _loadPlaylists() {
        var ids = providers.map(function(p) { return p.id; });
        if (ids.join(",") === _playlistsAskedFor)
            return;
        _playlistsAskedFor = ids.join(",");
        var asked = _playlistsAskedFor;
        var found = {};
        var pending = ids.length;
        var done = function() {
            if (--pending > 0 || store._playlistsAskedFor !== asked)
                return;
            store.servicePlaylists = ids.filter(function(id) { return found[id] && found[id].length; })
                                        .map(function(id) {
                return { provider: id, name: store.providerName(id), playlists: found[id] };
            });
        };
        if (pending === 0) {
            servicePlaylists = [];
            return;
        }
        ids.forEach(function(id) {
            // 409: the service has no playlists to share.
            transport("GET", baseUrl + "/provider/" + encodeURIComponent(id) + "/playlists", null, function(code, data) {
                if (code === 200 && data && Array.isArray(data.playlists))
                    found[id] = data.playlists.filter(function(p) { return p && p.id; });
                done();
            });
        });
    }

    /* done(tracks, error, next): a service playlist's tracks, from offset
     * (0 when left out); next is where the page after these starts, 0 when
     * there is none. */
    function playlistTracks(providerId, playlistId, done, offset) {
        transport("GET", baseUrl + "/provider/" + encodeURIComponent(providerId) + "/playlist?id="
                  + encodeURIComponent(playlistId) + (offset > 0 ? "&offset=" + offset : ""), null, function(code, data) {
            if (code !== 200 || !data || !Array.isArray(data.tracks)) {
                done([], (data && data.error) ? data.error : "The service did not answer.", 0);
                return;
            }
            var next = data.more === true && data.next > (offset || 0) ? data.next : 0;
            done(data.tracks.map(function(t) { return Streaming.track(t, store.providerName(providerId)); }), "", next);
        });
    }

    /* A service's library (a provider with "browse"): done(list, error).
     * what: "artists", "artist" (id: its albums), "album" (id: its tracks)
     * or "albums" (id: the list, "newest" and so on). */
    function browse(providerId, what, id, done) {
        var url = baseUrl + "/provider/" + encodeURIComponent(providerId) + "/" + what;
        if (what === "albums")
            url += "?list=" + encodeURIComponent(id || "newest");
        else if (what !== "artists")
            url += "?id=" + encodeURIComponent(id);
        var key = what === "artists" ? "artists" : what === "album" ? "tracks" : "albums";
        var name = providerName(providerId);
        transport("GET", url, null, function(code, data) {
            if (code !== 200 || !data || !Array.isArray(data[key])) {
                done([], (data && data.error) ? data.error : "The service did not answer.");
                return;
            }
            done(data[key].filter(function(x) { return x && x.id; }).map(function(x) {
                return key === "tracks" ? Streaming.track(x, name) : key === "artists" ? Streaming.artist(x)
                                                                                      : Streaming.album(x, name);
            }), "");
        });
    }

    /* Whether a track can be kept: its service lets its music be
     * downloaded. */
    function canDownload(track) {
        var p = provider(Streaming.providerOf(track));
        return p !== null && p.download === true && Streaming.downloadId(track) !== "";
    }

    function downloadState(track) {
        return Streaming.downloadState(downloads, track);
    }

    function refreshDownloads() {
        transport("GET", baseUrl + "/downloads", null, function(code, data) {
            if (code !== 200 || !data || !Array.isArray(data.downloads))
                return;
            var before = store.downloads;
            var after = Streaming.downloadsById(data.downloads);
            store.downloadList = data.downloads.filter(function(d) { return d && after[d.id] === d; });
            store.downloads = after;
            store.downloading = data.downloading > 0 ? data.downloading : 0;
            Streaming.finishedDownloads(before, after).forEach(function(d) { store.downloadFinished(d); });
        });
    }

    // A download's progress goes up by itself: ask again while any runs.
    Timer {
        interval: 1500
        repeat: true
        running: store.status === "ready" && store.downloading > 0
        onTriggered: store.refreshDownloads()
    }

    /* done(error): queues tracks' downloads, one request each; error is the
     * first refusal ("" when all were taken). */
    function download(tracks, done) {
        var list = (Array.isArray(tracks) ? tracks : [tracks]).filter(function(t) { return store.canDownload(t); });
        var pending = list.length, failed = "";
        if (pending === 0) {
            if (done)
                done("This cannot be downloaded.");
            return;
        }
        list.forEach(function(t) {
            var parts = Streaming.split(t.path);
            transport("POST", baseUrl + "/provider/" + encodeURIComponent(parts.provider) + "/download",
                      Streaming.downloadRequest(t, store.providerName(parts.provider)), function(code, data) {
                if (code !== 200 && failed === "")
                    failed = (data && data.error) ? data.error : "The streaming service is not running.";
                if (--pending > 0)
                    return;
                store.refreshDownloads();
                if (done)
                    done(failed);
            });
        });
    }

    /* A queued or running download stops; a failed one is forgotten. */
    function cancelDownload(id) {
        transport("POST", baseUrl + "/downloads/cancel", { id: id }, function() { store.refreshDownloads(); });
    }

    /* The download's file is removed from the device. */
    function deleteDownload(id) {
        transport("POST", baseUrl + "/downloads/delete", { id: id }, function() { store.refreshDownloads(); });
    }

    function provider(id) {
        for (var i = 0; i < providers.length; i++) {
            if (providers[i].id === id)
                return providers[i];
        }
        return null;
    }

    /* done(tracks, error): a service's search, as the app's tracks. */
    function search(providerId, text, limit, done) {
        var q = String(text).trim();
        if (q === "") {
            done([], "");
            return;
        }
        transport("GET", baseUrl + "/provider/" + encodeURIComponent(providerId) + "/search?q="
                  + encodeURIComponent(q) + "&limit=" + (limit || 25), null, function(code, data) {
            if (code !== 200 || !data || !Array.isArray(data.tracks)) {
                done([], (data && data.error) ? data.error : "The service did not answer.");
                return;
            }
            done(data.tracks.map(function(t) { return Streaming.track(t, store.providerName(providerId)); }), "");
        });
    }

    function providerName(id) {
        var p = provider(id);
        return p ? p.name : Streaming.displayName(id);
    }

    /* done(url, error, formats, preview): what plays a streamed track, in
     * format (a label from an earlier formats) or else the one preferred for
     * its service. formats is { format, formats: [labels] } - the one it
     * plays in and the ones it has - when the service has a choice, else
     * null. preview says why the service gives only a preview of the track
     * (a Tidal account without a subscription), "" for the whole track. */
    function resolve(track, done, format) {
        var parts = Streaming.split(track.path);
        if (!parts) {
            done("", "Not a streamed track.", null);
            return;
        }
        var body = { trackId: parts.id };
        var want = format || preferredFormats[parts.provider];
        if (want)
            body.format = want;
        transport("POST", baseUrl + "/provider/" + encodeURIComponent(parts.provider) + "/resolve",
                  body, function(code, data) {
            if (code === 200 && data && data.url)
                done(data.url, "", Streaming.formats(data), Streaming.previewOf(data));
            else
                done("", (data && data.error) ? data.error : "The streaming service is not running.", null, "");
        });
    }
}
