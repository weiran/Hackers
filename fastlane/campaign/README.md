# Hackers App Store screenshots

The finished English (UK) campaign is in [App Store Screenshots](../../artifacts/App%20Store%20Screenshots/). [Preview all ten designs](../../artifacts/App%20Store%20Screenshots/contact-sheet.jpg).

Render the artwork from the repository root on macOS with Xcode 27.2, ImageMagick, Ghostscript and Pillow installed.

```bash
python3 fastlane/campaign/store_artwork.py "artifacts/App Store Screenshots"
```

Each device frame contains the corresponding live PNG from `captures`. The paper photograph and headline sit outside the app display. The numbered files and the two device-specific ZIPs are the finished upload artwork.

## Source captures

The ten original PNGs in `captures` came directly from Hackers running on an iPhone 18 Pro Max simulator and a 13-inch iPad Pro (M4) simulator on iOS/iPadOS 27.2. Both launched the installed app normally in English (UK) and loaded Hacker News over the network. All five screens on each device show native Hackers views.

| Capture | Action in the app |
| --- | --- |
| Show HN | Switch the feed from Top to Show. On iPad, open *Synth Patch Hero* beside the feed. |
| Discussion | Open *Show HN: Old Nvidia and ATI tech demos, running again in the browser* from the Show feed. |
| Collapsed replies | In that discussion, tap the comments by saturn8601 and ogurechny. Their collapsed rows and the next expanded thread are visible. On iPad, hide the sidebar. |
| Search | Search for `synthesizer` and dismiss the keyboard. On iPad, select *Show HN: I built a synthesizer based on 3D physics* in the results. |
| Read status | Open the GPU demos, *Synth Patch Hero*, and *Rchive* stories. Return to the Show feed on iPhone and show the sidebar on iPad. Capture in dark appearance. |

The originals were taken on 26 November 2026 using `xcrun simctl io <udid> screenshot --mask=ignored <file>.png`. The simulator status bars show 09:41. The saved captures preserve the stories and comment counts seen that day. [GPU demos discussion](https://news.ycombinator.com/item?id=50638503) · [Synthesizer discussion](https://news.ycombinator.com/item?id=43873074)

## Full-screen and simple caption alternatives

Run from the repository root on macOS with Python and Pillow installed.

```bash
python3 fastlane/campaign/compose.py artifacts/screenshots/live-campaign/exports
```

- `screenshots` contains the full-screen App Store versions. RGB pixels match the originals exactly. The export removes the simulator’s fully opaque alpha channel for upload.
- `captioned` places a single benefit headline above each complete capture. The caption sits outside the app screen. [Paul Solt’s screenshot article](https://x.com/PaulSolt/status/2037591726227902555)

Each directory includes a contact sheet and separate five-image ZIPs for iPhone (1320 × 2868) and iPad (2064 × 2752). Both are accepted portrait dimensions in Apple’s specification, checked 26 November 2026. [Apple screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)
