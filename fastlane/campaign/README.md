# Hackers App Store screenshots

[Preview the campaign](../../artifacts/App%20Store%20Screenshots/contact-sheet.jpg) · [iPhone PNGs](../../artifacts/App%20Store%20Screenshots/iphone/) · [iPad PNGs](../../artifacts/App%20Store%20Screenshots/ipad/)

Five English (UK) portraits per device. The ZIPs in the output folder each contain five numbered PNGs. The iPhone artwork is 1320 × 2868 and the 13-inch iPad artwork is 2064 × 2752. Checked 27 November 2026. [Apple screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)

## Capture sources

The images in `edition/iphone` and `edition/ipad` are original screenshots of the live Hackers app on iPhone 18 Pro Max and 13-inch iPad Pro (M4) simulators. The campaign follows a reader from a discovery into its discussion, through the archive, and back for a late-night read. [Paul Solt’s screenshot article](https://x.com/PaulSolt/status/2037591726227902555)

| Slide | What the reader sees |
| --- | --- |
| Hacker News, opened up. | Open Bartosz Ciechanowski’s *Mechanical Watch* in the in-app browser. Drag the article’s slider and rotate the mechanism to reveal its layers. [Story and credits](https://ciechanow.ski/mechanical-watch/) |
| Of course someone read the source. | Open the same story’s discussion. ThePhysicist describes discovering how the watch was implemented in WebGL. [Original comment](https://news.ycombinator.com/item?id=31262720) |
| A LEGO Mac, one search away. | Search for Macintosh and open Jannis Hermanns’s 2017 e-paper build. The photo shows his finished model. iPhone pairs two separate native captures. iPad shows the actual search sidebar beside the article. [Original story](https://news.ycombinator.com/item?id=14058239) |
| Save it for Sunday. | Long-press the Susan Kare story in those search results to reveal the native Save Bookmark action. [Original story](https://news.ycombinator.com/item?id=16883633) |
| One more thread before bed. | Read the Ask HN book discussion in Dark Mode. iPad uses Hackers’ Extra Large text size with the sidebar closed. [Original discussion](https://news.ycombinator.com/item?id=19087418) |

Both simulators ran the installed app against live Hacker News data in English (UK). On 27 November 2026, the source PNGs were taken with `xcrun simctl io <udid> screenshot --mask=black <file>.png` on iOS/iPadOS 27.2 with the clock at 09:41. Article illustrations, photos and comments are third-party material visible inside the running app. Promotional reuse permissions have not been verified.

## Rendering

Run from the repository root on macOS with Xcode 27.2 DeviceKit, Apple SF Pro Display and New York fonts, ImageMagick, Ghostscript and Pillow installed.

```bash
python3 fastlane/campaign/store_artwork.py "artifacts/App Store Screenshots"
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
