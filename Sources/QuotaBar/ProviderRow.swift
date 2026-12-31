import QuotaBarCore
import SwiftUI

/// Compact, precision-aligned provider section with inline quota bars, reset clock hour, and countdown.
struct ProviderSection: View {
    let store: AppStore
    let sync: UsageSync
    let provider: Provider
    var isRecommended: Bool
    var canReorder: Bool
    var onEdit: () -> Void
    @ViewState private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            header

            if provider.updatedAt == nil {
                Text(emptyText)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            } else if !store.settings.compact {
                VStack(spacing: 6) {
                    ForEach(WindowKind.allCases, id: \.self) { kind in
                        if let window = provider[kind] {
                            let isBlocked = kind == .session && BurnEngine.isWeekUsedUp(provider, now: store.now)
                            InlineMeterRow(store: store, provider: provider, kind: kind, window: window)
                                .opacity(isBlocked ? 0.4 : 1)
                                .help(isBlocked ? "Not usable until the weekly limit resets" : "")
                        }
                    }
                }
            }

            if !store.settings.compact, let pace = provider.paceWarning(now: store.now) {
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 9))
                    Text(pace.warning(now: store.now))
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .foregroundStyle(Color.warning)
                .padding(.top, 1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, store.settings.compact ? 6 : 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(rowTint)
        )
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onHover { isHovering = $0 }
        .onTapGesture(perform: onEdit)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(provider.name), click to edit")
    }

    private var rowTint: Color {
        isHovering ? .notchSurfaceHover : isRecommended ? .notchSurface : .clear
    }

    private var emptyText: String {
        if provider.source == nil { return "No usage yet. Click to set it up." }
        let status = sync.status(of: provider.id)
        if status.isRunning || status.error == nil { return "Checking usage…" }
        let tool: String
        switch provider.source {
        case .claude: tool = "Claude Code"
        case .codex: tool = "Codex CLI"
        case .antigravity: tool = "Antigravity CLI (agy)"
        case nil: return "Enter usage manually."
        }
        if status.error == .notInstalled { return "Install \(tool) and sign in to sync usage." }
        return "Check your \(tool) sign-in and try again."
    }

    private var usedUpText: String {
        guard let back = BurnEngine.backAt(provider, now: store.now) else { return "Used up" }
        return "Used up until \(TimeText.clock(back, now: store.now))"
    }

    private var header: some View {
        HStack(spacing: 7) {
            ProviderLogo(provider: provider)
            Text(provider.name)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .layoutPriority(1)

            if provider.updatedAt != nil, provider.source != nil, sync.status(of: provider.id).error != nil {
                Text("Not updating")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Color.warning)
            } else {
                switch BurnEngine.verdict(for: provider, now: store.now) {
                case .save:
                    if provider.paceWarning(now: store.now) == nil {
                        Text("Save")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                case .out:
                    Text(store.settings.compact ? "Out" : usedUpText)
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .fixedSize()
                        .foregroundStyle(Color.danger)
                case .unknown, .ready:
                    EmptyView()
                }
            }

            if store.settings.compact {
                Spacer(minLength: 3)
                if provider.updatedAt != nil {
                    ForEach(WindowKind.allCases, id: \.self) { kind in
                        if let window = provider[kind] {
                            let value = window.effectiveRemaining(at: store.now)
                            let reset = window.timeLeft(at: store.now).map { " · " + TimeText.compact($0) } ?? ""
                            Pill(text: "\(provider.label(kind)) \(Int(value))%\(reset)",
                                 color: value <= 10 ? .danger : provider.accent.color)
                        }
                    }
                }
            } else if provider.source != nil, let account = sync.status(of: provider.id).account {
                AccountEmail(email: account, blursByDefault: store.settings.blursAccountEmail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Spacer(minLength: 8)
            }

            if !provider.tickets.isEmpty && !store.settings.compact {
                Pill(text: ticketText, symbol: "ticket.fill", color: provider.accent.color)
                    .help("Banked resets")
            }

            if canReorder {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.white.opacity(isHovering ? 0.6 : 0))
                    .help("Drag the row to reorder")
                    .accessibilityHidden(true)
            }

            pinButton

            Image(systemName: "chevron.right")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(isHovering ? Color.white.opacity(0.75) : Color.white.opacity(0.24))
        }
    }

    private var pinButton: some View {
        let isPinned = store.state.pinnedID == provider.id
        return Button {
            withAnimation(.drawer) { store.togglePin(provider.id) }
        } label: {
            Image(systemName: isPinned ? "pin.fill" : "pin")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(isPinned ? provider.accent.color : Color.white.opacity(isHovering ? 0.75 : 0.24))
                .frame(width: 22, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isPinned ? "Unpin and go back to the automatic pick" : "Pin to the top and the notch")
        .accessibilityLabel(isPinned ? "Unpin \(provider.name)" : "Pin \(provider.name)")
    }

    private var ticketText: String {
        let count = "\(provider.tickets.count)"
        guard let expiry = provider.nextTicket?.expiresAt else { return count }
        return "\(count) · \(TimeText.compact(expiry.timeIntervalSince(store.now)))"
    }
}

/// The signed-in email. While blurred, a click shows it until the next click or until the notch closes.
private struct AccountEmail: View {
    let email: String
    let blursByDefault: Bool
    @ViewState private var isRevealed = false

    var body: some View {
        if blursByDefault {
            Button { isRevealed.toggle() } label: {
                Group {
                    if isRevealed { text } else { text.hidden().overlay { blurred } }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // The tooltip and VoiceOver must not give away what the blur hides.
            .help(isRevealed ? "Signed in as \(email). Click to hide." : "Click to show the account email")
            .accessibilityLabel(isRevealed ? "Signed in as \(email)" : "Account email hidden")
            .accessibilityHint(isRevealed ? "Hides the email" : "Shows the email")
        } else {
            text
                .help("Signed in as \(email)")
                .accessibilityLabel("Signed in as \(email)")
                .onAppear { isRevealed = false }
        }
    }

    /// Blurs the pixels themselves. `.blur` is a layer filter that some snapshot paths skip, exposing the email.
    private var blurred: some View {
        Canvas { context, size in
            context.addFilter(.blur(radius: 6))
            context.draw(
                Text(email).font(.system(size: 10.5)).foregroundStyle(Color.white.opacity(0.75)),
                in: CGRect(origin: CGPoint(x: 12, y: 12), size: CGSize(width: size.width - 24, height: size.height - 24)))
        }
        .padding(-12)
        .allowsHitTesting(false)
    }

    private var text: some View {
        Text(email)
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
    }
}

/// Compact pill for hidden providers so they can be toggled back on cleanly.
struct HiddenProviderChip: View {
    let store: AppStore
    let provider: Provider

    var body: some View {
        Button {
            withAnimation(.drawer) {
                store.update(provider.id) { p, _ in p.isEnabled = true }
            }
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(provider.accent.color.opacity(0.65))
                    .frame(width: 6, height: 6)
                Text(provider.name)
                Image(systemName: "plus")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(ChipButtonStyle())
        .help("Show \(provider.name)")
    }
}

/// One line that reads as a sentence: 5-hour, 61% left, bar, resets in 58m, 19:00
private struct InlineMeterRow: View {
    let store: AppStore
    let provider: Provider
    let kind: WindowKind
    let window: QuotaWindow

    var body: some View {
        let remaining = window.effectiveRemaining(at: store.now)
        let isLow = remaining <= 10
        let evenPace = provider.preset != nil ? nil : window.evenPace(kind, at: store.now)
        let isTooFast = provider.pace(kind, now: store.now)?.isTooFast == true

        HStack(spacing: 8) {
            Text(provider.label(kind))
                .font(.system(size: 11.5))
                .foregroundStyle(Color.white.opacity(0.65))
                .frame(width: 40, alignment: .leading)

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(Int(remaining))%")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isLow ? Color.danger : .white)
                Text("left")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.55))
            }
            .frame(width: 60, alignment: .trailing)

            Capsule()
                .fill(Color.white.opacity(0.10))
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Capsule()
                            .fill(isLow ? Color.danger : provider.accent.color)
                            .frame(width: remaining > 0 ? max(5, proxy.size.width * remaining / 100) : 0)
                    }
                }
                .frame(height: 6)
                .overlay {
                    if let evenPace {
                        GeometryReader { proxy in
                            Capsule()
                                .fill(isTooFast ? Color.warning : Color.white.opacity(0.6))
                                .frame(width: 2, height: 11)
                                .position(
                                    x: min(proxy.size.width - 1, max(1, proxy.size.width * evenPace / 100)),
                                    y: proxy.size.height / 2
                                )
                        }
                    }
                }
                .help(evenPace.map { paceHelp(remaining: remaining, even: $0) } ?? "")

            resetText
                .font(.system(size: 11.5))
                .frame(width: 98, alignment: .leading)

            Text(window.timeLeft(at: store.now) == nil ? "" : window.resetsAt.map { TimeText.clock($0, now: store.now) } ?? "")
                .font(.system(size: 11))
                .foregroundStyle(Color.white.opacity(0.55))
                .frame(width: 60, alignment: .trailing)
        }
        .monospacedDigit()
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityHint(evenPace.map { paceHelp(remaining: remaining, even: $0) } ?? "")
    }

    @ViewBuilder private var resetText: some View {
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
        } else if let left = window.timeLeft(at: store.now), let resetsAt = window.resetsAt {
            Text("resets in \(TimeText.compact(left))")
                .foregroundStyle(Color.white.opacity(0.8))
                .help("Resets \(resetsAt.formatted(date: .complete, time: .shortened)), in \(TimeText.countdown(left))")
        } else {
            Text("No reset time").foregroundStyle(Color.white.opacity(0.5))
        }
    }

    private func paceHelp(remaining: Double, even: Double) -> String {
        let gap = Int((remaining - even).rounded())
        let position = gap == 0 ? "You are right on it."
            : gap > 0 ? "You have \(gap)% more than that." : "You have \(-gap)% less than that."
        return "The mark shows an even pace: \(Int(even.rounded()))% left by now. \(position)"
    }
}
