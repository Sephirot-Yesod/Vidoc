import Foundation

/// Lightweight project reference for listing/recent projects.
/// The full project data lives in the `.vidoc` bundle managed by VidocProject.
struct ProjectReference: Identifiable, Codable {
    let id: UUID
    var title: String
    var bundlePath: String      // Path to the .vidoc bundle
    var createdAt: Date
    var updatedAt: Date

    var bundleURL: URL {
        URL(fileURLWithPath: bundlePath)
    }
}
