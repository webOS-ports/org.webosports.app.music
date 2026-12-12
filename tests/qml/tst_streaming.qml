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
import QtTest

import "../../qml"
import "../../qml/js/Streaming.js" as Streaming
import "../../qml/js/Queue.js" as Queue

/*
 * Streaming: the track objects and paths (js/Streaming.js), StreamingStore
 * against a fake music streaming service, Player resolving streamed tracks
 * (to the fixture files, standing in for the web), and SpotifyEngine's
 * Connect control, its guess at the end of a track, and how far it trusts
 * the daemon's lagging play state - also as the media session sees it.
 */
Item {
    id: root
    width: 200
    height: 200

    readonly property string fixtures: String(Qt.resolvedUrl("../fixtures/music")).replace(/^file:\/\//, "")

    // The fake daemon: answers by method and path, and records the calls.
    property var calls: []
    property var answers: ({})
    // While set, a status poll is not answered but kept here, to be answered
    // later with held(code, json): a reply still on its way.
    property bool holdStatus: false
    property var held: null
    // The same for a load: its reply is kept in heldLoad.
    property bool holdLoad: false
    property var heldLoad: null
    // The same for a play: its reply is kept in heldPlay.
    property bool holdPlay: false
    property var heldPlay: null
    function fakeTransport(method, url, body, done) {
        var path = url.replace(/^http:\/\/127\.0\.0\.1:8730/, "");
        root.calls = root.calls.concat([{ method: method, path: path, body: body }]);
        var key = method + " " + path.replace(/\?.*$/, "");
        if (holdStatus && key === "GET /player/status") {
            root.held = done;
            return;
        }
        if (holdLoad && key === "POST /player/load") {
            root.heldLoad = done;
            return;
        }
        if (holdPlay && key === "POST /player/play") {
            root.heldPlay = done;
            return;
        }
        var a = root.answers[key];
        if (typeof a === "function")
            a = a(body, path);
        if (!a)
            a = [404, { error: "not here" }];
        done(a[0], a[1]);
    }

    StreamingStore {
        id: store
        transport: root.fakeTransport
    }

    Player {
        id: player
        replayGain: "off"
        urlResolver: function(track, done, format) { store.resolve(track, done, format); }
        streamingTransport: root.fakeTransport
    }

    SpotifyEngine {
        id: spotify
        transport: root.fakeTransport
    }

    // A media session on the Spotify engine, against a fake
    // com.webos.service.mediacontroller that records what it is told.
    property var sessionCalls: []
    QtObject {
        id: fakeBus
        function subscribe(uri, args, onReply, onError) {
            onReply({ payload: JSON.stringify({ returnValue: true, subscribed: true }) });
            return { cancel: function() {} };
        }
        function call(uri, args, onReply, onError) {
            root.sessionCalls = root.sessionCalls.concat([uri.replace(/^.*\//, "")]);
            onReply({ payload: "{\"returnValue\":true}" });
        }
    }
    QtObject {
        id: spotifyPlayer
        readonly property bool playing: spotify.isPlaying
        readonly property var current: ({ title: "T", path: "spotify:track:x" })
        readonly property real duration: spotify.duration
    }
    MediaSession {
        id: spotifySession
        bus: fakeBus
        appId: "org.webosports.app.music"
        player: spotifyPlayer
    }

    SignalSpy {
        id: finishedSpy
        target: store
        signalName: "downloadFinished"
    }

    SignalSpy {
        id: endSpy
        target: spotify
        signalName: "endOfMedia"
    }

    TestCase {
        name: "StreamingJs"

        function test_split() {
            compare(Streaming.split("youtube:abc"), { provider: "youtube", id: "abc" });
            compare(Streaming.split("spotify:track:9x"), { provider: "spotify", id: "track:9x" });
            compare(Streaming.split("/media/internal/a.mp3"), null);
            compare(Streaming.split("file:///a.mp3"), null);
            verify(Streaming.isSpotify("spotify:track:1"));
            verify(!Streaming.isSpotify("tidal:1"));
            verify(Streaming.isRemote("tidal:1"));
            verify(!Streaming.isRemote("/a.mp3"));
        }

        // A web stream plays through Internet Radio: "radio:u." and the
        // address as Go's base64.RawURLEncoding has it (radio.go decodes it).
        function test_web_stream_path() {
            compare(Streaming.webStreamPath("http://mine.example/1"), "radio:u.aHR0cDovL21pbmUuZXhhbXBsZS8x");
            compare(Streaming.webStreamPath("http://a.example/ab"), "radio:u.aHR0cDovL2EuZXhhbXBsZS9hYg");
            compare(Streaming.webStreamPath("http://a.example/abc"), "radio:u.aHR0cDovL2EuZXhhbXBsZS9hYmM");
            compare(Streaming.webStreamPath("http://a.example/~~~?>>"), "radio:u.aHR0cDovL2EuZXhhbXBsZS9-fn4_Pj4");
            compare(Streaming.webStreamPath("https://radio.example/caf\u00e9.mp3?a=1"),
                    "radio:u.aHR0cHM6Ly9yYWRpby5leGFtcGxlL2NhZsOpLm1wMz9hPTE");
            compare(Streaming.webStreamPath("HTTPS://radio.example/x"), "radio:u." + "SFRUUFM6Ly9yYWRpby5leGFtcGxlL3g");
            compare(Streaming.webStreamPath("/media/internal/a.mp3"), null);
            compare(Streaming.webStreamPath("file:///a.mp3"), null);
            compare(Streaming.webStreamPath("youtube:abc"), null);
            compare(Streaming.webStreamPath("ftp://a.example/x.mp3"), null);
            compare(Streaming.webStreamPath("http://"), null);
            compare(Streaming.webStreamPath("http://a.example/a b.mp3"), null);
            compare(Streaming.webStreamPath(undefined), null);
            var p = Streaming.webStreamPath("http://mine.example/1");
            compare(Streaming.split(p), { provider: "radio", id: "u.aHR0cDovL21pbmUuZXhhbXBsZS8x" });
            compare(Streaming.displayName("radio"), "Internet Radio");
        }

        function test_web_stream_title() {
            compare(Streaming.webStreamTitle("http://icecast.omroep.nl/radio1-bb-mp3"), "radio1-bb-mp3");
            compare(Streaming.webStreamTitle("https://s.example/live/caf%C3%A9.pls?x=1#y"), "caf\u00e9.pls");
            compare(Streaming.webStreamTitle("https://s.example/"), "s.example");
            compare(Streaming.webStreamTitle("https://s.example/stations/radio1/"), "radio1");
            compare(Streaming.webStreamTitle("https://s.example:8000"), "s.example:8000");
            compare(Streaming.webStreamTitle("https://s.example/a%ZZ"), "a%ZZ");
            compare(Streaming.webStreamTitle("not a link"), "");
        }

        function test_track() {
            var t = Streaming.track({ id: "42", provider: "tidal", title: "T", artist: "A", album: "",
                                      thumbnail: "https://img/1.jpg", duration_ms: 123000, path: "tidal:42" }, "Tidal");
            compare(t.path, "tidal:42");
            compare(t.album, "Tidal");
            compare(t.duration, 123000);
            compare(t.artUrl, "https://img/1.jpg");
            verify(t.remote);
            compare(Streaming.track({ id: "7", provider: "jamendo" }).path, "jamendo:7");
        }

        // The service's name standing in for an artist it did not give is no
        // artist; a self-titled album's artist is.
        function test_artist_of() {
            var none = Streaming.track({ id: "1", provider: "youtube", title: "T" }, "YouTube Music");
            compare(Streaming.artistOf(none, "YouTube Music"), "");
            compare(Streaming.artistOf(Streaming.track({ id: "2", provider: "tidal", title: "T" }), ""), "");
            var tracy = Streaming.track({ id: "3", provider: "tidal", title: "Fast Car", artist: "Tracy Chapman",
                                          album: "Tracy Chapman" }, "Tidal");
            compare(Streaming.artistOf(tracy, "Tidal"), "Tracy Chapman");
            compare(Streaming.artistOf({ path: "/m/a.mp3", artist: "X", album: "X" }, ""), "X");
            compare(Streaming.artistOf(null, ""), "");
        }

        // The dashboard's line under the title: which service a track is from.
        function test_source_line() {
            var paint = Streaming.track({ id: "63T7DJ1AFDD6Bn8VzG6JE8", provider: "spotify", title: "Paint It, Black",
                                          artist: "The Rolling Stones", album: "Aftermath" }, "Spotify");
            compare(Streaming.providerOf(paint), "spotify");
            compare(Streaming.sourceLine(paint, "Spotify"), "The Rolling Stones \u00b7 Spotify");
            // the service's own name when the daemon gives none
            compare(Streaming.sourceLine(paint, ""), "The Rolling Stones \u00b7 Spotify");
            // a station: no artist apart from the service
            var station = { path: "radio:s.abc", title: "Radio 1", artist: "Internet Radio", album: "Internet Radio",
                            remote: true };
            compare(Streaming.providerOf(station), "radio");
            compare(Streaming.sourceLine(station, "Internet Radio"), "Internet Radio");
            // a file on the device: its artist only
            var file = { path: "/media/internal/music/a.mp3", artist: "Blue Band", album: "Deep Water" };
            compare(Streaming.providerOf(file), "");
            compare(Streaming.sourceLine(file, ""), "Blue Band");
            compare(Streaming.sourceLine(null, ""), "");
            // a service that plays only a preview of it
            compare(Streaming.sourceLine(paint, "Spotify", true), "The Rolling Stones \u00b7 Spotify \u00b7 Preview");
            compare(Streaming.sourceLine(station, "Internet Radio", true), "Internet Radio \u00b7 Preview");
            compare(Streaming.sourceLine(file, "", true), "Blue Band");
        }

        function test_preview_of() {
            compare(Streaming.previewOf({ url: "u", preview: "Tidal plays 30-second previews" }), "Tidal plays 30-second previews");
            compare(Streaming.previewOf({ url: "u" }), "");
            compare(Streaming.previewOf({ url: "u", preview: true }), "");
            compare(Streaming.previewOf(null), "");
        }

        function test_signed_in() {
            var daemon = [{ id: "youtube", name: "YouTube" }, { id: "tidal", name: "Tidal" },
                          { id: "qobuz", name: "Qobuz" }, { id: "deezer", name: "Deezer" }];
            // Qobuz's account was removed; the daemon still has its token.
            var accounts = ["org.webosports.app.music.tidal", "org.webosports.app.music.deezer", "com.palm.google"];
            compare(Streaming.signedIn(daemon, accounts).map(function(p) { return p.id; }), ["deezer", "tidal", "youtube"]);
            // Accounts could not be asked: the daemon's list stands.
            compare(Streaming.signedIn(daemon, null).length, 4);
            compare(Streaming.signedIn(null, accounts).length, 0);
        }

        // A media server signed in in Videos is signed in here too; only
        // those three, and only with their own kind of account.
        function test_signed_in_through_videos() {
            var daemon = [{ id: "jellyfin" }, { id: "emby" }, { id: "plex", name: "Plex" }, { id: "tidal" }, { id: "subsonic" }];
            var accounts = ["org.webosports.video.jellyfin", "org.webosports.video.plex", "org.webosports.video.tidal",
                            "org.webosports.video.subsonic", "org.webosports.app.music.emby"];
            compare(Streaming.signedIn(daemon, accounts).map(function(p) { return p.id + "=" + p.name; }),
                    ["emby=Emby", "jellyfin=Jellyfin", "plex=Plex"]);
            compare(Streaming.signedIn(daemon, ["org.webosports.video.emby"]).map(function(p) { return p.id; }), ["emby"]);
        }

        // A Subsonic song says where it sits on its album; one that says
        // nothing, or nonsense, sits nowhere.
        // Each service shows its account's icon: Music's own account first,
        // Videos' for a media server only; none without an account.
        function test_signed_in_icons() {
            var daemon = [{ id: "jellyfin" }, { id: "subsonic" }, { id: "tidal" }, { id: "youtube" }, { id: "plex" }];
            var accounts = ["org.webosports.video.jellyfin", "org.webosports.app.music.subsonic",
                            "org.webosports.video.tidal", "org.webosports.app.music.plex", "org.webosports.video.plex"];
            var icons = {
                "org.webosports.video.jellyfin": "/usr/palm/public/accounts/org.webosports.video.jellyfin/images/jellyfin-48x48.png",
                "org.webosports.app.music.subsonic": "/a/subsonic.png",
                "org.webosports.video.tidal": "/a/tidal.png",
                "org.webosports.app.music.plex": "/a/music-plex.png",
                "org.webosports.video.plex": "/a/video-plex.png"
            };
            compare(Streaming.signedIn(daemon, accounts, icons).map(function(p) { return p.id + "=" + p.icon; }),
                    ["jellyfin=file:///usr/palm/public/accounts/org.webosports.video.jellyfin/images/jellyfin-48x48.png",
                     "plex=file:///a/music-plex.png", "subsonic=file:///a/subsonic.png", "youtube="]);
            // Only a file's own path; nothing given, nothing shown.
            compare(Streaming.signedIn([{ id: "subsonic" }], accounts, { "org.webosports.app.music.subsonic": "images/s.png" })[0].icon, "");
            compare(Streaming.signedIn([{ id: "subsonic" }], accounts)[0].icon, "");
            // A service of Music's own takes no icon of a Videos account.
            compare(Streaming.signedIn([{ id: "tidal" }], ["org.webosports.app.music.tidal"], icons)[0].icon, "");
        }

        // listAccounts' answer: the accounts not being deleted, with the
        // first 48x48 icon file of each kind; no list, null.
        function test_accounts_from() {
            var got = Streaming.accountsFrom({ returnValue: true, results: [
                { templateId: "org.webosports.video.m3u", icon: { loc_32x32: "/m32.png", loc_48x48: "/m1.png" } },
                { templateId: "org.webosports.video.m3u", icon: { loc_48x48: "/m2.png" } },
                { templateId: "org.webosports.app.music.tidal", beingDeleted: true, icon: { loc_48x48: "/t.png" } },
                { templateId: "org.webosports.app.music.subsonic" },
                { templateId: "org.webosports.app.music.deezer", icon: { loc_32x32: "/d32.png" } },
                { templateId: "org.webosports.app.music.qobuz", icon: { loc_32x32: "/q32.png", loc_48x48: 48 } },
                null
            ] });
            compare(got.ids, ["org.webosports.video.m3u", "org.webosports.video.m3u", "org.webosports.app.music.subsonic",
                              "org.webosports.app.music.deezer", "org.webosports.app.music.qobuz"]);
            compare(got.icons, { "org.webosports.video.m3u": "/m1.png" });
            compare(Streaming.accountsFrom({ returnValue: false, results: [] }), null);
            compare(Streaming.accountsFrom({ returnValue: true }), null);
            compare(Streaming.accountsFrom(null), null);
        }

        // A service playlist's line: its count, stations for radio; with no
        // count, where it is from.
        function test_playlist_detail() {
            compare(Streaming.playlistDetail("radio", 0, "Radio Browser"), "Radio Browser");
            compare(Streaming.playlistDetail("radio", 12, "stations.m3u"), "12 stations");
            compare(Streaming.playlistDetail("radio", 1, ""), "1 station");
            compare(Streaming.playlistDetail("tidal", 30, "me"), "30 songs");
            compare(Streaming.playlistDetail("tidal", 1, "me"), "1 song");
            compare(Streaming.playlistDetail("tidal", 0, ""), "");
            compare(Streaming.playlistDetail("tidal", undefined, "me"), "me");
        }

        function test_track_place() {
            var t = Streaming.track({ id: "s1", provider: "subsonic", title: "T", track: 3, disc: 2 }, "Subsonic");
            compare(t.track, 3);
            compare(t.disc, 2);
            var u = Streaming.track({ id: "s2", provider: "subsonic", title: "T", track: -1 }, "Subsonic");
            compare(u.track, 0);
            compare(u.disc, 0);
        }

        // Downloads: which tracks, what the service is asked with, how far.
        function test_signed_in_download() {
            var got = Streaming.signedIn([{ id: "jellyfin", name: "Jellyfin", download: true },
                                          { id: "tidal", name: "Tidal" },
                                          { id: "jamendo", name: "Jamendo", download: "yes" }], null);
            compare(got.map(function(p) { return p.id + ":" + p.download; }).join(" "),
                    "jamendo:false jellyfin:true tidal:false");
        }

        function test_download_id() {
            compare(Streaming.downloadId(Streaming.track({ id: "9", provider: "jamendo", path: "jamendo:9" })), "jamendo:9");
            compare(Streaming.downloadId({ path: "plex:srv.12", remote: true }), "plex:srv.12");
            compare(Streaming.downloadId({ path: "spotify:track:x", remote: true }), "");
            compare(Streaming.downloadId({ path: "/media/internal/a.mp3" }), "");
            compare(Streaming.downloadId({ path: "jamendo:9" }), "");
            compare(Streaming.downloadId(null), "");
        }

        function test_download_request() {
            var t = Streaming.track({ id: "7", provider: "jellyfin", title: "Song", artist: "Ana", album: "Sky",
                                      track: 3, disc: 2, path: "jellyfin:7" }, "Jellyfin");
            compare(JSON.stringify(Streaming.downloadRequest(t, "Jellyfin")),
                    JSON.stringify({ trackId: "7", title: "Song", artist: "Ana", album: "Sky", track: 3, disc: 2 }));
            // No artist or album from the service: not the service's name in their place.
            var bare = Streaming.track({ id: "live1", provider: "archive", title: "A Concert", path: "archive:live1" }, "Internet Archive");
            compare(bare.artist, "Internet Archive");
            compare(JSON.stringify(Streaming.downloadRequest(bare, "Internet Archive")),
                    JSON.stringify({ trackId: "live1", title: "A Concert", artist: "", album: "", track: 0, disc: 0 }));
            // An artist with no album keeps the artist.
            var solo = Streaming.track({ id: "2", provider: "archive", title: "T", artist: "Band", path: "archive:2" }, "Internet Archive");
            var req = Streaming.downloadRequest(solo, "Internet Archive");
            compare(req.artist, "Band");
            compare(req.album, "");
        }

        function test_download_state() {
            var by = Streaming.downloadsById([{ id: "jamendo:9", state: "downloading", progress: 0.5 }, null, { state: "done" },
                                              { id: "jamendo:8", state: "done" }, { id: "jamendo:7", state: "odd" }]);
            compare(Object.keys(by).sort().join(" "), "jamendo:7 jamendo:8 jamendo:9");
            compare(Streaming.downloadState(by, { path: "jamendo:9", remote: true }), "downloading");
            compare(Streaming.downloadState(by, { path: "jamendo:8", remote: true }), "done");
            compare(Streaming.downloadState(by, { path: "jamendo:7", remote: true }), "none");
            compare(Streaming.downloadState(by, { path: "jamendo:1", remote: true }), "none");
            compare(Streaming.downloadState(null, { path: "jamendo:1", remote: true }), "none");
            compare(Streaming.downloadsById("x") !== null, true);
        }

        function test_finished_downloads() {
            var before = Streaming.downloadsById([{ id: "a:1", state: "downloading" }, { id: "a:2", state: "done" }, { id: "a:3", state: "queued" }]);
            var after = Streaming.downloadsById([{ id: "a:1", state: "done" }, { id: "a:2", state: "done" }, { id: "a:3", state: "downloading" },
                                                 { id: "a:4", state: "done" }]);
            // Only what was on its way and is whole now: not one already done, nor one first seen done.
            compare(Streaming.finishedDownloads(before, after).map(function(d) { return d.id; }).join(" "), "a:1");
            compare(Streaming.finishedDownloads({}, after).length, 0);
        }

        function test_download_line() {
            compare(Streaming.downloadLine({ state: "done", artist: "Ana", album: "Sky" }), "Ana \u2014 Sky");
            compare(Streaming.downloadLine({ state: "downloading", progress: 0.426, artist: "Ana", album: "" }), "Ana \u00b7 Downloading 43%");
            compare(Streaming.downloadLine({ state: "downloading", progress: 7 }), "Downloading 100%");
            compare(Streaming.downloadLine({ state: "queued", artist: "", album: "" }), "Waiting");
            compare(Streaming.downloadLine({ state: "failed", error: "the download broke off", artist: "Ana" }),
                    "Ana \u00b7 Failed: the download broke off");
            compare(Streaming.downloadLine({ state: "failed" }), "Failed");
            compare(Streaming.downloadsSummary([], 0), "Songs kept on this device");
            compare(Streaming.downloadsSummary([{}], 0), "1 song");
            compare(Streaming.downloadsSummary([{}, {}, {}], 2), "3 songs \u00b7 2 downloading");
        }

        function test_signed_in_browse() {
            var got = Streaming.signedIn([{ id: "subsonic", name: "Subsonic", browse: true },
                                          { id: "jamendo", name: "Jamendo" },
                                          { id: "tidal", name: "Tidal", browse: "yes" }], null);
            compare(got.map(function(p) { return p.browse; }), [false, true, false]);
        }

        function test_album_and_artist() {
            var al = Streaming.album({ id: 9, provider: "subsonic", name: "Blue", artist: "Joni",
                                       artist_id: "ar1", year: 1971, thumbnail: "http://127.0.0.1:8730/subsonicart?id=c9",
                                       tracks: 10 }, "Subsonic");
            compare(al.id, "9");
            compare(al.title, "Blue");
            compare(al.artist, "Joni");
            compare(al.artistId, "ar1");
            compare(al.year, 1971);
            compare(al.trackCount, 10);
            compare(al.tracks, []);
            compare(al.artUrl, "http://127.0.0.1:8730/subsonicart?id=c9");
            verify(al.remote);
            // No artist given: the service stands in, as for its tracks.
            var bare = Streaming.album({ id: "x", provider: "subsonic" }, "Subsonic");
            compare(bare.artist, "Subsonic");
            compare(bare.year, 0);
            compare(bare.trackCount, 0);
            compare(bare.artistId, "");
            var ar = Streaming.artist({ id: "ar1", provider: "subsonic", name: "Joni", albums: 4, thumbnail: "u" });
            compare(ar.name, "Joni");
            compare(ar.albumCount, 4);
            compare(ar.artUrl, "u");
            verify(ar.remote);
            compare(Streaming.artist({ id: "y", albums: -2 }).albumCount, 0);
        }

        function test_album_detail() {
            compare(Streaming.albumDetail({ year: 1971, trackCount: 10 }), "1971 · 10 songs");
            compare(Streaming.albumDetail({ year: 0, trackCount: 1 }), "1 song");
            compare(Streaming.albumDetail({ year: 2001, trackCount: 0 }), "2001");
            compare(Streaming.albumDetail(null), "");
        }

        function test_formats() {
            compare(Streaming.formats(null), null);
            compare(Streaming.formats({ url: "u" }), null);
            compare(Streaming.formats({ url: "u", format: "" }), null);
            compare(Streaming.formats({ url: "u", format: "AAC 160", formats: ["AAC 160", "AAC 96"] }),
                    { format: "AAC 160", formats: ["AAC 160", "AAC 96"] });
            // The one playing is always among them; junk is left out.
            compare(Streaming.formats({ url: "u", format: "MP3 128", formats: ["AAC 96", "", 7] }),
                    { format: "MP3 128", formats: ["MP3 128", "AAC 96"] });
            compare(Streaming.formats({ url: "u", format: "OPUS 160" }),
                    { format: "OPUS 160", formats: ["OPUS 160"] });
        }

        function test_stored() {
            compare(Streaming.stored({ path: "/a.mp3", title: "x" }), "/a.mp3");
            var s = Streaming.stored({ path: "tidal:1", title: "T", artist: "A", album: "B", duration: 5,
                                       artUrl: "u", provider: "tidal", remote: true, extra: 1 });
            compare(s.path, "tidal:1");
            compare(s.artUrl, "u");
            verify(s.extra === undefined);
        }

        function test_queue_keeps_stream_fields() {
            var q = Queue.setTracks(Queue.create(), [{ path: "tidal:1", title: "T", artUrl: "u", provider: "tidal", remote: true }], 0, false);
            var r = Queue.deserialize(Queue.serialize(q, 0));
            compare(r.items[0].artUrl, "u");
            compare(r.items[0].provider, "tidal");
            verify(r.items[0].remote);
        }
    }

    Component {
        id: statsComponent
        StatsStore {}
    }

    // A favourite station keeps what Favorites shows of it, also after the
    // app starts again; a song of the library, or a track that is not the
    // one favourited, keeps nothing.
    TestCase {
        name: "StreamedFavorites"

        function fresh() {
            var st = createTemporaryObject(statsComponent, root);
            st.load();
            tryVerify(function() { return st.ready; }, 3000);
            return st;
        }

        function test_kept_and_listed() {
            var station = { path: "radio:rb.fav-test", title: "NPO Radio 1", artist: "The Netherlands",
                            album: "MP3 · 192 kbps", duration: 0, artUrl: "https://example.org/npo.png",
                            provider: "radio", remote: true };
            var song = { path: "tidal:fav-test", title: "Alpha", artist: "Aardvark", album: "A", duration: 1000,
                         artUrl: "", provider: "tidal", remote: true };
            var a = fresh();
            a.setFavorite(station.path, true, station);
            a.setFavorite(song.path, true, song);
            a.setFavorite("tidal:fav-test-nothing", true);
            a.setFavorite("tidal:fav-test-other", true, song);
            a.setFavorite("/music/fav-test.mp3", true, "/music/fav-test.mp3");
            compare(a.streamedFavorites().map(function(t) { return t.title; }), ["Alpha", "NPO Radio 1"]);
            verify(a.isFavorite("tidal:fav-test-nothing"));
            a.flush();

            var b = fresh();
            var got = b.streamedFavorites();
            compare(got.length, 2);
            compare(got[1].path, station.path);
            compare(got[1].artUrl, station.artUrl);
            compare(got[1].provider, "radio");
            verify(got[1].remote);

            // Favourited before Favorites kept streamed tracks: kept now.
            b.setFavorite("tidal:fav-test-nothing", true, { path: "tidal:fav-test-nothing", title: "Late",
                                                              artist: "", remote: true });
            compare(b.streamedFavorites().length, 3);
            // Taken out of Favorites.
            b.setFavorite(station.path, false, station);
            b.setFavorite(song.path, false);
            b.setFavorite("tidal:fav-test-nothing", false);
            compare(b.streamedFavorites().length, 0);
            b.flush();
        }
    }

    TestCase {
        name: "StreamingStore"

        function init() {
            root.calls = [];
            root.answers = {};
        }

        // A playlist a page at a time: offset asked for when given, next
        // from the service while it says there is more, and only forward.
        function test_playlist_pages() {
            root.answers["GET /provider/radio/playlist"] = function(body, path) {
                if (/offset=100/.test(path))
                    return [200, { tracks: [{ id: "rb.b", provider: "radio", title: "B", path: "radio:rb.b" }], more: false, next: 0 }];
                if (/offset=7/.test(path))
                    return [200, { tracks: [], more: true, next: 3 }];
                if (/offset=8/.test(path))
                    return [200, { tracks: [], more: true }];
                if (/offset=9/.test(path))
                    return [200, { tracks: [], more: false, next: 200 }];
                return [200, { tracks: [{ id: "rb.a", provider: "radio", title: "A", path: "radio:rb.a" }], more: true, next: 100 }];
            };
            var got = [];
            var keep = function(tracks, error, next) { got.push([tracks.map(function(t) { return t.title; }).join(","), error, next]); };
            store.playlistTracks("radio", "rb.top", keep);
            store.playlistTracks("radio", "rb.top", keep, 100);
            store.playlistTracks("radio", "rb.top", keep, 7);
            store.playlistTracks("radio", "rb.top", keep, 8);
            store.playlistTracks("radio", "rb.top", keep, 9);
            tryCompare(got, "length", 5);
            compare(got, [["A", "", 100], ["B", "", 0], ["", "", 0], ["", "", 0], ["", "", 0]]);
            var asked = root.calls.filter(function(c) { return c.path.indexOf("/provider/radio/playlist") === 0; })
                                  .map(function(c) { return c.path; });
            compare(asked.slice(-5), ["/provider/radio/playlist?id=rb.top", "/provider/radio/playlist?id=rb.top&offset=100",
                                      "/provider/radio/playlist?id=rb.top&offset=7", "/provider/radio/playlist?id=rb.top&offset=8",
                                      "/provider/radio/playlist?id=rb.top&offset=9"]);
            root.answers["GET /provider/radio/playlist"] = [502, { error: "down" }];
            got = [];
            store.playlistTracks("radio", "rb.top", keep, 100);
            tryCompare(got, "length", 1);
            compare(got[0], ["", "down", 0]);
            delete root.answers["GET /provider/radio/playlist"];
        }

        function test_unavailable_without_daemon() {
            store.refresh();
            tryCompare(store, "status", "unavailable");
            verify(!store.available);
            compare(store.providers.length, 0);
        }

        function test_providers_and_search() {
            root.answers["GET /providers"] = [200, { providers: [{ id: "youtube", name: "YouTube" }, { id: "jamendo", name: "Jamendo" }] }];
            root.answers["GET /provider/jamendo/search"] = function(body, path) {
                verify(path.indexOf("q=blue%20sky") > 0);
                verify(path.indexOf("limit=5") > 0);
                return [200, { tracks: [{ id: "9", provider: "jamendo", title: "Blue", artist: "Sky", path: "jamendo:9" }] }];
            };
            store.refresh();
            tryCompare(store, "status", "ready");
            verify(store.available);
            compare(store.providerName("jamendo"), "Jamendo");
            var got = null;
            store.search("jamendo", " blue sky ", 5, function(tracks) { got = tracks; });
            tryVerify(function() { return got !== null; });
            compare(got.length, 1);
            compare(got[0].path, "jamendo:9");
            verify(got[0].remote);
            // Nothing typed: no request.
            var before = root.calls.length;
            store.search("jamendo", "  ", 5, function(tracks) { got = tracks; });
            compare(root.calls.length, before);
        }

        function test_search_error() {
            root.answers["GET /provider/tidal/search"] = [502, { error: "tidal: 401" }];
            var err = null;
            store.search("tidal", "x", 5, function(tracks, e) { err = e; });
            tryVerify(function() { return err !== null; });
            compare(err, "tidal: 401");
        }

        function test_resolve() {
            root.answers["POST /provider/tidal/resolve"] = function(body) {
                compare(body.trackId, "42");
                return [200, { url: "http://127.0.0.1:8730/tidalstream?id=42" }];
            };
            var url = null;
            store.resolve({ path: "tidal:42" }, function(u) { url = u; });
            tryVerify(function() { return url !== null; });
            compare(url, "http://127.0.0.1:8730/tidalstream?id=42");
            var err = null;
            store.resolve({ path: "/local.mp3" }, function(u, e) { err = e; });
            verify(err !== "");
        }

        // Downloads: only for a service that lets its music be kept; each
        // track asked for with its names; the list kept by id; a download
        // that becomes whole is signalled once.
        function test_downloads() {
            var list = [];
            root.answers["GET /providers"] = [200, { providers: [{ id: "jamendo", name: "Jamendo", download: true },
                                                                 { id: "youtube", name: "YouTube" }] }];
            root.answers["GET /downloads"] = function() {
                return [200, { downloads: list, downloading: list.filter(function(d) { return d.state !== "done"; }).length }];
            };
            var asked = [];
            root.answers["POST /provider/jamendo/download"] = function(body) {
                asked.push(body);
                list = list.concat([{ id: "jamendo:" + body.trackId, provider: "jamendo", trackId: body.trackId, title: body.title,
                                      artist: body.artist, album: body.album, state: "downloading", progress: 0.25 }]);
                return [200, { download: list[list.length - 1] }];
            };
            store.refresh();
            tryCompare(store, "status", "ready");
            var song = Streaming.track({ id: "9", provider: "jamendo", title: "Blue", artist: "Sky", album: "Day", track: 2, path: "jamendo:9" }, "Jamendo");
            var video = Streaming.track({ id: "v", provider: "youtube", title: "Clip", path: "youtube:v" }, "YouTube");
            verify(store.canDownload(song));
            verify(!store.canDownload(video));
            verify(!store.canDownload({ path: "/media/internal/a.mp3" }));
            compare(store.downloadState(song), "none");

            finishedSpy.clear();
            var error = null;
            store.download([song, video], function(e) { error = e; });
            tryVerify(function() { return error !== null; });
            compare(error, "");
            // The video was never asked for.
            compare(asked.length, 1);
            compare(JSON.stringify(asked[0]), JSON.stringify({ trackId: "9", title: "Blue", artist: "Sky", album: "Day", track: 2, disc: 0 }));
            tryCompare(store, "downloading", 1);
            compare(store.downloadState(song), "downloading");
            compare(store.downloadList.length, 1);
            compare(finishedSpy.count, 0);

            // It becomes whole: signalled, once.
            list = [{ id: "jamendo:9", provider: "jamendo", trackId: "9", title: "Blue", artist: "Sky", album: "Day", state: "done",
                      progress: 1, path: "/media/internal/Music/Sky/Day/02 Blue.mp3" }];
            store.refreshDownloads();
            tryCompare(finishedSpy, "count", 1);
            compare(finishedSpy.signalArguments[0][0].title, "Blue");
            compare(store.downloadState(song), "done");
            compare(store.downloading, 0);
            store.refreshDownloads();
            wait(0);
            compare(finishedSpy.count, 1);

            // Nothing that can be downloaded: no request, and it says so.
            var before = root.calls.length;
            error = null;
            store.download(video, function(e) { error = e; });
            verify(error !== null && error !== "");
            compare(root.calls.length, before);

            // A refusal is passed on.
            root.answers["POST /provider/jamendo/download"] = [507, { error: "there is not enough free space for this track" }];
            error = null;
            store.download(song, function(e) { error = e; });
            tryVerify(function() { return error !== null; });
            compare(error, "there is not enough free space for this track");

            // Stop and delete name the download by its id.
            root.answers["POST /downloads/cancel"] = [200, { ok: true }];
            root.answers["POST /downloads/delete"] = [200, { ok: true }];
            root.calls = [];
            store.cancelDownload("jamendo:9");
            store.deleteDownload("jamendo:9");
            var posts = root.calls.filter(function(c) { return c.method === "POST"; });
            compare(posts.map(function(c) { return c.path + " " + c.body.id; }).join(", "),
                    "/downloads/cancel jamendo:9, /downloads/delete jamendo:9");

            // The service gone: nothing is listed as kept.
            delete root.answers["GET /providers"];
            store.refresh();
            tryCompare(store, "status", "unavailable");
            compare(store.downloadList.length, 0);
            compare(store.downloadState(song), "none");
        }

        // The user's playlists on the services that have any, asked once per
        // refresh; a playlist's tracks become the app's tracks.
        // A library to browse: each kind of page asks its own route, keeps
        // only what has an id, and says why when the service would not.
        function test_browse() {
            root.answers["GET /providers"] = [200, { providers: [{ id: "subsonic", name: "Subsonic", browse: true }] }];
            store.refresh();
            tryVerify(function() { return store.provider("subsonic") !== null; });
            verify(store.provider("subsonic").browse);
            root.answers["GET /provider/subsonic/artists"] = [200, { artists: [
                { id: "ar1", provider: "subsonic", name: "Joni", albums: 2 }, { name: "no id" }] }];
            root.answers["GET /provider/subsonic/albums"] = [200, { albums: [
                { id: "al1", provider: "subsonic", name: "Blue", artist: "Joni", artist_id: "ar1", tracks: 2 }] }];
            root.answers["GET /provider/subsonic/artist"] = [200, { albums: [
                { id: "al1", provider: "subsonic", name: "Blue" }, { id: "al2", provider: "subsonic", name: "Hejira" }] }];
            root.answers["GET /provider/subsonic/album"] = [200, { tracks: [
                { id: "s1", provider: "subsonic", title: "All I Want", artist: "Joni", album: "Blue", track: 1,
                  duration_ms: 214000, path: "subsonic:s1" },
                { provider: "subsonic", title: "no id" }] }];
            var got = null;
            function take(list, err) { got = { list: list, error: err }; }
            function lastPath() { return root.calls[root.calls.length - 1].path; }

            got = null;
            store.browse("subsonic", "artists", "", take);
            tryVerify(function() { return got !== null; });
            compare(lastPath(), "/provider/subsonic/artists");
            compare(got.error, "");
            compare(got.list.length, 1);
            compare(got.list[0].name, "Joni");
            compare(got.list[0].albumCount, 2);

            got = null;
            store.browse("subsonic", "albums", "", take);
            tryVerify(function() { return got !== null; });
            compare(lastPath(), "/provider/subsonic/albums?list=newest");
            compare(got.list[0].title, "Blue");
            compare(got.list[0].artistId, "ar1");
            got = null;
            store.browse("subsonic", "albums", "random", take);
            tryVerify(function() { return got !== null; });
            compare(lastPath(), "/provider/subsonic/albums?list=random");

            got = null;
            store.browse("subsonic", "artist", "ar 1", take);
            tryVerify(function() { return got !== null; });
            compare(lastPath(), "/provider/subsonic/artist?id=ar%201");
            compare(got.list.map(function(a) { return a.title; }), ["Blue", "Hejira"]);
            // An album of an artist with no artist of its own: the service.
            compare(got.list[0].artist, "Subsonic");

            got = null;
            store.browse("subsonic", "album", "al1", take);
            tryVerify(function() { return got !== null; });
            compare(lastPath(), "/provider/subsonic/album?id=al1");
            compare(got.list.length, 1);
            compare(got.list[0].path, "subsonic:s1");
            compare(got.list[0].track, 1);
            compare(got.list[0].duration, 214000);
            verify(got.list[0].remote);

            // Refused, and not answered at all.
            root.answers["GET /provider/subsonic/artists"] = [409, { error: "subsonic has no library to browse" }];
            got = null;
            store.browse("subsonic", "artists", "", take);
            tryVerify(function() { return got !== null; });
            compare(got.list, []);
            compare(got.error, "subsonic has no library to browse");
            root.answers["GET /provider/subsonic/album"] = [200, { albums: [] }];
            got = null;
            store.browse("subsonic", "album", "al1", take);
            tryVerify(function() { return got !== null; });
            compare(got.list, []);
            compare(got.error, "The service did not answer.");
            delete root.answers["GET /provider/subsonic/artist"];
            got = null;
            store.browse("subsonic", "artist", "ar1", take);
            tryVerify(function() { return got !== null; });
            compare(got.error, "not here");
        }

        function test_service_playlists() {
            root.answers["GET /providers"] = [200, { providers: [{ id: "spotify", name: "Spotify" }, { id: "jamendo", name: "Jamendo" }] }];
            root.answers["GET /provider/spotify/playlists"] = [200, { playlists: [
                { id: "p1", name: "Road", owner: "me", thumbnail: "https://i/1", tracks: 2 },
                { name: "no id" }] }];
            root.answers["GET /provider/jamendo/playlists"] = [409, { error: "jamendo has no playlists to share" }];
            root.answers["GET /provider/spotify/playlist"] = function(body, path) {
                verify(path.indexOf("id=p1") > 0, path);
                return [200, { tracks: [{ id: "t1", provider: "spotify", title: "One", artist: "A", album: "Al",
                                          duration_ms: 61000, path: "spotify:track:t1", thumbnail: "https://i/t" }] }];
            };
            store.refresh();
            tryVerify(function() { return store.servicePlaylists.length === 1; });
            compare(store.servicePlaylists[0].provider, "spotify");
            compare(store.servicePlaylists[0].name, "Spotify");
            compare(store.servicePlaylists[0].playlists.length, 1);
            compare(store.servicePlaylists[0].playlists[0].name, "Road");
            wait(50);
            var asked = root.calls.filter(function(c) { return c.path === "/provider/spotify/playlists"; }).length;
            compare(asked, 1);
            var got = null;
            store.playlistTracks("spotify", "p1", function(tracks, error) { got = { tracks: tracks, error: error }; });
            tryVerify(function() { return got !== null; });
            compare(got.error, "");
            compare(got.tracks.length, 1);
            compare(got.tracks[0].path, "spotify:track:t1");
            verify(got.tracks[0].remote);
            compare(got.tracks[0].duration, 61000);
            // Signed out of everything: no playlists left.
            root.answers["GET /providers"] = [200, { providers: [] }];
            store.refresh();
            tryVerify(function() { return store.servicePlaylists.length === 0; });
        }

        // The format asked for, else the service's preferred one, goes to
        // the service; the ones it has come back.
        function test_resolve_formats() {
            var asked = [];
            root.answers["POST /provider/soundcloud/resolve"] = function(body) {
                asked.push(body.format === undefined ? "none" : body.format);
                return [200, { url: "https://cdn/" + body.trackId, format: body.format || "AAC 160",
                               formats: ["AAC 160", "AAC 96"] }];
            };
            var got = null;
            store.preferredFormats = {};
            store.resolve({ path: "soundcloud:5" }, function(u, e, f) { got = f; });
            tryVerify(function() { return got !== null; });
            compare(got, { format: "AAC 160", formats: ["AAC 160", "AAC 96"] });
            store.preferredFormats = { soundcloud: "AAC 96", youtube: "OPUS 160" };
            got = null;
            store.resolve({ path: "soundcloud:5" }, function(u, e, f) { got = f; });
            tryVerify(function() { return got !== null; });
            compare(got.format, "AAC 96");
            got = null;
            store.resolve({ path: "soundcloud:5" }, function(u, e, f) { got = f; }, "AAC 160");
            tryVerify(function() { return got !== null; });
            compare(asked, ["none", "AAC 96", "AAC 160"]);
            // A service without a choice: no formats.
            root.answers["POST /provider/jamendo/resolve"] = [200, { url: "https://j/1.mp3" }];
            var done = false;
            store.resolve({ path: "jamendo:1" }, function(u, e, f) { got = f; done = true; });
            tryVerify(function() { return done; });
            compare(got, null);
            store.preferredFormats = {};
        }
    }

    TestCase {
        name: "PlayerStreams"
        when: windowShown

        function init() {
            root.calls = [];
            root.answers = {};
            player.clearQueue();
        }

        function fileUrl(rel) {
            return "file://" + (root.fixtures + "/" + rel).split("/").map(encodeURIComponent).join("/");
        }

        function test_streamed_track_plays_from_its_resolved_url() {
            root.answers["POST /provider/jamendo/resolve"] = function(body) {
                return [200, { url: fileUrl(body.trackId === "1" ? "Various/Summer Mix/01 Ana Ray - Sun.ogg"
                                                                 : "Various/Summer Mix/02 Cool Cats - Sun.ogg") }];
            };
            player.playTracks([{ path: "jamendo:1", title: "One", remote: true },
                               { path: "jamendo:2", title: "Two", remote: true }], 0, false);
            tryVerify(function() { return player.playing; }, 5000);
            compare(player.active.path, "jamendo:1");
            player.next();
            compare(player.current.title, "Two");
            tryVerify(function() { return player.playing && player.active.path === "jamendo:2"; }, 5000);
            var resolves = root.calls.filter(function(c) { return c.path.indexOf("/resolve") > 0; });
            verify(resolves.length >= 2);
        }

        // Internet radio takes a few seconds to start: waiting from the tap
        // until the stream is heard (resolving, then loading), a tap meanwhile
        // pauses, and a pause or the sound ends it.
        function test_waiting_until_the_stream_is_heard() {
            var held = null;
            var resolver = player.urlResolver;
            player.urlResolver = function(track, done) { held = done; };
            var url = fileUrl("Various/Summer Mix/01 Ana Ray - Sun.ogg");
            player.playTracks([{ path: "jamendo:slow", title: "Slow", remote: true }], 0, false);
            verify(held !== null);
            verify(player.waiting);
            verify(!player.playing);
            held(url, "", null, "");
            verify(player.waiting);
            tryVerify(function() { return player.playing && player.position > 0; }, 5000);
            tryVerify(function() { return !player.waiting; }, 2000);

            // Picked again and tapped while it resolves: paused, no spinner,
            // and the late answer does not start it.
            held = null;
            player.urlResolver = function(track, done) { held = done; };
            player.playTracks([{ path: "jamendo:slow2", title: "Slow 2", remote: true }], 0, false);
            verify(player.waiting);
            player.toggle();
            verify(!player.waiting);
            held(url, "", null, "");
            wait(300);
            verify(!player.playing);
            verify(!player.waiting);

            // Played from a pause: waiting again until the position moves.
            player.play();
            verify(player.waiting);
            tryVerify(function() { return player.playing && !player.waiting; }, 5000);
            player.pause();
            verify(!player.waiting);
            player.urlResolver = resolver;
        }

        function test_unresolvable_track_is_skipped() {
            root.answers["POST /provider/jamendo/resolve"] = function(body) {
                if (body.trackId === "bad")
                    return [502, { error: "gone" }];
                return [200, { url: fileUrl("Various/Summer Mix/03 Zed - Sun.ogg") }];
            };
            var failed = [];
            var onFailed = function(track, reason) { failed.push(reason); };
            player.failed.connect(onFailed);
            player.playTracks([{ path: "jamendo:bad", title: "Bad", remote: true },
                               { path: "jamendo:ok", title: "Ok", remote: true }], 0, false);
            tryCompare(player.current, "title", "Ok", 5000);
            tryVerify(function() { return player.playing; }, 5000);
            compare(failed, ["gone"]);
            player.failed.disconnect(onFailed);
        }

        // Jamendo's shared client id is refused now and then: the same
        // track picked again is tried again, and says so when it fails
        // again rather than doing nothing.
        function test_track_that_failed_can_be_picked_again() {
            var attempts = 0;
            root.answers["POST /provider/jamendo/resolve"] = function(body) {
                attempts++;
                if (attempts <= 2)
                    return [502, { error: "jamendo: no audio for " + body.trackId }];
                return [200, { url: fileUrl("Various/Summer Mix/01 Ana Ray - Sun.ogg") }];
            };
            var failed = [];
            var onFailed = function(track, reason) { failed.push(reason); };
            player.failed.connect(onFailed);
            var track = { path: "jamendo:flaky", title: "Flaky", remote: true };
            player.playTracks([track], 0, false);
            tryCompare(failed, "length", 1, 5000);
            verify(!player.playing);
            player.playTracks([track], 0, false);
            tryCompare(failed, "length", 2, 5000);
            compare(failed[1], "jamendo: no audio for flaky");
            player.playTracks([track], 0, false);
            tryVerify(function() { return player.playing && player.active.path === "jamendo:flaky"; }, 5000);
            compare(attempts, 3);
            player.failed.disconnect(onFailed);
            player.pause();
        }

        // The streamed track's formats, and a switch that carries on from
        // where it was in the other format's stream.
        function test_switch_format() {
            var asked = [];
            root.answers["POST /provider/soundcloud/resolve"] = function(body) {
                var f = body.format || "AAC 160";
                asked.push(f);
                if (f === "OPUS 64")
                    return [502, { error: "soundcloud: no OPUS 64" }];
                return [200, { url: fileUrl(f === "AAC 96" ? "Various/Summer Mix/02 Cool Cats - Sun.ogg"
                                                           : "Various/Summer Mix/01 Ana Ray - Sun.ogg"),
                               format: f, formats: ["AAC 160", "AAC 96", "OPUS 64"] }];
            };
            player.playTracks([{ path: "soundcloud:7", title: "Seven", remote: true }], 0, false);
            tryVerify(function() { return player.playing && player.seekable; }, 5000);
            compare(player.currentFormat, { format: "AAC 160", formats: ["AAC 160", "AAC 96", "OPUS 64"] });
            player.pause();
            player.seek(1500);
            tryVerify(function() { return player.position >= 1500; }, 5000);

            // Paused, so only the seek to where it was can bring it there.
            var result = null;
            player.switchFormat("AAC 96", function(e) { result = e; });
            tryVerify(function() { return result !== null; }, 5000);
            compare(result, "");
            compare(asked[asked.length - 1], "AAC 96");
            compare(player.currentFormat.format, "AAC 96");
            verify(String(player.active.source).indexOf("Cool Cats") >= 0, String(player.active.source));
            tryVerify(function() { return player.seekable && player.active.position >= 1400; }, 5000);
            verify(!player.playing);

            // Playing, it plays on in the new one.
            player.play();
            result = null;
            player.switchFormat("AAC 160", function(e) { result = e; });
            tryVerify(function() { return result !== null; }, 5000);
            tryVerify(function() { return player.playing && String(player.active.source).indexOf("Ana Ray") >= 0; }, 5000);

            // Not to be had: the stream playing plays on.
            result = null;
            player.switchFormat("OPUS 64", function(e) { result = e; });
            tryVerify(function() { return result !== null; }, 5000);
            compare(result, "soundcloud: no OPUS 64");
            compare(player.currentFormat.format, "AAC 160");
            verify(player.playing);
            // Not one the track has: nothing asked.
            var n = asked.length;
            result = null;
            player.switchFormat("FLAC", function(e) { result = e; });
            compare(result, "This track has no other formats.");
            compare(asked.length, n);
            player.pause();
        }

        // A service that sends only a preview says why; the player keeps it
        // with the track, as the formats, and the next track's own.
        function test_preview_follows_the_track() {
            var why = "Tidal plays 30-second previews: this Tidal account has no active subscription";
            root.answers["POST /provider/tidal/resolve"] = function(body) {
                return [200, body.trackId === "1"
                        ? { url: fileUrl("Various/Summer Mix/01 Ana Ray - Sun.ogg"), preview: why }
                        : { url: fileUrl("Various/Summer Mix/02 Cool Cats - Sun.ogg") }];
            };
            player.playTracks([{ path: "tidal:1", title: "One", remote: true },
                               { path: "tidal:2", title: "Two", remote: true }], 0, false);
            tryVerify(function() { return player.playing; }, 5000);
            compare(player.currentPreview, why);
            tryVerify(function() { return player._preloadedPos === 1 && player.standby.loaded; }, 5000);
            compare(player.currentPreview, why, "the next one's does not take the playing one's");
            player.next();
            tryVerify(function() { return player.playing && player.active.path === "tidal:2"; }, 5000);
            compare(player.currentPreview, "");
            player.pause();
        }

        // A preloaded next track brings its formats along, without taking
        // the playing one's; a track of a service without a choice has none.
        function test_formats_follow_the_track() {
            root.answers["POST /provider/soundcloud/resolve"] = function(body) {
                return [200, { url: fileUrl(body.trackId === "1" ? "Various/Summer Mix/01 Ana Ray - Sun.ogg"
                                                                 : "Various/Summer Mix/02 Cool Cats - Sun.ogg"),
                               format: body.trackId === "1" ? "AAC 160" : "MP3 128",
                               formats: ["AAC 160", "MP3 128"] }];
            };
            root.answers["POST /provider/jamendo/resolve"] = [200, { url: fileUrl("Various/Summer Mix/03 Zed - Sun.ogg") }];
            player.playTracks([{ path: "soundcloud:1", title: "One", remote: true },
                               { path: "soundcloud:3", title: "Three", remote: true },
                               { path: "jamendo:2", title: "Two", remote: true }], 0, false);
            tryVerify(function() { return player.playing; }, 5000);
            // A 3 s track: the next is loaded at once.
            tryVerify(function() { return player._preloadedPos === 1 && player.standby.loaded; }, 5000);
            compare(player.currentFormat.format, "AAC 160");
            player.next();
            tryVerify(function() { return player.playing && player.active.path === "soundcloud:3"; }, 5000);
            compare(player.currentFormat.format, "MP3 128");
            player.next();
            tryVerify(function() { return player.playing && player.active.path === "jamendo:2"; }, 5000);
            compare(player.currentFormat, null);
            var r = null;
            player.switchFormat("AAC 160", function(e) { r = e; });
            compare(r, "This track has no other formats.");
            player.pause();
        }

        // A long track carries on where it was left (resumeLookup), playing
        // or paused, also when it has to be resolved first.
        function test_resume_point_is_kept() {
            root.answers["POST /provider/jamendo/resolve"] = [200, { url: fileUrl("Various/Summer Mix/02 Cool Cats - Sun.ogg") }];
            player.resumeLookup = function(track) { return 1500; };
            var tracks = [{ path: fileUrl("Various/Summer Mix/01 Ana Ray - Sun.ogg").replace(/^file:\/\//, "").split("/").map(decodeURIComponent).join("/"),
                            title: "File" },
                          { path: "jamendo:9", title: "Streamed", remote: true }];
            for (var i = 0; i < tracks.length; i++) {
                // Paused: only the seek brings it there.
                player.playTracks([tracks[i]], 0, false);
                player.pause();
                tryVerify(function() { return player.active.seekable && player.active.position >= 1400; }, 5000,
                          tracks[i].title + " paused at " + player.active.position);
                // Playing: within the first second it is past the resume point.
                player.playTracks([tracks[i]], 0, false);
                tryVerify(function() { return player.playing; }, 5000);
                tryVerify(function() { return player.active.position >= 1500; }, 1000,
                          tracks[i].title + " playing at " + player.active.position);
            }
            player.resumeLookup = null;
            player.pause();
        }

        function test_spotify_goes_through_librespot() {
            root.answers["POST /player/load"] = [200, { ok: true, duration_ms: 200000 }];
            root.answers["POST /player/pause"] = [200, { ok: true }];
            root.answers["POST /player/volume"] = [200, { ok: true }];
            root.answers["GET /player/status"] = [200, { is_playing: true, position_ms: 1000, uri: "spotify:track:1", duration_ms: 200000 }];
            // A file first: it must stop when Spotify takes over.
            player.playTracks([{ path: root.fixtures + "/Ana Ray/Red Sky/02 Red Song 2.mp3", title: "File" }], 0, false);
            tryVerify(function() { return player.playing; }, 5000);
            player.playTracks([{ path: "spotify:track:1", title: "S", remote: true }], 0, false);
            compare(player.active.objectName, "spotifyEngine");
            verify(!findChild(player, "engineA").isPlaying);
            verify(!findChild(player, "engineB").isPlaying);
            tryVerify(function() { return root.calls.some(function(c) { return c.path === "/player/load"; }); });
            var load = root.calls.filter(function(c) { return c.path === "/player/load"; })[0];
            compare(load.body.uri, "spotify:track:1");
            verify(player.playing);
            compare(player.duration, 200000);
            // Back to a file: librespot is paused.
            root.calls = [];
            player.playTracks([{ path: root.fixtures + "/Ana Ray/Red Sky/01 Red Song 1.mp3", title: "Local" }], 0, false);
            verify(root.calls.some(function(c) { return c.path === "/player/pause"; }));
            verify(player.active.objectName === "engineA" || player.active.objectName === "engineB");
            compare(findChild(player, "spotifyEngine").path, "");
            tryVerify(function() { return player.playing; }, 5000);
        }
    }

    TestCase {
        name: "SpotifyEngine"

        function init() {
            root.calls = [];
            root.answers = {};
            root.holdStatus = false;
            root.held = null;
            root.holdLoad = false;
            root.heldLoad = null;
            root.holdPlay = false;
            root.heldPlay = null;
            endSpy.clear();
            spotify.unload();
        }

        function test_load_seek_volume() {
            root.answers["POST /player/load"] = [200, { ok: true, duration_ms: 180000 }];
            root.answers["POST /player/seek"] = [200, { ok: true }];
            root.answers["POST /player/volume"] = [200, { ok: true }];
            spotify.load("spotify:track:x");
            spotify.seek(30000);
            spotify.play();
            var load = root.calls.filter(function(c) { return c.path === "/player/load"; })[0];
            compare(load.body.position_ms, 30000);
            verify(spotify.isPlaying);
            compare(spotify.duration, 180000);
            spotify.seek(60000);
            compare(root.calls[root.calls.length - 1].body.position_ms, 60000);
            spotify.gainFactor = 0.5;
            tryVerify(function() { return root.calls.some(function(c) { return c.path === "/player/volume" && c.body.volume === 50; }); });
        }

        function test_failed_load() {
            root.answers["POST /player/load"] = [409, { error: "librespot device not found" }];
            var reason = "";
            var onFailed = function(r) { reason = r; };
            spotify.failed.connect(onFailed);
            spotify.load("spotify:track:x");
            spotify.play();
            compare(reason, "librespot device not found");
            spotify.failed.disconnect(onFailed);
        }

        function test_end_of_track() {
            root.answers["POST /player/load"] = [200, { ok: true, duration_ms: 10000 }];
            root.answers["GET /player/status"] = [200, { is_playing: true, position_ms: 9000, uri: "spotify:track:x", duration_ms: 10000 }];
            spotify.load("spotify:track:x");
            spotify.play();
            tryVerify(function() { return spotify.position >= 9000; }, 3000);
            compare(endSpy.count, 0);
            // librespot stops at the end; the daemon never says "ended".
            root.answers["GET /player/status"] = [200, { is_playing: false, position_ms: 0, uri: "spotify:track:x", duration_ms: 10000 }];
            tryCompare(endSpy, "count", 1, 3000);
            verify(!spotify.isPlaying);
        }

        // Plays, as the daemon says, with nothing asked of it since.
        function playing() {
            root.answers["POST /player/load"] = [200, { ok: true, duration_ms: 200000 }];
            root.answers["POST /player/pause"] = [200, { ok: true }];
            root.answers["POST /player/play"] = [200, { ok: true }];
            spotify.load("spotify:track:x");
            spotify.play();
            verify(spotify.isPlaying);
            // The daemon shows the load.
            report(true, 0);
            compare(spotify._expect, null);
        }

        function report(isPlaying, position, asked) {
            reportAs("spotify:track:x", isPlaying, position, asked);
        }

        function reportAs(uri, isPlaying, position, asked) {
            spotify._onStatus(200, { is_playing: isPlaying, position_ms: position, uri: uri,
                                     duration_ms: 200000 }, asked === undefined ? spotify._commands : asked);
        }

        function sent(path) {
            return root.calls.filter(function(c) { return c.path === path; }).length;
        }

        // Loaded and asked to play, with no report yet.
        function loading() {
            root.answers["POST /player/load"] = [200, { ok: true, duration_ms: 200000 }];
            root.answers["POST /player/pause"] = [200, { ok: true }];
            root.answers["POST /player/play"] = [200, { ok: true }];
            spotify.load("spotify:track:x");
            spotify.play();
            verify(spotify.isPlaying);
            compare(sent("/player/load"), 1);
        }

        // 12:32:55 on mindphone: the load was answered 200, librespot never
        // loaded it, and the reports kept naming the track before. It is
        // sent once more, then the engine fails instead of showing playing.
        function test_a_load_that_does_not_show_is_sent_again_then_fails() {
            loading();
            var reason = "";
            var onFailed = function(r) { reason = r; };
            spotify.failed.connect(onFailed);
            for (var i = 0; i < spotify.checkPolls - 1; ++i)
                reportAs("spotify:track:before", true, 1000 + i);
            compare(sent("/player/load"), 1, "sent again before checkPolls reports");
            ignoreWarning("Music: Spotify did not load (it reports spotify:track:before playing 6 times); asking again");
            reportAs("spotify:track:before", true, 9000);
            compare(sent("/player/load"), 2);
            compare(root.calls.filter(function(c) { return c.path === "/player/load"; })[1].body.uri, "spotify:track:x");
            verify(spotify.isPlaying);
            for (i = 0; i < spotify.checkPolls - 1; ++i)
                reportAs("spotify:track:before", true, 10000 + i);
            compare(reason, "");
            ignoreWarning("Music: Spotify did not load when asked twice (it reports spotify:track:before playing)");
            reportAs("spotify:track:before", true, 20000);
            compare(reason, "Spotify did not start the track.");
            verify(!spotify.isPlaying);
            compare(sent("/player/load"), 2, "asked a third time");
            spotify.failed.disconnect(onFailed);
        }

        function test_a_load_that_shows_after_it_is_sent_again_plays() {
            loading();
            var reason = "";
            var onFailed = function(r) { reason = r; };
            spotify.failed.connect(onFailed);
            ignoreWarning("Music: Spotify did not load (it reports no track paused 6 times); asking again");
            for (var i = 0; i < spotify.checkPolls; ++i)
                spotify._onStatus(200, { is_playing: false, position_ms: 0 }, spotify._commands);
            compare(sent("/player/load"), 2);
            report(true, 3000);
            compare(spotify._expect, null);
            verify(spotify.isPlaying);
            compare(spotify.position, 3000);
            compare(reason, "");
            spotify.failed.disconnect(onFailed);
        }

        // A second load that is answered "no" fails the engine.
        function test_a_load_sent_again_and_refused_fails() {
            loading();
            var reason = "";
            var onFailed = function(r) { reason = r; };
            spotify.failed.connect(onFailed);
            root.answers["POST /player/load"] = [409, { error: "librespot device not found" }];
            ignoreWarning("Music: Spotify did not load (it reports spotify:track:before playing 6 times); asking again");
            for (var i = 0; i < spotify.checkPolls; ++i)
                reportAs("spotify:track:before", true, 1000);
            compare(reason, "librespot device not found");
            verify(!spotify.isPlaying);
            compare(spotify._expect, null);
            spotify.failed.disconnect(onFailed);
        }

        // Q25, 18:09:34 and 18:09:35: a second play while the load was on
        // its way sent the load again, and librespot loaded the track twice.
        function test_a_play_while_the_load_is_on_its_way_sends_no_second_load() {
            root.holdLoad = true;
            root.answers["POST /player/volume"] = [200, { ok: true }];
            spotify.load("spotify:track:x");
            spotify.play();
            spotify.play();
            compare(sent("/player/load"), 1);
            verify(!spotify.isPlaying);
            root.heldLoad(200, { ok: true, duration_ms: 200000 });
            verify(spotify.isPlaying);
            compare(spotify.duration, 200000);
            compare(sent("/player/load"), 1);
        }

        // Q25, 18:09:41: librespot got no key for the track and played
        // silence; once the daemon says so the track fails, once.
        function test_a_track_without_a_key_fails() {
            playing();
            var reasons = [];
            var onFailed = function(r) { reasons.push(r); };
            spotify.failed.connect(onFailed);
            ignoreWarning("Music: Spotify cannot play spotify:track:x: no key");
            spotify._onStatus(200, { is_playing: false, position_ms: 0, uri: "spotify:track:x",
                                     error: "no key" }, spotify._commands);
            compare(reasons, ["no key"]);
            verify(!spotify.isPlaying);
            compare(spotify.errorString, "no key");
            // no more reports are taken, and none fails it again
            spotify._onStatus(200, { is_playing: false, uri: "spotify:track:x", error: "no key" },
                              spotify._commands);
            compare(reasons.length, 1);
            spotify.failed.disconnect(onFailed);
        }

        // An error about another track is not this one's.
        function test_an_error_about_another_track_is_not_ours() {
            playing();
            var reasons = [];
            var onFailed = function(r) { reasons.push(r); };
            spotify.failed.connect(onFailed);
            reportAs("spotify:track:other", true, 1000);
            spotify._onStatus(200, { is_playing: false, uri: "spotify:track:other", error: "no key" },
                              spotify._commands);
            compare(reasons.length, 0);
            verify(spotify.isPlaying);
            spotify.failed.disconnect(onFailed);
        }

        // A load answered "no" can be asked for again.
        function test_a_refused_load_can_be_sent_again() {
            root.answers["POST /player/load"] = [409, { error: "librespot device not found" }];
            spotify.load("spotify:track:x");
            spotify.play();
            compare(sent("/player/load"), 1);
            verify(!spotify.isPlaying);
            root.answers["POST /player/load"] = [200, { ok: true, duration_ms: 200000 }];
            root.answers["POST /player/volume"] = [200, { ok: true }];
            spotify.play();
            compare(sent("/player/load"), 2);
            verify(spotify.isPlaying);
        }

        // 12:32:47: a play answered 200 that did not reach librespot.
        function test_a_play_that_does_not_show_is_sent_again_then_taken() {
            playing();
            spotify.pause();
            report(false, 40000);
            compare(spotify._expect, null);
            spotify.play();
            compare(sent("/player/play"), 1);
            for (var i = 0; i < spotify.checkPolls - 1; ++i)
                report(false, 40000);
            verify(spotify.isPlaying, "a lagging report was taken");
            var before = spotify._commands;
            ignoreWarning("Music: Spotify did not play (it reports spotify:track:x paused 6 times); asking again");
            report(false, 40000);
            compare(sent("/player/play"), 2);
            // Replies to polls sent before the second play are about before it.
            for (i = 0; i < spotify.checkPolls; ++i)
                report(false, 40000, before);
            verify(spotify._expect !== null, "reports from before the second play counted");
            for (i = 0; i < spotify.checkPolls - 1; ++i)
                report(false, 40000);
            verify(spotify.isPlaying);
            ignoreWarning("Music: Spotify did not play when asked twice (it reports spotify:track:x paused)");
            report(false, 40000);
            verify(!spotify.isPlaying, "the paused report was not taken");
            compare(sent("/player/play"), 2);
        }

        // 12:37:15: a pause answered 200 and the music played on.
        function test_a_pause_that_does_not_show_is_sent_again_then_taken() {
            playing();
            root.calls = [];
            spotify.pause();
            compare(sent("/player/pause"), 1);
            for (var i = 0; i < spotify.checkPolls - 1; ++i)
                report(true, 40000 + i * 1000);
            verify(!spotify.isPlaying);
            ignoreWarning("Music: Spotify did not pause (it reports spotify:track:x playing 6 times); asking again");
            report(true, 46000);
            compare(sent("/player/pause"), 2);
            for (i = 0; i < spotify.checkPolls - 1; ++i)
                report(true, 47000 + i * 1000);
            verify(!spotify.isPlaying);
            ignoreWarning("Music: Spotify did not pause when asked twice (it reports spotify:track:x playing)");
            report(true, 52000);
            verify(spotify.isPlaying, "the playing report was not taken");
            compare(spotify.position, 52000);
        }

        // 12:31:13: just after a load the reports still say paused; two of
        // them used to pause it.
        function test_lagging_reports_after_a_load_are_not_taken() {
            loading();
            for (var i = 0; i < spotify.checkPolls - 1; ++i)
                report(false, 0);
            verify(spotify.isPlaying, "a lagging report after the load paused it");
            report(true, 2000);
            verify(spotify.isPlaying);
            compare(spotify._expect, null);
        }

        // The reply to a load for a track since left behind is not about
        // the track now loading.
        function test_a_reply_to_an_earlier_load_is_dropped() {
            root.answers["POST /player/play"] = [200, { ok: true }];
            root.holdLoad = true;
            spotify.load("spotify:track:a");
            spotify.play();
            var first = root.heldLoad;
            verify(first !== null, "the load was not sent");
            spotify.load("spotify:track:b");
            spotify.play();
            var second = root.heldLoad;
            verify(second !== first);
            root.holdLoad = false;
            first(200, { ok: true, duration_ms: 1000 });
            compare(spotify._expect, null, "the reply for a was taken for b");
            compare(spotify.duration, 0);
            second(200, { ok: true, duration_ms: 5000 });
            compare(spotify.duration, 5000);
            compare(spotify._expect.what, "load");
            compare(spotify._expect.body.uri, "spotify:track:b");
        }

        // A command answered other than 200 is in the journal.
        function test_a_refused_command_is_logged() {
            playing();
            root.answers["POST /player/pause"] = [503, { error: "no device" }];
            ignoreWarning("Music: Spotify /player/pause answered 503: no device");
            spotify.pause();
        }

        // The flicker: paused, and the next report still says playing.
        function test_a_stale_playing_after_a_pause_is_not_taken() {
            playing();
            spotify.pause();
            report(true, 41000);
            verify(!spotify.isPlaying, "one late report undid the pause");
            report(false, 41000);
            verify(!spotify.isPlaying);
            // Played from somewhere else after all: two reports say so.
            report(true, 42000);
            report(true, 43000);
            verify(spotify.isPlaying);
        }

        // A report on a poll sent before the pause is about before the pause.
        function test_a_report_asked_before_a_command_is_dropped() {
            playing();
            var asked = spotify._commands;
            report(true, 40000, asked);
            spotify.pause();
            var at = spotify.position;
            report(true, 99000, asked);
            report(true, 99000, asked);
            verify(!spotify.isPlaying);
            compare(spotify.position, at);
        }

        // The poll was on its way when the pause went out; its reply comes
        // after, and is about before.
        function test_a_reply_still_on_its_way_at_a_pause_is_dropped() {
            playing();
            root.holdStatus = true;
            spotify._poll();
            verify(root.held !== null, "the poll was not sent");
            var early = root.held;
            spotify.pause();
            early(200, { is_playing: true, position_ms: 99000, uri: "spotify:track:x", duration_ms: 200000 });
            spotify._poll();
            root.held(200, { is_playing: true, position_ms: 99000, uri: "spotify:track:x", duration_ms: 200000 });
            verify(!spotify.isPlaying, "a reply from before the pause counted towards undoing it");
        }

        // A command starts the count again: one stray report before it and
        // one after are not two in a row.
        function test_a_command_starts_the_count_again() {
            playing();
            report(false, 50000);
            spotify.seek(70000);
            report(false, 70000);
            verify(spotify.isPlaying, "reports either side of a seek were counted together");
        }

        // Now and then the daemon says paused for one poll mid-track.
        function test_one_paused_report_mid_track_is_not_taken() {
            playing();
            report(false, 50000);
            verify(spotify.isPlaying, "one stray report paused it");
            report(true, 51000);
            report(false, 52000);
            verify(spotify.isPlaying, "the count did not start again");
            report(false, 53000);
            verify(!spotify.isPlaying);
        }

        // What the session saw at 14:30:24: paused, activated, playing, with
        // nobody touching the player - so the keys went to it.
        function test_the_session_is_not_activated_again_by_a_stray_report() {
            playing();
            tryVerify(function() { return spotifySession.registered; });
            root.sessionCalls = [];
            report(false, 60000);
            report(true, 61000);
            compare(root.sessionCalls.filter(function(m) { return m === "activateMediaSession"; }).length, 0);
            compare(root.sessionCalls.filter(function(m) { return m === "setMediaPlayStatus"; }).length, 0);
            // A real pause and play are told, and the play activates it.
            spotify.pause();
            spotify.play();
            compare(root.sessionCalls.filter(function(m) { return m === "activateMediaSession"; }).length, 1);
        }

        // Paused at 40 s, with the reply to the next play held.
        function pausedAtForty() {
            playing();
            spotify.pause();
            report(false, 40000);
            compare(spotify._expect, null);
            root.holdPlay = true;
        }

        function answerPlay(code, data) {
            var done = root.heldPlay;
            done(code, data);
        }

        function test_a_refused_play_stops_the_counter_at_once() {
            playing();
            spotify.pause();
            report(false, 40000);
            root.answers["POST /player/play"] = [503, { error: "rate limited" }];
            ignoreWarning("Music: Spotify /player/play answered 503: rate limited");
            var failures = 0;
            var onFailed = function() { ++failures; };
            spotify.failed.connect(onFailed);
            spotify.play();
            spotify.failed.disconnect(onFailed);
            verify(!spotify.isPlaying);
            compare(spotify._expect, null);
            // The track stays loaded, for the next tap: this is no track error.
            compare(failures, 0);
            wait(300);
            compare(spotify.position, 40000);
            // Nothing is waited for or asked again: the reports go on as ever.
            for (var i = 0; i < 2 * spotify.checkPolls + 1; ++i)
                report(false, 40000);
            compare(sent("/player/play"), 1);
            verify(!spotify.isPlaying);
            compare(endSpy.count, 0);
        }

        function test_a_play_refused_with_no_reason_stops_too() {
            playing();
            spotify.pause();
            report(false, 40000);
            root.answers["POST /player/play"] = [0, null];
            ignoreWarning("Music: Spotify /player/play answered 0");
            spotify.play();
            verify(!spotify.isPlaying);
            compare(spotify._expect, null);
        }

        function test_a_play_is_on_until_its_refusal_arrives() {
            pausedAtForty();
            spotify.play();
            verify(spotify.isPlaying);
            verify(root.heldPlay !== null, "the play was not sent");
            ignoreWarning("Music: Spotify /player/play answered 409: no device");
            answerPlay(409, { error: "no device" });
            verify(!spotify.isPlaying);
            compare(spotify._expect, null);
        }

        function test_an_accepted_play_still_waits_for_its_report() {
            pausedAtForty();
            spotify.play();
            answerPlay(200, { ok: true });
            verify(spotify.isPlaying);
            compare(spotify._expect.what, "play");
        }

        // A seek changes no state a play refusal is about.
        function test_a_refusal_counts_after_a_seek() {
            pausedAtForty();
            root.answers["POST /player/seek"] = [200, { ok: true }];
            spotify.play();
            spotify.seek(50000);
            ignoreWarning("Music: Spotify /player/play answered 503");
            answerPlay(503, null);
            verify(!spotify.isPlaying);
            compare(spotify._expect, null);
        }

        function test_a_late_refusal_does_not_undo_a_pause() {
            pausedAtForty();
            spotify.play();
            spotify.pause();
            var pause = spotify._expect;
            compare(pause.what, "pause");
            ignoreWarning("Music: Spotify /player/play answered 503");
            answerPlay(503, null);
            verify(spotify._expect === pause, "the refusal took the pause's wait");
            verify(!spotify.isPlaying);
        }

        function test_a_late_refusal_does_not_stop_the_next_play() {
            pausedAtForty();
            spotify.play();
            var first = root.heldPlay;
            spotify.pause();
            spotify.play();
            var second = spotify._expect;
            ignoreWarning("Music: Spotify /player/play answered 503");
            first(503, null);
            verify(spotify.isPlaying, "the first play's refusal stopped the second");
            verify(spotify._expect === second);
        }

        function test_a_late_refusal_does_not_undo_a_shown_play() {
            pausedAtForty();
            spotify.play();
            report(true, 41000);
            compare(spotify._expect, null);
            ignoreWarning("Music: Spotify /player/play answered 503");
            answerPlay(503, null);
            verify(spotify.isPlaying, "the report showed it playing");
        }

        function test_a_late_refusal_leaves_the_next_track_alone() {
            pausedAtForty();
            spotify.play();
            root.answers["POST /player/load"] = [200, { ok: true, duration_ms: 100000 }];
            spotify.load("spotify:track:y");
            spotify.play();
            var load = spotify._expect;
            compare(load.what, "load");
            ignoreWarning("Music: Spotify /player/play answered 503");
            answerPlay(503, null);
            verify(spotify.isPlaying);
            verify(spotify._expect === load);
        }

        function test_a_refused_second_play_stops_the_counter_at_once() {
            playing();
            spotify.pause();
            report(false, 40000);
            spotify.play();
            for (var i = 0; i < spotify.checkPolls - 1; ++i)
                report(false, 40000);
            verify(spotify.isPlaying);
            root.answers["POST /player/play"] = [503, { error: "rate limited" }];
            ignoreWarning("Music: Spotify did not play (it reports spotify:track:x paused 6 times); asking again");
            ignoreWarning("Music: Spotify /player/play answered 503: rate limited");
            report(false, 40000);
            compare(sent("/player/play"), 2);
            verify(!spotify.isPlaying);
            compare(spotify._expect, null);
        }

        function test_pause_mid_track_is_no_end() {
            root.answers["POST /player/load"] = [200, { ok: true, duration_ms: 200000 }];
            root.answers["POST /player/pause"] = [200, { ok: true }];
            root.answers["GET /player/status"] = [200, { is_playing: true, position_ms: 49000, uri: "spotify:track:x", duration_ms: 200000 }];
            spotify.load("spotify:track:x");
            spotify.play();
            tryCompare(spotify, "_expect", null, 3000);
            root.answers["GET /player/status"] = [200, { is_playing: false, position_ms: 50000, uri: "spotify:track:x", duration_ms: 200000 }];
            wait(2500);
            compare(endSpy.count, 0);
            compare(spotify.position, 50000);
            verify(!spotify.isPlaying);
        }
    }
}
