extension MapShelf {
    /// For made-up data: as if Outland had been opened on the watch and had loaded everything meant for it.
    public func pretendLoaded() {
        change { state in
            let maps = state.memory.maps.filter(\.isForWatch).map { ($0.id, 9999) }
            let routes = (state.memory.routes ?? []).map { ($0.content, $0.count) }
            state.memory.watch.blocks = Dictionary(maps, uniquingKeysWith: max)
            state.memory.watch.routes = Dictionary(routes, uniquingKeysWith: max)
            (state.memory.watch.app, state.memory.watch.hasAsked) = (11, true)
        }
    }
}
