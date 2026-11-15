import Foundation

// MARK: - ProjectRef

/// What a document window was opened for.
enum ProjectRef: Codable, Hashable {
    /// An empty document that starts at the import step. The id keeps each
    /// new window distinct.
    case new(UUID)
    /// A saved project package.
    case open(URL)
}
