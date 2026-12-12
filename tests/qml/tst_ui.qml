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

import LuneOS.Service 1.0
import "../../qml/js/Streaming.js" as Streaming
import "../../qml/js/FmRadio.js" as Fm

/*
 * The app itself, qml/main.qml, with luneos-components' desktop stand-ins
 * for the bus and db8, the real MusicApp plugin, and the library in
 * tests/fixtures/music as the media indexer would have stored it.
 * Screenshots of each screen go to $MUSIC_SCREENSHOTS when it is set.
 */
Item {
    id: root
    width: 480
    height: 800

    readonly property string fixtures: String(Qt.resolvedUrl("../fixtures/music")).replace(/^file:\/\//, "")
    property var app: null
    // The album lists the fake library was asked for.
    property var libraryLists: []
    // The fake radio service fails its second page.
    property bool radioPageFails: false

    LunaService {
        id: bus
        name: "org.webosports.app.music.tests"
    }

    // The fixture library, as com.palm.media.audio.file:1 records: no
    // lengths, albumArtist copied from artist where the file has none.
    function records() {
        var f = fixtures;
        function r(rel, title, artist, album, track, disc, genre, mtime) {
            return { _kind: "com.palm.media.audio.file:1", path: f + "/" + rel, title: title, artist: artist,
                     albumArtist: artist, album: album, genre: genre, track: { position: track, total: 0 },
                     disc: { position: disc, total: 0 }, duration: 0, modifiedTime: mtime, isRingtone: false };
        }
        return [
            r("Ana Ray/Red Sky/01 Red Song 1.mp3", "Red Song 1", "Ana Ray", "Red Sky", 1, 0, "Pop", 100),
            r("Ana Ray/Red Sky/02 Red Song 2.mp3", "Red Song 2", "Ana Ray", "Red Sky", 2, 0, "Pop", 100),
            r("Ana Ray/Red Sky/03 Red Song 3.mp3", "Red Song 3", "Ana Ray", "Red Sky", 3, 0, "Pop", 100),
            r("Blue Band/Deep Water/CD1/01 Deep 1-1.flac", "Deep 1-1", "Blue Band", "Deep Water", 1, 1, "Rock", 200),
            r("Blue Band/Deep Water/CD1/02 Deep 1-2.flac", "Deep 1-2", "Blue Band", "Deep Water", 2, 1, "Rock", 200),
            r("Blue Band/Deep Water/CD2/01 Deep 2-1.flac", "Deep 2-1", "Blue Band", "Deep Water", 1, 2, "Rock", 200),
            r("Blue Band/Deep Water/CD2/02 Deep 2-2.flac", "Deep 2-2", "Blue Band", "Deep Water", 2, 2, "Rock", 200),
            r("Various/Summer Mix/01 Ana Ray - Sun.ogg", "Sun 1", "Ana Ray", "Summer Mix", 1, 0, "Dance", 300),
            r("Various/Summer Mix/02 Cool Cats - Sun.ogg", "Sun 2", "Cool Cats", "Summer Mix", 2, 0, "Dance", 300),
            r("Various/Summer Mix/03 Zed - Sun.ogg", "Sun 3", "Zed", "Summer Mix", 3, 0, "Dance", 300),
            // Deleted since the indexer saw it (or the indexer could not
            // write the removal): left out of the library.
            r("Gone/Lost Album/01 Gone.mp3", "Gone", "Lost Artist", "Lost Album", 1, 0, "Pop", 400)
        ];
    }

    Component {
        id: coverProbe
        Image {
            asynchronous: true
            sourceSize.width: 96
            sourceSize.height: 96
        }
    }

    TestCase {
        id: test
        name: "MusicUi"
        when: windowShown

        property int shot: 0

        // Screenshots go to test-screens/ in the directory the tests run
        // from (tests/run-qml-tests.sh runs them in build/test-output).
        function screenshot(name) {
            var item = root.app.contentItem;
            waitForRendering(item);
            var done = false;
            item.grabToImage(function(result) {
                result.saveToFile("test-screens/" + root.app.width + "x" + root.app.height + "-" + name + ".png");
                done = true;
            });
            tryVerify(function() { return done; }, 5000);
        }

        // Streaming, against a fake music streaming service: Jamendo
        // signed in (no account needed in the fake's absent Accounts), its
        // tracks "resolving" to the fixture files.
        function fakeStreaming(method, url, body, done) {
            var path = url.replace(/^http:\/\/127\.0\.0\.1:8730/, "").replace(/\?.*$/, "");
            if (method === "GET" && path === "/providers")
                return done(200, { providers: [{ id: "jamendo", name: "Jamendo" }] });
            if (method === "GET" && path === "/provider/jamendo/search")
                return done(200, { tracks: [
                    { id: "1", provider: "jamendo", title: "Sun Stream", artist: "Net Band", album: "Web",
                      duration_ms: 3000, path: "jamendo:1", thumbnail: "" },
                    { id: "2", provider: "jamendo", title: "Moon Stream", artist: "Net Band", album: "Web",
                      duration_ms: 3000, path: "jamendo:2", thumbnail: "" }] });
            if (method === "POST" && path === "/provider/jamendo/resolve")
                return done(200, { url: "file://" + (root.fixtures + "/Various/Summer Mix/0" + body.trackId
                                                     + (body.trackId === "1" ? " Ana Ray - Sun.ogg" : " Cool Cats - Sun.ogg"))
                                        .split("/").map(encodeURIComponent).join("/") });
            done(404, { error: "no" });
        }

        function test_18_streaming() {
            root.app.streaming.transport = fakeStreaming;
            root.app.streaming.refresh();
            tryVerify(function() { return root.app.streaming.available; });
            verify(root.app.categories.some(function(c) { return c.id === "streaming"; }));
            var lp = root.app.pageStack.get(0);
            lp.category = "streaming";
            wait(100);
            tryCompare(findByName(lp, "streamingList"), "count", 1);
            screenshot("streaming");
            root.app.openStreamingService("jamendo", "stream");
            settle();
            var page = root.app.pageStack.currentItem;
            compare(page.objectName, "streamSearchPage");
            tryVerify(function() { return page.results.length === 2; }, 3000);
            screenshot("stream-search");
            page.results.length && root.app.player.playTracks(page.results, 0, false);
            compare(root.app.player.current.title, "Sun Stream");
            tryVerify(function() { return root.app.player.playing; }, 5000);
            // What can be done with a streamed track: no Song Info, no album.
            root.app.songMenu(page.results[1], null);
            var labels = root.app.sheet.choices.map(function(c) { return c.label; });
            verify(labels.indexOf("Song Info") < 0);
            verify(labels.indexOf("Go to Album") < 0);
            verify(labels.indexOf("Play Next") >= 0);
            root.app.sheet.hide();
            // Into a playlist, and back out with its title and cover.
            var created = null;
            root.app.playlists.create("Net", [root.app.library.lib.songs[0].path], function(p) { created = p; });
            tryVerify(function() { return created !== null; });
            root.app.playlists.add(created._id, [{ path: "jamendo:2", title: "Moon Stream", artist: "Net Band",
                                                    album: "Web", duration: 3000, artUrl: "", provider: "jamendo", remote: true }]);
            var tracks = root.app.library.tracksFor(root.app.playlists.byId(created._id).tracks);
            compare(tracks[1].title, "Moon Stream");
            verify(tracks[1].remote);
            // The main search has a Jamendo section under the library's.
            root.app.pageStack.pop(null);
            root.app.openSearch();
            settle();
            var search = root.app.pageStack.currentItem;
            search.text = "stream";
            tryVerify(function() { return search.rows.some(function(r) { return r.header === "JAMENDO"; }); }, 3000);
            verify(search.rows.some(function(r) { return r.more === "jamendo"; }));
            screenshot("search-streaming");
            root.app.player.clearQueue();
            root.app.pageStack.pop(null);
            lp.category = "albums";
        }

        // A streamed track whose service has more than one format: its
        // badge under the seek bar, the Quality sheet, and the pick kept
        // for that service.
        function fakeQuality(method, url, body, done) {
            var path = url.replace(/^http:\/\/127\.0\.0\.1:8730/, "").replace(/\?.*$/, "");
            if (method === "GET" && path === "/providers")
                return done(200, { providers: [{ id: "soundcloud", name: "SoundCloud" }] });
            if (method === "POST" && path === "/provider/soundcloud/resolve") {
                var f = body.format || "AAC 160";
                return done(200, { url: "file://" + (root.fixtures + (f === "AAC 96" ? "/Various/Summer Mix/02 Cool Cats - Sun.ogg"
                                                                                       : "/Various/Summer Mix/01 Ana Ray - Sun.ogg"))
                                        .split("/").map(encodeURIComponent).join("/"),
                                   format: f, formats: ["AAC 160", "AAC 96"] });
            }
            done(404, { error: "no" });
        }

        // A streamed track has no lyrics of its own: they come from LRCLIB,
        // credited; with the lookup off, none are asked for.
        function test_18_streaming_lyrics() {
            var asked = [];
            root.app.lyricsLookup.transport = function(url, done) {
                asked.push(url);
                done(200, [{ duration: 3, syncedLyrics: "[00:00.50]Up in the cloud\n[00:01.50]Second line",
                             plainLyrics: "Up in the cloud" }]);
            };
            root.app.streaming.transport = fakeQuality;
            root.app.player.playTracks([{ path: "soundcloud:1", title: "Cloud Song", artist: "Someone", album: "SoundCloud",
                                          provider: "soundcloud", remote: true, duration: 3000 }], 0, false);
            root.app.openNowPlaying();
            var np = findByName(root.app.contentItem, "nowPlaying");
            tryCompare(np, "y", 0, 3000);
            np.showLyrics = true;
            tryCompare(np, "lyricsStatus", "found", 3000);
            verify(np.lyricsText.indexOf("Up in the cloud") >= 0);
            compare(asked.length, 1);
            verify(asked[0].indexOf("track_name=Cloud%20Song&artist_name=Someone") > 0, asked[0]);
            verify(findByName(np, "lyricsCredit").visible);
            wait(300);
            screenshot("lyrics-lrclib");
            np.showLyrics = false;
            root.app.prefs.lyricsOnline = false;
            np.showLyrics = true;
            compare(np.lyricsStatus, "none");
            compare(asked.length, 1);
            np.showLyrics = false;
            root.app.prefs.lyricsOnline = true;

            // LRCLIB busy (503) through every try: told apart from no lyrics,
            // and a tap asks again.
            var busy = true;
            asked = [];
            root.app.lyricsLookup.retryDelays = [10, 10];
            root.app.lyricsLookup.transport = function(url, done) {
                asked.push(url);
                if (busy)
                    done(503, { name: "ServerOverloaded", statusCode: 503 });
                else
                    done(200, [{ duration: 3, plainLyrics: "Busy no more" }]);
            };
            root.app.player.playTracks([{ path: "soundcloud:2", title: "Busy Song", artist: "Someone", album: "SoundCloud",
                                          provider: "soundcloud", remote: true, duration: 3000 }], 0, false);
            np.showLyrics = true;
            tryCompare(np, "lyricsStatus", "failed", 3000);
            compare(asked.length, 3);
            var status = findByName(np, "lyricsStatus");
            verify(status.visible);
            verify(status.text.indexOf("Could not reach LRCLIB") === 0, status.text);
            wait(300);
            screenshot("lyrics-lrclib-busy");
            busy = false;
            mouseClick(status);
            tryCompare(np, "lyricsStatus", "found", 3000);
            verify(np.lyricsText.indexOf("Busy no more") >= 0);
            np.showLyrics = false;
            root.app.lyricsLookup.retryDelays = [1000, 3000];

            root.app.lyricsLookup.transport = function(url, done) { done(200, []); };
            root.app.player.clearQueue();
            root.app.closeNowPlaying();
            settle();
        }

        // The user's Spotify playlists under their own, opened read only.
        // About the artist: in the cover's place, from the lookup, instead of
        // the lyrics; the way to their songs when the library has some.
        function test_18_streaming_artist() {
            var asked = [];
            var photo = "";
            root.app.artistLookup.transport = function(url, done) {
                asked.push(url);
                if (url.indexOf("wbsearchentities") > 0)
                    return done(200, { search: [{ id: "Q1", label: "Ana Ray", description: "Dutch singer" }] });
                if (url.indexOf("props=claims") > 0)
                    return done(200, { entities: { Q1: { descriptions: { en: { value: "Dutch singer" } },
                                                         sitelinks: { enwiki: { title: "Ana Ray" } },
                                                         claims: { P569: [{ mainsnak: { datavalue: { value: { time: "+1990-03-04T00:00:00Z", precision: 11 } } } }] } } } });
                if (url.indexOf("wikipedia.org") > 0)
                    return done(200, { extract: "Ana Ray is a Dutch singer of summer songs." });
                if (url.indexOf("deezer.com/search/artist") > 0)
                    return done(200, { data: [{ id: 7, name: "Ana Ray", nb_fan: 4321, picture_big: photo }] });
                done(404, null);
            };
            var song = root.app.library.lib.songs.filter(function(s) { return s.artist === "Ana Ray"; })[0];
            verify(song, "a song by Ana Ray in the fixtures");
            root.app.player.playTracks([song], 0, false);
            root.app.player.pause();
            root.app.openNowPlaying();
            var np = findByName(root.app.contentItem, "nowPlaying");
            tryCompare(np, "y", 0, 3000);
            np.showLyrics = true;
            mouseClick(findByName(np, "artistButton"));
            verify(np.showArtist);
            verify(!np.showLyrics, "the lyrics make way");
            tryCompare(np, "artistStatus", "found", 3000);
            compare(findByName(np, "artistName").text, "Ana Ray");
            compare(findByName(np, "artistFans").text, "4.3K fans on Deezer");
            compare(findByName(np, "artistBio").text, "Ana Ray is a Dutch singer of summer songs.");
            verify(findByName(np, "artistLibraryButton").visible);
            verify(!findByName(np, "nowPlayingCover").visible);
            // Without a photo the name is all there, not cut at the top.
            var flick = findByName(np, "artistFlick");
            var label = findByName(np, "artistName");
            verify(label.parent.mapToItem(flick, 0, 0).y >= 0, "the name block starts inside the panel");
            verify(!findByName(np, "artistPhoto").visible);
            // With one, it shows.
            np.showArtist = false;
            root.app.artistLookup._found = {};
            photo = Qt.resolvedUrl("../fixtures/cover-red.jpg").toString();
            np.showArtist = true;
            tryCompare(np, "artistStatus", "found", 3000);
            tryVerify(function() { return findByName(np, "artistPhoto").visible; }, 3000);
            verify(findByName(np, "artistHeader").height > 150, "the photo gives the header its height");
            verify(label.parent.mapToItem(flick, 0, 0).y >= 0);
            wait(300);
            screenshot("nowplaying-artist");
            mouseClick(findByName(np, "artistLibraryButton"));
            tryCompare(root.app, "nowPlayingOpen", false, 3000);
            compare(root.app.pageStack.currentItem.objectName, "artistPage");
            root.app.openNowPlaying();
            tryCompare(np, "y", 0, 3000);
            np.showLyrics = true;
            verify(!np.showArtist, "the artist makes way for the lyrics");
            np.showLyrics = false;
            // Off: nothing asked, and said why.
            var count = asked.length;
            root.app.prefs.artistOnline = false;
            np.showArtist = true;
            compare(np.artistStatus, "off");
            compare(asked.length, count);
            np.showArtist = false;
            root.app.prefs.artistOnline = true;
            root.app.artistLookup.transport = function(url, done) { done(200, {}); };
            root.app.player.clearQueue();
            root.app.closeNowPlaying();
            root.app.pageStack.pop(null);
            settle();
        }

        // A streamed artist the library does not have: tapped, their name is
        // searched on the track's service, results and no keyboard; one whose
        // album has their name is still an artist (not the service's stand-in).
        function test_18_streaming_artist_tap() {
            var searched = [];
            root.app.streaming.transport = function(method, url, body, done) {
                var path = url.replace(root.app.streaming.baseUrl, "");
                if (path === "/providers")
                    return done(200, { providers: [{ id: "tidal", name: "Tidal" }] });
                if (path.indexOf("/provider/tidal/search") === 0) {
                    searched.push(decodeURIComponent(path.split("q=")[1].split("&")[0]));
                    return done(200, { tracks: [{ id: "9", provider: "tidal", title: "Give Me One Reason",
                                                  artist: "Tracy Chapman", album: "New Beginning", path: "tidal:9" }] });
                }
                done(404, { error: "no" });
            };
            root.app.streaming.refresh();
            tryVerify(function() { return root.app.streaming.provider("tidal") !== null; }, 3000);
            var tracy = { path: "tidal:3", title: "Fast Car", artist: "Tracy Chapman", album: "Tracy Chapman",
                          provider: "tidal", remote: true, duration: 3000 };
            root.app.player.playTracks([tracy], 0, false);
            root.app.player.pause();
            root.app.openNowPlaying();
            var np = findByName(root.app.contentItem, "nowPlaying");
            tryCompare(np, "y", 0, 3000);
            compare(np.artistName, "Tracy Chapman");
            root.app.openArtistOf(np.track);
            tryCompare(root.app, "nowPlayingOpen", false, 3000);
            var page = root.app.pageStack.currentItem;
            compare(page.objectName, "streamSearchPage");
            compare(page.text, "Tracy Chapman");
            tryCompare(page, "searching", false, 3000);
            tryVerify(function() { return page.results.length === 1; }, 3000);
            compare(searched, ["Tracy Chapman"]);
            verify(!Qt.inputMethod.visible);
            root.app.player.clearQueue();
            root.app.pageStack.pop(null);
            settle();
        }

        function test_18_streaming_playlists() {
            root.app.streaming.transport = function(method, url, body, done) {
                var path = url.replace(/^http:\/\/127\.0\.0\.1:8730/, "").replace(/\?.*$/, "");
                if (path === "/providers")
                    return done(200, { providers: [{ id: "spotify", name: "Spotify" }] });
                if (path === "/provider/spotify/playlists")
                    return done(200, { playlists: [{ id: "p1", name: "Road Trip", owner: "me", thumbnail: "", tracks: 2 }] });
                if (path === "/provider/spotify/playlist")
                    return done(200, { tracks: [
                        { id: "a", provider: "spotify", title: "Highway", artist: "Band", album: "Roads", duration_ms: 3000, path: "spotify:track:a" },
                        { id: "b", provider: "spotify", title: "Byway", artist: "Band", album: "Roads", duration_ms: 3000, path: "spotify:track:b" }] });
                done(404, { error: "no" });
            };
            root.app.streaming.refresh();
            tryVerify(function() { return root.app.streaming.servicePlaylists.length === 1; });
            var lp = root.app.pageStack.get(0);
            lp.category = "playlists";
            wait(100);
            var view = lp.currentView;
            var row = -1;
            for (var i = 0; i < view.rows.length; i++)
                if (view.rows[i].kind === "service")
                    row = i;
            verify(row > 0);
            compare(view.rows[row - 1].name, "SPOTIFY");
            compare(view.rows[row].name, "Road Trip");
            screenshot("playlists-spotify");
            root.app.openServicePlaylist("spotify", view.rows[row].playlist);
            settle();
            var page = root.app.pageStack.currentItem;
            compare(page.objectName, "servicePlaylistPage");
            tryCompare(page, "loading", false);
            compare(page.songs.length, 2);
            compare(page.songs[0].title, "Highway");
            verify(!page.canEdit);
            screenshot("spotify-playlist");
            root.app.pageStack.pop(null);
            root.app.streaming.transport = function(method, url, body, done) { done(404, null); };
            root.app.streaming.refresh();
            tryVerify(function() { return root.app.streaming.servicePlaylists.length === 0; });
            lp.category = "albums";
        }

        // Radio's lists say what they are from, or how many stations - not
        // songs; a station favourited is in Favorites.
        function test_18_radio_lists_and_favorites() {
            root.app.streaming.transport = function(method, url, body, done) {
                var path = url.replace(/^http:\/\/127\.0\.0\.1:8730/, "").replace(/\?.*$/, "");
                if (path === "/providers")
                    return done(200, { providers: [{ id: "radio", name: "Internet Radio" }] });
                if (path === "/provider/radio/playlists")
                    return done(200, { playlists: [{ id: "rb.tag.jazz", name: "Jazz", owner: "Radio Browser", thumbnail: "", tracks: 0 },
                                                   { id: "l0", name: "Mine", owner: "mine.m3u", thumbnail: "", tracks: 2 }] });
                var s3 = { id: "rb.s3", provider: "radio", title: "Jazz Radio", artist: "FR", album: "MP3", duration_ms: 0, path: "radio:rb.s3" };
                var s2 = { id: "rb.s2", provider: "radio", title: "Jazz 24", artist: "US", album: "AAC", duration_ms: 0, path: "radio:rb.s2" };
                if (path === "/provider/radio/playlist" && /[?&]offset=100(&|$)/.test(url))
                    return root.radioPageFails ? done(502, { error: "Radio Browser did not answer." })
                                               : done(200, { tracks: [s2, s3], more: false, next: 0 });
                if (path === "/provider/radio/playlist" && /[?&]offset=/.test(url))
                    return done(400, { error: "offset" });
                if (path === "/provider/radio/playlist")
                    return done(200, { tracks: [
                        { id: "rb.s1", provider: "radio", title: "Jazz FM", artist: "UK", album: "MP3", duration_ms: 0, path: "radio:rb.s1" },
                        s2], more: true, next: 100 });
                done(404, { error: "no" });
            };
            root.app.streaming.refresh();
            tryVerify(function() { return root.app.streaming.servicePlaylists.length === 1; });
            // Radio has a tab of its own, after Home and before Streaming, and
            // the library starts a group of its own; Playlists has none of it.
            compare(root.app.categories.map(function(c) { return c.id; }).slice(0, 4), ["home", "radio", "streaming", "albums"]);
            compare(root.app.categories.filter(function(c) { return c.groupStart; }).map(function(c) { return c.id; }), ["albums"]);
            var dividers = function(item, name) {
                var n = item.objectName === name && item.visible ? 1 : 0;
                for (var i = 0; i < item.children.length; i++)
                    n += dividers(item.children[i], name);
                return n;
            };
            tryVerify(function() { return dividers(findByName(root.app, "categoryTabs"), "tabGroupDivider") === 1; });
            var lp = root.app.pageStack.get(0);
            lp.category = "playlists";
            tryVerify(function() { return lp.currentView !== null && lp.currentView.rows !== undefined && findByName(lp.currentView, "playlistsList") !== null; });
            verify(!lp.currentView.rows.some(function(r) { return r.provider === "radio" || r.id === "favoriteStations"; }));
            lp.category = "radio";
            tryVerify(function() { return lp.currentView !== null && findByName(lp.currentView, "radioList") !== null; });
            var view = lp.currentView;
            var list = findByName(view, "radioList");
            var shown = function() {
                var out = [];
                for (var i = 0; i < view.rows.length; i++) {
                    list.positionViewAtIndex(i, ListView.Contain);
                    tryVerify(function() { return list.itemAtIndex(i) !== null && list.itemAtIndex(i).item !== null; });
                    var it = list.itemAtIndex(i).item;
                    out.push(view.rows[i].kind === "header" ? view.rows[i].name : it.title + "=" + it.subtitle);
                }
                return out;
            };
            compare(shown(), ["Search stations=Tens of thousands, from Radio Browser",
                              "YOUR STATION LISTS", "Mine=2 stations", "RADIO BROWSER", "Jazz="]);
            screenshot("radio");
            // Search stations opens the radio search.
            list.positionViewAtBeginning();
            list.itemAtIndex(0).item.clicked();
            settle();
            compare(root.app.pageStack.depth, 2);
            root.app.pageStack.pop(null);
            var jazz = view.rows.filter(function(r) { return r.playlist && r.playlist.name === "Jazz"; })[0];
            root.app.openServicePlaylist("radio", jazz.playlist);
            settle();
            var page = root.app.pageStack.currentItem;
            tryCompare(page, "loading", false);
            compare(page.detail, "2 stations");
            // More stations: the next page, the one shown already not again;
            // one that fails leaves the row to try again.
            var more = findByName(page, "moreRow");
            verify(more.visible);
            compare(more.title, "More stations");
            root.radioPageFails = true;
            page.moreRequested();
            tryCompare(page, "loadingMore", false);
            compare(page.songs.length, 2);
            verify(more.visible);
            root.radioPageFails = false;
            findByName(page, "trackList").positionViewAtEnd();
            wait(50);
            mouseClick(more);
            verify(page.loadingMore || page.songs.length === 3);
            tryCompare(page, "loadingMore", false);
            compare(page.songs.map(function(t) { return t.title; }), ["Jazz FM", "Jazz 24", "Jazz Radio"]);
            compare(page.detail, "3 stations");
            verify(!more.visible);
            compare(page.moreLabel, "");
            // A station favourited is in the Radio tab's Favorite Stations,
            // a streamed song in Favorites; they show once there is one.
            var before = root.app.smartTracks("favorites").length;
            var hasStations = function() { return view.rows.some(function(r) { return r.kind === "header" && r.name === "FAVORITE STATIONS"; }); };
            verify(!hasStations());
            var station = page.songs[1];
            root.app.stats.setFavorite(station.path, true, Streaming.stored(station));
            var tidal = { path: "tidal:fav-ui", title: "Streamed", artist: "A", album: "B", duration: 1000, artUrl: "",
                          provider: "tidal", remote: true };
            root.app.stats.setFavorite(tidal.path, true, tidal);
            var stations = root.app.smartTracks("favoriteStations");
            compare(stations.map(function(t) { return t.title; }), ["Jazz 24"]);
            verify(stations[0].remote);
            var favs = root.app.smartTracks("favorites");
            compare(favs.length, before + 1);
            compare(favs[favs.length - 1].title, "Streamed");
            tryVerify(hasStations);
            root.app.pageStack.pop(null);
            compare(shown().slice(0, 3), ["Search stations=Tens of thousands, from Radio Browser",
                                          "FAVORITE STATIONS", "Jazz 24=US"]);
            // A favourite station plays on its own.
            list.positionViewAtIndex(2, ListView.Contain);
            list.itemAtIndex(2).item.clicked();
            compare(root.app.player.queue.items.length, 1);
            compare(root.app.player.current.path, station.path);
            root.app.player.clearQueue();
            root.app.openSmartPlaylist("favoriteStations");
            settle();
            compare(root.app.pageStack.currentItem.detail, "1 station");
            compare(root.app.pageStack.currentItem.songs.length, 1);
            root.app.stats.setFavorite(station.path, false);
            root.app.stats.setFavorite(tidal.path, false);
            compare(root.app.smartTracks("favorites").length, before);
            compare(root.app.smartTracks("favoriteStations").length, 0);
            tryVerify(function() { return !hasStations(); });
            root.app.pageStack.pop(null);
            root.app.streaming.transport = function(method, url, body, done) { done(404, null); };
            root.app.streaming.refresh();
            tryVerify(function() { return root.app.streaming.servicePlaylists.length === 0; });
            lp.category = "albums";
        }

        // FM, against a fake org.webosports.service.fmradio: a device with a
        // tuner has a Radio tab without the radio account, the tuner and the
        // last scan's stations first; a station plays through the player
        // (the radio on there), seek lands on the next one, pause and
        // clearing the queue turn the radio off, a scan keeps its stations.
        function test_18_fm_radio() {
            var calls = [];
            var sub = null;
            var answers = { powerOn: function(a) { return { returnValue: true, frequency: a.frequency || 95000 }; },
                            seek: function(a) { return { returnValue: true, frequency: a.direction === "up" ? 100100 : 91000 }; },
                            scan: function(a) { return { returnValue: true, stations: [91000, 95000, 100100] }; } };
            var fake = {
                subscribe: function(uri, args, onReply, onError) {
                    sub = { reply: function(p) { onReply({ payload: JSON.stringify(p) }); },
                            fail: function(e) { onError(e); }, cancel: function() { sub = null; } };
                    return sub;
                },
                call: function(uri, args, onReply, onError) {
                    var m = uri.replace("luna://org.webosports.service.fmradio/", "");
                    var a = JSON.parse(args);
                    calls.push({ method: m, payload: a });
                    onReply({ payload: JSON.stringify(answers[m] ? answers[m](a) : { returnValue: true }) });
                }
            };
            var status = function(extra) {
                var st = { returnValue: true, available: true, powered: false, frequency: 95000, busy: "idle",
                           audio: false, band: { min: 87500, max: 108000, step: 100 }, stations: [] };
                for (var k in extra)
                    st[k] = extra[k];
                return st;
            };
            var sent = function(m) { return calls.filter(function(c) { return c.method === m; }); };
            // A key is pressed once nothing lies on top of it. The action
            // sheet, hidden, still slides whenever the window's layout
            // changes (the mini player coming up), and while it slides it
            // is shown and takes every tap.
            var sheet = findByName(root.app.contentItem, "actionSheet");
            var tap = function(name) {
                var b = findByName(list, name);
                verify(b && b.visible, name + " shown");
                tryCompare(sheet, "visible", false);
                mouseClick(b);
                wait(20);
            };
            // From the library's first page, whatever an earlier test left open.
            root.app.pageStack.pop(null);
            settle();
            var radio = root.app.fmRadio;
            var realBus = radio.bus;
            try {
                root.app.prefs.fmStations = JSON.stringify([95000, 100100]);
                root.app.prefs.fmFrequency = 0;
                root.app.prefs.fmNames = "{}";
                root.app.prefs.fmOwnNames = "{}";
                // No radio account, no tuner: no Radio tab.
                verify(!root.app.hasInternetRadio);
                verify(!root.app.categories.some(function(c) { return c.id === "radio"; }));
                radio.bus = fake;
                verify(sub);
                // The radio's own list (from a scan before this app saw it)
                // does not replace the one kept here.
                sub.reply(status({ stations: [91000] }));
                // Off and idle: the kept stations' names looked for, once.
                compare(sent("findNames").length, 1);
                compare(sent("findNames")[0].payload, { stations: [95000, 100100] });
                sub.reply(status({ stations: [91000] }));
                compare(sent("findNames").length, 1);
                tryVerify(function() { return root.app.categories.some(function(c) { return c.id === "radio"; }); });
                var lp = root.app.pageStack.get(0);
                lp.category = "radio";
                tryVerify(function() { return lp.currentView !== null && findByName(lp.currentView, "radioList") !== null; });
                var view = lp.currentView;
                var list = findByName(view, "radioList");
                compare(view.rows.map(function(r) { return r.kind === "header" ? r.name : r.kind; }),
                        ["fmTuner", "FM STATIONS", "fmStation", "fmStation", "fmScan"]);
                list.positionViewAtBeginning();
                tryVerify(function() { return findByName(list, "fmFrequency") !== null; });
                compare(findByName(list, "fmFrequency").text, "95.0");
                compare(findByName(list, "fmState").text, "Off");
                screenshot("radio-fm");
                // A station from the list plays: the radio on there.
                list.positionViewAtIndex(3, ListView.Contain);
                tryVerify(function() { return list.itemAtIndex(3) !== null && list.itemAtIndex(3).item !== null; });
                compare(list.itemAtIndex(3).item.title, "100.1 FM");
                list.itemAtIndex(3).item.clicked();
                compare(root.app.player.current.path, "fm:100100");
                tryVerify(function() { return sent("powerOn").length === 1; });
                compare(sent("powerOn")[0].payload.frequency, 100100);
                sub.reply(status({ powered: true, frequency: 100100, audio: true, rssi: -70 }));
                tryVerify(function() { return root.app.player.playing; });
                compare(root.app.prefs.fmFrequency, 100100);
                list.positionViewAtBeginning();
                tryCompare(findByName(list, "fmFrequency"), "text", "100.1");
                compare(findByName(list, "fmState").text, "Good signal");
                compare(list.itemAtIndex(3).item.subtitle, "Playing");
                screenshot("radio-fm-playing");
                // Seek down: on to the station it found.
                tap("fmSeekDown");
                compare(sent("seek")[0].payload.direction, "down");
                compare(root.app.player.current.path, "fm:91000");
                compare(sent("powerOn")[sent("powerOn").length - 1].payload.frequency, 91000);
                sub.reply(status({ powered: true, frequency: 91000, audio: true, rssi: -82 }));
                tryCompare(findByName(list, "fmFrequency"), "text", "91.0");
                compare(findByName(list, "fmState").text, "Weak signal: the headphones are the antenna");
                // A step up while playing tunes there.
                tap("fmStepUp");
                compare(root.app.player.current.path, "fm:91100");
                // Off with the big key: the radio is switched off.
                tap("fmPlay");
                tryVerify(function() { return !root.app.player.playing; });
                verify(sent("powerOff").length >= 1);
                sub.reply(status({ powered: false, frequency: 91100 }));
                // A step while off only moves what will play.
                var ons = sent("powerOn").length;
                tap("fmStepDown");
                compare(root.app.prefs.fmFrequency, 91000);
                compare(sent("powerOn").length, ons);
                // RDS: the station says its name and what it plays. The track
                // takes both, the name is kept for its frequency, and the
                // list and the tuner show it.
                root.app.player.playTracks([Fm.track(95000)], 0, false);
                sub.reply(status({ powered: true, frequency: 95000, audio: true, rssi: -64,
                                   rds: { name: "100% NL", text: "Onair: Guus Meeuwis" } }));
                tryVerify(function() { return root.app.player.current.title === "100% NL"; }, 3000, "title " + "100% NL");
                compare(root.app.player.current.artist, "Onair: Guus Meeuwis");
                compare(root.app.player.current.album, "95.0 FM");
                compare(root.app.player.current.path, "fm:95000");
                compare(Fm.namesFrom(root.app.prefs.fmNames)["95000"], "100% NL");
                list.positionViewAtBeginning();
                tryCompare(findByName(list, "fmName"), "text", "100% NL");
                compare(findByName(list, "fmText").text, "Onair: Guus Meeuwis");
                var rowOf = function(khz) {
                    var at = view.rows.map(function(r) { return r.khz; }).indexOf(khz);
                    verify(at >= 0, khz + " listed");
                    list.positionViewAtIndex(at, ListView.Contain);
                    tryVerify(function() { return list.itemAtIndex(at) !== null && list.itemAtIndex(at).item !== null; });
                    return list.itemAtIndex(at).item;
                };
                compare(rowOf(95000).title, "100% NL");
                compare(rowOf(95000).subtitle, "95.0 FM · Playing");
                list.positionViewAtBeginning();
                screenshot("radio-fm-rds");
                // Played again where the radio already is: what it plays at
                // once, with no new status.
                root.app.player.playTracks([Fm.track(95000, "100% NL")], 0, false);
                compare(root.app.player.current.artist, "FM Radio");
                tryVerify(function() { return root.app.player.current.artist === "Onair: Guus Meeuwis"; },
                          3000, "RadioText at once");
                // Another station: the name of the last is not this one's.
                root.app.player.playTracks([Fm.track(100100)], 0, false);
                // Until the radio is there, what the last one plays is not
                // this one's either.
                wait(50);
                compare(root.app.player.current.artist, "FM Radio");
                sub.reply(status({ powered: true, frequency: 100100, audio: true, rssi: -70 }));
                tryVerify(function() { return root.app.player.current.title === "100.1 FM"; }, 3000, "title " + "100.1 FM");
                compare(root.app.player.current.artist, "FM Radio");
                // Nor kept for it: the status that tuned it still had the
                // last one's RDS in the properties not yet refreshed.
                compare(Fm.namesFrom(root.app.prefs.fmNames)["100100"], undefined);
                // Back from the list: the name it sent before, at once.
                rowOf(95000).clicked();
                compare(root.app.player.current.path, "fm:95000");
                compare(root.app.player.current.title, "100% NL");
                sub.reply(status({ powered: true, frequency: 95000, audio: true, rssi: -64 }));
                // A name of the user's own comes first; "Use" goes back to
                // the one it sends.
                var prompt = dialogOf("promptAcceptButton");
                root.app.fmStationMenu(95000);
                chooseInSheet("Rename…");
                verify(prompt.opened);
                compare(prompt.title, "Rename Station");
                compare(prompt.text, "100% NL");
                prompt.text = "Hits";
                tapButton("promptAcceptButton");
                compare(root.app.fmName(95000), "Hits");
                tryVerify(function() { return root.app.player.current.title === "Hits"; }, 3000, "title " + "Hits");
                compare(rowOf(95000).title, "Hits");
                root.app.fmStationMenu(95000);
                chooseInSheet("Use “100% NL”");
                compare(root.app.fmName(95000), "100% NL");
                tryVerify(function() { return root.app.player.current.title === "100% NL"; }, 3000, "title " + "100% NL");
                // Out of the list.
                var before = view.rows.filter(function(r) { return r.kind === "fmStation"; }).length;
                root.app.fmStationMenu(100100);
                chooseInSheet("Remove from List");
                tryVerify(function() { return view.rows.filter(function(r) { return r.kind === "fmStation"; }).length === before - 1; });
                verify(JSON.parse(root.app.prefs.fmStations).indexOf(100100) < 0);
                // Swiped: past a third of the row it asks in place; short
                // of it, or cancelled, the station stays.
                var swipe = function(r, fraction) {
                    mouseDrag(r, r.width * 0.2, r.height / 2, r.width * fraction, 0, Qt.LeftButton, Qt.NoModifier, 5);
                };
                var row95 = rowOf(95000);
                swipe(row95, 0.15);
                wait(300);
                verify(!findByName(row95, "swipeDeleteButton").visible, "asked after a short swipe");
                // Only stations go: the row that scans does not move.
                list.positionViewAtEnd();
                var scanAt = view.rows.length - 1;
                tryVerify(function() { return list.itemAtIndex(scanAt) !== null && list.itemAtIndex(scanAt).item !== null; });
                var scanRow = list.itemAtIndex(scanAt).item;
                var scans = sent("scan").length;
                // Held, not let go on it: that would be a tap, and scan.
                mousePress(scanRow, scanRow.width * 0.2, scanRow.height / 2);
                for (var step = 1; step <= 5; step++)
                    mouseMove(scanRow, scanRow.width * (0.2 + 0.12 * step), scanRow.height / 2, -1, Qt.LeftButton);
                compare(findByName(scanRow, "rowContent").x, 0, "the scan row moved");
                mouseMove(scanRow, scanRow.width * 0.8, scanRow.height * 3, -1, Qt.LeftButton);
                mouseRelease(scanRow, scanRow.width * 0.8, scanRow.height * 3);
                wait(300);
                verify(!scanRow.confirming, "the scan row asked to delete");
                compare(sent("scan").length, scans);
                row95 = rowOf(95000);
                swipe(row95, -0.6);
                var cancel = findByName(row95, "swipeCancelButton");
                tryVerify(function() { return cancel.visible; }, 2000, "no Cancel after a long swipe");
                mouseClick(cancel);
                tryVerify(function() { return !cancel.visible; });
                compare(JSON.parse(root.app.prefs.fmStations), [95000]);
                swipe(row95, 0.6);
                var del = findByName(row95, "swipeDeleteButton");
                tryVerify(function() { return del.visible; }, 2000, "no Delete after a long swipe");
                compare(JSON.parse(root.app.prefs.fmStations), [95000], "deleted before confirming");
                mouseClick(del);
                compare(JSON.parse(root.app.prefs.fmStations), []);
                tryVerify(function() { return view.rows.filter(function(r) { return r.kind === "fmStation"; }).length === 0; });
                // Emptied, it stays so: the radio's own list does not come back.
                sub.reply(status({ powered: true, frequency: 95000, audio: true, rssi: -64, stations: [91000] }));
                wait(50);
                compare(view.rows.filter(function(r) { return r.kind === "fmStation"; }).length, 0);
                root.app.player.clearQueue();
                sub.reply(status({ powered: false, frequency: 95000 }));
                // A scan: its stations kept.
                list.positionViewAtEnd();
                var last = view.rows.length - 1;
                tryVerify(function() { return list.itemAtIndex(last) !== null && list.itemAtIndex(last).item !== null; });
                list.itemAtIndex(last).item.clicked();
                compare(JSON.parse(root.app.prefs.fmStations), [91000, 95000, 100100]);
                tryCompare(view, "fmScanning", false);
                compare(view.rows.filter(function(r) { return r.kind === "fmStation"; }).length, 3);
                // Scanned with the radio off, the service names them in the
                // background: each kept as it comes, no more asked of it.
                sub.reply(status({ powered: false, frequency: 95000, busy: "naming",
                                   names: { "91000": "SKYRADIO", "95000": "100% NL" } }));
                compare(Fm.namesFrom(root.app.prefs.fmNames)["91000"], "SKYRADIO");
                compare(rowOf(91000).title, "SKYRADIO");
                list.positionViewAtBeginning();
                tryCompare(findByName(list, "fmState"), "text", "Off · finding station names...");
                sub.reply(status({ powered: false, frequency: 95000 }));
                compare(sent("findNames").length, 1);
                // Scanned while on: asked once it is off, for the ones with no name.
                sub.reply(status({ powered: true, frequency: 95000, audio: true, rssi: -64 }));
                list.positionViewAtEnd();
                last = view.rows.length - 1;
                tryVerify(function() { return list.itemAtIndex(last) !== null && list.itemAtIndex(last).item !== null; });
                list.itemAtIndex(last).item.clicked();
                tryCompare(view, "fmScanning", false);
                answers.findNames = function(a) { return { returnValue: false, errorCode: 16, errorText: "the radio is on" }; };
                var notified = root.app.lastNotification;
                // Not while it plays, nor while it is busy otherwise.
                sub.reply(status({ powered: true, frequency: 95000, audio: true, rssi: -63 }));
                sub.reply(status({ powered: false, frequency: 95000, busy: "scanning" }));
                compare(sent("findNames").length, 1);
                sub.reply(status({ powered: false, frequency: 95000 }));
                compare(sent("findNames").length, 2);
                compare(sent("findNames")[1].payload, { stations: [100100] });
                // Refused (the radio on again meanwhile): nothing to tell.
                compare(root.app.lastNotification, notified);
                // Clearing the queue while it plays switches it off as well.
                root.app.player.playTracks([Fm.track(95000)], 0, false);
                var offs = sent("powerOff").length;
                root.app.player.clearQueue();
                compare(sent("powerOff").length, offs + 1);
                // The service gone: no FM, and no Radio tab.
                radio.bus = realBus;
                sub.fail("gone");
                verify(!radio.available);
                tryVerify(function() { return !root.app.categories.some(function(c) { return c.id === "radio"; }); });
            } finally {
                // Whatever happened, the tests after this one have no FM.
                root.app.player.clearQueue();
                radio.bus = realBus;
                if (sub)
                    sub.fail("gone");
                root.app.prefs.fmStations = "";
                root.app.prefs.fmFrequency = 0;
                root.app.prefs.fmNames = "{}";
                root.app.prefs.fmOwnNames = "{}";
                root.app.pageStack.pop(null);
                root.app.pageStack.get(0).category = "albums";
                settle();
            }
        }

        // Home: what was left playing, the last played (the library's and
        // streamed ones), the favourite stations and songs, the playlists;
        // a station plays on its own, a song plays its list.
        function test_19_home() {
            var lp = root.app.pageStack.get(0);
            root.app.player.clearQueue();
            lp.category = "home";
            tryVerify(function() { return lp.currentView !== null && lp.currentView.few !== undefined; });
            var view = lp.currentView;
            var songs = root.app.library.lib.songs;
            var station = { path: "radio:rb.home", title: "Home FM", artist: "NL", album: "MP3", duration: 0, artUrl: "",
                            provider: "radio", remote: true };
            var streamed = { path: "tidal:home", title: "Streamed Home", artist: "Band", album: "B", duration: 200000,
                             artUrl: "", provider: "tidal", remote: true };
            // The fixtures are 3 s long, too short to count as played.
            root.app.stats.trackFinished({ path: songs[2].path, duration: 200000 }, 200000, true);
            wait(5);
            root.app.stats.trackFinished(streamed, 200000, true);
            wait(5);
            root.app.stats.trackFinished(station, 300000, false);
            root.app.stats.setFavorite(station.path, true, station);
            // Favourited, never played: not among the played.
            var unplayed = { path: "tidal:never", title: "Never", artist: "X", album: "Y", duration: 200000, artUrl: "",
                             provider: "tidal", remote: true };
            root.app.stats.setFavorite(unplayed.path, true, unplayed);
            var names = function() { return view.rows.filter(function(r) { return r.kind === "header"; }).map(function(r) { return r.name; }); };
            tryVerify(function() { return names().indexOf("FAVORITE STATIONS") >= 0; });
            var heads = names();
            verify(heads.indexOf("JUMP BACK IN") < 0);
            compare(heads.slice(0, 2), ["RECENTLY PLAYED", "FAVORITE STATIONS"]);
            var recent = root.app.smartTracks("recentlyPlayed");
            compare(recent.slice(0, 3).map(function(t) { return t.path; }), [station.path, streamed.path, songs[2].path]);
            verify(recent[0].remote);
            verify(!recent.some(function(t) { return t.path === unplayed.path; }));
            var rows = view.rows.filter(function(r) { return r.kind === "track" && r.list === "recentlyPlayed"; });
            verify(rows.length > 0 && rows.length <= view.few);
            screenshot("home");
            // A station: on its own.
            view.playFrom("recentlyPlayed", 0);
            compare(root.app.player.queue.items.length, 1);
            compare(root.app.player.current.path, station.path);
            // A song: its list, without the stations.
            view.playFrom("recentlyPlayed", 2);
            compare(root.app.player.current.path, songs[2].path);
            verify(root.app.player.queue.items.every(function(t) { return t.provider !== "radio"; }));
            // Playing: nothing to jump back into.
            tryVerify(function() { return root.app.player.playing; });
            verify(names().indexOf("JUMP BACK IN") < 0);
            // Left paused: Jump back in, at the top.
            root.app.player.pause();
            tryVerify(function() { return names()[0] === "JUMP BACK IN"; });
            compare(view.rows[1].kind, "resume");
            compare(view.rows[1].track.path, songs[2].path);
            // More than a few: See all opens the list.
            for (var i = 0; i < view.few + 1; i++)
                root.app.stats.setFavorite(songs[i].path, true);
            tryVerify(function() { return view.rows.some(function(r) { return r.kind === "all" && r.smart === "favorites"; }); });
            compare(view.rows.filter(function(r) { return r.kind === "track" && r.list === "favorites"; }).length, view.few);
            var list = findByName(view, "homeList");
            var at = -1;
            for (var k = 0; k < view.rows.length; k++)
                if (view.rows[k].kind === "all" && view.rows[k].smart === "favorites")
                    at = k;
            list.positionViewAtIndex(at, ListView.Contain);
            tryVerify(function() { return list.itemAtIndex(at) !== null && list.itemAtIndex(at).item !== null; });
            compare(list.itemAtIndex(at).item.title, "See all");
            list.itemAtIndex(at).item.clicked();
            settle();
            compare(root.app.pageStack.currentItem.objectName, "smartPlaylistPage");
            compare(root.app.pageStack.currentItem.title, "Favorites");
            root.app.pageStack.pop(null);
            for (var j = 0; j < view.few + 1; j++)
                root.app.stats.setFavorite(songs[j].path, false);
            root.app.stats.setFavorite(station.path, false);
            root.app.stats.setFavorite(unplayed.path, false);
            root.app.player.clearQueue();
            lp.category = "albums";
        }

        // A service with a library of its own (a Subsonic server): its
        // newest albums and its artists, an artist's albums and songs, an
        // album's numbered tracks, and playing and queueing them.
        function fakeLibrary(method, url, body, done) {
            var path = url.replace(/^http:\/\/127\.0\.0\.1:8730/, "");
            var q = path.replace(/^[^?]*\??/, "");
            path = path.replace(/\?.*$/, "");
            var cover = "file://" + (root.fixtures + "/../cover-red.jpg").split("/").map(encodeURIComponent).join("/");
            var blue = { id: "al1", provider: "subsonic", name: "Deep Blue", artist: "Net Band", artist_id: "ar1",
                         year: 2021, tracks: 2, thumbnail: cover };
            var red = { id: "al2", provider: "subsonic", name: "Red Room", artist: "Net Band", artist_id: "ar1",
                        year: 2019, tracks: 1, thumbnail: "" };
            if (method === "GET" && path === "/providers")
                return done(200, { providers: [{ id: "subsonic", name: "Subsonic", browse: true }] });
            if (method === "GET" && path === "/provider/subsonic/albums") {
                root.libraryLists.push(q);
                return done(200, { albums: [blue, red] });
            }
            if (method === "GET" && path === "/provider/subsonic/artists")
                return done(200, { artists: [
                    { id: "ar1", provider: "subsonic", name: "Net Band", albums: 2, thumbnail: cover },
                    { id: "ar2", provider: "subsonic", name: "Solo Act", albums: 1, thumbnail: "" }] });
            if (method === "GET" && path === "/provider/subsonic/artist")
                return done(200, { albums: q === "id=ar1" ? [blue, red] : [] });
            if (method === "GET" && path === "/provider/subsonic/album") {
                if (q === "id=al1")
                    return done(200, { tracks: [
                        { id: "1", provider: "subsonic", title: "Sun Stream", artist: "Net Band", album: "Deep Blue",
                          track: 1, duration_ms: 3000, path: "subsonic:1", thumbnail: cover },
                        { id: "2", provider: "subsonic", title: "Moon Stream", artist: "Net Band", album: "Deep Blue",
                          track: 2, duration_ms: 3000, path: "subsonic:2", thumbnail: cover }] });
                return done(200, { tracks: [
                    { id: "3", provider: "subsonic", title: "Red Light", artist: "Net Band", album: "Red Room",
                      track: 1, duration_ms: 3000, path: "subsonic:3", thumbnail: "" }] });
            }
            if (method === "POST" && path === "/provider/subsonic/resolve")
                return done(200, { url: "file://" + (root.fixtures + "/Various/Summer Mix/0" + (body.trackId === "1" ? "1 Ana Ray" : "2 Cool Cats")
                                                     + " - Sun.ogg").split("/").map(encodeURIComponent).join("/") });
            done(404, { error: "no" });
        }

        function test_18_streaming_library() {
            root.libraryLists = [];
            root.app.streaming.transport = fakeLibrary;
            root.app.streaming.refresh();
            tryVerify(function() { return root.app.streaming.provider("subsonic") !== null; });
            var lp = root.app.pageStack.get(0);
            lp.category = "streaming";
            wait(100);
            tryCompare(findByName(lp, "streamingList"), "count", 1);
            tryVerify(function() { return findByName(lp, "streamingList").itemAtIndex(0) !== null; });
            compare(findByName(lp, "streamingList").itemAtIndex(0).subtitle, "Artists, albums and search");
            screenshot("streaming-library-service");
            // The service opens on its library, not a search.
            root.app.openStreamingService("subsonic");
            settle();
            var lib = root.app.pageStack.currentItem;
            compare(lib.objectName, "streamLibraryPage");
            tryCompare(lib, "loading", false);
            compare(lib.error, "");
            compare(lib.newest.length, 2);
            compare(lib.artists.length, 2);
            compare(root.libraryLists, ["list=newest"]);
            tryCompare(findByName(lib, "streamArtists"), "count", 2);
            tryCompare(findByName(lib, "streamNewest"), "count", 2);
            verify(findByName(lib, "streamLibrarySearch") !== null);
            screenshot("stream-library");
            // Its search is a row away.
            root.app.openStreamingSearch("subsonic", "");
            settle();
            compare(root.app.pageStack.currentItem.objectName, "streamSearchPage");
            root.app.pageStack.pop();
            settle();
            // An artist: their albums, then the songs on them.
            root.app.openServiceArtist(lib.artists[0]);
            settle();
            var artist = root.app.pageStack.currentItem;
            compare(artist.objectName, "serviceArtistPage");
            compare(artist.title, "Net Band");
            tryCompare(artist, "loading", false);
            compare(artist.albums.length, 2);
            compare(artist.albums[0].title, "Deep Blue");
            compare(artist.songs.map(function(t) { return t.title; }), ["Sun Stream", "Moon Stream", "Red Light"]);
            // Still at its top, cover and all, though its albums came later.
            var tl = findByName(artist, "trackList");
            tryVerify(function() { return Math.abs(tl.contentY - tl.originY) < 1; }, 2000);
            screenshot("stream-artist");
            // One of their albums: its tracks, numbered.
            root.app.openAlbum(artist.albums[0]);
            settle();
            var album = root.app.pageStack.currentItem;
            compare(album.objectName, "serviceAlbumPage");
            compare(album.title, "Deep Blue");
            compare(album.detail, "2021 · 2 songs");
            verify(album.albumMode);
            tryCompare(album, "loading", false);
            compare(album.songs.length, 2);
            compare(album.songs[1].track, 2);
            verify(album.songs[0].remote);
            screenshot("stream-album");
            // Played as any streamed track is.
            root.app.player.playTracks(album.songs, 0, false);
            compare(root.app.player.current.title, "Sun Stream");
            tryVerify(function() { return root.app.player.playing; }, 5000);
            // An album's menu: its tracks fetched, then the usual choices.
            root.app.albumMenu(artist.albums[1]);
            tryVerify(function() { return root.app.sheet.choices.length > 0; }, 3000);
            var labels = root.app.sheet.choices.map(function(c) { return c.label; });
            verify(labels.indexOf("Play Next") >= 0, labels);
            verify(labels.indexOf("Go to Artist") >= 0, labels);
            var playNext = root.app.sheet.choices.filter(function(c) { return c.label === "Play Next"; })[0];
            root.app.sheet.hide();
            playNext.action();
            tryVerify(function() { return root.app.player.queue.items.some(function(t) { return t.path === "subsonic:3"; }); });
            root.app.player.stop();
            root.app.player.clearQueue();
            // The library, an artist and an album at every other size.
            var netBand = lib.artists[0], deepBlue = lib.newest[0];
            [[320, 480], [720, 720], [1024, 768], [768, 1024]].forEach(function(sz) {
                root.app.pageStack.pop(null);
                root.app.width = sz[0];
                root.app.height = sz[1];
                settle();
                root.app.openStreamingService("subsonic");
                settle();
                tryCompare(root.app.pageStack.currentItem, "loading", false);
                wait(200);
                var al = findByName(root.app.pageStack.currentItem, "streamArtists");
                tryVerify(function() { return Math.abs(al.contentY - al.originY) < 1; }, 2000);
                screenshot("stream-library");
                root.app.openServiceArtist(netBand);
                settle();
                tryCompare(root.app.pageStack.currentItem, "loading", false);
                wait(200);
                screenshot("stream-artist");
                root.app.openAlbum(deepBlue);
                settle();
                tryCompare(root.app.pageStack.currentItem, "loading", false);
                wait(200);
                screenshot("stream-album");
            });
            root.app.width = 480;
            root.app.height = 800;
            // A page left before its reply came is left alone: an artist
            // whose albums come after it was left fetches none of them.
            root.app.pageStack.pop(null);
            settle();
            var heldArtist = null, albumAsks = 0;
            root.app.streaming.transport = function(method, url, body, done) {
                if (url.indexOf("/provider/subsonic/artist?") > 0)
                    return (heldArtist = function() { fakeLibrary(method, url, body, done); });
                if (url.indexOf("/provider/subsonic/album?") > 0)
                    albumAsks++;
                fakeLibrary(method, url, body, done);
            };
            root.app.openServiceArtist(netBand);
            settle();
            tryVerify(function() { return heldArtist !== null; });
            root.app.pageStack.pop(null);
            settle();
            heldArtist();
            wait(200);
            compare(albumAsks, 0);
            root.app.streaming.transport = function(method, url, body, done) { done(404, null); };
            root.app.streaming.refresh();
            tryVerify(function() { return root.app.streaming.provider("subsonic") === null; });
            lp.category = "albums";
        }

        function test_18_streaming_quality() {
            root.app.prefs.streamFormats = "{}";
            root.app.streaming.transport = fakeQuality;
            root.app.streaming.refresh();
            tryVerify(function() { return root.app.streaming.available; });
            root.app.player.playTracks([{ path: "soundcloud:1", title: "Cloud Song", artist: "Someone", album: "SoundCloud",
                                          provider: "soundcloud", remote: true, duration: 3000 }], 0, false);
            tryVerify(function() { return root.app.player.playing; }, 5000);
            root.app.openNowPlaying();
            var np = findByName(root.app.contentItem, "nowPlaying");
            tryCompare(np, "y", 0, 3000); // slid in
            var badge = findByName(np, "formatBadge");
            tryVerify(function() { return badge.visible; }, 3000);
            screenshot("now-playing-quality");
            mouseClick(badge);
            verify(root.app.sheet.shown);
            wait(400); // the sheet slides up
            compare(root.app.sheet.title, "Quality");
            compare(root.app.sheet.subtitle, "SoundCloud");
            compare(root.app.sheet.choices.map(function(c) { return c.label + (c.checked ? "*" : ""); }), ["AAC 160*", "AAC 96"]);
            screenshot("quality-sheet");
            root.app.sheet.choose(1);
            tryVerify(function() { return root.app.player.currentFormat && root.app.player.currentFormat.format === "AAC 96"; }, 3000);
            compare(JSON.parse(root.app.prefs.streamFormats), { soundcloud: "AAC 96" });
            compare(root.app.streaming.preferredFormats.soundcloud, "AAC 96");
            // A local file has no badge.
            root.app.player.playTracks(root.app.library.lib.songs.slice(0, 1), 0, false);
            tryVerify(function() { return !badge.visible; }, 3000);
            root.app.player.clearQueue();
            root.app.prefs.streamFormats = "{}";
            root.app.closeNowPlaying();
            settle();
        }

        // A service that plays only previews (a Tidal account whose
        // subscription ended): "Preview" in Now Playing and after the
        // service in the line under the title, the reason in a toast the
        // first time and on a tap of the badge.
        function test_18b_streaming_preview() {
            var why = "Tidal plays 30-second previews: this Tidal account has no active subscription";
            root.app.streaming.transport = function(method, url, body, done) {
                var path = url.replace(/^http:\/\/127\.0\.0\.1:8730/, "").replace(/\?.*$/, "");
                if (method === "GET" && path === "/providers")
                    return done(200, { providers: [{ id: "tidal", name: "Tidal" }] });
                if (method === "POST" && path === "/provider/tidal/resolve")
                    return done(200, { url: "file://" + (root.fixtures + "/Various/Summer Mix/01 Ana Ray - Sun.ogg")
                                                       .split("/").map(encodeURIComponent).join("/"),
                                       format: "FLAC", formats: ["FLAC"], preview: why });
                done(404, { error: "no" });
            };
            root.app.streaming.refresh();
            root.app.lastNotification = "";
            root.app._previewsTold = [];
            root.app.player.playTracks([{ path: "tidal:542289", title: "Ghosts", artist: "Michael Jackson", album: "Blood on the Dance Floor",
                                          provider: "tidal", remote: true, duration: 3000 }], 0, false);
            tryVerify(function() { return root.app.player.playing; }, 5000);
            compare(root.app.player.currentPreview, why);
            compare(root.app.lastNotification, why);
            root.app.openNowPlaying();
            var np = findByName(root.app.contentItem, "nowPlaying");
            tryCompare(np, "y", 0, 3000);
            var badge = findByName(np, "previewBadge");
            verify(badge.visible);
            verify(findByName(np, "nowPlayingArtist").text.indexOf("\u00b7 Preview") > 0, findByName(np, "nowPlayingArtist").text);
            wait(400); // the slide in
            screenshot("now-playing-preview");
            // told once a session; a tap on the badge tells it again
            root.app.lastNotification = "";
            root.app.player.playTracks([{ path: "tidal:1781887", title: "Billie Jean", artist: "Michael Jackson", album: "Thriller",
                                          provider: "tidal", remote: true, duration: 3000 }], 0, false);
            tryVerify(function() { return root.app.player.playing && root.app.player.current.path === "tidal:1781887"; }, 5000);
            compare(root.app.player.currentPreview, why);
            compare(root.app.lastNotification, "");
            mouseClick(badge);
            compare(root.app.lastNotification, why);
            // a file on the device: no badge
            root.app.player.playTracks(root.app.library.lib.songs.slice(0, 1), 0, false);
            tryVerify(function() { return !badge.visible; }, 3000);
            root.app.player.clearQueue();
            root.app.closeNowPlaying();
            settle();
        }

        // Downloads, against a fake music streaming service: Download in the
        // menu of a song of a service that lets its music be kept and not of
        // one that does not; Stop Downloading while it runs; the Downloads
        // row and page; a downloaded song plays from its file and can be
        // deleted; an album's menu downloads what is not there yet.
        function test_18c_downloads() {
            var fixture = root.fixtures + "/Ana Ray/Red Sky/01 Red Song 1.mp3";
            var list = [], posts = [];
            root.app.streaming.transport = function(method, url, body, done) {
                var path = url.replace(/^http:\/\/127\.0\.0\.1:8730/, "").replace(/\?.*$/, "");
                if (method === "POST")
                    posts.push(path + " " + (body.trackId || body.id));
                if (method === "GET" && path === "/providers")
                    return done(200, { providers: [{ id: "jellyfin", name: "Jellyfin", browse: true, download: true },
                                                   { id: "tidal", name: "Tidal" }] });
                if (method === "GET" && path === "/downloads")
                    return done(200, { downloads: list, downloading: list.filter(function(d) { return d.state !== "done" && d.state !== "failed"; }).length });
                if (method === "POST" && path === "/provider/jellyfin/download") {
                    list = list.concat([{ id: "jellyfin:" + body.trackId, provider: "jellyfin", trackId: body.trackId, title: body.title,
                                          artist: body.artist, album: body.album, state: "downloading", progress: 0.4, bytes: 400, size: 1000 }]);
                    return done(200, { download: list[list.length - 1] });
                }
                if (method === "POST" && (path === "/downloads/cancel" || path === "/downloads/delete")) {
                    list = list.filter(function(d) { return d.id !== body.id; });
                    return done(200, { ok: true });
                }
                if (method === "GET" && path === "/provider/jellyfin/album")
                    return done(200, { tracks: [{ id: "a1", provider: "jellyfin", title: "One", artist: "Ana Ray", album: "Red Sky", track: 1, path: "jellyfin:a1" },
                                                { id: "a2", provider: "jellyfin", title: "Two", artist: "Ana Ray", album: "Red Sky", track: 2, path: "jellyfin:a2" }] });
                done(404, { error: "no" });
            };
            root.app.streaming.refresh();
            tryVerify(function() { return root.app.streaming.provider("jellyfin") !== null; });
            var labels = function() { return root.app.sheet.choices.map(function(c) { return c.label; }); };
            var song = { path: "jellyfin:a1", title: "One", artist: "Ana Ray", album: "Red Sky", track: 1, provider: "jellyfin", remote: true };

            // A service that only streams: no Download.
            root.app.songMenu({ path: "tidal:1", title: "T", artist: "A", album: "B", provider: "tidal", remote: true }, null);
            verify(labels().indexOf("Download") < 0, JSON.stringify(labels()));
            root.app.sheet.hide();
            // A file on the device: none either.
            root.app.songMenu(root.app.library.lib.songs[0], null);
            verify(labels().indexOf("Download") < 0, JSON.stringify(labels()));
            root.app.sheet.hide();

            root.app.lastNotification = "";
            root.app.songMenu(song, null);
            chooseInSheet("Download");
            tryCompare(root.app.streaming, "downloading", 1);
            compare(posts.join(", "), "/provider/jellyfin/download a1");
            compare(root.app.lastNotification, "Downloading “One”.");

            // The Downloads row under Streaming, and its page.
            var lp = root.app.pageStack.get(0);
            lp.category = "streaming";
            var rowItem = null;
            tryVerify(function() { rowItem = findByName(root.app.contentItem, "downloadsRow"); return rowItem !== null && rowItem.visible; }, 3000);
            compare(rowItem.subtitle, "1 song \u00b7 1 downloading");
            mouseClick(rowItem);
            var page = null;
            tryVerify(function() { page = findByName(root.app.contentItem, "downloadsPage"); return page !== null; }, 3000);
            var dl = findByName(page, "downloadsPageList");
            tryCompare(dl, "count", 1);
            settle();
            screenshot("downloads");

            // While it runs: Stop Downloading, in the song's menu and the page's.
            root.app.songMenu(song, null);
            verify(labels().indexOf("Stop Downloading") >= 0 && labels().indexOf("Download") < 0, JSON.stringify(labels()));
            root.app.sheet.hide();
            root.app.downloadMenu(root.app.streaming.downloadList[0]);
            compare(labels(), ["Stop Downloading"]);
            root.app.sheet.hide();

            // It becomes whole: told, and it plays from its file.
            root.app.lastNotification = "";
            list = [{ id: "jellyfin:a1", provider: "jellyfin", trackId: "a1", title: "One", artist: "Ana Ray", album: "Red Sky",
                      state: "done", progress: 1, path: fixture }];
            root.app.streaming.refreshDownloads();
            tryCompare(root.app, "lastNotification", "“One” is downloaded.");
            compare(root.app.streaming.downloadState(song), "done");
            // Tapped in the page, as a finger does (the row has a copy of
            // the download, not the list's object).
            tryVerify(function() { return dl.itemAtIndex(0) !== null && dl.itemAtIndex(0).modelData.state === "done"; }, 3000);
            mouseClick(dl.itemAtIndex(0), 40, dl.itemAtIndex(0).height / 2);
            tryVerify(function() { return root.app.player.current !== null && root.app.player.current.path === fixture; }, 5000);
            root.app.player.clearQueue();

            // The album: only what is not on the device yet.
            posts = [];
            root.app.albumMenu({ id: "al1", provider: "jellyfin", title: "Red Sky", artist: "Ana Ray", remote: true });
            tryVerify(function() { return labels().indexOf("Download All") >= 0; }, 3000);
            chooseInSheet("Download All");
            tryCompare(root.app.streaming, "downloading", 1);
            compare(posts.join(", "), "/provider/jellyfin/download a2");

            // Delete Download, from the song's menu.
            posts = [];
            root.app.songMenu(song, null);
            verify(labels().indexOf("Delete Download") >= 0, JSON.stringify(labels()));
            chooseInSheet("Delete Download");
            tryCompare(root.app.streaming.downloadList, "length", 1);
            compare(posts.join(", "), "/downloads/delete jellyfin:a1");
            compare(root.app.streaming.downloadState(song), "none");

            // A failed one: Try Again asks for it anew, Remove forgets it.
            list = [{ id: "jellyfin:a3", provider: "jellyfin", trackId: "a3", title: "Three", artist: "Ana Ray", album: "Red Sky",
                      state: "failed", error: "the download broke off" }];
            root.app.streaming.refreshDownloads();
            tryVerify(function() { return root.app.streaming.downloadState({ path: "jellyfin:a3", remote: true }) === "failed"; });
            root.app.downloadMenu(root.app.streaming.downloadList[0]);
            compare(labels(), ["Try Again", "Remove"]);
            posts = [];
            chooseInSheet("Try Again");
            tryVerify(function() { return posts.length === 1; });
            compare(posts[0], "/provider/jellyfin/download a3");

            list = [];
            root.app.streaming.refreshDownloads();
            tryCompare(root.app.streaming, "downloading", 0);
            root.app.pageStack.pop(null);
            lp.category = "home";
            settle();
        }

        // Every main screen at every size the app has to look right at:
        // a phone (480x800, and the small 320x480), the Q25's square
        // (720x720), a tablet both ways (1024x768, 768x1024).
        // An image without com.palm.mediapermissions, whose request never
        // gets an answer: the library gives up and says why, with Try
        // Again, rather than "Looking for your music..." for ever.
        function test_19_permission_service_missing() {
            var lib = root.app.library;
            var call = lib.permissionCall;
            lib.permissionCall = function() {};
            lib.permissionTimeout = 200;
            lib._askPermission();
            compare(lib.status, "loading");
            tryCompare(lib, "status", "error", 3000);
            verify(lib.errorText.indexOf("permission service") >= 0, lib.errorText);
            lib.permissionTimeout = 15000;
            lib.permissionCall = call;
            lib.load();
            tryCompare(lib, "status", "ready", 5000);
        }

        // Podcasts, against a fake music streaming service: the tab after
        // Radio with what was started, the new episodes and the podcasts; a
        // podcast's page and its next page of episodes; an episode plays from
        // where it was left and tells the service where it is and that it
        // ended; a video episode opens in Videos; Now Playing skips 15 s back
        // and 30 s on; a feed address typed in Find Podcasts opens its feed.
        function test_19b_podcasts() {
            var fixture = root.fixtures + "/Ana Ray/Red Sky/01 Red Song 1.mp3";
            var ep = function(id, extra) {
                var e = { id: "podcast:aaaaaaaaaaaa." + id, podcast: "aaaaaaaaaaaa", podcastTitle: "The Show", title: "Episode " + id,
                          published: Date.UTC(2026, 10, 3, 12), duration_ms: 3600000, url: "https://x.example/" + id + ".mp3",
                          type: "audio/mpeg", video: false, description: "About episode " + id, image: "",
                          position_ms: 0, played: false, "new": false, lastPlayed: 0, download: { state: "none", progress: 0 } };
                for (var k in extra)
                    e[k] = extra[k];
                return e;
            };
            var started = ep("2", { position_ms: 1500 });
            var fresh = ep("3", { "new": true });
            var video = ep("4", { video: true, type: "video/mp4", position_ms: 7000 });
            var states = [];
            var launched = null;
            var oldLaunch = root.app.launchApp;
            root.app.launchApp = function(id, params) { launched = { id: id, params: params }; };
            root.app.streaming.transport = function(method, url, body, done) {
                var path = url.replace(/^http:\/\/127\.0\.0\.1:8730/, "").replace(/\?.*$/, "");
                switch (method + " " + path) {
                case "GET /providers": return done(200, { providers: [] });
                case "GET /podcasts":
                    return done(200, { podcasts: [{ id: "aaaaaaaaaaaa", url: "https://x.example/feed", title: "The Show", author: "Someone",
                                                    description: "A show.", image: "", newCount: 1, episodeCount: 60, autoDownload: 0 }],
                                       refreshing: false, downloading: 0 });
                case "GET /podcasts/settings": return done(200, { refreshHours: 6, wifiOnly: true, autoDownload: 0, keepPlayedDays: 7, notify: true });
                case "GET /podcasts/new": return done(200, { episodes: [fresh] });
                case "GET /podcasts/inprogress": return done(200, { episodes: [started] });
                case "GET /podcasts/downloads": return done(200, { episodes: [] });
                case "GET /podcasts/episodes":
                    if (/[?&]offset=50(&|$)/.test(url))
                        return done(200, { episodes: [ep("9")], more: false, next: 0 });
                    return done(200, { podcast: {}, episodes: [fresh, started, video], more: true, next: 50 });
                case "POST /podcasts/resolve": return done(200, { url: "file://" + fixture, video: body.trackId === "aaaaaaaaaaaa.4" });
                case "POST /podcasts/state": states.push(body); return done(200, { episode: ep(body.id.split(".")[1], body) });
                case "POST /podcasts/preview":
                    return done(200, { podcast: { title: "Found", url: body.url, author: "Them" }, episodes: [ep("p1", { podcast: "", podcastTitle: "Found" })] });
                }
                done(404, { error: "no" });
            };
            root.app.streaming.refresh();
            root.app.podcasts.refresh();
            tryCompare(root.app.podcasts, "status", "ready");
            var ids = root.app.categories.map(function(c) { return c.id; });
            compare(ids.slice(0, 2), ["home", "podcasts"]);
            var lp = root.app.pageStack.get(0);
            lp.category = "podcasts";
            tryVerify(function() { return lp.currentView !== null && findByName(lp.currentView, "podcastsList") !== null; });
            var view = lp.currentView;
            tryVerify(function() { return view.rows.some(function(r) { return r.kind === "podcast"; }); });
            compare(view.rows.map(function(r) { return r.kind === "header" ? r.name : r.kind; }),
                    ["search", "CONTINUE LISTENING", "episode", "NEW EPISODES", "episode", "YOUR PODCASTS", "podcast",
                     "MORE", "refresh", "settings"]);
            screenshot("podcasts");
            // Home has the episode started too.
            lp.category = "home";
            tryVerify(function() { return lp.currentView !== null && lp.currentView.few !== undefined; });
            tryVerify(function() { return lp.currentView.rows.some(function(r) { return r.kind === "episode" && r.episode.id === started.id; }); });
            lp.category = "podcasts";
            // The podcast's page: its episodes, More episodes for the next page.
            root.app.openPodcast({ id: "aaaaaaaaaaaa" });
            settle();
            var page = root.app.pageStack.currentItem;
            compare(page.objectName, "podcastPage");
            tryCompare(page, "loading", false);
            verify(page.subscribed);
            compare(page.episodes.length, 3);
            compare(findByName(page, "podcastTitle").text, "The Show");
            verify(!findByName(page, "subscribeButton").visible);
            verify(findByName(page, "moreEpisodesRow").visible);
            screenshot("podcast");
            page.more();
            tryCompare(page, "loadingMore", false);
            compare(page.episodes.length, 4);
            verify(!findByName(page, "moreEpisodesRow").visible);
            // An episode plays from where it was left, and the audio ones
            // after it; the video one is left out of the queue.
            root.app.playEpisode(page.episodes, 0);
            compare(root.app.player.queue.items.length, 3);
            compare(root.app.player.current.path, fresh.id);
            compare(root.app.player.current.genre, "Podcast");
            root.app.player.clearQueue();
            root.app.playEpisode(page.episodes, 1);
            tryVerify(function() { return root.app.player.playing; }, 5000);
            compare(root.app.player.current.path, started.id);
            compare(root.app.player.resumeLookup(root.app.player.current), 1500);
            // Where it is goes to the service; once it ended, that it was played,
            // and no position after it.
            root.app.player.bookmark(root.app.player.current, 2500);
            compare(states[states.length - 1].id, started.id);
            compare(states[states.length - 1].position_ms, 2500);
            root.app.player.finished(root.app.player.current, 3000, true);
            compare(states[states.length - 1].played, true);
            var n = states.length;
            root.app.player.bookmark(root.app.player.current, 2990);
            compare(states.length, n);
            // Now Playing: back 15 s and on 30 s instead of shuffle and repeat.
            root.app.openNowPlaying();
            var np = findByName(root.app.contentItem, "nowPlaying");
            tryCompare(np, "y", 0, 3000);
            wait(300);
            verify(findByName(np, "skipBackButton").visible);
            verify(findByName(np, "skipForwardButton").visible);
            verify(!findByName(np, "shuffleButton").visible);
            verify(!findByName(np, "repeatButton").visible);
            screenshot("podcast-now-playing");
            // Paused: the 3 s fixture would end by itself meanwhile.
            root.app.player.pause();
            root.app.player.seek(2000);
            tryVerify(function() { return Math.abs(root.app.player.position - 2000) < 300; });
            findByName(np, "skipBackButton").clicked();
            tryVerify(function() { return root.app.player.position < 300; });
            wait(300);
            verify(root.app.player.position < 300);
            root.app.closeNowPlaying();
            root.app.player.pause();
            root.app.player.clearQueue();
            // A video episode: Videos, from where it was left.
            root.app.playEpisode(page.episodes, 2);
            tryVerify(function() { return launched !== null; });
            compare(launched.id, "org.webosports.app.videoplayer");
            compare(launched.params.stream.url, "file://" + fixture);
            compare(launched.params.stream.title, "Episode 4");
            compare(launched.params.position, 7000);
            compare(root.app.player.queue.items.length, 0);
            // The episode's page.
            root.app.openEpisode(fresh);
            settle();
            compare(root.app.pageStack.currentItem.objectName, "episodePage");
            compare(findByName(root.app.pageStack.currentItem, "episodeDescription").text, "About episode 3");
            compare(findByName(root.app.pageStack.currentItem, "episodePlayButton").text, "Play");
            screenshot("podcast-episode");
            root.app.pageStack.pop(null);
            // Find Podcasts: a feed's address opens that feed, to subscribe to.
            root.app.openPodcastSearch();
            settle();
            var search = root.app.pageStack.currentItem;
            search.text = "feeds.example.org/found.xml";
            compare(search.feedAddress, "https://feeds.example.org/found.xml");
            var results = findByName(search, "podcastResults");
            tryVerify(function() { return results.itemAtIndex(0) !== null; });
            compare(results.itemAtIndex(0).title, "Open this feed");
            results.itemAtIndex(0).clicked();
            settle();
            page = root.app.pageStack.currentItem;
            compare(page.objectName, "podcastPage");
            tryCompare(page, "loading", false);
            verify(!page.subscribed);
            verify(findByName(page, "subscribeButton").visible);
            compare(findByName(page, "podcastTitle").text, "Found");
            compare(page.episodes.length, 1);
            root.app.pageStack.pop(null);
            // The settings.
            root.app.openPodcastSettings();
            settle();
            compare(root.app.pageStack.currentItem.objectName, "podcastSettingsPage");
            screenshot("podcast-settings");
            root.app.pageStack.pop(null);
            root.app.launchApp = oldLaunch;
            root.app.streaming.transport = function(method, url, body, done) { done(404, null); };
            root.app.streaming.refresh();
            root.app.podcasts.refresh();
            tryCompare(root.app.podcasts, "status", "unavailable");
            lp.category = "albums";
        }

        // The dashboard swiped away: dismissed (main.qml pauses, which
        // stops Spotify in librespot); not before it has shown.
        function test_20_dashboard_dismissed() {
            var c = Qt.createComponent(Qt.resolvedUrl("../../qml/Dashboard.qml"));
            compare(c.status, Component.Ready, c.errorString());
            var dash = c.createObject(null, { player: root.app.player, theme: root.app.theme });
            verify(dash);
            var spy = Qt.createQmlObject('import QtTest; SignalSpy { signalName: "dismissed" }', test);
            spy.target = dash;
            verify(dash.visible);
            dash.visible = false;
            compare(spy.count, 1);
            dash.destroy();
            // As the shell does it on the device: a close request, the window
            // going without turning invisible. Once, also if it is hidden after.
            dash = c.createObject(null, { player: root.app.player, theme: root.app.theme });
            spy.clear();
            spy.target = dash;
            dash.windowCloseRequested(null);
            compare(spy.count, 1);
            dash.visible = false;
            compare(spy.count, 1);
            dash.destroy();
        }

        // The dashboard says which service the track plays from: its icon and
        // its name after the artist; a file on the device shows its artist.
        function test_20b_dashboard_shows_the_service() {
            var fake = Qt.createQmlObject('import QtQuick; QtObject { property var current: null; '
                                          + 'property bool playing: false; property bool hasNext: false }', test);
            var icon = Qt.resolvedUrl("../../qml/images/play.svg");
            var store = { provider: function(id) { return id === "spotify" ? { id: "spotify", name: "Spotify", icon: icon } : null; } };
            fake.current = { path: "spotify:track:63T7DJ1AFDD6Bn8VzG6JE8", title: "Paint It, Black",
                             artist: "The Rolling Stones", album: "Aftermath", provider: "spotify", remote: true };
            var c = Qt.createComponent(Qt.resolvedUrl("../../qml/Dashboard.qml"));
            compare(c.status, Component.Ready, c.errorString());
            var dash = c.createObject(null, { player: fake, theme: root.app.theme, streaming: store });
            verify(dash);
            compare(findByName(dash.contentItem, "dashboardSource").text, "The Rolling Stones \u00b7 Spotify");
            var img = findByName(dash.contentItem, "dashboardSourceIcon");
            verify(img.visible);
            compare(String(img.source), String(icon));
            // a file on the device: no service
            fake.current = { path: "/media/internal/music/a.mp3", title: "Deep 1-1", artist: "Blue Band", album: "Deep Water" };
            compare(findByName(dash.contentItem, "dashboardSource").text, "Blue Band");
            verify(!img.visible);
            dash.destroy();
            fake.destroy();
        }

        // The bar at the bottom says which service the track plays from, as
        // the dashboard does.
        function test_20c_bar_shows_the_service() {
            var fake = Qt.createQmlObject('import QtQuick; QtObject { property var current: null; '
                                          + 'property bool playing: false; property bool hasNext: false; '
                                          + 'property real position: 0; property real duration: 0 }', test);
            var icon = Qt.resolvedUrl("../../qml/images/play.svg");
            var store = { provider: function(id) { return id === "spotify" ? { id: "spotify", name: "Spotify", icon: icon } : null; } };
            fake.current = { path: "spotify:track:5", title: "Can You Feel It", artist: "The Jacksons",
                             album: "Triumph", provider: "spotify", remote: true };
            var c = Qt.createComponent(Qt.resolvedUrl("../../qml/components/MiniPlayer.qml"));
            compare(c.status, Component.Ready, c.errorString());
            var bar = c.createObject(root.app.contentItem, { player: fake, theme: root.app.theme, streaming: store,
                                                             width: 480, height: 60 });
            verify(bar);
            compare(findByName(bar, "miniSource").text, "The Jacksons \u00b7 Spotify");
            var img = findByName(bar, "miniSourceIcon");
            verify(img.visible);
            compare(String(img.source), String(icon));
            fake.current = { path: "/media/internal/music/a.mp3", title: "Deep 1-1", artist: "Blue Band", album: "Deep Water" };
            compare(findByName(bar, "miniSource").text, "Blue Band");
            verify(!img.visible);
            bar.destroy();
            fake.destroy();
        }

        // Closing the card on paused music, or swiping the dashboard, keeps
        // it away until the music plays or the card is back.
        function test_21_dashboard_stays_away() {
            root.app.player.pause();
            root.app.dashboardDismissed = false;
            // The card closed under a paused dashboard ends the app; with
            // nothing up it ends the usual way, or stays for the exhibition.
            var ended = 0;
            root.app.endApp = function() { ended++; };
            root.app.cardClosed(false);
            compare(ended, 0);
            verify(root.app.dashboardDismissed);
            root.app.dashboardDismissed = false;
            root.app.cardClosed(true);
            compare(ended, 1);
            verify(root.app.dashboardDismissed);
            root.app.player.playingChanged();
            verify(root.app.dashboardDismissed, "not playing: stays away");
            root.app.player.playTracks(root.app.library.lib.songs.slice(0, 1), 0, false);
            tryCompare(root.app.player, "playing", true, 5000);
            tryCompare(root.app, "dashboardDismissed", false, 1000);
            root.app.player.pause();
        }

        function test_99_all_sizes() {
            var sizes = [[480, 800], [320, 480], [720, 720], [1024, 768], [768, 1024]];
            var red = root.app.library.lib.albums.filter(function(a) { return a.title === "Red Sky"; })[0];
            var deep = root.app.library.lib.albums.filter(function(a) { return a.title === "Deep Water"; })[0];
            root.app.player.playTracks(red.tracks, 0, false);
            root.app.player.pause();
            sizes.forEach(function(sz) {
                root.app.width = sz[0];
                root.app.height = sz[1];
                init();
                settle();
                var lp = root.app.pageStack.get(0);
                ["albums", "artists", "songs", "playlists"].forEach(function(c) {
                    lp.category = c;
                    wait(150);
                    settle();
                    screenshot("lib-" + c);
                });
                lp.category = "albums";
                root.app.openAlbum(deep);
                settle();
                wait(200);
                screenshot("album");
                root.app.openArtist(root.app.library.artist("Ana Ray"));
                settle();
                wait(200);
                screenshot("artist");
                root.app.openQueue();
                settle();
                wait(200);
                screenshot("queue");
                root.app.songMenu(red.tracks[0], null);
                wait(250);
                screenshot("menu");
                root.app.sheet.hide();
                root.app.openNowPlaying();
                wait(300);
                screenshot("nowplaying");
                findChild(root.app.contentItem, "nowPlaying").showLyrics = true;
                wait(200);
                screenshot("lyrics");
                findChild(root.app.contentItem, "nowPlaying").showLyrics = false;
                root.app.closeNowPlaying();
                root.app.openPreferences();
                settle();
                wait(200);
                screenshot("preferences");
            });
            root.app.width = 480;
            root.app.height = 800;
        }

        function initTestCase() {
            bus.call("luna://com.palm.db/put", JSON.stringify({ objects: root.records() }), function() {}, function() {});
            var c = Qt.createComponent(Qt.resolvedUrl("../../qml/main.qml"));
            if (c.status === Component.Error)
                fail(c.errorString());
            root.app = c.createObject(null, { width: 480, height: 800, internalStorage: root.fixtures });
            verify(root.app, c.errorString());
            // Never LRCLIB itself: songs without lyrics find none.
            root.app.lyricsLookup.transport = function(url, done) { done(200, []); };
            // Nor Wikidata, Wikipedia or Deezer: nobody is known.
            root.app.artistLookup.transport = function(url, done) { done(200, {}); };
            tryCompare(root.app.library, "status", "ready", 5000);
            // TagReader fills in the lengths the indexer leaves at 0.
            tryVerify(function() { return !root.app.library.enriching; }, 10000);
            tryVerify(function() {
                var s = root.app.library.song(root.fixtures + "/Ana Ray/Red Sky/01 Red Song 1.mp3");
                return s && s.duration > 2000;
            }, 5000);
        }

        function cleanupTestCase() {
            if (root.app) {
                root.app.player.clearQueue();
                root.app.destroy();
            }
        }

        function init() {
            root.app.goBack();
            root.app.closeNowPlaying();
            root.app.sheet.hide();
            while (root.app.pageStack.depth > 1)
                root.app.pageStack.pop(null);
            wait(50);
        }

        // Until a pushed page has slid in, StackView takes no touches.
        function settle() {
            tryCompare(root.app.pageStack, "busy", false, 3000);
        }

        function findByName(item, name) {
            return findChild(item, name);
        }

        function test_01_library_built() {
            // The app opens on Home.
            compare(root.app.pageStack.get(0).category, "home");
            var lib = root.app.library.lib;
            compare(lib.songs.length, 10);
            compare(lib.albums.length, 3);
            verify(!lib.byPath[root.fixtures + "/Gone/Lost Album/01 Gone.mp3"]);
            verify(!root.app.library.artist("Lost Artist"));
            var titles = lib.albums.map(function(a) { return a.title + "/" + a.artist; }).sort();
            compare(titles, ["Deep Water/Blue Band", "Red Sky/Ana Ray", "Summer Mix/Various Artists"]);
            var red = lib.byPath[root.fixtures + "/Ana Ray/Red Sky/01 Red Song 1.mp3"];
            compare(red.year, 2019);
            fuzzyCompare(red.trackGain, -1.5, 0.01);
            fuzzyCompare(red.albumGain, -2.0, 0.01);
            screenshot("albums");
        }

        function test_02_covers() {
            var red = createTemporaryObject(coverProbe, root, {
                source: "image://musicart/" + encodeURIComponent("Red Sky") + "/"
                        + encodeURIComponent(root.fixtures + "/Ana Ray/Red Sky/02 Red Song 2.mp3") });
            var blue = createTemporaryObject(coverProbe, root, {
                source: "image://musicart/" + encodeURIComponent("Deep Water") + "/"
                        + encodeURIComponent(root.fixtures + "/Blue Band/Deep Water/CD2/01 Deep 2-1.flac") });
            var none = createTemporaryObject(coverProbe, root, {
                source: "image://musicart/" + encodeURIComponent("Summer Mix") + "/"
                        + encodeURIComponent(root.fixtures + "/Various/Summer Mix/02 Cool Cats - Sun.ogg") });
            tryCompare(red, "status", Image.Ready, 5000);
            tryCompare(blue, "status", Image.Ready, 5000);
            tryCompare(none, "status", Image.Ready, 5000);
            // Embedded (MP3), the folder.jpg one folder up from CD2 (FLAC), none.
            compare(red.implicitWidth, 96);
            compare(blue.implicitWidth, 96);
            compare(none.implicitWidth, 1);
        }

        function test_03_categories() {
            var page = root.app.pageStack.get(0);
            ["artists", "songs", "genres", "playlists", "folders", "albums"].forEach(function(c) {
                page.category = c;
                wait(100);
                verify(page.currentView, c);
                screenshot("category-" + c);
            });
            page.category = "artists";
            tryVerify(function() { return findByName(page, "artistsList") && findByName(page, "artistsList").count === 5; });
            page.category = "songs";
            tryVerify(function() { return findByName(page, "songsList") && findByName(page, "songsList").count === 10; });
            page.category = "genres";
            tryVerify(function() { return findByName(page, "genresList") && findByName(page, "genresList").count === 3; });
            page.category = "albums";
        }

        function test_04_album_page_and_play() {
            var deep = root.app.library.lib.albums.filter(function(a) { return a.title === "Deep Water"; })[0];
            root.app.openAlbum(deep);
            settle();
            var page = root.app.pageStack.currentItem;
            compare(page.objectName, "albumPage");
            // Two discs: a heading before each.
            compare(page.rows.length, 6);
            compare(page.rows[0].disc, 1);
            compare(page.rows[3].disc, 2);
            screenshot("album");
            var play = findByName(page, "playButton");
            verify(play);
            mouseClick(play);
            compare(root.app.player.current.title, "Deep 1-1");
            compare(root.app.player.count, 4);
            tryVerify(function() { return root.app.player.playing; }, 5000);
            root.app.player.next();
            compare(root.app.player.current.title, "Deep 1-2");
            root.app.player.previous();
            compare(root.app.player.current.title, "Deep 1-1");
            verify(root.app.findChild ? true : true);
            var mini = findByName(root.app.contentItem, "miniPlayer");
            verify(mini.visible);
            // The bar's previous, play/pause and next.
            mouseClick(findByName(mini, "miniNext"));
            compare(root.app.player.current.title, "Deep 1-2");
            mouseClick(findByName(mini, "miniPrevious"));
            compare(root.app.player.current.title, "Deep 1-1");
            tryVerify(function() { return root.app.player.playing; }, 5000);
            mouseClick(findByName(mini, "miniPlayPause"));
            verify(!root.app.player.playing);
            mouseClick(findByName(mini, "miniPlayPause"));
            verify(root.app.player.playing);
            screenshot("mini-player");
        }

        function test_05_now_playing() {
            root.app.player.playTracks(root.app.library.lib.albums.filter(function(a) { return a.title === "Red Sky"; })[0].tracks, 0, false);
            root.app.openNowPlaying();
            var np = findByName(root.app.contentItem, "nowPlaying");
            verify(np && np.visible);
            compare(findByName(np, "nowPlayingTitle").text, "Red Song 1");
            tryVerify(function() { return root.app.player.duration > 2000; }, 5000);
            // Album gain: an album playing in order.
            fuzzyCompare(root.app.player.active.gainFactor, Math.pow(10, -2 / 20), 0.001);
            // The other levelling modes, from the next track on.
            root.app.prefs.replayGain = "track";
            root.app.player.jumpTo(0);
            fuzzyCompare(root.app.player.active.gainFactor, Math.pow(10, -1.5 / 20), 0.001);
            root.app.prefs.replayGain = "off";
            root.app.player.jumpTo(0);
            compare(root.app.player.active.gainFactor, 1);
            root.app.prefs.replayGain = "album";
            root.app.player.setShuffle(true);
            root.app.player.jumpTo(root.app.player.currentPos);
            fuzzyCompare(root.app.player.active.gainFactor, Math.pow(10, -2 / 20), 0.001);
            root.app.player.setShuffle(false);
            root.app.prefs.replayGain = "auto";
            root.app.player.jumpTo(0);
            screenshot("now-playing");
            // A near-square screen (the Q25): cover and track side by side,
            // the buttons along the bottom at their full size, previous and
            // next as large as shuffle and repeat. Title and artist scroll
            // rather than elide (MarqueeText, tested in luneos-components).
            root.app.width = 720;
            root.app.height = 672;
            settle();
            tryVerify(function() { return np.width === 720 && np.height === 672; }, 2000, "Now Playing at " + np.width + "x" + np.height);
            verify(np.square);
            var band = findByName(np, "previousButton").parent.parent;
            compare(band.width, np.width);
            var cover = findByName(np, "nowPlayingCover");
            var title = findByName(np, "nowPlayingTitle");
            verify(title.mapToItem(np, 0, 0).x >= cover.mapToItem(np, 0, 0).x + cover.width, "the track beside the cover");
            verify(band.y >= cover.mapToItem(np, 0, cover.height).y, "the buttons under the cover");
            compare(findByName(np, "previousButton").width, findByName(np, "shuffleButton").width);
            verify(findByName(np, "previousButton").width >= 54, "full-size buttons");
            verify(findByName(np, "previousButton").iconSize >= findByName(np, "shuffleButton").iconSize);
            compare(findByName(np, "nextButton").width, findByName(np, "previousButton").width);
            verify(title.overflow !== undefined && findByName(np, "nowPlayingArtist").overflow !== undefined);
            compare(title.overflow, 0);
            screenshot("now-playing-square");
            root.app.width = 480;
            root.app.height = 800;
            settle();
            tryVerify(function() { return !np.square && np.height === 800; }, 2000);
            waitForRendering(np);
            np.showLyrics = true;
            tryVerify(function() { return np.lyricsText.indexOf("Chorus line") >= 0; });
            // The song's own lyrics: no credit.
            verify(!findByName(np, "lyricsCredit").visible);
            screenshot("lyrics");
            np.showLyrics = false;
            mouseClick(findByName(np, "shuffleButton"));
            verify(root.app.player.shuffle);
            mouseClick(findByName(np, "repeatButton"));
            compare(root.app.player.repeat, "all");
            mouseClick(findByName(np, "repeatButton"));
            compare(root.app.player.repeat, "one");
            mouseClick(findByName(np, "repeatButton"));
            compare(root.app.player.repeat, "off");
            mouseClick(findByName(np, "shuffleButton"));
            verify(!root.app.player.shuffle);
            compare(root.app.player.current.title, "Red Song 1");
            // Favourite from the heart.
            mouseClick(findByName(np, "favoriteButton"));
            verify(root.app.stats.isFavorite(root.app.player.current.path));
            mouseClick(findByName(np, "favoriteButton"));
            verify(!root.app.stats.isFavorite(root.app.player.current.path));
            // Tap regions on the cover: right edge = next, middle = pause.
            var cover = findByName(np, "nowPlayingCover");
            mouseClick(cover, cover.width * 0.9, cover.height / 2);
            compare(root.app.player.current.title, "Red Song 2");
            mouseClick(cover, cover.width * 0.1, cover.height / 2);
            compare(root.app.player.current.title, "Red Song 1");
            root.app.closeNowPlaying();
            verify(!np.visible);
        }

        function test_06_song_menu_and_queue() {
            root.app.player.playTracks(root.app.library.lib.songs.slice(0, 3), 0, false);
            var song = root.app.library.lib.songs[5];
            root.app.songMenu(song, null);
            verify(root.app.sheet.shown);
            var labels = root.app.sheet.choices.map(function(c) { return c.label; });
            compare(labels.slice(0, 3), ["Play Next", "Add to Queue", "Add to Playlist…"]);
            screenshot("song-menu");
            root.app.sheet.choose(0);
            verify(!root.app.sheet.shown);
            compare(root.app.player.queue.items[1].path, song.path);
            root.app.openQueue();
            settle();
            var page = root.app.pageStack.currentItem;
            var list = findByName(page, "queueList");
            tryCompare(list, "count", 4);
            screenshot("queue");
            root.app.player.moveItem(1, 3);
            compare(root.app.player.queue.items[3].path, song.path);
            root.app.player.removeItem(3);
            compare(root.app.player.count, 3);
            root.app.player.clearUpcoming();
            compare(root.app.player.count, 1);

            // A long queue on a small phone: the summary stays whole, the
            // buttons take their short labels (and the summary its own line
            // when even those do not leave room).
            root.app.width = 320;
            tryCompare(page, "width", 320);
            var many = [];
            for (var i = 0; i < 30; i++)
                many = many.concat(root.app.library.lib.songs);
            root.app.player.playTracks(many, 0, false);
            root.app.player.pause();
            var summary = findByName(page, "queueSummary");
            var save = findByName(page, "saveQueue");
            tryVerify(function() { return summary.text.indexOf("300 songs") === 0; });
            verify(!summary.truncated, summary.text);
            // Either beside the buttons or above them, never under them.
            var end = summary.mapToItem(page, summary.contentWidth, summary.height);
            var btn = save.mapToItem(page, 0, 0);
            verify(end.x <= btn.x || end.y <= btn.y, "the summary runs under the buttons");
            compare(save.text, "Save");
            // Wide enough again: one row, full labels.
            root.app.width = 1024;
            tryCompare(save, "text", "Save as Playlist");
            verify(summary.mapToItem(page, summary.contentWidth, 0).x <= save.mapToItem(page, 0, 0).x);
            root.app.player.clearQueue();
            root.app.width = 480;
        }

        function test_07_playlists() {
            var created = null;
            var paths = root.app.library.lib.songs.slice(0, 3).map(function(s) { return s.path; });
            root.app.playlists.create("Road Trip", paths, function(p) { created = p; });
            tryVerify(function() { return created !== null; });
            verify(created._id);
            compare(root.app.playlists.uniqueName("Road Trip"), "Road Trip 2");
            root.app.openPlaylist(created._id);
            settle();
            var page = root.app.pageStack.currentItem;
            compare(page.objectName, "playlistPage");
            compare(page.songs.length, 3);
            verify(page.canEdit);
            screenshot("playlist");
            page.moveRequested(0, 2);
            compare(root.app.playlists.byId(created._id).tracks[2], paths[0]);
            compare(page.songs[2].path, paths[0]);
            page.removeRequested(0);
            compare(page.songs.length, 2);
            root.app.playlists.rename(created._id, "Weekend");
            compare(page.title, "Weekend");
            // Smart lists see the favourite.
            root.app.stats.setFavorite(paths[1], true);
            compare(root.app.smartTracks("favorites").length, 1);
            root.app.openSmartPlaylist("favorites");
            settle();
            compare(root.app.pageStack.currentItem.songs.length, 1);
            root.app.pageStack.pop(null);
            root.app.pageStack.get(0).category = "playlists";
            wait(100);
            screenshot("playlists");
            root.app.pageStack.get(0).category = "albums";
        }

        // The dialog a button of luneos-components' PromptDialog or
        // ConfirmDialog is in, and that button tapped.
        function dialogOf(button) {
            var it = findByName(root.app.contentItem, button);
            while (it && it.acceptText === undefined)
                it = it.parent;
            return it;
        }
        function tapButton(name) {
            var b = findByName(root.app.contentItem, name);
            verify(b && b.visible, name + " shown");
            mouseClick(b);
            wait(20);
        }
        function chooseInSheet(label) {
            var labels = root.app.sheet.choices.map(function(c) { return c.label; });
            var i = labels.indexOf(label);
            verify(i >= 0, "no choice " + label + " in " + JSON.stringify(labels));
            root.app.sheet.choose(i);
        }

        // Rename, Delete and New Playlist, through their dialogs.
        function test_07_playlist_dialogs() {
            var created = null;
            var paths = root.app.library.lib.songs.slice(0, 2).map(function(s) { return s.path; });
            root.app.playlists.create("Road Mix", paths, function(p) { created = p; });
            tryVerify(function() { return created !== null; });
            var id = created._id;
            var prompt = dialogOf("promptAcceptButton");
            var confirm = dialogOf("confirmAcceptButton");
            verify(prompt && confirm);

            root.app.newPlaylist([]);
            verify(prompt.opened);
            compare(prompt.title, "New Playlist");
            compare(prompt.text, "Playlist");
            screenshot("playlist-new");
            // With the on-screen keyboard up (the lower 45% of a phone's
            // screen), the field and both buttons stay above it.
            var kb = Math.round(root.app.contentItem.height * 0.45);
            prompt.keyboardHeightForTest = kb;
            wait(20);
            var kbTop = root.app.contentItem.height - kb;
            ["promptField", "promptAcceptButton", "promptRejectButton"].forEach(function(name) {
                var it = findByName(root.app.contentItem, name);
                var bottom = it.mapToItem(root.app.contentItem, 0, it.height).y;
                verify(bottom <= kbTop, name + " ends at " + bottom + ", the keyboard starts at " + kbTop);
            });
            screenshot("playlist-new-keyboard");
            prompt.keyboardHeightForTest = -1;
            tapButton("promptRejectButton");
            verify(!prompt.opened);

            root.app.playlistMenu(id);
            chooseInSheet("Rename…");
            verify(prompt.opened);
            compare(prompt.title, "Rename Playlist");
            compare(prompt.text, "Road Mix");
            screenshot("playlist-rename");
            // An empty name is not taken: the dialog stays.
            prompt.text = "   ";
            tapButton("promptAcceptButton");
            verify(prompt.opened, "an empty name is not taken");
            compare(root.app.playlists.byId(id).name, "Road Mix");
            prompt.text = "Night Mix";
            tapButton("promptAcceptButton");
            verify(!prompt.opened);
            compare(root.app.playlists.byId(id).name, "Night Mix");

            // Cancelled: nothing renamed.
            root.app.playlistMenu(id);
            chooseInSheet("Rename…");
            prompt.text = "Other";
            tapButton("promptRejectButton");
            verify(!prompt.opened);
            compare(root.app.playlists.byId(id).name, "Night Mix");
            // The next question starts afresh, not with what was typed.
            root.app.newPlaylist([]);
            compare(prompt.text, "Playlist");
            tapButton("promptRejectButton");

            root.app.playlistMenu(id);
            chooseInSheet("Delete");
            verify(confirm.opened);
            compare(confirm.title, "Delete “Night Mix”?");
            compare(confirm.message, "The songs stay in your library.");
            compare(confirm.acceptText, "Delete");
            verify(confirm.destructive);
            screenshot("playlist-delete");
            tapButton("confirmRejectButton");
            verify(!confirm.opened);
            verify(root.app.playlists.byId(id), "kept when cancelled");
            root.app.playlistMenu(id);
            chooseInSheet("Delete");
            tapButton("confirmAcceptButton");
            verify(!confirm.opened);
            tryVerify(function() { return !root.app.playlists.byId(id); });
        }

        function test_08_playlist_files() {
            root.app.openPlaylistFile(root.fixtures + "/mix.m3u");
            settle();
            var page = root.app.pageStack.currentItem;
            // The stream is skipped; the relative and the Windows paths are found.
            compare(page.songs.map(function(s) { return s.title; }), ["Red Song 2", "Deep 1-1"]);
        }

        function test_09_search() {
            root.app.openSearch();
            settle();
            var page = root.app.pageStack.currentItem;
            compare(page.objectName, "searchPage");
            page.text = "sun";
            tryVerify(function() { return page.result.songs.length === 3; });
            screenshot("search");
            // A song tapped: it plays, and the keyboard goes with the field's focus.
            var field = findByName(page, "searchField");
            field.forceActiveFocus(); // as on opening, also when the test window is not active
            verify(field.focus);
            var list = findByName(page, "searchResults");
            var at = -1;
            for (var i = 0; i < page.rows.length && at < 0; i++)
                if (page.rows[i].song)
                    at = i;
            verify(at >= 0);
            list.positionViewAtIndex(at, ListView.Contain);
            waitForRendering(list);
            mouseClick(list.itemAtIndex(at).item);
            verify(!field.focus);
            compare(root.app.player.current.path, page.rows[at].song.path);
            root.app.player.pause();
            field.forceActiveFocus();
            page.text = "blue";
            compare(page.result.artists[0].name, "Blue Band");
            // Just Type's Search Music action.
            root.app.pageStack.pop(null);
            root.app.launchParams = JSON.stringify({ search: "red" });
            settle();
            compare(root.app.pageStack.currentItem.objectName, "searchPage");
            compare(root.app.pageStack.currentItem.text, "red");
            compare(root.app.pageStack.currentItem.result.songs.length, 3);
        }

        function test_10_folders() {
            var lp = root.app.pageStack.get(0);
            lp.category = "folders";
            wait(100);
            var view = lp.currentView;
            verify(view.entries.length >= 1);
            view.enter(root.fixtures + "/Ana Ray/Red Sky");
            compare(view.audioEntries.length, 3);
            screenshot("folder");
            verify(root.app.goBack());
            compare(view.path, "");
            lp.category = "albums";
        }

        function test_11_open_target() {
            root.app.openTarget("file://" + encodeURI(root.fixtures + "/Various/Summer Mix/02 Cool Cats - Sun.ogg"));
            compare(root.app.player.current.title, "Sun 2");
            compare(root.app.player.count, 3);
            root.app.closeNowPlaying();
            root.app.openTarget("/no/such/file.mp3");
            compare(root.app.lastNotification, "Cannot find file.mp3.");
        }

        // A web stream handed to the app (Atlas, Files, Email: Music is the
        // system default for audio) plays through Internet Radio, which
        // resolves it - a station's .pls or .m3u to its stream.
        function test_11_open_web_stream() {
            var resolved = [];
            root.app.streaming.transport = function(method, url, body, done) {
                var path = url.replace(root.app.streaming.baseUrl, "");
                if (path === "/provider/radio/resolve") {
                    resolved.push(body.trackId);
                    return done(200, { url: "http://icecast.example/radio1-bb-mp3" });
                }
                done(404, { error: "no" });
            };
            root.app.openTarget("http://icecast.example/radio1-bb-mp3");
            compare(root.app.player.current.path, "radio:u.aHR0cDovL2ljZWNhc3QuZXhhbXBsZS9yYWRpbzEtYmItbXAz");
            compare(root.app.player.current.title, "radio1-bb-mp3");
            compare(root.app.player.current.album, "Internet Radio");
            compare(root.app.player.current.duration, 0);
            tryVerify(function() { return resolved.length > 0; }, 3000);
            compare(resolved[0], "u.aHR0cDovL2ljZWNhc3QuZXhhbXBsZS9yYWRpbzEtYmItbXAz");
            root.app.closeNowPlaying();
            root.app.openTarget("https://s.example/live.pls", { title: "My Station" });
            compare(root.app.player.current.title, "My Station");
            compare(root.app.player.count, 1);
            root.app.player.clearQueue();
            root.app.closeNowPlaying();
        }

        function test_12_launch_actions_and_exhibition() {
            root.app.player.playTracks(root.app.library.lib.songs.slice(0, 2), 0, false);
            root.app.launchParams = JSON.stringify({ action: "next" });
            compare(root.app.player.current.path, root.app.library.lib.songs[1].path);
            root.app.launchParams = JSON.stringify({ windowType: "dockModeWindow", dockMode: true });
            verify(root.app.exhibitionWanted);
            wait(200);
        }

        function test_13_preferences_and_info() {
            root.app.openPreferences();
            settle();
            compare(root.app.pageStack.currentItem.objectName, "preferencesPage");
            screenshot("preferences");
            root.app.pageStack.pop();
            root.app.openSongInfo(root.app.library.lib.byPath[root.fixtures + "/Ana Ray/Red Sky/01 Red Song 1.mp3"]);
            settle();
            var info = root.app.pageStack.currentItem;
            compare(info.tags.year, 2019);
            verify(info.tags.lyrics.indexOf("First line") >= 0);
            screenshot("song-info");
        }

        function test_14_play_counts() {
            root.app.player.clearQueue();
            var track = { path: "/test/not-playing.mp3", duration: 3000 };
            var before = root.app.stats.get(track.path) ? root.app.stats.get(track.path).playCount : 0;
            var skipsBefore = root.app.stats.get(track.path) ? root.app.stats.get(track.path).skipCount : 0;
            // Half of a 3 s track is not enough: under 30 s never counts.
            root.app.stats.trackFinished(track, 3000, true);
            compare(root.app.stats.get(track.path) ? root.app.stats.get(track.path).playCount : 0, before);
            var longTrack = { path: track.path, duration: 600000 };
            root.app.stats.trackFinished(longTrack, 240000, false);
            compare(root.app.stats.get(track.path).playCount, before + 1);
            root.app.stats.trackFinished(longTrack, 100000, false);
            compare(root.app.stats.get(track.path).playCount, before + 1);
            compare(root.app.stats.get(track.path).skipCount, skipsBefore + 1);
        }

        function test_15_sleep_timer_and_speed() {
            root.app.player.playTracks(root.app.library.lib.songs.slice(0, 2), 0, false);
            root.app.chooseSleepTimer();
            verify(root.app.sheet.shown);
            root.app.sheet.choose(0);
            verify(root.app.sleepTimer.running);
            compare(root.app.sleepTimer.remainingText, "15 min");
            root.app.sleepTimer.cancel();
            verify(!root.app.sleepTimer.running);
            root.app.chooseSpeed();
            root.app.sheet.choose(4);
            compare(root.app.player.rate, 1.5);
            root.app.player.rate = 1;
        }

        function test_16_queue_saved() {
            root.app.player.playTracks(root.app.library.lib.songs.slice(2, 6), 1, false);
            root.app.saveQueue();
            var c = Qt.createComponent(Qt.resolvedUrl("../../qml/main.qml"));
            var second = c.createObject(null, { width: 480, height: 800 });
            verify(second);
            compare(second.player.count, 4);
            compare(second.player.current.path, root.app.library.lib.songs[3].path);
            // Restoring never starts the music.
            verify(!second.player.playing);
            second.destroy();
        }

        function test_17_tablet_layout() {
            root.app.width = 1024;
            root.app.height = 768;
            wait(200);
            verify(root.app.wide);
            root.app.pageStack.get(0).category = "albums";
            screenshot("tablet-albums");
            root.app.openNowPlaying();
            wait(300);
            screenshot("tablet-now-playing");
            root.app.closeNowPlaying();
            root.app.width = 720;
            root.app.height = 720;
            wait(200);
            screenshot("square-albums");

            // An album in the Q25's card (720x545 at its grid unit, under
            // the narrow width - 430x325 at the desktop one): the cover
            // beside the text, Play on screen without scrolling; on the
            // phone the cover above.
            var deep = root.app.library.lib.albums.filter(function(a) { return a.title === "Deep Water"; })[0];
            root.app.width = 430;
            root.app.height = 325;
            root.app.openAlbum(deep);
            settle();
            var page = root.app.pageStack.currentItem;
            var header = findByName(page, "collectionHeader");
            tryVerify(function() { return !header.narrow; });
            var play = findByName(header, "playButton");
            verify(play.mapToItem(page, 0, play.height).y <= page.height, "Play is below the fold");
            var shuffle = findByName(header, "shuffleButton");
            verify(shuffle.mapToItem(page, shuffle.width, 0).x <= page.width - root.app.theme.margin + 0.5,
                   "Shuffle runs off the edge");
            screenshot("q25-album");
            root.app.width = 480;
            root.app.height = 800;
            tryVerify(function() { return header.narrow; });
            init();
        }
    }
}
