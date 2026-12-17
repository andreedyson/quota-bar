import QuotaBarCore
import SwiftUI

struct ProviderRow: View {
    let store: AppStore
    let sync: UsageSync
    let provider: Provider
    @ViewState private var isHovering = false

    private var isExpanded: Bool { store.expandedID == provider.id }

    var body: some View {
        if provider.isEnabled {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    VStack(spacing: 14) {
                        ForEach(WindowKind.allCases, id: \.self) { kind in
                            if let window = provider[kind] {
                                MeterLine(store: store, provider: provider, kind: kind, window: window)
                            }
                        }
                    }
                    if let pace = provider.paceWarning(now: store.now) {
                        Text(pace.warning(now: store.now))
                            .font(.system(size: 11)).monospacedDigit().foregroundStyle(Color.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, Layout.gutter)
                .padding(.vertical, 16)
                if isExpanded {
                    ProviderEditor(store: store, sync: sync, provider: provider)
                        .padding(.horizontal, Layout.gutter)
                        .padding(.bottom, 14)
                        .transition(.opacity)
                }
            }
            .clipped()
        } else {
            HStack(spacing: 8) {
                ProviderLogo(provider: provider)
                Text(provider.name).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Toggle("Show \(provider.name)", isOn: Binding(
                    get: { false },
                    set: { isOn in withAnimation(.drawer) { store.update(provider.id) { p, _ in p.isEnabled = isOn } } }
                ))
                .toggleStyle(.switch).controlSize(.mini).labelsHidden()
            }
            .padding(.horizontal, Layout.gutter)
            .frame(height: 34)
        }
    }

    private var header: some View {
        Button {
            withAnimation(.drawer) { store.expandedID = isExpanded ? nil : provider.id }
        } label: {
            HStack(spacing: 8) {
                ProviderLogo(provider: provider)
                Text(provider.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                if provider.source != nil, sync.status(of: provider.id).error != nil {
                    Text("Not updating").font(.system(size: 11)).foregroundStyle(Color.warning)
                }
                switch BurnEngine.verdict(for: provider, now: store.now) {
                case .save:
                    // The slow-down line already says it.
                    if provider.paceWarning(now: store.now) == nil {
                        Text("Save").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                case .out: Text("Used up").font(.system(size: 11)).foregroundStyle(Color.danger)
                case .unknown, .ready: EmptyView()
                }
                Spacer(minLength: 8)
                if !provider.tickets.isEmpty {
                    Pill(text: ticketText, symbol: "ticket.fill", color: provider.accent.color)
                        .help("Banked resets")
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isHovering ? .primary : .tertiary)
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
            }
            .frame(height: 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel("\(provider.name), \(isExpanded ? "close" : "edit")")
    }

    private var ticketText: String {
        let count = "\(provider.tickets.count)"
        guard let expiry = provider.nextTicket?.expiresAt else { return count }
        return "\(count) · \(TimeText.compact(expiry.timeIntervalSince(store.now)))"
    }
}

private struct MeterLine: View {
    let store: AppStore
    let provider: Provider
    let kind: WindowKind
    let window: QuotaWindow

    var body: some View {
        let isKnown = provider.updatedAt != nil
        let remaining = window.effectiveRemaining(at: store.now)
        let evenPace = isKnown ? window.evenPace(kind, at: store.now) : nil
        let isTooFast = provider.pace(kind, now: store.now)?.isTooFast == true
        VStack(spacing: 7) {
            HStack(spacing: 8) {
                Text(kind == .session ? "5h" : "Week")
                    .foregroundStyle(.secondary)
                    .frame(width: 34, alignment: .leading)
                Text(isKnown ? "\(Int(remaining))%" : "–")
                    .fontWeight(.semibold)
                    .foregroundStyle(!isKnown ? AnyShapeStyle(.tertiary)
                        : remaining <= 10 ? AnyShapeStyle(Color.danger) : AnyShapeStyle(.primary))
                Spacer(minLength: 12)
                if window.timeLeft(at: store.now) != nil, let resetsAt = window.resetsAt {
                    Text(TimeText.clock(resetsAt, now: store.now))
                        .foregroundStyle(.secondary)
                        .help("Resets \(resetsAt.formatted(date: .complete, time: .shortened))")
                        .accessibilityLabel("Resets \(resetsAt.formatted(date: .complete, time: .shortened))")
                }
                Group {
                    if window.hasReset(at: store.now), provider.source != nil {
                        Text("Just reset").foregroundStyle(.secondary)
                    } else if window.hasReset(at: store.now) {
                        Button("Refresh") {
                            withAnimation(.drawer) { store.update(provider.id) { $0.refresh(kind, now: $1) } }
                        }
                        .buttonStyle(.plain)
                        .fontWeight(.semibold)
                        .foregroundStyle(provider.accent.color)
                        .help("The countdown reached 0:00. Set this window back to 100%.")
                    } else if let left = window.timeLeft(at: store.now) {
                        Text(TimeText.countdown(left)).foregroundStyle(.secondary)
                    } else {
                        Text("No timer").foregroundStyle(.tertiary)
                    }
                }
                .frame(minWidth: 76, alignment: .trailing)
            }
            Capsule().fill(.primary.opacity(0.1))
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Capsule().fill(provider.accent.color)
                            .frame(width: isKnown && remaining > 0 ? max(5, proxy.size.width * remaining / 100) : 0)
                    }
                }
                .frame(height: 5)
                .overlay {
                    if let evenPace {
                        GeometryReader { proxy in
                            Capsule().fill(isTooFast ? Color.warning : .primary)
                                .frame(width: 2, height: 11)
                                .position(x: min(proxy.size.width - 1, max(1, proxy.size.width * evenPace / 100)),
                                          y: proxy.size.height / 2)
                        }
                    }
                }
                .help(evenPace.map { paceHelp(remaining: remaining, even: $0) } ?? "")
        }
        .font(.system(size: 12))
        .monospacedDigit()
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityHint(evenPace.map { paceHelp(remaining: remaining, even: $0) } ?? "")
    }

    private func paceHelp(remaining: Double, even: Double) -> String {
        let gap = Int((remaining - even).rounded())
        let position = gap == 0 ? "You are right on it."
            : gap > 0 ? "You have \(gap)% more than that." : "You have \(-gap)% less than that."
        return "The mark shows an even pace: \(Int(even.rounded()))% left by now. \(position)"
    }
}
