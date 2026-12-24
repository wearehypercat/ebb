import EbbCore
import SwiftUI

/// The menu bar panel shows each provider's totals and one list of its connected accounts.
struct PoolPanel: View {
    let store: PoolStore
    let connection: ProxyConnection

    @State private var showsAccounts: Bool
    /// The setup steps to draw instead of working them out: `--snapshot` only.
    private let fixedSetup: ProxySetup?
    @AppStorage(ProxySetupView.skippedKey) private var skippedSetup = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openSettings) private var openSettings

    /// Expands, then collapses, on its own: `--demo disclosure`, and the tests that watch the height.
    private let playsDisclosureDemo: Bool
    /// The login whose reset card starts open: `--snapshot` only.
    private let initialResets: String?

    init(
        store: PoolStore, connection: ProxyConnection, showsAccounts: Bool? = nil, setup: ProxySetup? = nil,
        playsDisclosureDemo: Bool = LaunchOptions.demo == .disclosure, openResets: String? = nil
    ) {
        self.store = store
        self.connection = connection
        _showsAccounts = State(initialValue: showsAccounts ?? (LaunchOptions.demo == .accounts || (!LaunchOptions.isDemo && !playsDisclosureDemo)))
        fixedSetup = setup
        self.playsDisclosureDemo = playsDisclosureDemo
        initialResets = openResets
    }

    /// The first-run steps, while CLIProxyAPI isn't running here or no key works; see `ProxySetup`.
    private var setup: ProxySetup? {
        if let fixedSetup { return fixedSetup }
        guard !store.isOffline, !LaunchOptions.isDemo, LaunchOptions.snapshotDirectory == nil else { return nil }
        return ProxySetup.needed(ProxySetup.Facts(
            answers: connection.answers, install: connection.install, hasBinary: connection.hasBinary,
            keyCheck: connection.keyCheck, managementKeyIsSet: connection.managementKeyIsSet, hasSavedKey: connection.hasSavedKey,
            isRemote: connection.isRemote, hasLogins: !store.state.details.isEmpty, isSkipped: skippedSetup
        ))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // With Reduce Motion the swap between the two cross-fades without the height easing along.
            if let setup {
                ProxySetupView(setup: setup, connection: connection, store: store)
                    .transition(reduceMotion ? .opacity.animation(.easeInOut(duration: 0.2)) : .opacity)
            } else {
                pool
                    .transition(reduceMotion ? .opacity.animation(.easeInOut(duration: 0.2)) : .opacity)
            }
            Divider()
                .padding(.top, 8)
                .padding(.bottom, 6)
            footer
        }
        .padding(.horizontal, 14)
        .padding(.top, 11)
        .padding(.bottom, 8)
        .frame(width: 374)
        .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: 18))
        // The menu bar window sizes itself to this; without it, expanding clips the content.
        .fixedSize(horizontal: false, vertical: true)
        // The window has no title, so VoiceOver names the panel here.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: "Ebb"))
        .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: setup == nil)
        // Setup just ended, by a key or by skipping it: read at once rather than at the next poll.
        .onChange(of: setup == nil) { _, isDone in
            if isDone { store.refreshNow() }
        }
        .onAppear {
            PanelOpener.isPanelOpen = true
            store.panelDidOpen()
            if playsDisclosureDemo { playDisclosureDemo() }
        }
        .onDisappear { PanelOpener.isPanelOpen = false }
    }

    private var pool: some View {
        VStack(alignment: .leading, spacing: 0) {
            if store.outageAdvice != .none {
                ProxyDownNotice(store: store, connection: connection)
                    .padding(.bottom, 12)
            }
            if !store.state.providers.isEmpty {
                VStack(spacing: 5) {
                    ForEach(store.state.providers, id: \.self) { provider in
                        ProviderSummaryRow(provider: provider, summary: store.state.summaries[provider], forecast: store.state.forecasts[provider])
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(.primary.opacity(0.045), in: .rect(cornerRadius: 8))
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Pool usage")
            } else if store.state.details.isEmpty {
                noReading
            }
            ForEach(store.state.providers, id: \.self) { provider in
                if let health = store.incidents[provider], let line = health.line(title: ProviderDisplay.title(provider)),
                   let page = StatusPage.forProvider(provider) {
                    IncidentLine(text: line, page: page.pageURL)
                        .padding(.top, 6)
                }
            }
            ExpiringResetsNotice(details: store.state.details)
            if !store.state.details.isEmpty {
                AccountsDisclosure(count: store.state.details.count, showsQuotas: !store.state.providers.isEmpty, isExpanded: showsAccounts, limitResets: showsAccounts ? 0 : limitResetCount, action: toggleAccounts)
                    .padding(.top, 8)
                if showsAccounts {
                    AccountsSection(
                        store: store,
                        details: store.state.details,
                        isOffline: store.isOffline,
                        hasManagementKey: connection.endpoint != nil,
                        proxyReadAt: store.proxyReadAt,
                        usageAPIReadAt: store.state.usageAPIReadAt.values.max(),
                        proxyURL: connection.baseURL,
                        openResets: initialResets
                    )
                    .task(id: store.state.details.compactMap(\.authIndex)) { await store.loadResetRows() }
                    .padding(.top, 6)
                    .transition(.opacity.animation(.easeInOut(duration: 0.2)))
                }
            }
        }
    }

    /// Limit resets held across every login.
    private var limitResetCount: Int {
        LimitResets.count(store.state.details.compactMap(\.limitResets), at: .now)
    }

    /// The height changes in one step, on purpose: the menu bar's window takes its size from this
    /// view, so an animated height resizes it frame by frame, and each resize fights the status
    /// item's placement of the window, which jumps and settles. Only the rows and the chevron move.
    private func toggleAccounts() {
        showsAccounts.toggle()
    }

    /// Expands, then collapses, for screen recordings.
    private func playDisclosureDemo() {
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            toggleAccounts()
            try? await Task.sleep(for: .seconds(2.2))
            toggleAccounts()
        }
    }

    private func showSettings() {
        SettingsOpener.open(openSettings)
    }

    private var noReading: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: "–")
                .font(.system(size: 34, weight: .semibold, design: .rounded))
                .foregroundStyle(.tertiary)
            Text("No account could be read yet.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            RefreshButton(store: store)

            if store.state.summaries.values.contains(where: \.isPartial) {
                Label("Partial", systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help("Some accounts can't be read right now, so they're left out of these numbers.")
            }

            Spacer()

            Menu {
                Button("Copy Diagnostics") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(store.diagnosticsText(), forType: .string)
                }
                Button("Settings…", action: showSettings)
                    .keyboardShortcut(",")
                Divider()
                Button("Quit Ebb") {
                    NSApp.terminate(nil)
                }
                .keyboardShortcut("q")
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 22, height: 22)
                    .contentShape(.rect)
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("More")
        }
        .foregroundStyle(.secondary)
    }
}

/// The footer's refresh arrow. A tap starts the symbol's continuous rotation, which runs for at
/// least a turn and as long as the refresh does, then settles on its own; a refresh that got
/// through swaps in a checkmark for a second, one that got nothing shakes the arrow. Under
/// Reduce Motion the arrow pulses instead of turning, the checkmark cross-fades, and the
/// shake is a blink. The panel closing cuts all of it short.
private struct RefreshButton: View {
    let store: PoolStore

    @State private var isSpinning = false
    @State private var showsCheckmark = false
    @State private var isBlinking = false
    @State private var shakes = 0
    @State private var spunAt = Date.distantPast
    @State private var ending: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// A tap shows at least this much of the turn, even when the proxy answers at once.
    private static let shortestSpin: Duration = .milliseconds(800)
    /// Lets the rotation's outro settle before the arrow becomes a checkmark or shakes.
    private static let settle: Duration = .milliseconds(300)
    private static let checkmarkHold: Duration = .seconds(1)

    var body: some View {
        Button(action: tap) {
            Image(systemName: showsCheckmark ? "checkmark" : "arrow.clockwise")
                .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
                .symbolEffect(.rotate.byLayer, options: .repeat(.continuous), isActive: isSpinning && !reduceMotion)
                .symbolEffect(.pulse, options: .repeat(.continuous), isActive: isSpinning && reduceMotion)
                .symbolEffect(.wiggle.left, value: reduceMotion ? 0 : shakes)
                .opacity(isBlinking ? 0.25 : 1)
                .frame(width: 22, height: 22)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .help("Refresh")
        .accessibilityLabel("Refresh")
        // A refresh the setup steps start spins the arrow too.
        .onChange(of: store.isRefreshing) { _, inFlight in
            if inFlight { begin() }
        }
        .onChange(of: store.lastRefresh) { _, outcome in
            if let outcome { end(failed: outcome.failed) }
        }
        .onDisappear(perform: reset)
    }

    /// A second tap mid-flight starts nothing: the store refuses it, and the arrow is already turning.
    private func tap() {
        store.refreshNow()
        if store.isRefreshing { begin() }
    }

    private func begin() {
        ending?.cancel()
        withAnimation(.default) { showsCheckmark = false }
        guard !isSpinning else { return }
        spunAt = .now
        isSpinning = true
    }

    /// Only for a refresh this button is showing: one that ended while the panel was closed has
    /// nothing to finish. A sleep that ran out just as `reset()` cancelled the task resumes
    /// normally, so each step checks the cancellation itself.
    private func end(failed: Bool) {
        guard isSpinning else { return }
        ending?.cancel()
        ending = Task {
            let remaining = Self.shortestSpin - .seconds(Date.now.timeIntervalSince(spunAt))
            guard (try? await Task.sleep(for: max(remaining, .zero))) != nil, !Task.isCancelled else { return }
            isSpinning = false
            guard (try? await Task.sleep(for: Self.settle)) != nil, !Task.isCancelled else { return }
            if failed {
                if reduceMotion { await blink() } else { shakes += 1 }
                return
            }
            withAnimation(.default) { showsCheckmark = true }
            guard (try? await Task.sleep(for: Self.checkmarkHold)) != nil, !Task.isCancelled else { return }
            withAnimation(.default) { showsCheckmark = false }
        }
    }

    /// Two dips in place of the shake.
    private func blink() async {
        for _ in 0..<2 {
            withAnimation(.easeInOut(duration: 0.12)) { isBlinking = true }
            guard (try? await Task.sleep(for: .milliseconds(140))) != nil, !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.12)) { isBlinking = false }
            guard (try? await Task.sleep(for: .milliseconds(140))) != nil, !Task.isCancelled else { return }
        }
    }

    private func reset() {
        ending?.cancel()
        ending = nil
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            isSpinning = false
            showsCheckmark = false
            isBlinking = false
        }
    }
}

/// The proxy didn't answer: says so and, for a Homebrew install on this Mac, starts it on request;
/// otherwise shows the command to run. A refused key points at Settings; a remote proxy gets
/// neither, since nothing here could start it. See `ProxyOutage` for the choice.
private struct ProxyDownNotice: View {
    let store: PoolStore
    let connection: ProxyConnection

    @Environment(\.openSettings) private var openSettings
    @State private var didCopy = false

    var body: some View {
        let advice = store.outageAdvice
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(title(advice))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                switch advice {
                case .keyRefused:
                    Button("Settings…") { SettingsOpener.open(openSettings) }
                case .start:
                    Button(connection.startState == .starting ? String(localized: "Starting…") : String(localized: "Start"), action: start)
                        .disabled(connection.startState == .starting)
                case let .command(command):
                    Button(didCopy ? String(localized: "Copied") : String(localized: "Copy")) { copy(command) }
                case .none, .remoteUnreachable:
                    EmptyView()
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            if case let .command(command) = advice {
                Text(verbatim: command)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .lineLimit(2)
            }
            if case let .failed(message) = connection.startState {
                Text("Couldn't start: \(message)")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func title(_ advice: ProxyOutage.Advice) -> String {
        switch advice {
        case .keyRefused: String(localized: "The proxy refused the management key")
        case let .remoteUnreachable(host): String(localized: "Can't reach the proxy at \(host)")
        case .start, .command, .none: String(localized: "CLIProxyAPI isn't running")
        }
    }

    private func start() {
        Task {
            await connection.startProxy()
            if connection.startState == .idle { store.proxyWasStarted() }
        }
    }

    private func copy(_ command: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
        didCopy = true
    }
}

enum Motion {
    /// Delay between consecutive rows as they cascade in.
    static let stagger = 0.03
    static let reveal = Animation.spring(response: 0.35, dampingFraction: 0.85)
}

// MARK: - Windows

private struct ProviderSummaryRow: View {
    let provider: String
    let summary: PoolSummary?
    let forecast: PoolForecast?

    private var short: ShortWindow { ProviderDisplay.shortWindow(provider) }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let now = context.date
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    ProviderLogo(provider: provider)
                    Text(ProviderDisplay.title(provider))
                        .lineLimit(1)
                }
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)

                quota(.session, abbreviation: short.abbreviation, reading: summary?.session, now: now)
                quota(.weekly, abbreviation: String(localized: "Week"), reading: summary?.weekly, now: now)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(ProviderDisplay.title(provider))
        }
    }

    private func quota(_ window: PoolWindow, abbreviation: String, reading: WindowSummary?, now: Date) -> some View {
        let resets = reading?.resets.filter { $0.date > now } ?? []
        let notes = summary.map { PoolNotes.lines($0, window: window, now: now) } ?? []
        return ProviderQuotaMeter(
            window: window, short: short, abbreviation: abbreviation,
            reading: reading,
            line: window == .session ? GainLine.session(resets) : GainLine.weekly(resets),
            forecast: window == .session ? forecast?.session : forecast?.weekly,
            budget: window == .weekly ? summary?.weeklyBudget : nil,
            notes: notes, now: now,
            opensInHoverDemo: provider == ClaudeProvider().proxyName && window == .session
        )
    }
}

private struct ProviderQuotaMeter: View {
    let window: PoolWindow
    let short: ShortWindow
    let abbreviation: String
    let reading: WindowSummary?
    let line: GainLine?
    let forecast: Pace.Forecast?
    let budget: WeeklyBudget?
    let notes: [String]
    let now: Date
    let opensInHoverDemo: Bool

    @Environment(\.self) private var environment
    @State private var showsBreakdown = false
    @State private var pendingOpen: Task<Void, Never>?

    var body: some View {
        Group {
            if let reading {
                let level = PoolLevel(reading.freePercent)
                Button {
                    showsBreakdown.toggle()
                } label: {
                    meter(level: level, reading: reading)
                }
                .buttonStyle(.plain)
                .onHover(perform: hover)
                .popover(isPresented: $showsBreakdown, arrowEdge: .bottom) {
                    GainBreakdown(window: window, short: short, line: line, forecast: forecast, budget: budget, notes: notes, now: now)
                }
                .onAppear {
                    if opensInHoverDemo && LaunchOptions.demo == .hover { hover(true) }
                }
                .onDisappear { pendingOpen?.cancel() }
                .accessibilityLabel(window.title(short))
                .accessibilityValue(AccessibilityText.meter(
                    freePercent: level.percent, comingBackPercent: line?.points ?? 0,
                    lockedPercent: Int(reading.lockedPercent.rounded())
                ))
            } else {
                HStack {
                    Text(abbreviation).foregroundStyle(.secondary).fixedSize()
                    Spacer(minLength: 0)
                    Text(verbatim: "—").foregroundStyle(.secondary)
                }
                .help("No reading")
            }
        }
        .font(.caption)
        .frame(width: 88)
    }

    private func meter(level: PoolLevel, reading: WindowSummary) -> some View {
        HStack(spacing: 3) {
            Text(abbreviation).foregroundStyle(.secondary).fixedSize()
            Spacer(minLength: 0)
            Meter(
                free: reading.freePercent, comingBack: Double(line?.points ?? 0),
                locked: reading.lockedPercent, tint: level.warningTint ?? Color(Color.primary.resolve(in: environment))
            )
            .frame(width: 20, height: 4)
            Text(verbatim: "\(level.percent)%")
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(level.warningTint ?? Color.primary)
                .frame(width: 31, alignment: .trailing)
        }
        .contentShape(.rect)
    }

    private func hover(_ isHovering: Bool) {
        pendingOpen?.cancel()
        if !isHovering {
            showsBreakdown = false
            return
        }
        pendingOpen = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            showsBreakdown = true
        }
    }
}

/// Free share as a capsule; what comes back soon shows as a lighter segment after it, and what a
/// spent week locks is hatched at the far end. The plain track between them is what's used. A week
/// that resets within the window is both locked and coming back, so its hatch lies over the lighter
/// segment.
private struct Meter: View {
    let free: Double
    let comingBack: Double
    var locked = 0.0
    let tint: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Capsule()
            .fill(contrast.track)
            .overlay {
                GeometryReader { geometry in
                    let width = geometry.size.width
                    let freeWidth = width * min(max(free, 0), 100) / 100
                    ZStack(alignment: .trailing) {
                        HStack(spacing: 0) {
                            Rectangle().fill(tint).frame(width: freeWidth)
                            Rectangle().fill(tint.opacity(contrast == .increased ? 0.5 : 0.28)).frame(width: min(width * comingBack / 100, width - freeWidth))
                            Spacer(minLength: 0)
                        }
                        Hatch()
                            .fill(contrast == .increased ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                            .frame(width: min(width * max(locked, 0) / 100, width - freeWidth))
                            .clipped()
                    }
                }
            }
            .clipShape(.capsule)
            .animation(reduceMotion ? nil : .smooth, value: free)
    }
}

/// Diagonal bands over the track, the way Storage hatches purgeable space: there, but not to be
/// had. Laid from the trailing edge, so the pattern holds still while the segment grows.
private struct Hatch: Shape {
    private static let pitch: CGFloat = 4
    private static let band: CGFloat = 1.5

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let rise = rect.height
        var x = rect.maxX
        while x > rect.minX - rise {
            path.move(to: CGPoint(x: x, y: rect.maxY))
            path.addLine(to: CGPoint(x: x + Self.band, y: rect.maxY))
            path.addLine(to: CGPoint(x: x + Self.band + rise, y: rect.minY))
            path.addLine(to: CGPoint(x: x + rise, y: rect.minY))
            path.closeSubpath()
            x -= Self.pitch
        }
        return path
    }
}

/// The resets behind the gain line, the weekly window's daily share, then the pace sentence and what it rests on.
struct GainBreakdown: View {
    let window: PoolWindow
    let short: ShortWindow
    let line: GainLine?
    let forecast: Pace.Forecast?
    /// A daily share that lasts until the capped accounts reset; weekly only, see `WeeklyBudget`.
    var budget: WeeklyBudget?
    /// What's left out of the numbers, and how old they are once that's stale; see `PoolNotes`.
    var notes: [String] = []
    let now: Date

    var body: some View {
        let budgetLine = budget.flatMap { PaceText.budget($0, now: now) }
        VStack(alignment: .leading, spacing: 5) {
            if let line {
                Text("\(window.title(short)) resets")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 1)
                ForEach(line.items + line.later, id: \.date) { item in
                    HStack(spacing: 18) {
                        Text(verbatim: "+\(item.points)%")
                            .fontWeight(.medium)
                        Spacer(minLength: 0)
                        Text(window == .session ? TimeText.soon(item.date, now: now) : TimeText.later(item.date, now: now))
                            .foregroundStyle(.secondary)
                    }
                    .monospacedDigit()
                    .accessibilityElement(children: .combine)
                }
            }
            if let budgetLine {
                Text(budgetLine)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, line == nil ? 0 : 6)
            }
            if let forecast {
                Text("Pace")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.top, line == nil && budgetLine == nil ? 0 : 6)
                    .padding(.bottom, 1)
                Text(PaceText.sentence(forecast, window: window, short: short, now: now))
                    .fixedSize(horizontal: false, vertical: true)
                Text(PaceText.basis(forecast, window: window))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !notes.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(notes, id: \.self) { note in
                        Text(note)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            }
        }
        .frame(maxWidth: 220, alignment: .leading)
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(minWidth: 150)
    }
}

// MARK: - Accounts

private struct AccountsDisclosure: View {
    let count: Int
    let showsQuotas: Bool
    let isExpanded: Bool
    let limitResets: Int
    let action: () -> Void

    @State private var isHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Text("All accounts")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(count, format: .number)
                    .font(.caption.monospacedDigit())
                Spacer()
                if showsQuotas && isExpanded {
                    Text("Quota left").font(.caption)
                } else if limitResets > 0 {
                    LimitResetMark(count: limitResets)
                        .help(LimitResetText.count(limitResets))
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .animation(reduceMotion ? nil : Motion.reveal, value: isExpanded)
            }
            .foregroundStyle(.secondary)
            .padding(.vertical, 3)
            .padding(.horizontal, 6)
            .background(.quaternary.opacity(isHovering ? 1 : 0), in: .rect(cornerRadius: 6))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -6)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .accessibilityLabel(isExpanded ? String(localized: "Hide accounts") : String(localized: "Show accounts"))
        .accessibilityValue([count.formatted(), limitResets > 0 ? LimitResetText.count(limitResets) : nil].compactMap(\.self).joined(separator: ", "))
    }
}

/// A reset arrow and a count: how many limit resets the logins hold, while the list is closed.
private struct LimitResetMark: View {
    let count: Int

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: "arrow.counterclockwise")
                .font(.caption2.weight(.bold))
            Text(verbatim: "\(count)")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
        }
        .accessibilityHidden(true)
    }
}

/// A provider's accounts, in the order the summary lists providers; the rest follow by name.
struct AccountGroup: Identifiable {
    let provider: String
    let accounts: [AccountDetail]
    /// Rows before this group, so the cascade runs on through the list.
    let offset: Int

    var id: String { provider }

    static func make(_ accounts: [AccountDetail], order: [String]) -> [Self] {
        let byProvider = Dictionary(grouping: accounts, by: \.provider)
        let rest = byProvider.keys.filter { !order.contains($0) }.sorted {
            ProviderDisplay.title($0).localizedStandardCompare(ProviderDisplay.title($1)) == .orderedAscending
        }
        var offset = 0
        return (order + rest).compactMap { provider in
            guard let accounts = byProvider[provider] else { return nil }
            defer { offset += accounts.count }
            return Self(provider: provider, accounts: accounts, offset: offset)
        }
    }
}

private struct AccountsSection: View {
    let store: PoolStore
    let details: [AccountDetail]
    let isOffline: Bool
    let hasManagementKey: Bool
    let proxyReadAt: Date?
    let usageAPIReadAt: Date?
    let proxyURL: URL
    /// The login whose reset card is open, by its proxy key; one at a time.
    @State var openResets: String?

    var body: some View {
        let accounts = AccountDetail.orderedForDisplay(details)
        VStack(alignment: .leading, spacing: 5) {
            // Tall enough for ten accounts before it scrolls.
            if accounts.count > 10 {
                ScrollView { rows(accounts) }
                    .frame(height: 420)
            } else {
                rows(accounts)
            }
            let held = accounts.filter(\.isStuckInCooldown)
            if !held.isEmpty {
                StuckCooldownLine(count: held.count, command: StuckCooldown.resetCommand(baseURL: proxyURL, authIndexes: held.compactMap(\.authIndex)))
                    .padding(.top, 2)
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(freshness(now: context.date))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 7)
        }
    }

    private func rows(_ accounts: [AccountDetail]) -> some View {
        let groups = AccountGroup.make(accounts, order: store.state.providers)
        return TimelineView(.periodic(from: .now, by: 60)) { context in
            VStack(alignment: .leading, spacing: 12) {
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        AccountGroupHeader(
                            provider: group.provider, showsQuotas: group.accounts.contains { !$0.isHealthOnly },
                            showsFable: group.accounts.contains(where: \.showsFableWeekly)
                        )
                        ForEach(Array(group.accounts.enumerated()), id: \.element.id) { index, detail in
                            AccountRow(store: store, detail: detail, now: context.date, openResets: $openResets)
                                .cascadeIn(index: group.offset + index)
                        }
                    }
                }
            }
        }
    }

    private func freshness(now: Date) -> String {
        if isOffline { return String(localized: "Offline · cached readings only") }
        let proxy = proxyReadAt.map { String(localized: "From proxy · \(TimeText.ago($0, now: now))") }
            ?? (hasManagementKey ? String(localized: "No proxy reading") : String(localized: "No management access"))
        guard let usageAPIReadAt else { return proxy }
        return String(localized: "\(proxy) · Usage API · \(TimeText.ago(usageAPIReadAt, now: now))")
    }
}

/// Accounts the proxy keeps skipping though their quota is back. Ebb never resets them itself.
private struct StuckCooldownLine: View {
    let count: Int
    /// Empty when no held login has a usable auth index.
    let command: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(StuckCooldown.line(count: count))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !command.isEmpty {
                Spacer(minLength: 0)
                Button("Copy Fix") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(command, forType: .string)
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .help("Copies the curl command for CLIProxyAPI's reset-quota call. Set MANAGEMENT_KEY to your management key before running it.")
            }
        }
    }
}

/// The provider's status page reports a problem with what this pool runs on.
private struct IncidentLine: View {
    let text: String
    let page: URL

    var body: some View {
        let host = page.host() ?? String(localized: "the status page")
        Link(destination: page) {
            Label(text, systemImage: "exclamationmark.triangle.fill")
                .labelStyle(IncidentLabelStyle())
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .help("Open \(host)")
    }
}

private struct IncidentLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.foregroundStyle(.orange)
            configuration.title
        }
    }
}

/// Column widths shared by the group headers and the rows, so every number lines up.
private enum AccountColumns {
    static let quota: CGFloat = 42
    static let reset: CGFloat = 56
    static let dot: CGFloat = 14
    /// Sets the header's text in from its band, and the rows' dots under it.
    static let inset: CGFloat = 8
    /// A model name, the same in every language.
    static let fable = "Fable"
}

/// A provider's name over its accounts, with the column titles its rows line up under.
private struct AccountGroupHeader: View {
    let provider: String
    let showsQuotas: Bool
    let showsFable: Bool

    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 5) {
                ProviderLogo(provider: provider)
                Text(ProviderDisplay.title(provider)).fontWeight(.semibold).lineLimit(1)
            }
            Spacer(minLength: 4)
            if showsQuotas {
                Group {
                    Text(ProviderDisplay.shortWindow(provider).abbreviation)
                    Text("Week")
                    Text(verbatim: AccountColumns.fable).opacity(showsFable ? 1 : 0)
                }
                .foregroundStyle(.secondary)
                .frame(width: AccountColumns.quota, alignment: .trailing)
                Color.clear.frame(width: AccountColumns.reset, height: 1)
            }
        }
        .font(.caption)
        .padding(.leading, AccountColumns.inset)
        .padding(.vertical, 5)
        .background {
            // Strongest behind the name and fading toward the numbers, so the column titles stay easy to read.
            let tint = ProviderDisplay.tint(provider)
            let strength = contrast == .increased ? 1.5 : 1
            RoundedRectangle(cornerRadius: 6)
                .fill(LinearGradient(colors: [tint.opacity(0.34 * strength), tint.opacity(0.12 * strength)], startPoint: .leading, endPoint: .trailing))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ProviderDisplay.title(provider))
        .accessibilityAddTraits(.isHeader)
    }
}

/// One account: who it is and when its week turns over, what's left in each window, and its reset.
private struct AccountRow: View {
    let store: PoolStore
    let detail: AccountDetail
    let now: Date
    @Binding var openResets: String?

    private var providerName: String { ProviderDisplay.title(detail.provider) }
    private var short: ShortWindow { ProviderDisplay.shortWindow(detail.provider) }
    private var isOpen: Bool { detail.authIndex != nil && openResets == detail.authIndex }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 0) {
                identity.padding(.leading, AccountColumns.inset)
                Spacer(minLength: 4)
                if note == nil {
                    quotas
                    // The clear layer holds the column open for accounts with nothing to reset.
                    ZStack(alignment: .trailing) {
                        Color.clear.frame(height: 1)
                        resetSlot
                    }
                    .frame(width: AccountColumns.reset)
                }
            }
            if let index = detail.authIndex {
                if isOpen, let grants = detail.currentResets(at: now), !grants.isEmpty {
                    ResetCard(detail: detail, grants: grants, now: now, isOffline: store.isOffline) {
                        openResets = nil
                    } use: { grant in
                        openResets = nil
                        Task { await store.updateResets(detail, using: grant) }
                    }
                } else if let outcome {
                    ResetOutcomeLine(outcome: outcome)
                        .padding(.leading, AccountColumns.inset + AccountColumns.dot)
                        .id(index)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var identity: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            StatusDot(status: detail.status, readAt: detail.readAt, message: detail.healthMessage, proxyHealth: detail.proxyHealth)
                .frame(width: AccountColumns.dot, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(detail.label)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let plan = detail.planBadge {
                        Text(plan).font(.caption).foregroundStyle(.secondary).fixedSize()
                    }
                }
                if let subtitle {
                    Text(subtitle.text)
                        .font(.caption)
                        .foregroundStyle(subtitle.isWarning ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
        }
        .contentShape(.rect)
        .help(hoverLines.joined(separator: "\n"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rowLabel)
        .accessibilityValue(hoverLines.joined(separator: ", "))
    }

    private var subtitle: (text: String, isWarning: Bool)? {
        if let note { return (note, false) }
        if case let .coolingDown(until) = detail.proxyHealth {
            return (until.map { String(localized: "Retry \(TimeText.later($0, now: now))") } ?? String(localized: "Cooling down"), true)
        }
        if let reset = detail.weeklyResetsAt, reset > now {
            return (String(localized: "Week resets \(TimeText.later(reset, now: now))"), false)
        }
        if let reset = detail.fableWeekly?.resetsAt, reset > now {
            return (String(localized: "Fable resets \(TimeText.later(reset, now: now))"), false)
        }
        return detail.readAt == nil ? (String(localized: "No reading"), false) : nil
    }

    private var quotas: some View {
        HStack(spacing: 0) {
            QuotaCell(title: short.title, free: detail.sessionFree, reset: detail.sessionResetsAt, now: now)
            QuotaCell(title: String(localized: "Weekly"), free: detail.weeklyFree, reset: detail.weeklyResetsAt, isUncapped: detail.hasNoWeeklyCap, now: now)
            if detail.showsFableWeekly {
                QuotaCell(title: AccountColumns.fable, free: detail.fableFree(at: now), reset: detail.fableWeekly?.resetsAt, now: now)
            } else {
                Color.clear.frame(width: AccountColumns.quota, height: 1)
            }
        }
    }

    @ViewBuilder private var resetSlot: some View {
        if detail.provider == ClaudeProvider().proxyName, let index = detail.authIndex {
            if store.resetBusy.contains(index) {
                ProgressView()
                    .controlSize(.mini)
                    .frame(width: 44)
                    .help(Text(verbatim: "Checking resets…"))
            } else if let grants = detail.currentResets(at: now) {
                if !grants.isEmpty {
                    Button {
                        openResets = isOpen ? nil : index
                    } label: {
                        Text(verbatim: "Reset")
                    }
                    .buttonStyle(ResetButtonStyle(isUrgent: detail.isWorthResetting(grants, at: now), isOpen: isOpen))
                    .help(Text(verbatim: grants.map { ResetText.summary($0, now: now) }.joined(separator: "\n")))
                    .accessibilityLabel(Text(verbatim: "Resets for \(detail.email)"))
                    .accessibilityValue(Text(verbatim: grants.map { ResetText.summary($0, now: now) }.joined(separator: ", ")))
                }
            } else {
                Button { Task { await store.updateResets(detail) } } label: {
                    Image(systemName: "arrow.clockwise").font(.caption).frame(width: 44, height: 20).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .disabled(store.isOffline)
                .help(Text(verbatim: "Check for resets"))
                .accessibilityLabel(Text(verbatim: "Check for resets"))
            }
        }
    }

    /// What the last tap on Use came to. A failed check only leaves the arrow to try again.
    private var outcome: ResetOutcomeLine.Outcome? {
        guard let index = detail.authIndex else { return nil }
        if store.resetApplying.contains(index) { return .applying }
        guard let message = store.resetMessages[index] else { return nil }
        return message == ResetService.Result.used.message ? .used(message) : .problem(message)
    }

    private var hoverLines: [String] {
        [detail.email, detail.share.map { String(localized: "Share of new threads within \(providerName)") + ": \(Int($0.rounded()))%" },
         detail.extraUsage?.text, detail.healthMessage,
         detail.isStuckInCooldown ? String(localized: "Still held in cooldown by CLIProxyAPI, though its quota is back") : nil]
            .compactMap { $0 }
    }

    private var note: String? {
        switch detail.status {
        case .limitsUnavailable: String(localized: "Limits not available")
        case .disabledByUser, .health(.disabled): String(localized: "Disabled")
        case .retired: String(localized: "Retired")
        case .health(.ok): String(localized: "Operational")
        case let .health(.coolingDown(until)):
            until.map { String(localized: "Retry \(TimeText.later($0, now: now))") } ?? String(localized: "Cooling down")
        case .health(.failing): String(localized: "Failing")
        case .active, .stale: nil
        }
    }

    private var rowLabel: String {
        let status = StatusDot.description(status: detail.status, readAt: detail.readAt, message: detail.healthMessage)
        if let note { return [detail.label, providerName, detail.planBadge, note].compactMap { $0 }.joined(separator: ", ") }
        return AccessibilityText.accountRow(
            name: "\(detail.label), \(providerName)", plan: detail.planBadge, status: status, short: short,
            sessionFree: detail.sessionFree.map { PoolLevel($0).percent }, weeklyFree: detail.weeklyFree.map { PoolLevel($0).percent },
            hasNoWeeklyCap: detail.hasNoWeeklyCap, share: detail.share.map { Int($0.rounded()) }
        )
    }
}

/// What's left in one window: the number, over a hairline meter.
private struct QuotaCell: View {
    let title: String
    let free: Double?
    let reset: Date?
    var isUncapped = false
    let now: Date

    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let level = free.map(PoolLevel.init)
        VStack(alignment: .trailing, spacing: 4) {
            Text(verbatim: level.map { "\($0.percent)%" } ?? (isUncapped ? "∞" : "—"))
                .font(.caption.weight(level?.warningTint == nil ? .medium : .semibold))
                .monospacedDigit()
                .foregroundStyle(level.map { AnyShapeStyle($0.warningTint ?? .primary) } ?? AnyShapeStyle(.secondary))
            Capsule()
                .fill(contrast.track)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(level?.warningTint ?? Color.primary.opacity(0.4))
                        .frame(width: 30 * min(max(free ?? 0, 0), 100) / 100)
                }
                .frame(width: 30, height: 3)
                .opacity(level == nil ? 0 : 1)
        }
        .frame(width: AccountColumns.quota, alignment: .trailing)
        .contentShape(.rect)
        .help(help(level))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(help(level))
    }

    private func help(_ level: PoolLevel?) -> String {
        guard let level else { return isUncapped ? String(localized: "No weekly limit") : String(localized: "No reading") }
        let remaining = String(localized: "\(title): \(level.percent)% left")
        guard let reset, reset > now else { return remaining }
        return remaining + "\n" + String(localized: "Resets \(reset.formatted(date: .abbreviated, time: .shortened))")
    }
}

// MARK: - Manual resets

enum ResetText {
    /// "tonight at 11:59 PM", "tomorrow at 9:00 AM", "Mar 8, 2027".
    static func deadline(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let time = ClockText.time(date, timeZone: calendar.timeZone)
        if calendar.isDate(date, inSameDayAs: now) {
            return (calendar.component(.hour, from: date) >= 18 ? "tonight at " : "today at ") + time
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return "tomorrow at " + time
        }
        return "on " + date.formatted(date: .abbreviated, time: .omitted)
    }

    static func summary(_ grant: ManualReset, now: Date) -> String {
        "\(grant.kind) reset" + (grant.count > 1 ? " ×\(grant.count)" : "")
            + (grant.available ? "" : ", on hold")
            + (grant.expiry.map { ", expires " + deadline($0, now: now) } ?? "")
    }

    /// One line for everything about to lapse, instead of a warning on every row.
    static func expiring(_ grants: [ManualReset], now: Date) -> String? {
        let soon = grants.filter { $0.available && $0.expiresSoon(at: now) }
        guard let first = soon.compactMap(\.expiry).min() else { return nil }
        let count = soon.reduce(0) { $0 + $1.count }
        let kinds = Set(soon.map(\.kind))
        let kind = kinds.count == 1 ? (kinds.first == "Full" ? "full " : "\(kinds.first ?? "") ") : ""
        let noun = "\(count) \(kind)reset" + (count == 1 ? "" : "s")
        let isShared = soon.allSatisfy { $0.expiry == first }
        return isShared
            ? "\(noun) expire\(count == 1 ? "s" : "") \(deadline(first, now: now))"
            : "\(noun) expire within a day, the first \(deadline(first, now: now))"
    }
}

private struct ExpiringResetsNotice: View {
    let details: [AccountDetail]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            if let text = ResetText.expiring(details.flatMap { $0.currentResets(at: context.date) ?? [] }, now: context.date) {
                HStack(spacing: 6) {
                    Image(systemName: "clock.badge.exclamationmark").foregroundStyle(.orange)
                    Text(verbatim: text)
                    Spacer(minLength: 0)
                }
                .font(.caption.weight(.medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(.orange.opacity(0.12), in: .rect(cornerRadius: 8))
                .padding(.top, 6)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Quiet until the account is running dry, so the one worth resetting stands out.
private struct ResetButtonStyle: ButtonStyle {
    let isUrgent: Bool
    let isOpen: Bool

    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        let strength = (isUrgent ? 0.18 : 0.07) + (isOpen || isHovering ? 0.07 : 0) + (configuration.isPressed ? 0.07 : 0)
        configuration.label
            .font(.caption.weight(.medium))
            .foregroundStyle(isUrgent ? Color.accentColor : Color.primary.opacity(0.8))
            .frame(width: 44, height: 20)
            .background((isUrgent ? Color.accentColor : Color.primary).opacity(strength), in: .capsule)
            .contentShape(.capsule)
            .onHover { isHovering = $0 }
    }
}

/// What a reset would give back, then the button that spends it. This is the confirmation:
/// nothing is sent until Use is pressed here.
private struct ResetCard: View {
    let detail: AccountDetail
    let grants: [ManualReset]
    let now: Date
    let isOffline: Bool
    let cancel: () -> Void
    let use: (ManualReset) -> Void

    @State private var position = 0

    var body: some View {
        let grant = grants[min(position, grants.count - 1)]
        let effects = detail.effects(of: grant, at: now)
        VStack(alignment: .leading, spacing: 10) {
            if grants.count > 1 {
                Picker(selection: $position) {
                    ForEach(grants.indices, id: \.self) { Text(verbatim: "\(grants[$0].kind) reset").tag($0) }
                } label: {
                    Text(verbatim: "Reset")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
            }
            if !grant.clears.isEmpty {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(effects, id: \.title) { effect in
                        self.effect(effect).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            HStack(alignment: .center, spacing: 6) {
                Text(verbatim: footnote(grant, effects: effects))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button(action: cancel) { Text(verbatim: "Cancel") }
                Button { use(grant) } label: { Text(verbatim: "Use \(grant.kind == "Full" ? "full" : grant.kind) reset") }
                    .buttonStyle(UseButtonStyle())
                    .disabled(isOffline || !grant.available || grant.id == nil)
                    .accessibilityLabel(Text(verbatim: "Use \(grant.kind) reset for \(detail.email)"))
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 8))
    }

    private func effect(_ effect: ResetEffect) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: effect.title).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 3) {
                if effect.isRestored, effect.percent != 100 {
                    Text(verbatim: effect.percent.map { "\($0)%" } ?? "—").foregroundStyle(.secondary)
                    Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.secondary)
                    Text(verbatim: "100%").fontWeight(.semibold).foregroundStyle(.green)
                } else {
                    Text(verbatim: effect.percent.map { "\($0)%" } ?? "—")
                    Text(verbatim: "no change").font(.caption2)
                }
            }
            .font(.callout)
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    private func footnote(_ grant: ManualReset, effects: [ResetEffect]) -> String {
        if !grant.available { return "On hold right now." }
        if !grant.clears.isEmpty, effects.allSatisfy({ !$0.isRestored || $0.percent == 100 }) {
            return "Already full, so this would be wasted."
        }
        return "Can’t be undone." + (grant.expiry.map { "\nExpires \(ResetText.deadline($0, now: now))." } ?? "")
    }
}

/// Always in the accent colour: the system's prominent button turns grey, and reads like Cancel,
/// whenever the menu bar's window isn't key.
private struct UseButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.medium)
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .frame(height: 20)
            .background(Color.accentColor, in: .rect(cornerRadius: 5))
            .brightness(configuration.isPressed ? -0.1 : 0)
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(.rect)
    }
}

private struct ResetOutcomeLine: View {
    enum Outcome: Equatable {
        case applying, used(String), problem(String)
    }

    /// Where a reset can always be spent, whatever Anthropic lets this login do from here.
    static let usagePage = URL(string: "https://claude.ai/settings/usage")!

    let outcome: Outcome

    var body: some View {
        HStack(spacing: 5) {
            switch outcome {
            case .applying:
                Text(verbatim: "Applying reset…")
            case let .used(message):
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text(verbatim: message)
            case let .problem(message):
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(verbatim: message)
                Spacer(minLength: 4)
                Link("Use on claude.ai", destination: Self.usagePage)
                    .foregroundStyle(Color.accentColor)
                    .fixedSize()
                    .help("Opens Settings → Usage on claude.ai. Sign in there as the account whose reset you want to use.")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .contain)
    }
}

private struct StatusDot: View {
    let status: AccountDetail.Status
    let readAt: Date?
    var message: String?
    var proxyHealth: AccountHealth.State?

    var body: some View {
        let description = Self.description(status: status, readAt: readAt, message: message)
        Group {
            if case .coolingDown = proxyHealth {
                Circle().fill(.orange)
            } else {
                dot
            }
        }
        .frame(width: 7, height: 7)
        .help(description)
        .accessibilityLabel(description)
    }

    @ViewBuilder private var dot: some View {
        switch status {
        case .active, .health(.ok): Circle().fill(.green)
        case .stale: Circle().fill(.yellow)
        case .retired: Circle().strokeBorder(.secondary, lineWidth: 1.2)
        case .disabledByUser, .health(.disabled): Circle().fill(.tertiary)
        case .limitsUnavailable: Circle().strokeBorder(.yellow, lineWidth: 1.2)
        case .health(.coolingDown): Circle().fill(.orange)
        case .health(.failing): Circle().fill(.red)
        }
    }

    static func description(status: AccountDetail.Status, readAt: Date?, message: String?) -> String {
        switch status {
        case .active: String(localized: "Counted in the pool")
        case .stale: readAt.map { String(localized: "Last read \(TimeText.ago($0, now: .now)); counted as last seen") } ?? String(localized: "Not read yet")
        case .retired: String(localized: "Retired by Ebb: its plan isn't active")
        case .disabledByUser, .health(.disabled): String(localized: "Disabled in the proxy")
        case .limitsUnavailable: String(localized: "The provider refused the proxy's token for its usage, so this login is left out of the pool")
        case .health(.ok): String(localized: "Working; this provider reports no usage windows")
        case .health(.coolingDown): message.map { String(localized: "Held back by the proxy: \($0)") } ?? String(localized: "Held back by the proxy")
        case .health(.failing): message.map { String(localized: "Failing: \($0)") } ?? String(localized: "Failing")
        }
    }
}

private struct CascadeIn: ViewModifier {
    let index: Int

    @State private var isShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(isShown ? 1 : 0)
            .offset(y: isShown || reduceMotion ? 0 : -5)
            .onAppear {
                let animation = reduceMotion ? Animation.easeOut(duration: 0.2) : Motion.reveal.delay(Motion.stagger * Double(index))
                withAnimation(animation) { isShown = true }
            }
    }
}

private extension View {
    /// Fades and settles in after `index` rows' worth of delay.
    func cascadeIn(index: Int) -> some View {
        modifier(CascadeIn(index: index))
    }
}

extension ColorSchemeContrast {
    /// Tertiary text and quaternary tracks read at the standard contrast; someone who asked
    /// for more gets them a step stronger.
    var faint: HierarchicalShapeStyle { self == .increased ? .secondary : .tertiary }
    var track: HierarchicalShapeStyle { self == .increased ? .tertiary : .quaternary }
}
