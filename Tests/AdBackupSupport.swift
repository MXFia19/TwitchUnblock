import Foundation

// Ce que AdBackup.swift prend au reste de l'app (Models.swift, Logger.swift),
// en plus simple : tools/test-ad-backup.sh.
typealias QualityLinks = [String: String]

struct VariantInfo: Equatable {
    let height: Int
    let fps: Double
    let bandwidth: Int
}

struct QuietLogger {
    func info(_ category: String, _ message: String, _ detail: String? = nil) {}
    func warn(_ category: String, _ message: String, _ detail: String? = nil) {}
}
let logger = QuietLogger()
