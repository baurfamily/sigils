import Testing
import Sigils

@Test func languageVersionUsesTheCurrentRelease() {
    #expect(SigilsVersion.language == "0.3.1")
    #expect(SigilsVersion.tooling == "0.3.1")
}
