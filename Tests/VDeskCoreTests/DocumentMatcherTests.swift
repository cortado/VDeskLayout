import CoreGraphics
import Testing
@testable import VDeskCore

@Suite struct DocumentMatcherTests {
    @Test func matchesNameWithoutExtension() {
        #expect(DocumentMatcher.matches(windowTitle: "Roadmap_v0.5", documentName: "Roadmap_v0.5.xlsx"))
    }
    @Test func matchesExactName() {
        #expect(DocumentMatcher.matches(windowTitle: "Notat.docx", documentName: "Notat.docx"))
    }
    @Test func matchesTitleWithSuffix() {
        #expect(DocumentMatcher.matches(windowTitle: "Notat [Skrivebeskyttet]", documentName: "Notat.docx"))
        #expect(DocumentMatcher.matches(windowTitle: "Notat - Kompatibilitetsmodus", documentName: "Notat.docx"))
    }
    @Test func rejectsDifferentDocument() {
        #expect(!DocumentMatcher.matches(windowTitle: "Notat 2", documentName: "Notat.docx"))
    }
    @Test func rejectsPrefixOfLongerName() {
        #expect(!DocumentMatcher.matches(windowTitle: "Roadmap_v0.5", documentName: "Roadmap_v0.xlsx"))
    }
    @Test func isCaseInsensitive() {
        #expect(DocumentMatcher.matches(windowTitle: "notat", documentName: "Notat.docx"))
    }
    @Test func frameRoundTripsCGRect() {
        let rect = CGRect(x: 577, y: 30, width: 1939, height: 1351)
        #expect(Frame(rect).rect == rect)
    }
}
