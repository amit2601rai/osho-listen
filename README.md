# Osho Listen: streaming oshoworld.com discourses

Two clients for the same catalog:

| Folder | What | How to run |
|---|---|---|
| [`ios/`](ios/) | Native SwiftUI iPhone app (masters/categories, live API, background audio) | Mac + Xcode, see below |
| [`index.html`](index.html) | Single-file web app (works in Safari; Add to Home Screen) | Live on GitHub Pages, see "Web version" |

## iOS app

A SwiftUI app that browses, searches and streams every audio discourse on oshoworld.com
(about 2,500 English and 3,150 Hindi). The catalog is fetched when the app launches, and each
MP3 streams on demand. Nothing is saved unless you tap a download button.

### Run it on your iPhone (about 5 minutes, needs a Mac with Xcode 15 or later)

**Option A, XcodeGen (one command):**
```
brew install xcodegen
cd ios && xcodegen generate && open OshoListen.xcodeproj
```

**Option B, plain Xcode:**
1. File → New → Project → iOS → App. Name it `OshoListen`, Interface SwiftUI, Language Swift.
2. Delete the template's `ContentView.swift` and `OshoListenApp.swift`.
3. Drag the `OshoListen/` source folder (the one with the `.swift` files) into the project navigator and tick "Copy items if needed".
4. Go to Target → General and set Minimum Deployments to iOS 17.0.
5. Go to Target → Signing & Capabilities → + Capability → **Background Modes** and tick **Audio, AirPlay, and Picture in Picture**.
6. Go to Target → Info and add two keys, both set to YES, so downloads show up in the Files app:
   **Application supports iTunes file sharing** (`UIFileSharingEnabled`) and
   **Supports opening documents in place** (`LSSupportsOpeningDocumentsInPlace`).

Then plug in the iPhone, pick it as the run destination, choose your Apple ID team under
Signing, and press ⌘R. A free Apple ID works, but the app expires after 7 days and you
reinstall it from Xcode. A paid developer account ($99/yr) lasts a year and also lets you
use TestFlight.

## What you get

- **Browse**: English / हिन्दी switch, a "Masters & Traditions" shelf (Buddha, Zen, Kabir, Jesus, Sufis…), and every series A–Z.
- **Series page**: all discourses in order with durations, a filter box, and tap-to-play. The rest of the series queues up automatically.
- **Search tab**: searches series, masters and individual discourse titles across both languages. Discourse titles become searchable after a one-time background pass on each launch (progress bar shown).
- **Downloads**: a ⤓ button on every discourse, in series pages, search results and the full player.
  It shows a progress ring while downloading; tap the ring to cancel. A series page also has
  **Download all**. Files land in Files → On My iPhone → Osho Listen → *series name*, and the
  player uses a downloaded copy automatically, so those discourses play offline. To remove one,
  touch and hold its ✓.
- **Player**: mini bar above the tabs, a full player sheet, ±15/30 s skips, 0.75–2× speed, a sleep timer (15–90 min or end of discourse), and "Up next".
- **System integration**: lock-screen and Control Center controls, scrubbing, headphone and CarPlay buttons, and background playback.

## How it works, from first principles

**1. Where the data really comes from.** oshoworld.com is a *single-page app*: the HTML
you download says only "Loading…", and JavaScript then calls a JSON API and draws the
page. So the app skips the HTML and calls the same API:

| Purpose | Request | Returns |
|---|---|---|
| Catalog | `GET /api/audio/catalog/english` (or `hindi`) | `series[]` (`_id`, `title`, `image`, `count`) and `masters[]` (`title`, `series_list` = series IDs) |
| One series | `GET /api/audio/get-all-audios-list/{series _id}` | `[ { title, index, duration "01:25:26", file "/wp-content/…mp3" } ]` |

"Categorised" maps onto the site's own **masters**: each master lists the series that
belong to it. The link runs one way (master → series), so `Library.series(in:)` resolves it.

**2. Why streaming needs no storage.** An MP3 is a sequence of small, independent audio
frames. AVPlayer sends HTTP *range requests* ("give me bytes 4,000,000–4,500,000"), so it
can start playback after a few seconds of data and jump anywhere without fetching the rest
of the file. `preferredForwardBufferDuration = 60` keeps only about a minute buffered in RAM.

**3. Why audio keeps playing with the screen locked.** iOS suspends apps in the background
unless they declare a reason. Two things together grant that reason here: the `audio`
background mode, and an `AVAudioSession` in the `.playback` category. The `.spokenAudio`
mode tells the system this is speech, so a navigation prompt pauses it instead of
"ducking" (lowering) it.

**4. Lock screen and Control Center.** These are not drawn by the app. The app publishes
metadata to `MPNowPlayingInfoCenter` (title, elapsed time, rate, artwork) and registers
handlers on `MPRemoteCommandCenter` (play, skip 15/30, scrub). iOS extrapolates the
progress bar from *elapsed time + rate*, so the app updates it only when state changes,
not on every tick.

**5. Search without a server.** At launch the app has only the series names (about 350
rows). To search individual discourse titles, `Library.buildIndexIfNeeded()` fetches every
series' track list four at a time (about 350 small JSON requests, kind to the site). It
normalises each title into a search key: lowercased, accents folded, punctuation turned
into spaces. A query matches when every query word appears in the key. The index lives
only in memory, so this costs a few seconds per launch and no disk.

**6. Defensive decoding.** The API is undocumented, so one malformed record must not break
the whole list. `Lossy<T>` skips elements that fail to decode. Fields that arrive as either
a number or a string (`"001"` vs `1`) go through `flexibleInt` / `flexibleString`. File
paths may already be percent-encoded (`Hindi%20Audio`) or contain raw spaces, so
`OshoAPI.mediaURL` decodes once and then re-encodes once.

## Files

| File | Role |
|---|---|
| `Models.swift` | `Series`, `Master`, `Track`, lenient decoders, search normalisation |
| `OshoAPI.swift` | HTTP client with retries and URL building; caching off, so nothing is stored |
| `Library.swift` | In-memory catalog, per-series track cache, search index |
| `Player.swift` | AVPlayer queue, background audio, Now Playing, remote commands, sleep timer |
| `Downloads.swift` | Opt-in downloads with progress, stored in Documents for the Files app; offline playback |
| `Views/*` | Browse, Master, Series, Search, mini and full player |

## Caveats

- **Unofficial API.** It is undocumented and could change without notice. If browsing
  breaks, check what the website itself calls (Safari Web Inspector → Network) and update `OshoAPI.swift`.
- **Copyright.** The discourses are copyrighted. A personal app that streams from the official
  source, the way this one does, is the respectful path. Publishing it on the App Store would
  need permission from the rights holders, and Apple checks this under guideline 5.2
  (Intellectual Property).
- **Not compiled here.** The code was written without a Mac to build it on. If Xcode
  reports an error, paste it back and it can be fixed quickly.

## Web version (`index.html`)

The page has no build step and no dependencies; it runs in any browser.

- **Data:** browsers usually block one website from reading another site's data, so the page
  loads a public catalog snapshot from the `nirmalveer/osho` GitHub repo through jsDelivr,
  which lets any site read it. The snapshot lists every series and track with its MP3 URL
  and duration. MP3s stream directly from oshoworld.com: an `<audio>` element can play a
  file from another site without that site's permission.
- **Enrichment:** the page also tries oshoworld's own `/api/audio/catalog/*` for masters
  (categories) and cover art. If the browser blocks that request, the page runs on the
  snapshot alone.
- **Lock screen:** the Media Session API supplies the title and series, and handles
  play/pause, skip ±15/30 s, next/previous and scrubbing.
- **Downloads:** every discourse row, and the player bar, has a ⤓ button. The page first tries
  to fetch the MP3 itself, showing progress on the button (tap again to cancel), and saves it
  as "*Series* - *Discourse*.mp3". On iPhone it goes to Files → Downloads. That only works if
  oshoworld.com allows other sites to read its files (CORS). If it doesn't, the page says so
  and the button opens the MP3 instead: on iPhone tap Share → Save to Files, on a computer
  use the player's ⋮ menu → Download. Browsers block saving many files at once, so the web
  version has no "Download all"; the iOS app does.
- **Hosting:** served by GitHub Pages from this repo's root (Settings → Pages → branch `main`, folder `/ (root)`). In Safari, choose Share → Add to Home Screen to open it full-screen.

## Credits and rights

All discourses are © their rights holders. This project only links to and streams audio
that oshoworld.com hosts publicly, and offers it for download for personal listening, as
oshoworld.com itself does. It rehosts no audio. The catalog snapshot
comes from [nirmalveer/osho](https://github.com/nirmalveer/osho).
