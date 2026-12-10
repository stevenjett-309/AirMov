import AirMovKit
import Foundation

enum MirrorError: LocalizedError {
    case cameraDenied

    var errorDescription: String? {
        switch self {
        case .cameraDenied:
            return L10n.t(.iosMirrorCameraDenied)
        }
    }
}
