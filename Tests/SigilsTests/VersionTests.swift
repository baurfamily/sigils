import Testing
import Sigils

@Test func languageVersionUsesTheCurrentRelease() {
    #expect(SigilsVersion.language == "0.3.0")
    #expect(SigilsVersion.tooling == "0.3.0")
}
