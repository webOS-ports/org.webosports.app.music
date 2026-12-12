# Music tests

## QML (`qml/`), on the build host

    tests/run-qml-tests.sh <host build dir> [luneos-components]

The host build is this project built for the host (`cmake -S . -B <dir>
-DBUILD_TESTING=ON`, TagLib from a sysroot works: see below); its plugin
is the real one. luneos-components needs its desktop build, ActionSheet
and FastScroller, ConfirmDialog and PromptDialog with ask(), MarqueeText,
and the
desktop stand-in Db8Model with status, the error properties and the
writing calls.

- `tst_queue.qml`: `qml/js/Queue.js` - order, shuffle and unshuffle (with
  changes made meanwhile), repeat, play next, move, remove, save/restore.
- `tst_library.qml`: `qml/js/Library.js` and `Lyrics.js`, `Art.js` - the
  indexer's records, compilations, disc folders, album artists, system
  sounds and the indexer's "Unknown ..." stand-ins left out, sorting,
  search, the automatic playlists, formatting, LRC parsing.
- `tst_fmradio.qml`: FM - `qml/js/FmRadio.js` (paths, the band and its
  steps, the service's status with what a missing field means, signal bars,
  the station list, RDS name and RadioText, names kept per frequency),
  `FmRadio.qml` against a fake service (the status
  subscription, each request and its answer, a refusal, no answer, the
  service going and asked again) and `FmEngine.qml` (play is the radio on
  at the station, pause and unload off, another station tunes only while
  playing, a late answer to an older play dropped, switched off elsewhere).
- `tst_ui.qml`: the app itself against `fixtures/music` as the indexer would
  have stored it: Home (what was left playing, the last played, favourite
  stations and songs, playlists), the Radio tab (search, favourite stations,
  station lists; none of it under Playlists; FM against a fake
  `org.webosports.service.fmradio`: the tab without the radio account, the
  tuner, a station played, seek, a step, off, RDS (the track named, the
  name kept and not given to the next station, RadioText while the radio is
  there, Rename and Use in the station menu, Remove from List), a scan, the
  service going), library, covers (embedded, folder.jpg above a disc folder,
  none), every category, album page and playback, Now Playing (ReplayGain in
  every mode, lyrics, shuffle/repeat, favourite, cover tap regions, the
  near-square layout with the buttons along the bottom), menus,
  queue, playlists (Rename, Delete and New Playlist through their
  dialogs' buttons), playlist files, search, folders, opening a file, launch
  actions and exhibition, preferences, song info, play counts, sleep timer
  and speed, the saved queue, and screenshots of every screen at 480x800,
  320x480, 720x720, 1024x768 and 768x1024 in `build/test-output/test-screens`.

- `tst_mediasession.qml`: `qml/js/MediaSession.js` and MediaSession.qml
  against a fake com.webos.service.mediacontroller and a fake player:
  registering once, what is told to the service and when (play status,
  metadata, activating when playing starts), each key event's action -
  play and pause never a toggle - and a refusal or the service going
  retried, the session ended with the app.
- `tst_streaming.qml`: `qml/js/Streaming.js` (paths, track objects, which
  services count as signed in, what a playlist keeps, the queue keeping
  them), what listAccounts answered and the icon each service takes from
  its account, favourite streamed tracks kept (also across a restart), how
  a service playlist counts (stations for radio), StreamingStore against a
  fake music streaming service (no daemon,
  providers, search, errors, resolve; downloads - only for a service that
  lets its music be kept, what each is asked with, the list by id, one
  signal when a download becomes whole, stop and delete), Player resolving streamed tracks (to
  the fixture files), skipping one that does not resolve, and handing
  Spotify to SpotifyEngine and back, and SpotifyEngine's Connect calls and
  end-of-track guess (stopped near the end is an end, paused mid-track is
  not), and how far it trusts the daemon's lagging play state: a reply to a
  poll sent before the last command is dropped, and a different play state
  needs two reports in a row - so a stray report neither undoes a pause nor
  activates the media session again. A play while a load is on its way
  sends no second load, and a refused load can be asked for again
  (`test_a_play_while_the_load_is_on_its_way_sends_no_second_load`,
  `test_a_refused_load_can_be_sent_again`), and a track the daemon reports
  an error for (no key from Spotify) fails once, an error about another
  track is not its own (`test_a_track_without_a_key_fails`,
  `test_an_error_about_another_track_is_not_ours`); mutation-checked
  2026-11-25.
  A web address handed to the app (`{target: "http://..."}`) becomes a
  stream of the Internet Radio service (`radio:u.<base64url>`), titled
  after its last path part or its host (`test_web_stream_path`,
  `test_web_stream_title`, `tst_ui` `test_11_open_web_stream`); mutation-
  checked 2026-11-04, 13 of 13 caught.
  A Jellyfin, Emby or Plex server signed in in Videos counts as signed in
  here (`test_signed_in_through_videos`), only those three and only through
  their own kind of account; mutation-checked 2026-11-04.
- `tst_podcasts.qml`: `qml/js/Podcasts.js` (an episode as a track, the
  line under it - date, time left, played, download - podcasts' and the
  downloads' lines, a feed address in what was typed, the settings' labels
  and the import's summary) and PodcastStore against a fake music
  streaming service: unavailable without it, its lists, where each episode
  was left (known at once when it changes), asking again while it
  refreshes or downloads and not after, and every call's route and body.
- `tst_ui.qml` `test_19b_podcasts`: the Podcasts tab and its rows, Home's
  Continue Listening, a podcast's page and its next page, an episode
  playing from where it was left with the audio ones after it, its position
  and its end told to the service (and no position after the end), 15 s
  back and 30 s on in Now Playing, a video episode opened in Videos, an
  episode's page, a feed address in Find Podcasts opening that feed to
  subscribe, and the settings page; mutation-checked 2026-11-05, 4 of 4
  caught.
- `tst_resume.qml`: Player playing on after the sound server went away,
  which the app sees only as the engine going to Stopped (here stopped
  behind Player's back): again from where it was, later and later, five
  tries and then paused there; a pause, another track or the end of the
  queue is no loss, playing meanwhile plays from there too, and Spotify's
  engine (Stopped only while librespot loads) is left alone.
- `tst_ui.qml` `test_18_streaming`: the Streaming category, a service's
  search, playing a result, its menu, a playlist with a streamed track, and
  the per-service section in Search.
- `tst_ui.qml` `test_18_streaming_library`: a service with a library to
  browse (Subsonic): it opens on its newest albums and artists, an
  artist's albums and their songs, an album's numbered tracks, playing
  one, an album's menu (Play Next, Go to Artist), pages that stay at their
  top while their albums arrive, a reply to a page already left ignored,
  and the three pages at every size. `tst_streaming.qml` covers the albums
  and artists as the app's (`Streaming.album`, `artist`, `albumDetail`, a
  track's place on its album) and `StreamingStore.browse`'s routes,
  filtering and errors.

- `tst_ui.qml` also covers: a song the indexer lists whose file is gone
  (left out), the queue's header at 320 px (short labels, the summary on a
  line of its own), an album in a window wider than tall (the Q25's card:
  cover beside the text, Play and Shuffle on screen), the permission
  service not answering (an error with Try Again, not an endless
  spinner), and the dashboard's dismissed signal (main.qml pauses on it,
  which stops Spotify in librespot).

`fixtures/make-fixtures.sh` rebuilds the fixture library (ffmpeg, ImageMagick).
`tools/make-demo-library.sh` makes the larger demo library the README's
screenshots were taken with.

## Device-sized screenshots

    tools/screenshots-host.sh <host build dir> [luneos-components] [profile...]

Every screen at a device's screen size and grid unit (the stand-ins'
`--profile`: by default mindphone, q25, tp, n7 and radon, 720x1600 with a
notch and rounded corners), one contact sheet per device in
`build/test-output/screens`. qmltestrunner cannot pass the profile through,
hence the small runner `screens/main.cpp`.

## Unit tests (`unit/`), gtest

`tagcache.cpp` also checks that a file gone since it was cached comes back
as missing and leaves the cache. `tags.cpp` (fields, gains, numbers, years, embedded and folder covers, disc
folders, sidecar lyrics), `artwork.cpp` (keys, buckets, the image provider's
id round trip through QUrl, caching, the no-cover marker, a re-tagged file,
the accent colour), `tagcache.cpp` (the cache file, versions, enrich and
cancel), `playlistfiles.cpp` (M3U/PLS entries, Latin-1, M3U8 out, safe
names, writing confined to the export folder) and `filebrowser.cpp`
(listing, natural order, roots, the state file's names).

    tests/host-sysroot.sh <build TMPDIR> <sysroot>
    cmake -S . -B build/unit -G Ninja -DBUILD_TESTING=ON \
        -DCMAKE_TOOLCHAIN_FILE=tests/host-toolchain.cmake \
        -DTEST_SYSROOT=<sysroot> -DQT_HOST_PATH=<qtbase-native etc.>/usr
    ninja -C build/unit
    QT_PLUGIN_PATH=<sysroot>/usr/lib/plugins QT_QPA_PLATFORM=offscreen \
        <sysroot>/usr/lib/ld-linux-x86-64.so.2 --library-path <sysroot>/usr/lib \
        build/unit/tests/musicapp-tests

(set PKG_CONFIG_SYSROOT_DIR and PKG_CONFIG_LIBDIR to the sysroot for TagLib.)

Mutation-checked, 2026-10-18: each of these broke a test - gain range,
cover name preference, the single-image rule, file validity, the disc
folder cover, the no-cover marker, cache freshness, the tag cache's mtime
and version, skipping streams, the Latin-1 fallback, safe names, folders
first, natural order, empty mounts, state file names; in QML, keeping the
playing track on move, unshuffle, repeat one only at a track's end,
compilations, disc folders, articles in names, Memory Lane, the LRC offset,
the 30 s rule, a finished track not counted as a skip, the cover's tap
regions, album gain, saving the queue, merging the tag data. Two
mutations survived as equivalent: splitting the provider id at the last
"/" (both parts are percent-encoded, so there is only one) and dropping the
BOM strip (QString::fromUtf8 does it; the code was removed).

Mutation-checked, 2026-10-29, the playlist dialogs: refusing an empty
name, renaming, deleting, the red Delete, its message, and a fresh text
in each prompt (the old prompt opened with the text of the one before).

## Sanitizers and valgrind

ASan+UBSan with GCC (`-static-libasan -static-libubsan`) and Clang against
the same sysroot: clean. TSan: the sysroot's loader confuses TSan's thread
registry (an internal CHECK); built against the host's Qt instead it runs,
and reports four races, all on memory Qt hands between threads inside
libQt6Core (implicitly shared strings in the tag cache's maps, the thread
pool's runnable), which TSan cannot see synchronised because Qt itself is
not instrumented - false positives; no report touches the app's own shared
state (an atomic generation, a mutex around the cache file). Since the
missing-file test (2026-10-18) a run of the whole suite in one process can
also hit TSan's own thread-registry CHECK (`sanitizer_thread_registry.cpp:186`)
when the thread pool starts a thread; run in groups
(`--gtest_filter=TagReader.*` and `-TagReader.*`) every test passes, with
reports of the same kind only.

    valgrind --leak-check=full --errors-for-leak-kinds=definite \
        <sysroot>/usr/lib/ld-linux-x86-64.so.2 --library-path ... musicapp-tests

Clean with `JSIMD_FORCENONE=1 QT_ENABLE_REGEXP_JIT=0`: without them it
reports libjpeg-turbo's SIMD Huffman coder and PCRE2's JIT code, both known
false positives (nothing in the app's frames).

## Static analysis

    APP_SYSROOT=<sysroot> tests/static-analysis.sh

gcc `-fanalyzer` at -O0 and -O2, the clang analyzer with the alpha checkers,
clang-tidy (without the WebKit-only checks), cppcheck exhaustive and
inconclusive, flawfinder, Coccinelle: all clean. sparse parses C only.

## Six builds

    tests/build-matrix.sh <build TMPDIR> <Qt host dir> <work dir>

GCC and Clang for armv7 (the halium armv7 components, with a machine's
libhybris for EGL/GLES), aarch64 and x86-64, with `-Wall -Wextra -Wpedantic
-Wshadow -Wold-style-cast -Wcast-align` and more: no warnings in the app's
code.

## On a device

    tools/prepare-device.sh <serial> <luneos-components> <mediaindexer> [--service-plugin <libLuneOSService.so>]
    tools/install.sh <build dir> <serial>
    tools/test-device.sh <serial> <name> [--with-fixtures]

`prepare-device.sh` puts the luneos-components additions and the indexer's
read grant on the device (keeping what it replaces) and refuses a device
whose luneos-components is older than the checkout; `--service-plugin`
replaces the LuneOS.Service plugin with one built for the device (an image
whose Db8Model has no pages, errors or writes yet), renamed into place so
running apps keep theirs. `install.sh` installs an
"Architecture: all" ipk through appInstallService and makes the hub rescan
the app's permissions (without it SAM's registerApp is denied and SAM closes
the app after each launch). `test-device.sh` checks that Shuffle All plays
(a PulseAudio stream from qml-runner) and keeps playing with the card in the
background, and takes screenshots of the screens.

Streaming on the mindphone, 2026-10-18, with luneos-synergy-music built
from `herrie/music-resolve`: the Internet Archive and YouTube searched; an
Archive track resolved and played by the app (`{"target":"archive:<id>"}`,
a qml-runner stream in PulseAudio). YouTube resolved, but its upstream
answered 403 after the first MiB (the daemon's known YouTube problem,
recorded in luneos-synergy-connectors' tests), so it did not play. Spotify,
Tidal, Deezer, Qobuz and Apple need accounts and were not tried.

Db8Model, 2026-10-18 on the mindphone (armv7, its own 482 songs), with the
LuneOS.Service plugin of luneos-components' Db8Model change: the library
read through it, the play-count kind registered and read, and a favourite
written and unwritten (the record's revision and value checked in db8 after
each tap).

Screenshots 2026-10-18 on all three (docs/screenshots), with the demo
library: the mindphone (armv7, 480x800), the Q25 (aarch64, 720x720) and
the TouchPad (armv7, 1024x768, luneos-components 8d1e0bb installed for it).
On the TouchPad the root file system was 96% full, db8 refused every write
("quota exceeded", its space alert at 95%) and stayed refusing after space
was freed, until db8-maindb was restarted; the app then hid the indexer's
stale records for files moved away. Not shot: exhibition on the Q25 and
TouchPad (their dock window is shown only in real dock mode) and the
dashboard (the card could not be sent to the background by launch).

Passed 2026-10-18 on the mindphone (armv7, 480x800, 482 songs) and the Q25
(aarch64, 720x720). Not run: the TouchPad (its luneos-components predates
the shared parts this needs); exhibition in dock mode (the carousel needs a
swipe, and injected touches did not reach the mindphone's shell).
