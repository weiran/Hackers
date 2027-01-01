public enum AccessibilityIdentifier {
    public enum Feed {
        public static let list = "feed.list"
        public static let searchResults = "search.results"
        public static let accountMenu = "feed.account.menu"
        public static let filtersButton = "feed.filters"
        public static let manageFilters = "feed.manageFilters"
        public static let historyList = "history.list"
        public static let settingsButton = "settings.button"
        public static let searchSortMenu = "search.sort.menu"
        public static let searchAuthor = "search.author"
        public static let authorField = "search.author.field"
        public static let clearSearchAuthor = "search.author.clear"
        public static let searchDateMenu = "search.date.menu"
        public static let bestRangeMenu = "feed.bestRange.menu"

        public static func category(_ value: String) -> String {
            "feed.category.\(value)"
        }

        public static func bestRange(_ value: String) -> String {
            "feed.bestRange.\(value)"
        }

        public static func post(_ id: Int) -> String {
            "feed.post.\(id)"
        }

        public static let whatsNewPanel = "feed.whatsNewPanel"
        public static let whatsNewPanelDismiss = "feed.whatsNewPanel.dismiss"
        public static let allCaughtUp = "feed.allCaughtUp"
        public static let showReadPosts = "feed.showReadPosts"
        public static let allFilteredOut = "feed.allFilteredOut"
    }

    public enum Settings {
        public static let form = "settings.form"
        public static let account = "settings.account"
        public static let close = "settings.close"
        public static let showThumbnails = "settings.showThumbnails"
        public static let tapToOpen = "settings.tapToOpen"
        public static let compactFeed = "settings.compactFeed"
        public static let linkBrowserMode = "settings.linkBrowserMode"
        public static let safariReaderMode = "settings.safariReaderMode"
        public static let readPostsDisplay = "settings.readPostsDisplay"
        public static let filters = "settings.filters"
        public static let swipeCollapseThreads = "settings.swipeCollapseThreads"
        public static let showNextCommentButton = "settings.showNextCommentButton"
        public static let clearHistory = "settings.clearHistory"
    }

    public enum Filters {
        public static let list = "filters.list"
        public static let addPhrase = "filters.addPhrase"
        public static let addDomain = "filters.addDomain"
        public static let phraseField = "filters.phraseField"
        public static let domainField = "filters.domainField"

        public static func phrase(_ value: String) -> String {
            "filters.phrase.\(value)"
        }

        public static func domain(_ value: String) -> String {
            "filters.domain.\(value)"
        }
    }

    public enum Toast {
        public static let banner = "toast.banner"
        public static let action = "toast.action"
    }

    public enum Login {
        public static let close = "login.close"
        public static let username = "login.username"
        public static let password = "login.password"
        public static let signIn = "login.signIn"
    }

    public enum Comments {
        public static let list = "comments.list"
        public static let nextCommentButton = "comments.nextCommentButton"

        public static let composerCollapsed = "comments.composer.collapsed"
        public static let composerExpanded = "comments.composer.expanded"
        public static let composerEditor = "comments.composer.editor"
        public static let composerCancel = "comments.composer.cancel"
        public static let composerPost = "comments.composer.post"
        public static let composerSpinner = "comments.composer.spinner"
        public static let composerReplyLabel = "comments.composer.replyLabel"
        public static let composerError = "comments.composer.error"
        public static let discardDraftAlert = "comments.composer.discardDraftAlert"
        public static let outcomeUnknownAlert = "comments.composer.outcomeUnknownAlert"

        public static func comment(_ id: Int) -> String {
            "comments.comment.\(id)"
        }

        public static func collapseThreadAction(_ id: Int) -> String {
            "comments.collapseThreadAction.\(id)"
        }

        public static func vote(_ id: Int) -> String {
            "comments.vote.\(id)"
        }

        public static func reply(_ id: Int) -> String {
            "comments.reply.\(id)"
        }
    }

    public enum Browser {
        public static let view = "browser.view"
        public static let reader = "browser.reader"
        public static let fixtureArticle = "browser.fixtureArticle"
        public static let missingFixtureArticle = "browser.fixtureArticle.missing"
        public static let commentsSheetHandle = "browser.commentsSheet.handle"
        public static let collapsedCommentsHeader = "browser.commentsSheet.collapsedHeader"
        public static let expandedCommentsTitle = "browser.commentsSheet.expandedTitle"
    }
}
