import SwiftUI

extension View {
    /// Asks before a pairing link that a web page or another app opened decides where the data goes.
    func asksBeforePairing(_ home: HomeModel) -> some View { modifier(HomeOffer(home: home)) }
}

private struct HomeOffer: ViewModifier {
    @Bindable var home: HomeModel

    func body(content: Content) -> some View {
        content
            .onOpenURL { url in
                if url.scheme == "librewatch" { home.consider(url.absoluteString) }
            }
            .alert("Connect to Home Assistant?", isPresented: $home.isOffered, presenting: home.offer) { offer in
                Button("Connect") { home.pair(offer.link) }
                Button("Cancel", role: .cancel) {}
            } message: { offer in
                Text(offer.address)
            }
    }
}
