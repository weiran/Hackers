# Hackers App Store screenshots

[Preview the campaign](../../artifacts/Hackers%20Listing/contact-sheet.jpg) · [iPhone PNGs](../../artifacts/Hackers%20Listing/iphone/) · [iPad PNGs](../../artifacts/Hackers%20Listing/ipad/)

Five English (UK) portraits per device. The ZIPs in the output folder each contain five numbered PNGs. The iPhone artwork is 1320 × 2868 and the 13-inch iPad artwork is 2064 × 2752. Checked 27 November 2026. [Apple screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)

## Capture sources

The images in `edition/iphone` and `edition/ipad` are original screenshots of the live Hackers app on iPhone 18 Pro Max and 13-inch iPad Pro (M4) simulators. The five panels show the Show HN feed, a reader’s reply, switching between a story and its comments, bookmarks, and reading in Dark Mode. [Paul Solt’s screenshot article](https://x.com/PaulSolt/status/2037591726227902555)

| Slide | What the reader sees |
| --- | --- |
| Hacker News, opened up. | Open the live Show HN feed. On iPad the author’s explanation of a four-year Vim project appears beside the feed. [Original discussion](https://news.ycombinator.com/item?id=50655868) |
| Of course someone read the source. | Open the Mechanical Watch discussion. ThePhysicist describes discovering how the watch was implemented in WebGL. [Original comment](https://news.ycombinator.com/item?id=31262720) |
| One tap to the comments. | The linked article *How SQLite Is Tested* and its 47-comment discussion. On each device, tap Show Comments, then Show Article to return. The overlapping devices show the two full captures. [Original discussion](https://news.ycombinator.com/item?id=29460240) |
| Save it for Sunday. | Long-press the Vim manual in Show HN to show the native Save Bookmark action on each device. |
| One more thread before bed. | Read the Ask HN book discussion in Dark Mode. iPad uses Hackers’ Extra Large text size with the sidebar closed. [Original discussion](https://news.ycombinator.com/item?id=19087418) |

Both simulators ran the installed app against live Hacker News data in English (UK). On 27 November 2026, the source PNGs were taken with `xcrun simctl io <udid> screenshot --mask=black <file>.png` on iOS/iPadOS 27.2 with the clock at 09:41. The current set shows native feeds, comments and menus. The earlier watch illustration, brick-built computer photo and search campaign are excluded. Public story titles, favicons and comments are visible as rendered by Hackers.

The customer-facing copy and version notes are in [the English (UK) listing](listing-en-GB.md).

## Rendering

Run from the repository root on macOS with Xcode 27.2 DeviceKit, Apple SF Pro Display and New York fonts, ImageMagick, Ghostscript and Pillow installed.

```bash
python3 fastlane/campaign/store_artwork.py "artifacts/Hackers Listing"
```

The compositor fits each capture to the corresponding simulator mask and bezel, then positions it on the export canvas. A generated close-up of anodised metal supplies the background for the opening and closing artwork. All headlines are typeset separately outside the device screens.

## Full-screen and simple caption alternatives

The preceding campaign’s original captures remain in `captures`. To render its full-screen and captioned alternatives, run the following command from the repository root.

```bash
python3 fastlane/campaign/compose.py artifacts/screenshots/live-campaign/exports
```

- `screenshots` contains the full-screen App Store versions. RGB pixels match the originals exactly. The export removes the simulator’s fully opaque alpha channel for upload.
- `captioned` places a single benefit headline above each complete capture. The caption sits outside the app screen. [Paul Solt’s screenshot article](https://x.com/PaulSolt/status/2037591726227902555)

Each directory includes a contact sheet and separate five-image ZIPs for iPhone (1320 × 2868) and iPad (2064 × 2752). Both are accepted portrait dimensions in Apple’s specification, checked 26 November 2026. [Apple screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)
