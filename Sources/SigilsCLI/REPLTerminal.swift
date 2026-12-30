import Foundation
import SigilsCLICore
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(WinSDK)
import WinSDK
#endif

enum REPLInput: Equatable, Sendable {
    case command(REPLLineEditor.Command)
    case endOfInput
    case timeout
}

final class REPLTerminal {
    private var restored = false

    #if canImport(Darwin) || canImport(Glibc)
    private var originalMode: termios
    #elseif canImport(WinSDK)
    private let inputHandle: HANDLE
    private let originalMode: DWORD
    #endif

    init?() {
        #if canImport(Darwin) || canImport(Glibc)
        var originalMode = termios()
        guard isatty(STDIN_FILENO) != 0,
              tcgetattr(STDIN_FILENO, &originalMode) == 0 else {
            return nil
        }
        self.originalMode = originalMode
        var rawMode = originalMode
        rawMode.c_iflag &= ~tcflag_t(BRKINT | ICRNL | INPCK | ISTRIP | IXON)
        rawMode.c_lflag &= ~tcflag_t(ECHO | ICANON | IEXTEN | ISIG)
        rawMode.c_cflag |= tcflag_t(CS8)
        guard tcsetattr(STDIN_FILENO, TCSAFLUSH, &rawMode) == 0 else {
            return nil
        }
        #elseif canImport(WinSDK)
        let handle = GetStdHandle(STD_INPUT_HANDLE)
        var mode: DWORD = 0
        guard let inputHandle = handle, GetConsoleMode(inputHandle, &mode) != 0 else {
            return nil
        }
        self.inputHandle = inputHandle
        originalMode = mode
        mode &= ~(ENABLE_ECHO_INPUT | ENABLE_LINE_INPUT | ENABLE_PROCESSED_INPUT)
        guard SetConsoleMode(inputHandle, mode) != 0 else {
            return nil
        }
        #else
        return nil
        #endif
        enableBracketedPaste()
    }

    deinit {
        restore()
    }

    func readInput() -> REPLInput {
        readInputBlocking()
    }

    func readInput(timeoutMilliseconds: Int32) -> REPLInput {
        #if canImport(Darwin) || canImport(Glibc)
        var descriptor = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
        let result = poll(&descriptor, 1, timeoutMilliseconds)
        if result == 0 { return .timeout }
        if result < 0 { return .endOfInput }
        #elseif canImport(WinSDK)
        let result = WaitForSingleObject(inputHandle, DWORD(timeoutMilliseconds))
        if result == WAIT_TIMEOUT { return .timeout }
        if result != WAIT_OBJECT_0 { return .endOfInput }
        #endif
        return readInputBlocking()
    }

    private func readInputBlocking() -> REPLInput {
        guard let first = readByte() else { return .endOfInput }
        switch first {
        case 0x01:
            return .command(.moveToStart)
        case 0x03:
            return .command(.cancel)
        case 0x04:
            return .command(.endOfTransmission)
        case 0x05:
            return .command(.moveToEnd)
        case 0x08, 0x7F:
            return .command(.deleteBackward)
        case 0x0C:
            return .command(.clear)
        case 0x0A, 0x0D:
            return .command(.submit)
        case 0x1A:
            #if os(Windows)
            guard let terminator = readByte() else { return .endOfInput }
            if terminator == 0x0A || terminator == 0x0D {
                return .command(.endOfTransmission)
            }
            return decodeUTF8(startingWith: terminator)
            #else
            return decodeUTF8(startingWith: first)
            #endif
        case 0x1B:
            return readEscapeSequence()
        default:
            return decodeUTF8(startingWith: first)
        }
    }

    func restore() {
        guard !restored else { return }
        restored = true
        disableBracketedPaste()
        #if canImport(Darwin) || canImport(Glibc)
        _ = tcsetattr(STDIN_FILENO, TCSANOW, &originalMode)
        #elseif canImport(WinSDK)
        _ = SetConsoleMode(inputHandle, originalMode)
        #endif
    }

    func size() -> REPLTerminalSize? {
        #if canImport(Darwin)
        var size = winsize()
        guard ioctl(STDOUT_FILENO, TIOCGWINSZ, &size) == 0,
              size.ws_col > 0, size.ws_row > 0 else {
            return nil
        }
        return REPLTerminalSize(columns: Int(size.ws_col), rows: Int(size.ws_row))
        #elseif canImport(Glibc)
        var size = winsize()
        guard ioctl(STDOUT_FILENO, UInt(TIOCGWINSZ), &size) == 0,
              size.ws_col > 0, size.ws_row > 0 else {
            return nil
        }
        return REPLTerminalSize(columns: Int(size.ws_col), rows: Int(size.ws_row))
        #elseif canImport(WinSDK)
        var info = CONSOLE_SCREEN_BUFFER_INFO()
        guard let output = GetStdHandle(STD_OUTPUT_HANDLE),
              GetConsoleScreenBufferInfo(output, &info) != 0 else {
            return nil
        }
        return REPLTerminalSize(
            columns: Int(info.srWindow.Right - info.srWindow.Left + 1),
            rows: Int(info.srWindow.Bottom - info.srWindow.Top + 1)
        )
        #else
        return nil
        #endif
    }

    func supportsColor() -> Bool {
        Self.standardOutputSupportsColor()
    }

    static func standardOutputSupportsColor() -> Bool {
        let environment = ProcessInfo.processInfo.environment
        guard environment["NO_COLOR"] == nil,
              environment["CLICOLOR"] != "0" else {
            return false
        }
        if environment["FORCE_COLOR"] != nil { return true }
        if let term = environment["TERM"], term.lowercased() == "dumb" { return false }
        #if canImport(Darwin) || canImport(Glibc)
        return isatty(STDOUT_FILENO) != 0
        #elseif canImport(WinSDK)
        var mode: DWORD = 0
        return GetConsoleMode(GetStdHandle(STD_OUTPUT_HANDLE), &mode) != 0
        #else
        return false
        #endif
    }

    private func readEscapeSequence() -> REPLInput {
        guard let prefix = readByte() else { return .endOfInput }
        if prefix == 0x4F {
            guard let key = readByte() else { return .endOfInput }
            return command(forCursorKey: key)
        }
        guard prefix == 0x5B else {
            return decodeUTF8(startingWith: prefix)
        }

        var sequence: [UInt8] = []
        while let byte = readByte() {
            sequence.append(byte)
            if (0x40...0x7E).contains(byte) {
                break
            }
        }

        if sequence == Array("200~".utf8) {
            return readBracketedPaste()
        }
        if sequence.count == 1 {
            return command(forCursorKey: sequence[0])
        }
        switch String(decoding: sequence, as: UTF8.self) {
        case "3~":
            return .command(.deleteForward)
        case "H", "1~", "7~":
            return .command(.moveToStart)
        case "F", "4~", "8~":
            return .command(.moveToEnd)
        default:
            return .command(.insert(""))
        }
    }

    private func command(forCursorKey key: UInt8) -> REPLInput {
        switch key {
        case 0x41:
            return .command(.previousHistory)
        case 0x42:
            return .command(.nextHistory)
        case 0x43:
            return .command(.moveRight)
        case 0x44:
            return .command(.moveLeft)
        case 0x48:
            return .command(.moveToStart)
        case 0x46:
            return .command(.moveToEnd)
        default:
            return .command(.insert(""))
        }
    }

    private func readBracketedPaste() -> REPLInput {
        var bytes: [UInt8] = []
        let endMarker = Array("\u{1B}[201~".utf8)
        while let byte = readByte() {
            bytes.append(byte)
            if bytes.count >= endMarker.count,
               bytes.suffix(endMarker.count).elementsEqual(endMarker) {
                bytes.removeLast(endMarker.count)
                break
            }
        }
        let text = String(decoding: bytes, as: UTF8.self)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\n", with: " ")
        return .command(.insert(withoutControlCharacters(text)))
    }

    private func decodeUTF8(startingWith first: UInt8) -> REPLInput {
        let additionalCount: Int
        switch first {
        case 0x00...0x7F:
            additionalCount = 0
        case 0xC2...0xDF:
            additionalCount = 1
        case 0xE0...0xEF:
            additionalCount = 2
        case 0xF0...0xF4:
            additionalCount = 3
        default:
            return .command(.insert(""))
        }

        var bytes = [first]
        for _ in 0..<additionalCount {
            guard let byte = readByte() else { return .endOfInput }
            bytes.append(byte)
        }
        guard let text = String(bytes: bytes, encoding: .utf8) else {
            return .command(.insert(""))
        }
        guard !text.unicodeScalars.contains(where: isControlCharacter) else {
            return .command(.insert(""))
        }
        return .command(.insert(text))
    }

    private func withoutControlCharacters(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter {
            !isControlCharacter($0)
        }))
    }

    private func isControlCharacter(_ scalar: UnicodeScalar) -> Bool {
        (scalar.value >= 0x00 && scalar.value <= 0x1F)
            || (scalar.value >= 0x7F && scalar.value <= 0x9F)
    }

    private func readByte() -> UInt8? {
        let data = FileHandle.standardInput.readData(ofLength: 1)
        return data.first
    }

    private func enableBracketedPaste() {
        writeOutput("\u{1B}[?2004h")
    }

    private func disableBracketedPaste() {
        writeOutput("\u{1B}[?2004l")
    }
}
