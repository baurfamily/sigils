import Foundation

public enum StandardLibrary {
    public static var grimoireURL: URL? {
        if let bundleURL = Bundle.main.url(
            forResource: "Sigils_Sigils", withExtension: "bundle"
        ), let packagedBundle = Bundle(url: bundleURL) {
            return packagedBundle.url(forResource: "Grimoire", withExtension: nil)
        }
        return Bundle.module.url(forResource: "Grimoire", withExtension: nil)
    }
}
