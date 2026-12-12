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

import LunaNext.Common 0.1

import "../components"
import "../js/Streaming.js" as Streaming

/*
 * The songs kept from the streaming services that let their music be
 * downloaded (the user's own servers, the Internet Archive, Jamendo), as
 * the music streaming service has them now: those on their way first, with
 * how far they are, then the ones on the device. A downloaded song is a
 * file in the device's music, so it is in the library too; here it plays
 * from that file.
 */
Item {
    id: page

    property string title: "Downloads"
    readonly property var store: appWindow.streaming
    readonly property var theme: appWindow.theme
    readonly property var downloads: store.downloadList

    // The downloaded ones as tracks, and where the tapped one is in them.
    function play(d) {
        var done = downloads.filter(function(x) { return x.state === "done" && x.path; });
        // By its id: the row's modelData is a copy, not the list's object
        // (on a Q25 the tap did nothing).
        var at = -1;
        for (var i = 0; i < done.length && at < 0; i++) {
            if (done[i].id === d.id)
                at = i;
        }
        if (at < 0)
            return;
        appWindow.player.playTracks(appWindow.library.tracksFor(done.map(function(x) { return x.path; })), at, false);
    }

    ListView {
        id: list
        objectName: "downloadsPageList"
        anchors.fill: parent
        clip: true
        model: page.downloads
        delegate: ListRow {
            required property var modelData
            theme: page.theme
            title: modelData.title || "Unknown Title"
            subtitle: Streaming.downloadLine(modelData)
            artPath: modelData.state === "done" ? modelData.path || "" : ""
            artAlbum: modelData.album || ""
            icon: "download"
            showMenu: true
            onClicked: {
                if (modelData.state === "done")
                    page.play(modelData);
                else
                    appWindow.downloadMenu(modelData);
            }
            onMenuRequested: appWindow.downloadMenu(modelData)
        }
        footer: Item { width: 1; height: Units.gu(2) }
    }

    StatusPanel {
        anchors.fill: parent
        theme: page.theme
        visible: page.downloads.length === 0
        icon: "download"
        title: "No downloads"
        text: "Songs from your own servers, the Internet Archive and Jamendo can be kept on this device: choose Download in a song's or an album's menu. They play without a connection, from the library too."
    }
}
