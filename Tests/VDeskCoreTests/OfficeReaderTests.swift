import CoreGraphics
import Testing
@testable import VDeskCore

@Suite struct OfficeReaderTests {
    let excel = "com.microsoft.Excel"
    let pid: Int32 = 42

    func setup() -> (FakeSpaces, FakeDocumentReader, FakeWindowReader) {
        let spaces = FakeSpaces()
        spaces.addApp(pid: pid, bundleID: excel, name: "Excel", windows: [])
        return (spaces, FakeDocumentReader(), FakeWindowReader())
    }

    func window(_ id: UInt32, _ title: String) -> OfficeWindow {
        OfficeWindow(id: id, title: title, frame: CGRect(x: 100, y: 30, width: 800, height: 600))
    }

    @Test func readAttachesPlacementToMatchingWindow() async {
        let (spaces, docs, windows) = setup()
        docs.set(excel, [OfficeDocument(name: "A.xlsx", fullName: "https://x/A.xlsx")])
        windows.set(pid, [window(7, "A")])
        spaces.setSpaces(ofWindow: 7, [spaces.desktop(3).id])
        let read = await OfficeReader.read(bundleID: excel, pid: pid, documents: docs, windows: windows, spaces: spaces)
        let placement = read?.first?.placement
        #expect(placement?.desktop.globalNumber == 3)
        #expect(placement?.frame == Frame(x: 100, y: 30, width: 800, height: 600))
        #expect(placement?.displaySet == spaces.displaySet)
    }

    @Test func readKeepsUnmatchedDocumentWithoutPlacement() async {
        let (spaces, docs, windows) = setup()
        docs.set(excel, [OfficeDocument(name: "A.xlsx", fullName: "https://x/A.xlsx")])
        windows.set(pid, [window(7, "Something else")])
        let read = await OfficeReader.read(bundleID: excel, pid: pid, documents: docs, windows: windows, spaces: spaces)
        #expect(read == [ReadDocument(name: "A.xlsx", fullName: "https://x/A.xlsx", placement: nil)])
    }

    @Test func readGivesPlacementNilForWindowOffDesktop() async {
        let (spaces, docs, windows) = setup()
        docs.set(excel, [OfficeDocument(name: "A.xlsx", fullName: "https://x/A.xlsx")])
        windows.set(pid, [window(7, "A")])
        let read = await OfficeReader.read(bundleID: excel, pid: pid, documents: docs, windows: windows, spaces: spaces)
        #expect(read?.first?.placement == nil)
    }

    @Test func readSkipsUnsavedDocument() async {
        let (spaces, docs, windows) = setup()
        docs.set(excel, [OfficeDocument(name: "Arbeidsbok1", fullName: ""),
                         OfficeDocument(name: "A.xlsx", fullName: "/Users/x/A.xlsx")])
        let read = await OfficeReader.read(bundleID: excel, pid: pid, documents: docs, windows: windows, spaces: spaces)
        #expect(read?.map(\.name) == ["A.xlsx"])
    }

    @Test func readReturnsNilWhenDocumentsFail() async {
        let (spaces, docs, windows) = setup()
        docs.set(excel, nil)
        let read = await OfficeReader.read(bundleID: excel, pid: pid, documents: docs, windows: windows, spaces: spaces)
        #expect(read == nil)
    }

    @Test func twoDocumentsDoNotShareOneWindow() async {
        let (spaces, docs, windows) = setup()
        docs.set(excel, [OfficeDocument(name: "A.xlsx", fullName: "https://x/A.xlsx"),
                         OfficeDocument(name: "A.xlsm", fullName: "https://x/A.xlsm")])
        windows.set(pid, [window(7, "A")])
        spaces.setSpaces(ofWindow: 7, [spaces.desktop(3).id])
        let read = await OfficeReader.read(bundleID: excel, pid: pid, documents: docs, windows: windows, spaces: spaces)
        #expect(read?.compactMap(\.placement).count == 1)
    }

    @Test func exactTitleWinsOverSuffixVariant() async {
        let (spaces, docs, windows) = setup()
        // "Plan.xlsx" must not take the window of "Plan - Kopi.xlsx", whatever the order.
        docs.set(excel, [OfficeDocument(name: "Plan.xlsx", fullName: "https://x/Plan.xlsx"),
                         OfficeDocument(name: "Plan - Kopi.xlsx", fullName: "https://x/Plan - Kopi.xlsx")])
        windows.set(pid, [window(5, "Plan - Kopi"), window(9, "Plan")])
        spaces.setSpaces(ofWindow: 5, [spaces.desktop(2).id])
        spaces.setSpaces(ofWindow: 9, [spaces.desktop(4).id])
        let read = await OfficeReader.read(bundleID: excel, pid: pid, documents: docs, windows: windows, spaces: spaces)
        #expect(read?.map { $0.placement?.desktop.globalNumber } == [4, 2])
    }

    @Test func suffixVariantStillMatchesWhenNoExactTitle() async {
        let (spaces, docs, windows) = setup()
        docs.set(excel, [OfficeDocument(name: "Plan.xlsx", fullName: "https://x/Plan.xlsx")])
        windows.set(pid, [window(5, "Plan [Skrivebeskyttet]")])
        spaces.setSpaces(ofWindow: 5, [spaces.desktop(2).id])
        let read = await OfficeReader.read(bundleID: excel, pid: pid, documents: docs, windows: windows, spaces: spaces)
        #expect(read?.first?.placement?.desktop.globalNumber == 2)
    }
}
