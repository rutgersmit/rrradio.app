import SwiftUI

struct StationCatalog: Decodable {
    let version: Int
    let countries: [CountryEntry]
}

struct CountryEntry: Decodable, Identifiable {
    let code: String
    let name: String
    let directory: String
    let stations: [StationEntry]
    var id: String { code }
}

struct StationEntry: Decodable {
    let name: String
    let streamURL: String
    let image: String
}

/// Lets the user add preset stations per country. Stations already in the
/// list are skipped; existing stations are never removed.
struct DefaultImportView: View {
    @ObservedObject var store: StationStore

    @State private var countries: [CountryEntry] = []
    @State private var selectedCodes: Set<String> = []
    @State private var isLoading = true
    @State private var isImporting = false
    @State private var result: StationImportResult?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Import presets")
                .font(.title2).bold()
                .padding()

            Divider()

            if let result {
                resultView(result)
            } else {
                selectionView
            }
        }
        #if os(macOS)
        .frame(width: 380)
        #endif
        .task {
            let (catalog, _) = await CatalogFetcher.loadCatalog()
            var seen = Set<String>()
            countries = catalog.countries.filter { seen.insert($0.code).inserted }
            // Pre-select everything only for an empty list; otherwise let the
            // user pick what to add.
            if store.stations.isEmpty {
                selectedCodes = Set(countries.filter { !$0.stations.isEmpty }.map(\.code))
            }
            isLoading = false
        }
    }

    @ViewBuilder
    private var selectionView: some View {
        Text("Choose the countries whose stations you want to add. Stations already in your list are skipped.")
            .font(.subheadline)
            .foregroundColor(.rrSecondaryText)
            .fixedSize(horizontal: false, vertical: true)
            .padding([.horizontal, .top])
            .padding(.bottom, 8)

        ZStack {
            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else if countries.isEmpty {
                Text("Couldn't load the presets. Check your internet connection and try again.")
                    .font(.subheadline)
                    .foregroundColor(.rrSecondaryText)
                    .multilineTextAlignment(.center)
                    .padding()
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                List(countries) { country in
                    HStack {
                        Toggle(isOn: Binding(
                            get: { selectedCodes.contains(country.code) },
                            set: { if $0 { selectedCodes.insert(country.code) } else { selectedCodes.remove(country.code) } }
                        )) {
                            Text(country.name)
                        }
                        .disabled(country.stations.isEmpty || isImporting)

                        Spacer()

                        Text(country.stations.isEmpty ? "Coming soon" : "\(country.stations.count) stations")
                            .font(.caption)
                            .foregroundColor(.rrSecondaryText)
                    }
                }
                .frame(minHeight: 160)
            }
        }

        Divider()

        HStack {
            Button("Cancel") {
                store.showPresetImport = false
            }
            .keyboardShortcut(.cancelAction)
            .disabled(isImporting)

            Spacer()

            if isImporting {
                ProgressView()
                    .controlSize(.small)
                    .padding(.trailing, 8)
            }

            Button("Add stations") {
                let selected = countries.filter { selectedCodes.contains($0.code) }
                isImporting = true
                Task {
                    result = await store.importFromCatalog(selected)
                    isImporting = false
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(selectedCodes.isEmpty || isLoading || isImporting)
        }
        .padding()
    }

    @ViewBuilder
    private func resultView(_ result: StationImportResult) -> some View {
        Text(Self.summary(of: result))
            .foregroundColor(.rrPrimaryText)
            .fixedSize(horizontal: false, vertical: true)
            .padding()

        Divider()

        HStack {
            Spacer()
            Button("Done") {
                store.showPresetImport = false
            }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
        }
        .padding()
    }

    static func summary(of result: StationImportResult) -> String {
        let added = result.added == 1 ? "Added 1 station." : "Added \(result.added) stations."
        guard result.skipped > 0 else { return added }
        let skipped = result.skipped == 1
            ? "1 station was skipped because it's already in your list."
            : "\(result.skipped) stations were skipped because they're already in your list."
        return added + " " + skipped
    }
}
