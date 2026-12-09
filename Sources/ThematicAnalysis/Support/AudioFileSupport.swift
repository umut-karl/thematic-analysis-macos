import Foundation
import UniformTypeIdentifiers

enum AudioFileSupport {
    static let knownAudioExtensions: Set<String> = [
        "aac", "aif", "aiff", "caf", "m4a", "mp3", "mp4", "mpeg", "mpga", "wav", "webm"
    ]

    static var supportedContentTypes: [UTType] {
        var types = [UTType.audio]
        for fileExtension in knownAudioExtensions.sorted() {
            if let type = UTType(filenameExtension: fileExtension), !types.contains(type) {
                types.append(type)
            }
        }
        return types
    }

    static func isSupported(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        let fileExtension = url.pathExtension.lowercased()
        if knownAudioExtensions.contains(fileExtension) { return true }
        return (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType)?.conforms(to: .audio) == true
    }
}
