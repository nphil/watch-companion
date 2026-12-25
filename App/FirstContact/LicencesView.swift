import SwiftUI

/// The terms of what others made and this app carries. The texts are files in the app.
struct LicencesView: View {
    private static let files = [("GRDB", "GRDB-LICENSE"), ("Manrope", "Manrope-LICENSE"), ("Clock numerals", "Numerals-LICENSE"),
                                ("Roboto", "Roboto-LICENSE")]

    var body: some View {
        List(Self.files, id: \.0) { name, file in
            NavigationLink(name) {
                ScrollView {
                    Text(Self.text(file)).font(.footnote).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding()
                }
                .navigationTitle(name).navigationBarTitleDisplayMode(.inline)
            }
        }
        .navigationTitle("Licences").navigationBarTitleDisplayMode(.inline)
    }

    private static func text(_ file: String) -> String {
        Bundle.main.url(forResource: file, withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }
}
