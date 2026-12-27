import AppKit
import QuotaBarCore
import SwiftUI

struct ProviderEditor: View {
    let store: AppStore
    let sync: UsageSync
    let provider: Provider

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            identity
            Hairline()
            if let source = provider.source {
                LiveStatus(store: store, sync: sync, provider: provider, source: source)
            } else {
                sectionTitle("Usage left")
                PasteField(store: store, provider: provider)
                ForEach(WindowKind.allCases, id: \.self) { kind in
                    if let window = provider[kind] {
                        WindowEditor(store: store, provider: provider, kind: kind, window: window)
                    }
                }
                actions
            }
            paceSummary
            if provider.preset == nil {
                Hairline()
                tickets
            }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
    }

    private func update(_ body: @escaping (inout Provider, Date) -> Void) {
        withAnimation(.drawer) { store.update(provider.id, body) }
    }

    private var actions: some View {
        HStack(spacing: 6) {
            if provider.session != nil {
                Button("Start 5h Window") { update { $0.startSession(now: $1) } }
            }
            if provider.preset == nil {
                Button("Use Banked Reset") { update { $0.popTicket(now: $1) } }
                    .disabled(provider.tickets.isEmpty)
            }
            if provider.weekly != nil {
                Button(provider.preset.map { "Start New " + $0.period } ?? "Reset Weekly") { update { $0.resetWeekly(now: $1) } }
            }
        }
        .buttonStyle(ChipButtonStyle(tint: provider.accent.color))
    }

    private var tickets: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                sectionTitle(provider.tickets.isEmpty ? "No banked resets" : "Banked resets")
                Spacer()
                if !ticketsAreLive { Button { update { p, now in p.tickets.append(ResetTicket()); p.updatedAt = now } } label: {
                    Label("Add", systemImage: "plus").labelStyle(TightLabel())
                }
                .buttonStyle(ChipButtonStyle())
                .accessibilityLabel("Add banked reset") }
            }
            ForEach(provider.tickets) { ticket in
                HStack(spacing: 8) {
                    Image(systemName: "ticket.fill").font(.system(size: 10)).foregroundStyle(provider.accent.color)
                    Text(expiryText(ticket)).font(.system(size: 11)).monospacedDigit().lineLimit(1)
                    Spacer(minLength: 4)
                    if !ticketsAreLive {
                    ResetField(prompt: "Expires in", width: 80) { date in
                        update { p, now in
                            guard let i = p.tickets.firstIndex(where: { $0.id == ticket.id }) else { return }
                            p.tickets[i].expiresAt = date
                            p.updatedAt = now
                        }
                    }
                    Button { update { p, _ in p.tickets.removeAll { $0.id == ticket.id } } } label: {
                        Image(systemName: "minus").frame(width: 8)
                    }
                    .buttonStyle(ChipButtonStyle())
                    .accessibilityLabel("Remove banked reset")
                    }
                }
            }
        }
    }

    @ViewBuilder private var paceSummary: some View {
        let paces = WindowKind.allCases.compactMap { provider.pace($0, now: store.now) }
        if !paces.isEmpty {
            Hairline()
            VStack(alignment: .leading, spacing: 3) {
                sectionTitle("Your pace")
                ForEach(paces, id: \.kind) { Text($0.summary(now: store.now)) }
                Text("The mark on each bar is an even pace. Stay past it to last until the reset.")
            }
            .font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
        }
    }

    private var ticketsAreLive: Bool { provider.source?.reportsTickets == true }

    private func expiryText(_ ticket: ResetTicket) -> String {
        guard let date = ticket.expiresAt else { return "No expiry set" }
        return date.formatted(.dateTime.day().month(.abbreviated).hour().minute())
            + " (\(TimeText.countdown(date.timeIntervalSince(store.now))))"
    }

    private var identity: some View {
        HStack(spacing: 6) {
            NameField(name: provider.name) { name in update { p, _ in p.name = name } }
            // Where the numbers come from is the first choice for a new provider, so it stays visible.
            if let preset = provider.preset {
                Text(preset.rawValue + " · manual").font(.system(size: 11)).foregroundStyle(.secondary).fixedSize()
            } else {
                Picker("Usage from", selection: Binding(
                    get: { provider.source },
                    set: { source in
                        sync.reset(provider.id)
                        update { p, _ in
                            if source != nil && source != p.source {
                                // Do not show the previous login's last reading as a new one.
                                p.updatedAt = nil
                            }
                            p.source = source
                        }
                    }
                )) {
                    Text("Enter by Hand").tag(UsageSource?.none)
                    ForEach(UsageSync.availableSources(including: provider.source), id: \.self) {
                        Text($0.label).tag(UsageSource?.some($0))
                    }
                }
                .pickerStyle(.menu)
                .controlSize(.small)
                .font(.system(size: 11))
                .fixedSize()
            }
            Menu {
                Picker("Color", selection: Binding(
                    get: { provider.accent }, set: { accent in update { p, _ in p.accent = accent } }
                )) {
                    ForEach(ProviderAccent.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                if provider.source == nil && provider.preset == nil {
                    Divider()
                    Toggle("Track 5-hour window", isOn: tracks(.session))
                        .disabled(provider.session != nil && provider.weekly == nil)
                    Toggle("Track weekly window", isOn: tracks(.weekly))
                        .disabled(provider.weekly != nil && provider.session == nil)
                }
                Divider()
                Button("Hide Provider") {
                    withAnimation(.drawer) {
                        store.expandedID = nil
                        store.update(provider.id) { p, _ in p.isEnabled = false }
                    }
                }
            } label: {
                Text("Options")
            }
            .menuStyle(.button)
            .buttonStyle(ChipButtonStyle())
            .fixedSize()
        }
    }

    private func tracks(_ kind: WindowKind) -> Binding<Bool> {
        Binding(
            get: { provider[kind] != nil },
            set: { isOn in update { p, _ in p[kind] = isOn ? QuotaWindow() : nil } })
    }
}

/// An untouched provider goes right away; one with usage asks for a second click.
struct DeleteProviderButton: View {
    let store: AppStore
    let provider: Provider
    @ViewState private var isConfirming = false

    var body: some View {
        HStack(spacing: 6) {
            if isConfirming {
                Button("Cancel") { isConfirming = false }
                    .buttonStyle(ChipButtonStyle())
            }
            Button {
                if provider.updatedAt == nil || isConfirming {
                    withAnimation(.drawer) { store.remove(provider.id) }
                } else {
                    isConfirming = true
                }
            } label: {
                if isConfirming {
                    Text("Delete?")
                } else {
                    Image(systemName: "trash")
                }
            }
            .buttonStyle(ChipButtonStyle(tint: .danger))
            .help("Delete \(provider.name) from QuotaBar")
            .accessibilityLabel(isConfirming ? "Confirm deleting \(provider.name)" : "Delete \(provider.name)")
        }
    }
}

/// Shown instead of the manual controls while a provider updates itself.
private struct LiveStatus: View {
    let store: AppStore
    let sync: UsageSync
    let provider: Provider
    let source: UsageSource

    var body: some View {
        let status = sync.status(of: provider.id)
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text("From \(source.label)\(age)")
                    .font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                Spacer(minLength: 4)
                Button(status.isRunning ? "Updating…" : "Update Now") { sync.refresh(provider, store: store) }
                    .buttonStyle(ChipButtonStyle(tint: provider.accent.color))
                    .disabled(status.isRunning)
            }
            if let error = status.error {
                Text(message(error)).font(.system(size: 11)).foregroundStyle(Color.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var age: String {
        guard let date = provider.updatedAt else { return "" }
        let seconds = store.now.timeIntervalSince(date)
        return seconds < 60 ? ", just now" : ", \(TimeText.compact(seconds)) ago"
    }

    private func message(_ error: LiveUsageError) -> String {
        switch error {
        case .notInstalled: "The \(source.label) command line tool was not found on this Mac."
        case .noUsage: "\(source.label) reported no usage. Check that it is signed in to your subscription."
        case .failed: "\(source.label) did not answer. QuotaBar will keep trying."
        }
    }
}

private struct WindowEditor: View {
    let store: AppStore
    let provider: Provider
    let kind: WindowKind
    let window: QuotaWindow

    var body: some View {
        let remaining = window.effectiveRemaining(at: store.now)
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Text(provider.label(kind))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .frame(width: 42, alignment: .leading)
                Slider(
                    value: Binding(
                        get: { remaining },
                        set: { value in store.update(provider.id) { $0.setRemaining(value, for: kind, now: $1) } }),
                    in: 0...100
                )
                .controlSize(.mini)
                .tint(provider.accent.color)
                .accessibilityLabel("\(provider.name) \(provider.label(kind)) percent left")
                Text("\(Int(remaining))% left")
                    .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                    .frame(width: 58, alignment: .trailing)
            }
            HStack(spacing: 4) {
                nudge("0%") { $0.setRemaining(0, for: kind, now: $1) }
                nudge("−10%") { $0.nudge(-10, for: kind, now: $1) }
                nudge("+10%") { $0.nudge(10, for: kind, now: $1) }
                nudge("100%") { $0.setRemaining(100, for: kind, now: $1) }
                Spacer(minLength: 4)
                ResetField(prompt: kind == .session ? "Resets in 2h 30m" : "Resets in 3d 16h", width: 122) { date in
                    store.update(provider.id) { $0.setReset(date, for: kind, now: $1) }
                }
            }
        }
    }

    private func nudge(_ title: String, _ body: @escaping (inout Provider, Date) -> Void) -> some View {
        Button(title) { withAnimation(.drawer) { store.update(provider.id, body) } }
            .buttonStyle(ChipButtonStyle())
            .accessibilityLabel("Set \(provider.label(kind)) \(title)")
    }
}

/// Accepts `2h 30m`, `3d 16h`, `14:30`, `Dec 20 9am`. Commits on Return or when focus leaves.
private struct ResetField: View {
    var prompt: String
    var width: CGFloat
    var commit: (Date) -> Void
    @ViewState private var text = ""
    @ViewState private var isInvalid = false
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(prompt, text: $text)
            .quietField(isInvalid: isInvalid)
            .frame(width: width)
            .focused($isFocused)
            .onSubmit(submit)
            .onChange(of: text) { isInvalid = false }
            .onChange(of: isFocused) { if !isFocused { submit() } }
            .help("Examples: 5h, 2h 30m, 3d 16h, 14:30, Dec 20 9am")
    }

    private func submit() {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        guard let date = ResetTimeParser.parse(text, now: Date()) else {
            isInvalid = true
            return
        }
        commit(date)
        text = ""
    }
}

private struct NameField: View {
    var name: String
    var commit: (String) -> Void
    @ViewState private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("Name", text: $text)
            .quietField()
            .focused($isFocused)
            .onAppear { text = name }
            .onSubmit(submit)
            .onChange(of: isFocused) { if !isFocused { submit() } }
            .onDisappear(perform: submit)
            .accessibilityLabel("Provider name")
    }

    private func submit() {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return text = name }
        if trimmed != name { commit(trimmed) }
    }
}

private struct PasteField: View {
    let store: AppStore
    let provider: Provider
    @ViewState private var text = ""

    var body: some View {
        let parsed = provider.preset?.parse(text, now: store.now) ?? UsageParser.parse(
            text, fallback: provider.session == nil ? .weekly : .session, now: store.now)
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                TextField(provider.preset?.hint ?? "Paste usage, e.g. 39% 5h resets in 2h 15m", text: $text)
                    .quietField()
                    .onSubmit { apply(parsed) }
                if text.isEmpty {
                    Button("Paste") { text = NSPasteboard.general.string(forType: .string) ?? "" }
                        .buttonStyle(ChipButtonStyle())
                } else {
                    Button("Apply") { apply(parsed) }
                        .buttonStyle(ChipButtonStyle(tint: provider.accent.color, isSelected: true))
                        .disabled(parsed.isEmpty)
                }
            }
            // Show what was understood before anything changes: pasted text can be ambiguous.
            if !text.isEmpty {
                Text(parsed.isEmpty ? "No usage found in this text" : summary(parsed))
                    .font(.system(size: 11)).monospacedDigit()
                    .foregroundStyle(parsed.isEmpty ? AnyShapeStyle(Color.warning) : AnyShapeStyle(.secondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func apply(_ usage: ParsedUsage) {
        guard !usage.isEmpty else { return }
        withAnimation(.drawer) {
            store.update(provider.id) { $0.apply(usage, now: $1) }
            text = ""
        }
    }

    private func summary(_ usage: ParsedUsage) -> String {
        var parts = WindowKind.allCases.compactMap { kind -> String? in
            guard let window = usage[kind] else { return nil }
            let values = [
                window.remaining.map { "\(Int($0.rounded()))% left" },
                window.resetsAt.map { "resets in \(TimeText.compact($0.timeIntervalSince(store.now)))" },
            ].compactMap { $0 }
            return "\(provider.label(kind)): \(values.joined(separator: ", "))"
        }
        if usage.ticketCount != nil || usage.ticketExpiresAt != nil {
            let expiry = usage.ticketExpiresAt.map { ", expires in \(TimeText.compact($0.timeIntervalSince(store.now)))" }
            parts.append("Banked: \(usage.ticketCount ?? max(1, provider.tickets.count))\(expiry ?? "")")
        }
        return parts.joined(separator: "\n")
    }
}
