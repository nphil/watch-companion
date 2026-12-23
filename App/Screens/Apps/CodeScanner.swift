import SwiftUI
import Vision
import VisionKit

/// The camera, until it reads a QR code.
struct CodeScanner: View {
    var found: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .topLeading) {
            Camera(found: found).ignoresSafeArea()
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44)
                    .glassEffect(.regular.interactive(), in: .circle)
            }
            .accessibilityLabel("Close").padding(16)
        }
        .background(.black)
    }

    private struct Camera: UIViewControllerRepresentable {
        var found: (String) -> Void

        func makeCoordinator() -> Coordinator { Coordinator(found) }

        func makeUIViewController(context: Context) -> DataScannerViewController {
            let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])],
                                                    isHighlightingEnabled: true)
            scanner.delegate = context.coordinator
            return scanner
        }

        func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
            if !scanner.isScanning { try? scanner.startScanning() }
        }

        static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
            scanner.stopScanning()
        }

        final class Coordinator: NSObject, DataScannerViewControllerDelegate {
            private let found: (String) -> Void
            private var isDone = false

            init(_ found: @escaping (String) -> Void) { self.found = found }

            func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem],
                             allItems: [RecognizedItem]) {
                for case .barcode(let code) in addedItems {
                    guard !isDone, let text = code.payloadStringValue else { continue }
                    isDone = true
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    found(text)
                }
            }
        }
    }
}
