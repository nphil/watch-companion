import Glance
import ScreenData
import SwiftUI

extension Transfer.Kind {
    var goal: Goal {
        switch self {
        case .app, .map: .apps
        case .route: .routes
        case .workout: .workouts
        }
    }
}

extension TransferState {
    /// `isStale`: nothing was heard for a while.
    func words(_ words: Words, isStale: Bool) -> String {
        switch stage {
        case .done: "On watch"
        case .failed: "Not sent"
        case .waiting: "Waiting for watch"
        case .moving where isStale: "Waiting for watch"
        case .moving: minutesLeft.map { "\(words.left(Double($0))) left" } ?? "Sending"
        }
    }

    var percent: String { "\(Int((share * 100).rounded()))%" }
}

struct TransferSign: View {
    var kind: Transfer.Kind

    var body: some View {
        switch kind {
        case .app: Image(.apps).resizable().scaledToFit()
        case .route: Image(.route).resizable().scaledToFit()
        case .map: Image(systemName: "map").resizable().scaledToFit()
        case .workout: Image(systemName: "chart.bar.fill").resizable().scaledToFit()
        }
    }
}

struct TransferBar: View {
    var state: TransferState

    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.faint)
                Capsule().fill(state.stage == .done ? Color.energy : .accent)
                    .frame(width: max(space.size.width * state.share, 6))
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

/// On the Lock Screen.
struct TransferBanner: View {
    var transfer: Transfer
    var state: TransferState
    var isStale: Bool
    var words: Words

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                TransferSign(kind: transfer.kind).frame(width: 22, height: 22).foregroundStyle(Color.accent)
                    .frame(width: 44, height: 44).background(Color.raised, in: .rect(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 2) {
                    Text(transfer.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.ink)
                    Text(state.words(words, isStale: isStale)).font(.system(size: 15)).foregroundStyle(Color.ink2)
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                TransferEnd(state: state, size: 24)
            }
            if state.stage != .done && state.stage != .failed { TransferBar(state: state) }
        }
        .padding(16)
    }
}

/// The share, a tick when it is there.
struct TransferEnd: View {
    var state: TransferState
    var size: CGFloat

    var body: some View {
        switch state.stage {
        case .done:
            Image(systemName: "checkmark").font(.system(size: size * 0.8, weight: .semibold)).foregroundStyle(Color.energy)
                .accessibilityHidden(true)
        case .failed:
            Image(systemName: "exclamationmark").font(.system(size: size * 0.8, weight: .semibold))
                .foregroundStyle(Color.bad).accessibilityHidden(true)
        default:
            Text(state.percent).font(.figure(size, .semibold)).monospacedDigit().foregroundStyle(Color.ink)
        }
    }
}

/// The share as a ring, where there is room for nothing else.
struct TransferRing: View {
    var state: TransferState

    var body: some View {
        ZStack {
            Circle().stroke(Color.faint, lineWidth: 3)
            if state.stage == .done {
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.energy)
            } else {
                Circle().trim(from: 0, to: max(state.share, 0.02))
                    .stroke(Color.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
            }
        }
        .frame(width: 20, height: 20)
        .accessibilityElement(children: .ignore).accessibilityLabel(state.percent)
    }
}
