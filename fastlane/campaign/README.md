# Hackers App Store campaign

Five English (UK) portrait screenshots per device. The opening question names a frustration with reading Hacker News. The next three panels follow a reader from a linked page into its 664-comment discussion and back to the post through search. The final panel shows how dimmed stories help readers see what is still unread. [Paul Solt’s screenshot article](https://x.com/PaulSolt/status/2037591726227902555)

## Render

From the repository root on macOS with Xcode 27.2, ImageMagick, Ghostscript and Python with Pillow installed, run the following command.

```bash
python3 fastlane/campaign/compose.py \
  artifacts/screenshots/campaign-2026-11/exports
```

The compositor uses the installed DeviceKit frame pieces and display masks for the iPhone 18 Pro Max and iPad Pro 13-inch (M4). It preserves the display aspect ratio, then adds the app’s H mark, SF Pro and Georgia Italic headlines. Each ZIP contains the five numbered PNGs for one device. The contact sheet is a separate review image.

## Source captures

The `captures` directory contains lossless WebP copies of the ten selected simulator captures. The app build used commit `bac24ea7` on iOS/iPadOS 27.2. These inputs are versioned so the campaign can be rendered again after the live results, article design or comment counts change.

| Panel | iPhone source | iPad source |
| --- | --- | --- |
| Too many Hacker News tabs? | `feed.webp` • marketing feed | `article.webp` • Swift.org open beside the marketing feed |
| Keep the replies one tap away. | `keyboard-article.webp` • live linked page, comments bar visible | `keyboard-article.webp` • same page with search sidebar |
| 664 comments. Follow one thread. | `replies.webp` • nested replies | `replies.webp` • nested replies with sidebar hidden |
| Find that story you half remember. | `keyboard-search.webp` • live search results | `keyboard-thread.webp` • results with the selected discussion |
| Skip what you’ve already read. | `unread.webp` • dark feed with three read posts | `unread.webp` • same read state with comments beside the feed |

For panels 2–4, search for **mechanical keyboard** in Hackers, open the result titled *I spent a year designing a low profile, minimal mechanical keyboard*, and switch between the linked site and the replies. The count of 664 belongs to that public discussion. [Hacker News discussion](https://news.ycombinator.com/item?id=32507172)

For the fixture captures, use the `marketing` profile with thumbnails and read-post dimming enabled. The iPad article uses the `story` route for post `48350598`, the custom browser, `collapsedBrowser` presentation and the live article source. The dark iPad capture uses the `comments` route for the same post. Both dark captures set read IDs `48345248,48347354,48345840`. Originals were captured with the simulator status bar set to 09:41.

## Export specification

Checked 26 November 2026. The large Dynamic Island iPhone class accepts 1260 × 2736, 1290 × 2796 and 1320 × 2868 in portrait. The 13-inch iPad class accepts 2048 × 2732 and 2064 × 2752 in portrait. The exports use the larger canvas for each device. Apple accepts one to ten JPEG, JPG or PNG files per set and requires opaque images. [Apple screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)

## Background

`paper.jpg` is a compressed copy of the built-in ImageGen paper photograph. The compositor applies the campaign colours to the paper. All app UI comes from the simulator.

**Generation prompt**

Produce a single high-end editorial material photograph for the background of a Hacker News reading app campaign. Flat lay, edge-to-edge portrait sheet of warm ivory uncoated printing paper, with near-invisible fine-grained paper tooth. Broad beautifully lit, nearly uniform blank cream field from the top to 80 percent down. At the extreme bottom right corner and bottom edge only, a small stack of overlapping unprinted sheets cuts diagonally across the corner, top sheet vermilion orange, showing a few sharply cut cream edges and tiny natural contact shadows. Crisp modern Swiss book-design aesthetic, matte paper stock, minimal almost abstract photographic detail, flat orthographic camera, no desk visible, no harsh cast shadows. Portrait 2:3. No words, letters, marks, ink, numbers, logos, phone, tablet, screen, interface, electronics, watermarks or pseudo-text.
