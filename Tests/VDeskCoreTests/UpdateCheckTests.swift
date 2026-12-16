import Foundation
import Testing
@testable import VDeskCore

@Suite struct UpdateCheckTests {
    @Test func comparesVersions() {
        #expect(AppVersion("2.2.0") > AppVersion("2.1.0"))
        #expect(AppVersion("v2.10.0") > AppVersion("2.9.1"))
        #expect(AppVersion("2.1") == AppVersion("2.1.0"))
        #expect(!(AppVersion("2.1.0") > AppVersion("2.1.0")))
        #expect(AppVersion("2.0.0-beta") == AppVersion("2.0.0"))
    }

    let json = #"{"tag_name":"v2.2.0","html_url":"https://github.com/cortado/VDeskLayout/releases/tag/v2.2.0","draft":false,"prerelease":false}"#

    @Test func reportsNewerRelease() async {
        let release = await UpdateCheck.newerRelease(than: "2.1.0") { Data(self.json.utf8) }
        #expect(release?.version == "2.2.0")
        #expect(release?.url.absoluteString == "https://github.com/cortado/VDeskLayout/releases/tag/v2.2.0")
    }

    @Test func ignoresSameOrOlderRelease() async {
        #expect(await UpdateCheck.newerRelease(than: "2.2.0") { Data(self.json.utf8) } == nil)
        #expect(await UpdateCheck.newerRelease(than: "3.0.0") { Data(self.json.utf8) } == nil)
    }

    @Test func ignoresDraftsAndPrereleases() async {
        let pre = json.replacingOccurrences(of: #""prerelease":false"#, with: #""prerelease":true"#)
        #expect(await UpdateCheck.newerRelease(than: "2.1.0") { Data(pre.utf8) } == nil)
    }

    @Test func failuresGiveNil() async {
        struct Offline: Error {}
        #expect(await UpdateCheck.newerRelease(than: "2.1.0") { throw Offline() } == nil)
        #expect(await UpdateCheck.newerRelease(than: "2.1.0") { Data("not json".utf8) } == nil)
    }

    @Test func checksAtMostDaily() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(UpdateCheck.isDue(lastCheck: nil, now: now))
        #expect(!UpdateCheck.isDue(lastCheck: now.addingTimeInterval(-3600), now: now))
        #expect(UpdateCheck.isDue(lastCheck: now.addingTimeInterval(-86_400), now: now))
    }
}
