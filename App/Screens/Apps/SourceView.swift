import AppCore
import AppSources
import AVFoundation
import SwiftUI
import VisionKit

/// One source: its apps with a button each, whether they update by themselves, and removing it.
struct SourceView: View {
    var book: Book
    var address: URL
    var open: (String) -> Void

    @State private var asksToRemove = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let source: AppSource? = book.apps.sources.first { $0.address == address }
        ScrollView {
            if let source { content(source) }
        }
        .fadesUnderBar()
        .background(Color.ground)
        .navigationTitle(source?.name ?? "")
        .navigationBarTitleDisplayMode(.large)
        .settles("source", when: source != nil)
        .confirmationDialog("Its apps stay on your watch.", isPresented: $asksToRemove, titleVisibility: .visible) {
            Button("Remove source", role: .destructive) {
                dismiss()
                book.apps.remove(source: address)
            }
        }
    }

    private func content(_ source: AppSource) -> some View {
        let apps: [ListedApp] = book.apps.list.apps(in: address)
        return VStack(spacing: 0) {
            if apps.isEmpty {
                Text("No apps").font(.head(20)).foregroundStyle(Color.ink2).padding(.vertical, 60)
            } else {
                rows(apps)
            }
            automatic(source)
            removeButton
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 24)
    }

    private func rows(_ apps: [ListedApp]) -> some View {
        Card(inset: 96) {
            ForEach(apps) { app in row(app) }
        }
    }

    private func row(_ app: ListedApp) -> some View {
        HStack(spacing: 12) {
            Button { open(app.id) } label: {
                HStack(spacing: 14) {
                    AppPicture(app: app, size: 66, pictures: book.apps.pictures)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.name).foregroundStyle(Color.ink)
                        Text(app.kind.title).font(.subheadline).foregroundStyle(Color.ink2)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(PressStyle())
            AppGetButton(book: book, app: app, isSmall: true)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    private func automatic(_ source: AppSource) -> some View {
        let isOn = Binding<Bool>(get: { source.isAutomatic }, set: { book.apps.set(source: address, isAutomatic: $0) })
        return Card {
            SwitchRow(symbol: "arrow.triangle.2.circlepath", title: "Automatic updates", isOn: isOn)
        }
        .padding(.top, 30)
    }

    private var removeButton: some View {
        Button { asksToRemove = true } label: {
            Text("Remove source").font(.system(.body, weight: .semibold)).foregroundStyle(Color.bad)
                .frame(maxWidth: .infinity, minHeight: 50).background(Color.panel, in: .capsule)
        }
        .buttonStyle(PressStyle()).padding(.top, 12)
    }
}

/// The link of a new source: typed, pasted or read from a code.
struct AddSourceSheet: View {
    var book: Book

    @State private var link = ""
    @State private var isAdding = false
    @State private var problem: String?
    @State private var isScanning = false
    @State private var isRefused = false
    @FocusState private var isTyping: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 14) {
            Text("Add source").font(.head(20)).foregroundStyle(Color.ink).titleSize().accessibilityAddTraits(.isHeader)
            field
            ways
            complaint
            addButton
        }
        .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 12)
        .frame(maxHeight: .infinity, alignment: .top)
        .presentationDetents([.height(320), .large])
        .presentationDragIndicator(.visible)
        .fullScreenCover(isPresented: $isScanning) {
            CodeScanner { code in
                link = code
                isScanning = false
            }
        }
        .onChange(of: link) { problem = nil }
        .settles("addsource")
    }

    private var field: some View {
        TextField("Link", text: $link, prompt: Text("Link").foregroundStyle(Color.ink2))
            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            .submitLabel(.done).focused($isTyping).onSubmit(add)
            .padding(.horizontal, 16).frame(minHeight: 54)
            .background(Color.raised, in: .rect(cornerRadius: 14, style: .continuous))
    }

    private var ways: some View {
        HStack(spacing: 12) {
            PasteButton(payloadType: String.self) { texts in
                Task { @MainActor in if let text = texts.first { link = text } }
            }
            .buttonBorderShape(.capsule).tint(.accent)
            if DataScannerViewController.isSupported {
                Button { Task { await scan() } } label: { Label("Scan code", systemImage: "qrcode.viewfinder") }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule)
            }
        }
    }

    @ViewBuilder
    private var complaint: some View {
        if isRefused {
            Button("Camera not allowed") {
                if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
            }
            .font(.subheadline).foregroundStyle(Color.bad)
        } else if let problem {
            Text(problem).font(.subheadline).foregroundStyle(Color.bad)
        }
    }

    private var addButton: some View {
        let isEmpty: Bool = link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return Button(action: add) {
            HStack(spacing: 8) {
                if isAdding { ProgressView() }
                Text(isAdding ? "Adding" : "Add").font(.system(.body, weight: .semibold))
            }
            .foregroundStyle(isEmpty || isAdding ? Color.ink2 : Color.accentInk)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(isEmpty || isAdding ? Color.raised : Color.accent, in: .capsule)
        }
        .buttonStyle(PressStyle()).disabled(isAdding)
    }

    private func add() {
        guard !link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return isTyping = true }
        guard !isAdding else { return }
        isAdding = true
        problem = nil
        Task {
            do throws(SourceError) {
                try await book.apps.add(link)
                dismiss()
            } catch {
                problem = AppFailure.source(error).words
            }
            isAdding = false
        }
    }

    private func scan() async {
        isRefused = !(await AVCaptureDevice.requestAccess(for: .video))
        if !isRefused { isScanning = true }
    }
}
