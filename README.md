# Turntable

A floating mini player for **YouTube Music in Safari** on macOS. Drag the artwork anywhere on your desktop. Hover to pause, skip, scrub through a track or save it to a playlist while Safari stays in the background.

<p align="center">
  <img src="docs/hover.png" alt="Turntable playback and rating controls" width="30%">
  <img src="docs/home.png" alt="Playlist browser and song search" width="30%">
  <img src="docs/queue.png" alt="Up Next with selectable songs" width="30%">
</p>

## What you need

- A Mac with Safari and an internet connection. The app targets macOS 14 or newer. The build has been tested on Apple silicon with the macOS 26.5 SDK.
- A YouTube Music tab in Safari. Sign in for personal playlists, likes and mixes. English menus work best for playlist editing and confirmations.
- Apple’s [Command Line Tools for Xcode](https://developer.apple.com/documentation/xcode/installing-the-command-line-tools) or Xcode to build the app. No API key, paid developer account, browser extension or package manager is required.

## Install

1. If you don’t already have Apple’s tools, run `xcode-select --install` in Terminal and finish the installation.
2. On GitHub choose **Code → Download ZIP** and unzip it. Alternatively, clone the repository with Git.
3. Open the extracted folder and double-click **Install.command**. It builds and signs the app locally, installs it in **~/Applications** and opens it. If macOS blocks a downloaded script, review the source and use the Terminal method below.
4. Find the **record icon in the menu bar**. Use it to show, hide, resize or quit Turntable. The app has no Dock icon. To reopen it, press **⇧⌘G** in Finder, enter `~/Applications` and open **Turntable**.

<details>
<summary>Install from Terminal</summary>

After installing Apple’s tools, run these commands in Terminal.

```sh
git clone https://github.com/nathnotifia/Turntable.git
cd Turntable
bash Install.command
```

If you already have the source folder, open Terminal there and run only the last command. To build without installing or launching, run `bash build.sh`. The output is `dist/Turntable.app`. The local signature is ad hoc. This project does not distribute a notarized app.

</details>

## Connect Safari

1. Open [YouTube Music](https://music.youtube.com/) in a regular Safari tab and play a song.
2. In **Safari → Settings → Advanced**, enable [Show features for web developers](https://support.apple.com/guide/safari/use-the-developer-tools-in-the-develop-menu-sfri20948/mac).
3. In **Safari → Settings → Developer**, enable [Allow JavaScript from Apple Events](https://developer.apple.com/documentation/safari-developer-tools/developer-settings). This setting applies across Safari. Only allow apps you trust to automate Safari.
4. Allow Turntable to control Safari when macOS asks. If you declined, go to **System Settings → Privacy & Security → Automation → Turntable**, enable Safari, then click **Try again**.

You should see the playing song’s artwork. Hover and click pause to check the connection. Leave the YouTube Music tab open. Safari can stay in the background.

## Using Turntable

| To do this | Use this control |
| --- | --- |
| Play, pause, skip or rate | Hover over the artwork. Click a filled thumbs-up again to remove a like. |
| Seek | Drag the progress bar and release. It appears when a duration is available. |
| Save a song | Click the list-plus button beside the title and choose a playlist. A checkmark means YouTube Music confirmed the save. If confirmation times out, check the playlist before trying again. |
| Remove a song | Play an editable playlist and click list-minus, then confirm. The button appears only when Turntable can match the playing song to a specific loaded entry. |
| Pick another playlist | Use the top-left arrow. Click a tile to browse tracks or the small play button to start the playlist. Filter loaded songs with the magnifier. |
| Search YouTube Music | Type a title or artist in **Search songs** on the playlist screen. Press Return to search immediately. Selecting a result can replace the current queue. |
| Find mixes | Choose **Explore**. Turntable remembers mixes loaded on YouTube Music Home for the current tab. If the list is empty, visit Home in Safari and scroll to your mixes. Allow about 15 seconds for refresh. |
| See what’s next | Click **Up Next** for up to 100 upcoming tracks. Select one to jump to it. Turntable retries incomplete reads and checks the order again before playback. |

With no current track, Turntable opens the playlist browser. Pausing keeps the artwork visible. Playlists come from the YouTube Music sidebar. Missing covers show initials. Autoplay tracks may need to load before they can be selected.

## Troubleshooting

- **Connecting to Safari** — Check both permissions above and look for an unanswered macOS prompt. Reload the Music tab, play a song and click **Try again**. With multiple tabs, Turntable prefers a playing tab.
- **Missing tracks or controls** — Some commands depend on the page and menus YouTube Music has loaded. Load more songs in the playlist or refresh Up Next. Site changes can break the integration.
- **Build fails with a SwiftUI macro error** — The build prefers the macOS 26 SDK when installed, then tries the active SDK from `xcrun`. Some standalone 27.x tools lack the SwiftUI macro plugin. Use a matching Xcode toolchain or set `TURNTABLE_SDK` to your installed macOS 26 SDK directory before running `bash Install.command`.
- **Updating** — Quit Turntable, move the existing app out of `~/Applications` and run the installer from the new source. It won’t overwrite an existing copy. macOS may ask for Automation permission again.

## What stays on your Mac

Safari handles sign-in and audio. Turntable sends Apple events to Safari, checks for YouTube Music tabs and runs its [player script](Resources/player.js) on the Music origin. Playlist actions and ratings change the signed-in account. Browsing a playlist or mix can change the page in the Music tab.

Search sends queries to YouTube Music in a temporary WebKit view with separate website data. Results may differ from signed-in search. If that fails, Turntable can search in the Safari tab, which may add the query to your YouTube Music history.

Turntable saves window preferences locally and caches playlist track metadata and thumbnails in `~/Library/Caches/org.turntableplayer.Turntable`. It fetches images from Google and YouTube hosts. It does not download audio. The writable playlist picker rechecks its destination in Safari before saving.

To disconnect, quit Turntable and revoke Safari access under Automation. Turn off JavaScript from Apple Events if you enabled it only for Turntable. To uninstall, move the app and its cache folder to the Trash.

## Development

SwiftUI and AppKit draw the player. An AppleScript helper talks to Safari. The JavaScript files in `Resources` handle page controls and search results. The icon is rendered from Swift source during the build.

```sh
bash build.sh          # Build, verify the signature and test the helper
bash Tests/preview.sh  # Run Swift tests and render sample screens in dist/
node Tests/player.cjs  # Simulate the YouTube Music page with Node.js 20+
```

Node.js is optional and only needed for the JavaScript tests. The automated tests use simulated responses. For a live check, follow the Safari setup above. When reporting a problem, include the macOS and Safari versions and steps to reproduce it. Remove account details and personal playlist names from screenshots.

## License

[MIT](LICENSE). Turntable is an independent project unaffiliated with YouTube, Google or Apple.
