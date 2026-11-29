import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// Outcome of adding stations from presets or a backup file.
struct StationImportResult {
    let added: Int
    /// Stations skipped because they were already in the list (same stream URL)
    /// or invalid.
    let skipped: Int
}

enum StationBackupError: LocalizedError {
    case unreadable, tooLarge, tooLargeToExport

    var errorDescription: String? {
        switch self {
        case .unreadable: return "This file isn't an rrradio station backup."
        case .tooLarge: return "This file is too large to be an rrradio station backup."
        case .tooLargeToExport:
            return "Your stations are too large to export (over 100 MB), mostly because of custom images. Replace some large images and try again."
        }
    }
}

@MainActor
class StationStore: ObservableObject {
    @Published var stations: [RadioStation] = []
    /// Shows the "Import presets" sheet.
    @Published var showPresetImport = false

    static let maxBackupBytes = 100_000_000

    private let saveKey = "savedStations"
    /// Copy of saved data that could not be decoded, kept so a later save
    /// can never silently destroy the user's stations.
    private let unreadableBackupKey = "savedStations.unreadableBackup"
    private let hasLaunchedKey = "hasLaunchedBefore"

    init() {
        load()
    }

    /// Adds the stations of the given preset countries to the list, skipping
    /// stations that are already there. Never removes existing stations.
    func importFromCatalog(_ countries: [CountryEntry]) async -> StationImportResult {
        let items: [(index: Int, directory: String, entry: StationEntry)] = countries.enumerated().flatMap { (ci, country) in
            country.stations.enumerated().map { (si, entry) in
                (index: ci * 10000 + si, directory: country.directory, entry: entry)
            }
        }

        var indexed: [(Int, RadioStation)] = []
        await withTaskGroup(of: (Int, RadioStation)?.self) { group in
            for item in items {
                group.addTask {
                    guard let safeStreamURL = URLSecurityPolicy.safeStreamURL(from: item.entry.streamURL)?.absoluteString else {
                        return nil
                    }

                    let imageData = await CatalogFetcher.fetchImageData(directory: item.directory, filename: item.entry.image)

                    let station = RadioStation(
                        name: item.entry.name,
                        streamURL: safeStreamURL,
                        localImageData: URLSecurityPolicy.boundedLocalImageData(imageData),
                        isDefault: true
                    )
                    return (item.index, station)
                }
            }
            for await pair in group {
                if let pair {
                    indexed.append(pair)
                }
            }
        }

        return merge(indexed.sorted { $0.0 < $1.0 }.map { $0.1 })
    }

    // MARK: - Backup file

    /// All stations (including custom images) as a JSON backup file.
    func exportBackup() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(StationBackup(stations: stations.compactMap(normalized(station:))))
        // Never write a backup that importBackup would refuse.
        guard data.count <= Self.maxBackupBytes else { throw StationBackupError.tooLargeToExport }
        return data
    }

    /// Adds the stations from a backup file, skipping ones already in the list.
    func importBackup(_ data: Data) throws -> StationImportResult {
        guard data.count <= Self.maxBackupBytes else { throw StationBackupError.tooLarge }
        let decoder = JSONDecoder()
        if let backup = try? decoder.decode(StationBackup.self, from: data) {
            return merge(backup.stations)
        }
        // Also accept a bare station array (the format stored in UserDefaults).
        if let list = try? decoder.decode([RadioStation].self, from: data) {
            return merge(list)
        }
        throw StationBackupError.unreadable
    }

    /// Appends stations whose stream URL isn't in the list yet.
    private func merge(_ incoming: [RadioStation]) -> StationImportResult {
        var knownURLs = Set(stations.map { Self.dedupeKey($0.streamURL) })
        var knownIDs = Set(stations.map(\.id))
        var added = 0, skipped = 0

        for candidate in incoming {
            guard var station = normalized(station: candidate),
                  knownURLs.insert(Self.dedupeKey(station.streamURL)).inserted
            else {
                skipped += 1
                continue
            }
            if !knownIDs.insert(station.id).inserted {
                station.id = UUID()
                knownIDs.insert(station.id)
            }
            stations.append(station)
            added += 1
        }

        if added > 0 { save() }
        return StationImportResult(added: added, skipped: skipped)
    }

    /// Only the scheme and host are case-insensitive; path and query keep their
    /// case, so streams that differ only there stay distinct.
    private static func dedupeKey(_ streamURL: String) -> String {
        let trimmed = streamURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: trimmed) else { return trimmed }
        components.scheme = components.scheme?.lowercased()
        components.host = components.host?.lowercased()
        // Use the encoded path: `path` decodes %2F to "/", which would make
        // "/live%2F" and "/live" look the same.
        var path = components.percentEncodedPath
        while path.hasSuffix("/") { path.removeLast() }
        components.percentEncodedPath = path
        return components.string ?? trimmed
    }

    func add(_ station: RadioStation) {
        guard let normalized = normalized(station: station) else { return }
        stations.append(normalized)
        save()
    }

    func update(_ station: RadioStation) {
        guard let normalized = normalized(station: station) else { return }
        guard let idx = stations.firstIndex(where: { $0.id == station.id }) else { return }
        stations[idx] = normalized
        save()
    }

    func delete(_ station: RadioStation) {
        stations.removeAll { $0.id == station.id }
        save()
    }

    func move(from source: IndexSet, to destination: Int) {
        stations.move(fromOffsets: source, toOffset: destination)
        save()
    }

    // MARK: - Persistence

    private func load() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: saveKey) {
            if let decoded = try? JSONDecoder().decode([RadioStation].self, from: data) {
                stations = decoded.compactMap(normalized(station:))
            } else if defaults.data(forKey: unreadableBackupKey) == nil {
                // The next save would overwrite this data; keep a copy.
                defaults.set(data, forKey: unreadableBackupKey)
            }
        }
        // import prompt disabled for now — re-enable when needed
        // if stations.isEmpty {
        //     showPresetImport = true
        // }
    }

    private func save() {
        let safeStations = stations.compactMap(normalized(station:))
        if let data = try? JSONEncoder().encode(safeStations) {
            UserDefaults.standard.set(data, forKey: saveKey)
        }
    }

    private func normalized(station: RadioStation) -> RadioStation? {
        guard let streamURL = URLSecurityPolicy.safeStreamURL(from: station.streamURL)?.absoluteString else { return nil }

        let trimmedName = station.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty,
              trimmedName.count <= URLSecurityPolicy.maxStationNameLength
        else { return nil }

        let imageURL: String
        if station.imageURL.isEmpty {
            imageURL = ""
        } else if let safeImageURL = URLSecurityPolicy.safeImageURL(from: station.imageURL)?.absoluteString {
            imageURL = safeImageURL
        } else {
            imageURL = ""
        }

        return RadioStation(
            id: station.id,
            name: trimmedName,
            streamURL: streamURL,
            imageURL: imageURL,
            localImageData: URLSecurityPolicy.boundedLocalImageData(station.localImageData),
            isDefault: station.isDefault,
            padImage: station.padImage
        )
    }
}

// MARK: - Backup file format

private struct StationBackup: Codable {
    var format = "rrradio-stations"
    var version = 1
    var stations: [RadioStation]
}

/// JSON document wrapper for `fileExporter`.
struct StationBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw StationBackupError.unreadable
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
