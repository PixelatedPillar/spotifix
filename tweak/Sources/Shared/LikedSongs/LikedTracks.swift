import Foundation

@objc(SGLikedTracks)
final class SGLikedTracks: NSObject {
    @objc(playlistModel:)
    static func playlistModel(_ controller: NSObject) -> NSObject? {
        SGStoredField.child(controller, "playlistViewModel") as? NSObject
    }

    @objc(renderedTrackIn:)
    static func renderedTrack(in content: NSObject) -> Any? {
        guard let configuration = SGStoredField.child(content, "elementConfiguration") else { return nil }
        guard let props = SGStoredField.child(configuration, "props"),
              let item = SGStoredField.child(props, "item") else { return NSNull() }
        return trackURL(item)
    }

    @objc(legacyTrackIn:)
    static func legacyTrack(in view: NSObject) -> Any? {
        guard let optional = SGStoredField.child(view, "track"),
              let track = Mirror(reflecting: optional).children.first?.value else { return nil }
        return trackURL(track)
    }

    private static func trackURL(_ item: Any) -> Any {
        // A known non-track or recommendation must not fall through to the legacy menu identifier.
        guard SGStoredField.child(item, "isRecommendation") as? Bool != true,
              let url = SGStoredField.child(item, "url") as? URL else { return NSNull() }
        return url
    }

    private static func url<C: RandomAccessCollection>(in tracks: C, row: Int) -> URL? {
        guard row >= 0, row < tracks.count else { return nil }
        let index = tracks.index(tracks.startIndex, offsetBy: row)
        return SGStoredField.child(tracks[index], "url") as? URL
    }

    private static func artistModel(_ binder: NSObject) -> Any? {
        guard let optional = SGStoredField.child(binder, "model") else { return nil }
        return Mirror(reflecting: optional).children.first?.value
    }

    @objc(artistTrackIn:row:)
    static func artistTrack(in binder: NSObject, row: Int) -> URL? {
        guard let model = artistModel(binder),
              let tracks = SGStoredField.child(model, "tracks") as? any RandomAccessCollection else { return nil }
        return url(in: tracks, row: row)
    }

    @objc(playbackContextIn:shuffling:)
    static func playbackContext(in binder: NSObject, shuffling: UnsafeMutablePointer<ObjCBool>) -> URL? {
        guard let model = artistModel(binder),
              let tracks = SGStoredField.child(model, "tracks") as? any RandomAccessCollection,
              let track = tracks.first,
              let button = SGStoredField.child(model, "playButtonState"),
              let shuffle = SGStoredField.child(button, "isShuffling") as? Bool,
              let state = SGStoredField.child(model, "playState"),
              let list = SGStoredField.child(state, "list"),
              String(describing: list) != "locked" else { return nil }
        shuffling.pointee = ObjCBool(shuffle)
        return SGStoredField.child(track, "contextURL") as? URL
    }
}
