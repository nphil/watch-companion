import Faces
import SwiftUI

/// The second city of the faces that show one.
struct CityList: View {
    var book: Book

    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    /// The system's cities by name, without its technical zones.
    private static let all: [FaceCity] = TimeZone.knownTimeZoneIdentifiers.compactMap { zone in
        guard zone.contains("/"), let last = zone.split(separator: "/").last else { return nil }
        return FaceCity(name: last.replacingOccurrences(of: "_", with: " "), zone: zone)
    }
    .sorted { $0.name < $1.name }

    var body: some View {
        let found: [FaceCity] = search.isEmpty ? Self.all : Self.all.filter { $0.name.localizedStandardContains(search) }
        List(found, id: \.zone) { city in
            row(city).listRowBackground(Color.panel)
        }
        .scrollContentBackground(.hidden)
        .fadesUnderBar()
        .background(Color.ground)
        .navigationTitle("City").navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search")
    }

    private func row(_ city: FaceCity) -> some View {
        let isChosen: Bool = city.zone == book.faces.city.zone
        return Button { choose(city) } label: {
            HStack(spacing: 12) {
                Text(city.name).foregroundStyle(Color.ink)
                Spacer(minLength: 0)
                if isChosen { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Color.accent) }
            }
            .frame(minHeight: 44).contentShape(.rect)
        }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func choose(_ city: FaceCity) {
        book.faces.set(city: city)
        dismiss()
    }
}
