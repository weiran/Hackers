public enum UITestFixtureReference {
    public static let screenshotPostID = 48_350_598
    public static let longCommentsPostID = 48_345_840
    public static let largeCommentsPostID = 48_399_999
    public static let searchOnlyPostID = 48_400_101
    public static let secondPagePostID = 48_400_202
    public static let jobPostID = 48_000_301
    public static let askPostID = 48_000_101

    public static let firstPagePostIDs: [Int] = [
        48_345_248, 48_347_354, 48_345_840, screenshotPostID, 48_349_527,
        48_353_497, 48_346_257, 48_348_864, 48_350_149, 48_345_896,
        48_345_282, 48_344_961, 48_349_487, 48_345_694, 48_352_939,
        48_350_131, 48_347_153, 48_340_411, 48_352_627, 48_343_683,
        48_346_693, 48_345_090
    ]

    public static let firstLongCommentID = 48_346_154
    public static let secondLongRootCommentID = 48_354_612
    public static let collapsibleRootCommentID = 48_348_985
    public static let collapsibleChildCommentID = 48_349_298
    public static let firstScreenshotCommentID = 48_354_262
    public static let secondReplyTargetCommentID = 48_353_305
    public static let firstNestedReplyID = 48_353_877
    public static let secondNestedReplyID = 48_353_928

    /// Deterministic server-assigned id for comments submitted through the
    /// UI-test fixture use case.
    public static let submittedCommentID = 49_390_001
    public static let laterScreenshotCommentID = 48_354_415
    public static let firstLargeCommentID = 49_000_000
    public static let largeCollapsibleRootCommentID = 49_000_003
    public static let largeCollapsibleChildCommentID = 49_000_004
    public static let largeDeepReplyID = 49_000_009

    public static let bestDayFirstPostID = 48_510_101
    public static let bestDaySecondPagePostID = 48_510_201
    public static let bestWeekFirstPostID = 48_520_101
    public static let bestWeekSecondPagePostID = 48_520_201
    public static let bestMonthFirstPostID = 48_530_101
    public static let bestMonthSecondPagePostID = 48_530_201
    public static let bestYearFirstPostID = 48_540_101
    public static let bestYearSecondPagePostID = 48_540_201
    public static let bestMonthUpvoteScore = 4_321
}

/// Darwin notifications a UI test posts to simulate the window's horizontal size class
/// changing, as happens when an iPhone Duo folds or unfolds. Neither XCUITest nor `simctl`
/// can fold the simulator, so the app applies the same trait change itself.
public enum UITestSizeClassNotification {
    public static let regular = "com.weiranzhang.Hackers.uitest.horizontalSizeClass.regular"
    public static let compact = "com.weiranzhang.Hackers.uitest.horizontalSizeClass.compact"
}
