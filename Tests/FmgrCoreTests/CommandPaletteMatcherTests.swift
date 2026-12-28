import Testing
@testable import FmgrCore

@Suite("CommandPaletteMatcher")
struct CommandPaletteMatcherTests {
    private let sampleItems: [CommandPaletteItem] = [
        CommandPaletteItem(id: "1", title: "Toggle Split Pane", sectionPath: "View", shortcutDisplay: "⌘\\"),
        CommandPaletteItem(id: "2", title: "Compare Panes", sectionPath: "View", shortcutDisplay: "⌃⌘D"),
        CommandPaletteItem(id: "3", title: "Group by Date Modified", sectionPath: "View → Sort By"),
        CommandPaletteItem(id: "4", title: "Reset Layout Proportions", sectionPath: "View", shortcutDisplay: "⌃⌘0"),
        CommandPaletteItem(id: "5", title: "Split", sectionPath: "File", isEnabled: false),
        CommandPaletteItem(id: "6", title: "Name", sectionPath: "View → Sort By"),
        CommandPaletteItem(id: "7", title: "Quick Jump…", sectionPath: "Go", shortcutDisplay: "⌘K"),
        CommandPaletteItem(id: "8", title: "새 폴더 만들기", sectionPath: "File"),
    ]

    @Test("empty query preserves original order with enabled items first")
    func emptyQueryOrder() {
        let result = CommandPaletteMatcher.filter(items: sampleItems, query: "   ")
        #expect(result.count == sampleItems.count)
        #expect(result.last?.id == "5")
        #expect(result.dropLast().map(\.id) == ["1", "2", "3", "4", "6", "7", "8"])
    }

    @Test("ranks exact, prefix, word boundary, substring, section match, title fuzzy, and section fuzzy in order")
    func rankingTiers() {
        let items = [
            CommandPaletteItem(id: "secFuz", title: "Alpha", sectionPath: "Show Order Tabs"),
            CommandPaletteItem(id: "fuz", title: "Show Order Tabs", sectionPath: "View"),
            CommandPaletteItem(id: "secSub", title: "Beta", sectionPath: "Unsorted Group"),
            CommandPaletteItem(id: "sec", title: "Gamma", sectionPath: "View → Sort By"),
            CommandPaletteItem(id: "sub", title: "Unsorted", sectionPath: "View"),
            CommandPaletteItem(id: "bnd", title: "Date Sort", sectionPath: "View"),
            CommandPaletteItem(id: "pre", title: "Sort By Name", sectionPath: "View"),
            CommandPaletteItem(id: "ex", title: "Sort", sectionPath: "View"),
        ]
        let ranked = CommandPaletteMatcher.filter(items: items, query: "sort")
        #expect(ranked.map(\.id) == ["ex", "pre", "bnd", "sub", "sec", "secSub", "fuz", "secFuz"])
    }

    @Test("query sort ranks View → Sort By items strictly above sparse cross-word fuzzy Reset Layout Proportions")
    func sortRanksSectionHitsAboveSparseFuzzy() {
        let items = [
            CommandPaletteItem(id: "reset", title: "Reset Layout Proportions", sectionPath: "View", shortcutDisplay: "⌃⌘0"),
            CommandPaletteItem(id: "name", title: "Name", sectionPath: "View → Sort By"),
            CommandPaletteItem(id: "date", title: "Date Modified", sectionPath: "View → Sort By"),
            CommandPaletteItem(id: "size", title: "Size", sectionPath: "View → Sort By"),
            CommandPaletteItem(id: "kind", title: "Kind", sectionPath: "View → Sort By"),
            CommandPaletteItem(id: "group", title: "Group by Date Modified", sectionPath: "View → Sort By"),
        ]
        let ranked = CommandPaletteMatcher.filter(items: items, query: "sort")
        #expect(ranked.map(\.id) == ["name", "date", "size", "kind", "group", "reset"])
    }

    @Test("supports multi-token AND matching across title and sectionPath")
    func multiTokenAndSectionFallback() {
        let hits = CommandPaletteMatcher.filter(items: sampleItems, query: "sort name")
        #expect(hits.map(\.id) == ["6"])

        let dateHits = CommandPaletteMatcher.filter(items: sampleItems, query: "view date")
        #expect(dateHits.map(\.id) == ["3"])
    }

    @Test("matches Korean NFC/NFD queries and returns empty on no match")
    func unicodeAndNoMatch() {
        let nfdQuery = "새 폴더".decomposedStringWithCanonicalMapping
        let hits = CommandPaletteMatcher.filter(items: sampleItems, query: nfdQuery)
        #expect(hits.map(\.id) == ["8"])
        #expect(CommandPaletteMatcher.filter(items: sampleItems, query: "zzzz-missing").isEmpty)
    }

    @Test("breaks ties deterministically by original index and prioritizes enabled items")
    func tieBreakingAndEnabledPriority() {
        let items = [
            CommandPaletteItem(id: "a", title: "Open Beta", sectionPath: "File", isEnabled: false),
            CommandPaletteItem(id: "b", title: "Open Beta", sectionPath: "File", isEnabled: true),
            CommandPaletteItem(id: "c", title: "Open Beta", sectionPath: "File", isEnabled: true),
        ]
        let ranked = CommandPaletteMatcher.filter(items: items, query: "open beta")
        #expect(ranked.map(\.id) == ["b", "c", "a"])
    }
}
