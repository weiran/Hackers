# Project Overview

Hackers is an iOS Hacker News client built with SwiftUI, Swift Package Manager modules, Swift 6.4, and an iOS 26+ deployment target.

The app is organized around feature modules, protocol-based use cases, repository implementations, and a small shared dependency container. UI state lives in SwiftUI views and feature ViewModels; networking, parsing, persistence, voting, settings, authentication, and release-note state are kept behind protocols where practical.

## Repository Map

| Path | Responsibility |
| --- | --- |
| `App/` | App entry point, root navigation, app delegates, in-app browser, release "What's New" coordination. |
| `Packages/Domain/` | Core models, use case protocols, parser helpers, and domain-level contracts. |
| `Packages/Data/` | Repository implementations, Hacker News parsing, persistence, authentication, bookmarks, search, support purchase state. |
| `Packages/Networking/` | `NetworkManagerProtocol` and HTTP implementation. |
| `Packages/Shared/` | Dependency container, shared services, navigation protocol, voting ViewModel, loading state, session/toast/share/link helpers. |
| `Packages/DesignSystem/` | Shared SwiftUI components, colors, text scaling, post display, thumbnail, vote UI, mail view. |
| `Packages/Features/Authentication/` | Login UI and authentication ViewModel. |
| `Packages/Features/Feed/` | Feed lists, post loading, pagination, voting, bookmarks, search entry points. |
| `Packages/Features/Comments/` | Comment tree UI, comment loading, collapse/expand, voting. |
| `Packages/Features/Settings/` | Settings UI, app preferences, support UI, authentication entry points, what's-new entry points. |
| `Packages/Features/WhatsNew/` | Release notes presentation and "seen version" state. |
| `Widgets/` | WidgetKit extension for configurable Stories and Bookmarks on the Home Screen. |
| `Extensions/` | Share/action extension code for opening Hacker News item URLs in the main app. |
| `App/UITesting/` | Deterministic dependency overrides and fixtures used by UI tests and screenshot generation. |
| `HackersUITests/` | UI smoke tests and App Store screenshot flows. |

## Module Shape

All local modules are defined in a single `Packages/Package.swift` manifest using Swift tools 6.4 and `platforms: [.iOS(.v26)]`, tested in a single `HackersPackages-Package` invocation via `./run_tests.sh`.

Current package set:

* `Domain`
* `Data`
* `Networking`
* `Shared`
* `DesignSystem`
* `Authentication`
* `Feed`
* `Comments`
* `Settings`
* `WhatsNew`

`Data` uses SwiftSoup for Hacker News HTML parsing. Keep external dependencies rare and justified.

## App Flow

1. `App/HackersApp.swift` starts the SwiftUI app.
2. `App/ContentView.swift` composes the main interface and environment.
3. `Shared.DependencyContainer` wires use cases, repositories, services, and feature dependencies.
4. Feature views own or receive ViewModels.
5. ViewModels call domain use case protocols.
6. Data repositories perform networking, parsing, persistence, and voting/authentication work.
7. Domain models flow back to feature UI and DesignSystem components.

## Home Screen widgets

The app and `HackersWidgets` share snapshots in `group.com.weiranzhang.Hackers`.
The app publishes bookmark changes and story filters through `WidgetSync` and first-page
feed results through the production repository callback. Stories can also refresh
anonymously using the existing feed parser. Stories preserves the selected feed’s
order regardless of reading history while applying the shared story filters. Bookmarks uses the saved metadata
from the last app sync without applying story filters. The extension never needs the app’s login session.

Widget taps carry a post ID, source and destination. The app selects Feed, closes any open sheets or Safari article and resolves the
post from the feed, the shared snapshot or the cached thread model. Both widget
and feed taps use `FeedViewModel.openPost` for read state, browser preferences
and split-view navigation. Text-only posts open their discussion.

## Key Patterns

* Use SwiftUI for UI and `@Observable` for current ViewModel state.
* Keep UI mutations on the main actor.
* Inject dependencies through initializers or factories where possible.
* Use `DependencyContainer.shared` at composition boundaries, not deep inside business logic.
* Keep Domain contracts small and testable.
* Use `async`/`await` for asynchronous work.
* Prefer `Sendable` value models and explicit actor/main-actor isolation over unchecked sharing.
* Test ViewModels, repositories, parsers, and services; avoid brittle view rendering tests.

## Feature Workflows

Feed opens on the last category used unless the reader disabled Remember Feed Category. Its title menu groups Top, New, Best, Active and Pool above Ask, Show and Jobs. `FeedViewModel` loads `PostType` feeds, deduplicates posts by ID, annotates fetched posts with bookmark/read state, and handles pagination. Top, Ask, Show, Best and Active use page numbers. New, Jobs and [Pool](images/pool-feed.png) use the Hacker News `next` cursor. Bookmarks and History are separate destinations. `BookmarksController` provides the bookmarked stories. History uses undimmed feed rows grouped by day (Today, Yesterday, then dates), most recently opened first. Tapping a History thumbnail opens the article, tapping the row opens comments, and swipe-to-delete removes one entry. Bookmarks keeps its own `FeedViewModel` so the saved category and Feed pagination stay intact.

When Best is selected, the title stays Best with the active range as its subtitle, and a range menu offers Last day, Last 2 days, Last week, Last month and Last year. Last 2 days keeps the existing Best list, which Hacker News currently describes as the last 48 hours. Last day and Last week load Hacker News `/best?h=24` and `/best?h=168` with page numbers. Last month and Last year use popular Algolia search with empty keywords and the past-month/past-year cutoffs; their vote links resolve from the Hacker News item only when voting. Changing range clears the list, resets pagination and discards stale page responses, and switching to another feed returns Best to Last 2 days. Range fetching stays separate from common page annotation, deduplication and pagination so feed filters and read-post paging apply consistently.

Search uses `SearchUseCase` and keeps its own pagination state. Readers can sort by popularity or date, select a date range and [filter by author](images/author-search.png) with or without keywords. Usernames are case sensitive. Search results show the same bookmark and read state as the feed.

The profile button on each list opens a menu with Settings and, for signed-in readers, View Profile and Replies. View Profile opens Posts. Replies opens the same sheet on the Replies tab. Signed-out readers can sign in from the menu. To open another profile, tap a comment username or choose View Profile in a post or comment context menu. Feed rows and discussion headers omit post bylines. `App/ProfileView.swift` uses `Data.ProfileRepository` for the public Hacker News bio, karma and join date. The profile keeps independent paginated Algolia results for newest posts, popular posts and recent comments. Pulling to refresh reloads the profile and active history. Results are limited to indexed items.

Profile posts use `PostDisplayView` and shared read, bookmark and voting state. Algolia lacks session-specific vote links, so a vote tap fetches the HN item when those links are missing. In comment history the story title opens the full thread and the comment body targets the specific reply.

Only the signed-in user’s own profile has a Replies tab. The unread count appears on the profile button. Opening a reply marks it read and highlights the comment in its story. Long-press a submission on the Posts tab to choose All Comments, Top-Level Comments (default), or Muted. These controls always preserve direct replies to the user’s comments at any depth.

`Packages/Data/Sources/Data/ReplyThreads.swift` parses the HN threads page by indentation. `ReplyDiscovery.swift` also pages through Algolia comments for submitted stories and periodically checks older comments’ children using Firebase. The inbox merges by comment ID. Refreshes run at launch, on return to the foreground, when opening Replies and on pull. Older threads and heavily commented submissions can take multiple refreshes or pages to catch up.

Comments are loaded through `CommentsViewModel`. If a post is already available from the feed, it is passed as the initial post; otherwise comments load by post ID. The repository resolves comment permalink pages back to their parent story, inserts story text as a synthetic top comment with a negative ID, builds comment-tree indexes, and keeps a `visibleComments` projection for collapse/expand behavior.

`CollapsedThreadsStore` persists explicit collapse and expand actions locally for the last 200 edited stories. The model restores [collapsed threads](images/collapsed-threads.png) before rebuilding the comment tree. Following a direct link or revealing a submitted reply only expands ancestors for the current view. Flagged comments keep their default state until the reader changes it.

Commenting and replies submit through the HN website forms. `PostRepository` fetches the item or `/reply` page form (hidden `parent`, `goto`, `hmac` fields), posts it with the shared form encoder, handles at most one `commconfirm` round, and classifies `/x` message pages and auth failures. Read-back and server-ID resolution re-use the same HN item and `threads` pages the app already parses — no Firebase or other third-party API. HMACs are fetched per submission and never persisted. Only a server-confirmed comment is inserted into the in-memory tree (no full refresh, no optimistic rows); ambiguous transport outcomes reconcile without ever re-POSTing. The feature is gated by `AppRuntimePolicy.allowsCommenting` (off in release builds; DEBUG builds enable it by default, with a `disableCommenting` launch argument to opt out) plus an authenticated session, drafts are view-local in `CommentComposerModel`, and HTML-contract fixtures plus live verification are required before the production gate is enabled.

Voting is optimistic in the UI and link-driven in the data layer. Hacker News vote/unvote URLs are parsed from HTML into `VoteLinks`; upvoted state can come from explicit `unvote` links or hidden `nosee` upvote arrows. Post and comment voting should go through the shared voting use cases/providers so score, upvoted state, and authentication failure handling stay consistent.

Authentication is HN-cookie based. `AuthenticationRepository` posts credentials to `/login`, stores the username in `UserDefaults` under `hn_username`, and treats authentication as valid only when both a cookie named exactly `user` for the HN origin and a stored username exist; login responses that do not set that cookie are rejected. Logout clears cookies and the stored username.

The Filters item at the bottom of the feed title menu opens the same editor as Settings and shows the number of active phrases and domains. Settings are immediate-write preferences backed by `SettingsUseCase`. They control browser mode, Safari reader mode, thumbnails, [Tap to Open](images/tap-to-open.png) for comments or articles, remembered feed category, text size, compact feed layout, showing, dimming or hiding read posts, story filters, swipe-to-collapse comment threads (iOS 27+), and Storage actions for Clear Cache and Clear History. Feed and comments observe defaults changes so visual settings update without recreating the app.

WhatsNew is version-gated by `WhatsNewUseCase`. First launch stores the current version without showing the sheet, minor/major version increases can show it, and `disableWhatsNew` suppresses it for automated runs unless force-show is requested.

`NavigationStore` tracks the selected destination and a separate `ReadingNavigation` for Feed, Bookmarks, History and Search. Widget and item links select Feed. Links within a discussion push onto its existing detail path.

* iPhone and iPhone Duo use a native `TabView` with a `NavigationSplitView` in each tab. Search uses the system search role. The tab bar minimizes when scrolling down and hides in compact detail views. On an unfolded Duo the system moves tabs to the right edge, with Next Comment under Share.
* iPad uses a three-column `NavigationSplitView`. It starts with the list and detail visible. The leading button opens the destination sidebar and selecting a row closes it. In narrow windows, each column can occupy the whole window.

A change in width keeps the selected destination. Each destination owns its detail root, pushed screens, preferred compact column, browser controllers, comment models and scroll anchors. When a Duo folds or unfolds with a detail selected, the active tab rebuilds its split view so UIKit recreates the shared vertical toolbar. Inactive tabs and a feed being browsed keep their existing views. Comments restore the top visible row when the detail navigation bar changes orientation.

On iOS 27.3 and later, In-App Browser presents external web links in `SFSafariViewController` so Safari can apply the user's Adaptive Dark Mode preference. With Reader off, `SafariPresenter` presents [Safari beside the feed](images/safari-beside-feed.png) at regular width and keeps the same Safari controller across Duo folds. Dismissing Safari returns to the feed or comments underneath. Older systems keep the detail browser. Reader uses Safari at either width. Hacker News item links stay in comments.

At regular width, Embedded Browser story links use the same `EmbeddedWebView` detail browser as other web links, with system browser toolbar items and no draggable comments panel. Comment selections show `CommentsView` directly in the detail column. A system-colored separator marks the list boundary. The two-column phone layout retains the native list toggle. At compact width, Embedded Browser uses the custom story browser and comments panel. Cached browser controllers and comment models remain above the compact/regular navigation-host boundary.

WebKit handles back and forward edge swipes in the embedded browser. When a previous page is available, the navigation stack yields its back gesture to WebKit. On the first page or with comments expanded, swiping back closes the compact browser. The web view stays within the horizontal safe area while its container passes touches from the screen edges to WebKit.

The embedded browser offers [Reader mode](images/embedded-reader.png) (`App/Reader/`) powered by Defuddle (MIT) running in an isolated `WKContentWorld`. A lightweight DOM heuristic decides whether to show the Reader toggle in the floating compact bar, the iPad/wide navigation toolbar, and the iPhone Duo native story toolbar. Tapping Reader extracts the live DOM on demand and displays the formatted article (with JavaScript disabled, a strict CSP, dark mode, and live app Text Size scaling) in a second `WKWebView` stacked over the page so leaving Reader restores scroll position and state without reloading. Edge swipes in Reader navigate the underlying page history, and links open in the underlying page.

The custom story browser reads `toolbarVerticalEdge` on iOS 27.1+ to adopt native vertical toolbar items on iPhone Duo. Individual symbol actions use `axisBehavior(.verticalPreferred)`; the system owns placement and overflow. Standard iPhones keep the floating browser controls and comments toolbar. On iOS 27.1 and later, iPhone Duo uses native toolbar items in both toolbar orientations. The vertical presentation keeps comments inside the toolbar-safe viewport. On iPhone, the dedicated Show Comments/Show Article toolbar button is available only on iPhone Duo, including its regular-width detail view. In this presentation, the panel's top corner radius follows expansion progress to zero at full height, and the top content inset reserves only the drag-handle area plus the physical safe inset, without a horizontal navigation-bar allowance.

## Action Extension

The action extension is "Open in Hackers." It accepts one shared web URL and only handles Hacker News item URLs from `news.ycombinator.com` with an `id` query item.

The extension flow is:

1. `OpenInViewController` reads the shared `public.url`.
2. If the URL is a Hacker News item URL, it opens `com.weiranzhang.Hackers://item?id=<id>`.
3. The main app handles that custom scheme in `NavigationStore` and opens the matching discussion in Feed.
4. Unsupported URLs reveal the extension's error label instead of opening the app.

Keep the action extension's `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` aligned with the main app target during releases.

## Data And Persistence

Settings use `UserDefaults` through `UserDefaultsProtocol` for testability. Current keys include `tapToOpen`, `safariReaderMode`, `linkBrowserMode`, `ShowThumbnails`, `RememberFeedCategory`, `LastFeedCategory`, `textSize`, `compactFeedDesign`, `readPostsDisplay`, and `SwipeToCollapseThreads`. `openInDefaultBrowser` and `DimReadPosts` are legacy keys migrated into `linkBrowserMode` and `readPostsDisplay`.

Bookmarks use `NSUbiquitousKeyValueStore` under `Bookmarks.posts`. Stored bookmark entries include enough post metadata to render the Bookmarks feed offline from HN feed pages, plus optional vote links and the bookmark timestamp used for recency ordering.

Read state uses `NSUbiquitousKeyValueStore` under `ReadStatus.posts`. It stores recent read IDs with timestamps and trims to 5,000 entries. The repository checks stored bytes before each read or mutation and reuses decoded entries only while those bytes are unchanged. Bookmark, read-status, history and story-filter repositories preserve malformed stored payloads and their last valid snapshots, refusing writes until valid data returns. Story filters use `NSUbiquitousKeyValueStore` under `StoryFilters.rules` (separate phrase and domain lists) and mirror to the app group for the Stories widget. Feed and search rows are annotated from read state, and `readPostsDisplay` (`show`, `dim`, or `hide`) controls whether read rows are shown normally, visually dimmed, or hidden on feed load/refresh (while staying visible and dimmed in Bookmarks, Search, and profiles); story filters hide matching titles (whole words/phrases ignoring case and accents) and domains (including subdomains) across story feeds and the Stories widget while leaving Bookmarks, History, profiles, and search unaffected. Shared controllers refresh external changes without applying snapshots invalidated by local mutations; generic bookmark changes update Feed and Comments annotations.

Browsing history uses `NSUbiquitousKeyValueStore` under `History.posts` in a separate `HistoryRepository` modelled on bookmarks. It keeps compact story metadata and opening times (title, URL, age, score, comment count, author, post type, and opened date) for at most 500 stories, newest first, and omits post bodies and vote links to respect the shared 1 MB key-value budget. Reopening a story moves it to the top without duplicating it; history is never backfilled from read IDs. `FeedViewModel.markPostRead` records visits from feed, search, profiles, and widgets, while links that open by HN item ID record once the thread resolves. Clearing history in Settings leaves read state and bookmarks untouched.

`App/ReplyInbox.swift` keeps a separate Application Support snapshot per account with the discovery index, recent replies, unread items and subscription choices. The first sync establishes a local cutoff so importing older pages stays quiet. Reply read IDs and the Mark All as Read timestamp merge through `NSUbiquitousKeyValueStore` under `Replies.read.<username>`. UI tests exercise the parser through `ReplyFixture` with disk writes and iCloud disabled.

Authentication stores only the HN username in `UserDefaults`; the authenticated session itself is held by shared HN cookies in `HTTPCookieStorage`. Networking deliberately preserves shared cookie behavior so login, voting, and page fetches see the same session.

WhatsNew stores the last shown version in a dedicated `com.weiran.hackers.whatsnew` defaults suite. Cache clearing removes `URLCache.shared` responses and best-effort temporary files; cache usage includes Library/Caches and the temporary directory.

## Design System

Shared UI belongs in `Packages/DesignSystem/Sources/DesignSystem`.

Use existing components before creating feature-local variants:

* `PostDisplayView`
* `ThumbnailView`
* `VoteButton`
* `VoteIndicator`
* `VotingContextMenuItems`
* `AppTextField`
* `AppStateViews`
* `AppColors`
* `TextScaling`

Feature-specific layout belongs in the feature package. Reusable visual primitives belong in `DesignSystem`.

Design-system conventions:

* Use `PostDisplayView` for post rows, post headers, metadata pills, thumbnail behavior, matched geometry IDs, bookmark controls, and read-state dimming.
* Use `PostPillView`/pill helpers for score, comments, and bookmark controls so active/inactive colors and numeric transitions stay consistent.
* Use `VoteButton` for standalone voting controls and preserve its accessibility labels, hints, disabled state, and loading behavior.
* Use `AppLoadingStateView`, `AppEmptyStateView`, and `ToastBanner` for shared loading, empty, and toast states.
* Use `AppColors` and asset-backed tint/upvoted colors instead of feature-local color constants.
* Use `.scaledFont(...)` and `.textScaling(for:)` for app text that should respect the in-app text-size setting. Plain `.font(...)` is fine only when the text should ignore that setting.
* Keep reusable view primitives free of feature-specific navigation, repository, or dependency-container access.

## Hacker News Integration

The app primarily works against Hacker News HTML endpoints and parses them into domain models. This makes parser tests important: small HN markup changes can break behavior without compiler errors.

Common integration areas:

* Feed/category loading
* Comment tree parsing
* Voting links and optimistic voting state
* Authentication/session handling
* Bookmarks and search
* External link and in-app browser handling

Endpoint patterns:

* Feed pages use `https://news.ycombinator.com/<postType>?p=<page>` for most categories.
* Best's 2-day range uses the default `/best?p=<page>` endpoint (Hacker News currently describes `/best` as the last 48 hours). Day and Week use `https://news.ycombinator.com/best?h=24` and `?h=168`, adding `&p=<page>` after the first page.
* Newest, Jobs and Pool use `https://news.ycombinator.com/<postType>?next=<lastPostId>`.
* Active uses `https://news.ycombinator.com/active?p=<page>`.
* Story/comment pages use `https://news.ycombinator.com/item?id=<id>`.
* Login posts to `https://news.ycombinator.com/login`.
* Voting follows parsed `vote?id=...&how=up` and `vote?id=...&how=un` links.

`PostRepository` parses HN HTML with SwiftSoup. Keep parser changes covered by focused fixtures for title rows, subtext rows, Ask/Show/job variants, top text, comment indentation, parent/on-story links, hidden vote arrows, explicit unvote links, and pagination.

Search is the exception to HN HTML scraping. `SearchRepository` uses the Algolia HN API:

* popular search: `https://hn.algolia.com/api/v1/search`
* recent search: `https://hn.algolia.com/api/v1/search_by_date`

Search requests use `tags=story` or `tags=story,author_<username>`, page/hits-per-page parameters, and optional `created_at_i` numeric filters for date ranges.

## UI Test Fixtures

UI tests do not hit live Hacker News by default. `App/UITesting/UITestingBootstrap.swift` installs dependency overrides only when `HACKERS_UI_TESTING=1` is set.

The fixture layer provides deterministic posts, comments, search results, settings, bookmarks, read-state, authentication, voting, article content, and WhatsNew behavior. A typed launch configuration shared by the app and UI-test targets validates the fixture profile, browser mode, initial route, post ID, story presentation, article source, read-state options, and thumbnail option. Unknown keys, invalid values, unavailable fixture posts/articles, and incompatible route options fail at launch.

Functional UI tests use stable, state-specific accessibility identifiers, but assert hittability and stable, meaningful viewport intersection rather than treating hierarchy existence as visibility. This proves functional presentation, while screenshots remain the source of truth for visual claims. Browsing-history UI tests can select an isolated persistent Application Support store with `UITEST_HISTORY_STORAGE` so history survives a relaunch without leaking into other tests. The `HackersScreenshotTests` class is separate manual capture orchestration, excluded from automatic smoke and full runs, and uses the deterministic `marketing` fixture profile through the same typed `HACKERS_UI_*` launch contract.

## What Not To Reintroduce

The previous docs included historical migration plans, generated API listings, and broad status reports. Those are intentionally removed. Keep future documentation focused on current behavior and durable operational knowledge.
