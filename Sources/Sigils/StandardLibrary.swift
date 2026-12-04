import Foundation

public enum StandardLibrary {
    public static var grimoireURL: URL? {
        Bundle.module.url(forResource: "Grimoire", withExtension: nil)
    }
}
