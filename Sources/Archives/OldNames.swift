import Foundation

/// Names in archives are bytes. Today they are UTF-8; older programs wrote them as their computer did and didn't say how.
enum OldNames {
    static func text(_ bytes: UnsafeBufferPointer<UInt8>) -> String {
        if let text = String(bytes: bytes, encoding: .utf8) { return text }
        func read(_ encoding: CFStringEncodings) -> String? { read(CFStringEncoding(encoding.rawValue)) }
        func read(_ encoding: CFStringEncoding) -> String? { CFStringCreateWithBytes(nil, bytes.baseAddress, bytes.count, encoding, false) as String? }
        // Japanese and Chinese stand together; single such letters among others come from reading it wrongly.
        for encoding in [CFStringEncodings.dosJapanese, .GB_18030_2000] { if let text = read(encoding), hasEastAsianWord(text) { return text } }
        let dos = read(.dosLatinUS)
        for text in [dos, read(CFStringBuiltInEncodings.windowsLatin1.rawValue)] { if let text, text.unicodeScalars.allSatisfy({ $0.isASCII || $0.properties.isAlphabetic }) { return text } }
        return dos ?? String(decoding: bytes, as: UTF8.self)
    }
    private static func hasEastAsianWord(_ text: String) -> Bool {
        let isEastern = text.unicodeScalars.map { (0x3041...0x30ff).contains($0.value) || (0x4e00...0x9fff).contains($0.value) }
        return zip(isEastern, isEastern.dropFirst()).contains { $0 && $1 }
    }
}
