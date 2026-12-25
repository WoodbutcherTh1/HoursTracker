import SwiftUI
import UIKit

@main
struct HoursTrackerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var viewModel = AppViewModel.shared
    @StateObject private var appLock = AppLockController()
    @ObservedObject private var appLanguage = AppLanguageController.shared
    @ObservedObject private var legal = LegalConsent.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var showLaunchSplash = true

    var body: some Scene {
        WindowGroup {
            ZStack {
                MainTabView(viewModel: viewModel)
                    .keyboardDismissible()
                    // Remount tabs when language changes so UIKit tab items + L10n
                    // strings refresh. Keep this off the splash/`@State` so changing
                    // language does not replay the launch animation.
                    .id(appLanguage.preference)

                // Terms of Use + Privacy Policy: nothing else is usable until agreed
                // (onboarding waits for it too, see MainTabView).
                if !legal.isAccepted {
                    LegalConsentView(consent: legal, viewModel: viewModel)
                        .id(appLanguage.preference)
                        .transition(.opacity)
                        .animation(.easeInOut(duration: 0.25), value: legal.isAccepted)
                }

                if appLock.isEnabled && appLock.isLocked {
                    AppLockView(controller: appLock)
                        .transition(.opacity)
                        .animation(.easeInOut(duration: 0.2), value: appLock.isLocked)
                }

                // Always redact for app-switcher snapshots, regardless of App Lock.
                if scenePhase != .active {
                    PrivacyOverlayView()
                        .transition(.opacity)
                        .animation(.easeInOut(duration: 0.15), value: scenePhase)
                }

                if showLaunchSplash {
                    LaunchHourglassSplash()
                        .transition(.opacity)
                        .zIndex(100)
                        .animation(.easeInOut(duration: 0.45), value: showLaunchSplash)
                }
            }
            .environment(\.locale, appLanguage.locale)
            .environment(\.layoutDirection, appLanguage.layoutDirection)
            // HoursTracker is a dark app: Home, the payslip screens, the lock screen and
            // the splash have always painted their own dark surface regardless of the
            // device appearance. History, Export and Settings used to follow the system
            // instead, so a phone in light mode got a half-light app. Pinning the scheme
            // makes the whole thing consistent and lets AppBackgroundTheme's color show
            // through on every screen, which is the point of the background picker.
            .preferredColorScheme(.dark)
            .environmentObject(appLock)
            .environmentObject(appLanguage)
            .onAppear {
                // Prime the shared App Group cache off the main thread so later reads of
                // WidgetBridge.hidePay (Settings body, Watch snapshot) don't block on
                // cfprefsd. Must run before those views evaluate — kick it off first.
                WidgetBridge.warmSharedCache()
                ExportTempFileStore.wipeAll()
                PayslipStore.shared.sweepOrphanedFiles()
                viewModel.retryLoadIfNeeded()
                WatchConnectivityManager.shared.configure(viewModel: viewModel, appLock: appLock)
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("UITEST_SCREENSHOTS") {
                    viewModel.seedDemoDataForScreenshots()
                } else {
                    viewModel.syncNow()
                }
                #else
                viewModel.syncNow()
                #endif
                KeyboardTapDismissInstaller.shared.installIfNeeded()
                // Widget button taps that happened while the app was closed
                // are consumed here (the Darwin observer handles the warm path).
                WidgetActionBroadcaster.shared.installIfNeeded()
                viewModel.consumeWidgetActionIfNeeded()
                viewModel.refreshAppShortcuts()
                AnnouncementCenter.shared.refresh()
                if appLock.isEnabled {
                    Task { await appLock.unlock() }
                }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(2100))
                    showLaunchSplash = false
                }
            }
            // Widgets, Live Activity and Watch follow the in-app language.
            .onChange(of: appLanguage.preference) { _, _ in
                viewModel.refreshLiveSurfaces()
            }
            .onChange(of: scenePhase) { _, phase in
                appLock.handleScenePhase(phase)
                // Wipe on background only — `.inactive` also fires while the share
                // sheet is presented and would delete the file mid-share.
                if phase == .active {
                    HomeAccentTheme.shared.applyUIKitTint()
                    SettingsUnsavedReminder.cancel()
                    viewModel.retryLoadIfNeeded()
                    // The live pay curve prices against the settings/session list at
                    // the moment it was built — rebuild it the instant the app comes
                    // back, so a shift left open in the background doesn't show a pay
                    // figure priced against stale inputs until something else happens
                    // to trigger a rebuild.
                    viewModel.refreshLiveCurve()
                    viewModel.syncNow()
                    viewModel.refreshShiftReminders()
                    viewModel.takeDailyBackupIfNeeded()
                    AnnouncementCenter.shared.refresh()
                    Task { await SupportInbox.shared.check() }
                    Task { await WidgetNudge.refresh() }
                    if appLock.isEnabled && appLock.isLocked {
                        Task { await appLock.unlock() }
                    }
                } else if phase == .background {
                    // iOS suspends the app shortly after this, which stops the 60s
                    // `syncWidget()` refresh loop — the Live Activity's curve (and
                    // the slope it extrapolates from) is then frozen at whatever it
                    // was when suspension hit. One last push right before that,
                    // priced at this exact instant, gives the Live Activity the
                    // freshest possible starting point for however long the device
                    // actually keeps it suspended. This is a mitigation, not a fix —
                    // the real fix for a shift left open for a long background
                    // stretch is ActivityKit push updates (APNs-delivered
                    // `ContentState`, which land even while the app is fully
                    // suspended); there is no push infrastructure in this project
                    // yet, so that remains a future backend task.
                    if viewModel.activeSession != nil {
                        viewModel.syncWidget()
                    }
                    ExportTempFileStore.wipeAll()
                    if SettingsUnsavedChanges.shared.hasChanges {
                        SettingsUnsavedReminder.schedule()
                    }
                }
            }
        }
    }
}

/// The two sheets a `MainTabView` can show at its own level (as opposed to inside a
/// single tab). Kept as one routed sheet rather than two independent
/// `.sheet(isPresented:)` modifiers on the same `TabView`: `showPendingScannerReview`
/// flips `true` from inside a background `Task` the instant a scan finishes, entirely
/// independent of whatever the user is doing — including with the assistant chat already
/// open, since both are reachable from every tab. Two simultaneously-live sheets on one
/// view is a documented SwiftUI conflict (at most one can actually present), so unifying
/// them here removes the race outright rather than leaving it to be discovered live.
private enum MainSheetRoute: Identifiable, Hashable {
    case assistant
    case scannerReview
    case scanner
    case supportChat

    var id: Self { self }
}

/// Destinations reachable from the `hourstracker://` deep-link scheme
/// (widget taps, widgetURL areas, and home-screen quick actions).
private enum AppTab: String {
    case home
    case history
    case payslips
    case export
    case settings
}

struct MainTabView: View {
    @ObservedObject var viewModel: AppViewModel
    @EnvironmentObject private var appLanguage: AppLanguageController
    // Deep links (widget taps / quick actions) switch tabs by name.
    @State private var selectedTab: AppTab = .home
    /// The tab the user tried to open while Settings had unsaved changes.
    @State private var pendingTab: AppTab?
    @ObservedObject private var unsavedSettings = SettingsUnsavedChanges.shared
    @AppStorage("hasSeenOnboarding.v1") private var hasSeenOnboarding = false
    @ObservedObject private var legal = LegalConsent.shared
    // The Home screen's color picker is app-wide: this drives the tab bar's selected
    // color and every standard button/toggle/link tint across History, Export, and
    // Settings, not just Home's own neon-styled elements.
    @ObservedObject private var homeTheme = HomeAccentTheme.shared
    @ObservedObject private var announcements = AnnouncementCenter.shared
    @ObservedObject private var supportInbox = SupportInbox.shared
    @ObservedObject private var whatsNew = WhatsNewCenter.shared
    @ObservedObject private var updateReminder = UpdateReminderCenter.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var showAnnouncementDetails = false
    @State private var pendingSupportChatPrefill: String?
    @State private var keyboardVisible = false

    /// A scan that completes while the assistant is already open stays queued rather
    /// than yanking the assistant away mid-conversation: the existing "ready for review"
    /// banner (below) already reappears the moment the assistant closes, since clearing
    /// the route resets `showPendingScannerReview` back to false and its guard condition
    /// is keyed on exactly that flag. Nothing is lost — the user just finishes what they
    /// were doing first.
    private var activeSheetRoute: Binding<MainSheetRoute?> {
        Binding(
            get: {
                if viewModel.showScannerSheet { return .scanner }
                if supportInbox.showChat { return .supportChat }
                if viewModel.showAssistant { return .assistant }
                if viewModel.showPendingScannerReview { return .scannerReview }
                return nil
            },
            set: { newRoute in
                viewModel.showAssistant = (newRoute == .assistant)
                supportInbox.showChat = (newRoute == .supportChat)
                viewModel.showPendingScannerReview = (newRoute == .scannerReview)
                viewModel.showScannerSheet = (newRoute == .scanner)
            }
        )
    }

    var body: some View {
        let _ = appLanguage.preference // keep tab labels tied to language changes
        // Each tab now resets its own transient UI (expanded calendar, open
        // sheets/dialogs, selection, pushed screens) from its own `.onDisappear` —
        // "comes back closed," same intent as the removed `.id(tabResetTokens[...])`
        // below, but without forcing SwiftUI to destroy and rebuild the tab's entire
        // view (and the UIKit UIHostingController TabView backs it with) on every
        // single switch. That destroy-and-rebuild-on-every-switch pattern is the
        // suspected cause of an EXC_BAD_ACCESS crash reported on-device during rapid
        // tab switching — not confirmed with a symbolicated crash log, but
        // architecturally the single highest-risk thing in this file, so it's the
        // first thing removed. `HomeView` already proved `.onAppear`/`.onDisappear`
        // fire reliably per tab switch here (see its pre-existing `isHomeVisible`).
        TabView(selection: tabSelection) {
            HomeView(viewModel: viewModel)
                .tabItem {
                    Label(L10n.tabHome, systemImage: "clock.fill")
                        .accessibilityIdentifier("tab.home")
                }
                .tag(AppTab.home)
                .toolbar(nativeTabBarVisibility, for: .tabBar)
                .alert(
                    L10n.errorTitle,
                    isPresented: Binding(
                        get: { viewModel.errorMessage != nil },
                        set: { if !$0 { viewModel.errorMessage = nil } }
                    )
                ) {
                    Button(L10n.errorOK, role: .cancel) {
                        viewModel.errorMessage = nil
                    }
                } message: {
                    Text(viewModel.errorMessage ?? "")
                }

            HistoryView(viewModel: viewModel)
                .tabItem {
                    Label(L10n.tabHistory, systemImage: "list.bullet.rectangle")
                        .accessibilityIdentifier("tab.history")
                }
                .tag(AppTab.history)
                .toolbar(nativeTabBarVisibility, for: .tabBar)

            PayslipsTabView(viewModel: viewModel)
                .tabItem {
                    Label(L10n.tabPayslips, systemImage: "doc.text.viewfinder")
                        .accessibilityIdentifier("tab.payslips")
                }
                .tag(AppTab.payslips)
                .toolbar(nativeTabBarVisibility, for: .tabBar)

            // Export deliberately keeps its state across tab switches now — format,
            // date range, and language are meaningful choices the user made, not UI
            // chrome to clear. The old .id() reset nuked these every time you glanced
            // at another tab, which was never asked for by the "comes back closed"
            // intent (that was about expanded calendars/selections/pushed screens).
            ExportView(viewModel: viewModel)
                .tabItem {
                    Label(L10n.tabExport, systemImage: "square.and.arrow.up")
                        .accessibilityIdentifier("tab.export")
                }
                .tag(AppTab.export)
                .toolbar(nativeTabBarVisibility, for: .tabBar)

            SettingsView(viewModel: viewModel)
                .tabItem {
                    Label(L10n.tabSettings, systemImage: "gearshape.fill")
                        .accessibilityIdentifier("tab.settings")
                }
                .tag(AppTab.settings)
                .toolbar(nativeTabBarVisibility, for: .tabBar)
        }
        .tint(homeTheme.accent)
        // 2027: the real TabView stays (content, state, deep links) but its bar is
        // hidden and replaced by the expanding-pill bar. Hidden while the keyboard
        // is up, like the native bar, so it never rides on top of the keyboard.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if DS.Design2027.isOn && !keyboardVisible {
                ExpandPillTabBar(items: pillTabItems, selection: tabSelection, accent: homeTheme.accent)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardVisible = false
        }
        // Leaving Settings with unsaved changes: save, discard, or stay.
        .alert(
            L10n.settingsUnsavedTitle,
            isPresented: Binding(
                get: { pendingTab != nil },
                set: { if !$0 { pendingTab = nil } }
            )
        ) {
            Button(L10n.settingsSave) {
                unsavedSettings.save()
                leaveSettings()
            }
            Button(L10n.settingsUnsavedDiscard, role: .destructive) {
                unsavedSettings.discard()
                leaveSettings()
            }
            Button(L10n.settingsUnsavedStay, role: .cancel) {
                pendingTab = nil
            }
        } message: {
            Text(L10n.settingsUnsavedMessage)
        }
        // The assistant lives in each tab root's navigation bar now
        // (`AssistantToolbarButton` in the leading slot), so there is no floating
        // overlay to cover screen content. Below the toast, so a confirmation
        // banner is never hidden behind anything.
        .overlay(alignment: .bottom) {
            if let message = viewModel.successToast {
                SuccessToastBanner(message: message)
                    .swipeDownToDismiss { viewModel.dismissSuccessToast() }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .padding(.bottom, DS.Design2027.isOn ? 84 : 56)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: viewModel.successToast)
        // "Shift deleted · Undo" for a few seconds after any delete.
        .overlay(alignment: .bottom) {
            if viewModel.undoableDeletion != nil {
                UndoDeleteBanner(count: viewModel.undoableDeletionCount) { viewModel.undoLastDeletion() }
                    .swipeDownToDismiss { viewModel.dismissUndoBanner() }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .padding(.bottom, DS.Design2027.isOn ? 84 : 56)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: viewModel.undoableDeletion?.id)
        // Owner announcements (in the user's language), one at a time, until "Later"
        // or "Open" — a center overlay, not the old top banner, so it can't be
        // glanced past. Hidden while its own details sheet is up so the two never
        // visually stack.
        .overlay {
            if let announcement = announcements.current, !showAnnouncementDetails {
                AnnouncementCenterOverlay(
                    announcement: announcement,
                    onLater: { announcements.dismissCurrent() },
                    onOpen: { showAnnouncementDetails = true }
                )
                .transition(.scale(scale: 0.85).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: announcements.current?.id)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: showAnnouncementDetails)
        // Opening the details sheet never changes `announcements.current` itself —
        // only dismissing it (here, via `onDismiss`) marks the announcement seen,
        // same as "Later" did before. A reply-to-developer tap is deferred until
        // this sheet has actually closed, so it never fights the chat sheet for
        // presentation (see `MainSheetRoute`'s doc comment above).
        .sheet(isPresented: $showAnnouncementDetails, onDismiss: {
            announcements.dismissCurrent()
            if let prefill = pendingSupportChatPrefill {
                pendingSupportChatPrefill = nil
                supportInbox.openChat(prefill: prefill)
            }
        }) {
            if let announcement = announcements.current {
                AnnouncementDetailsSheet(announcement: announcement) {
                    pendingSupportChatPrefill = "בנוגע להודעה: \(announcement.title)\n"
                    showAnnouncementDetails = false
                }
            }
        }
        // First launch after an update: what's new, once; About keeps it for 24 hours.
        .overlay {
            if whatsNew.showPopup, hasSeenOnboarding, legal.isAccepted,
               let release = whatsNew.activeRelease() {
                WhatsNewPopup(release: release) {
                    withAnimation(.easeOut(duration: 0.2)) { whatsNew.dismissPopup() }
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: whatsNew.showPopup)
        // Behind on versions: a polite reminder, a few times at most, only while the
        // app is open and nothing else is asking for attention.
        .overlay {
            if updateReminder.promptPending, canShowUpdatePrompt {
                UpdatePromptPopup(
                    version: updateReminder.latestVersion,
                    onUpdate: { updateReminder.openStore() },
                    onLater: { withAnimation(.easeOut(duration: 0.2)) { updateReminder.dismiss() } }
                )
                .transition(.opacity)
                .onAppear { updateReminder.registerShown() }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: updateReminder.promptPending)
        .task(id: "\(hasSeenOnboarding)-\(legal.isAccepted)-\(scenePhase == .active)-\(whatsNew.showPopup)") {
            guard hasSeenOnboarding, legal.isAccepted, scenePhase == .active, !whatsNew.showPopup else { return }
            await updateReminder.evaluate()
        }
        .task(id: "\(hasSeenOnboarding)-\(legal.isAccepted)-\(scenePhase == .active)") {
            guard legal.isAccepted, scenePhase == .active else { return }
            whatsNew.evaluate(hasOnboarded: hasSeenOnboarding)
        }
        // The owner answered the user's support chat.
        .overlay(alignment: .top) {
            if supportInbox.promptVisible, announcements.current == nil {
                SupportReplyBanner(
                    preview: supportInbox.preview,
                    onOpen: { supportInbox.openChat() },
                    onLater: { supportInbox.dismissPrompt() }
                )
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.3), value: supportInbox.promptVisible)
        // A single routed sheet — see `MainSheetRoute` — rather than one
        // `.sheet(isPresented:)` per case, so the assistant and the scanner-review sheet
        // (which a background scan can request at any moment) can never both be live at
        // once and fight over which actually presents.
        .sheet(item: activeSheetRoute) { route in
            switch route {
            case .assistant:
                AssistantChatSheet(viewModel: viewModel)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            case .scannerReview:
                // `pendingScannerResult` is deliberately left set after this sheet closes
                // — Keep result until import commits or user explicitly clears — so the
                // "ready for review" banner below can still reopen it later.
                if let result = viewModel.pendingScannerResult {
                    TimesheetScannerView(appViewModel: viewModel, initialResult: result)
                }
            case .supportChat:
                SupportChatSheet()
            case .scanner:
                // Deep-linked (widget / quick action) scanner — no pending result
                // yet, so TimesheetScannerView runs its own capture/import flow.
                TimesheetScannerView(appViewModel: viewModel)
            }
        }
        .overlay(alignment: .top) {
            if case .processing = viewModel.scannerImportPhase {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(L10n.scannerAnalyzing)
                        .font(.footnote.weight(.medium))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.top, 8)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(L10n.scannerAnalyzing)
            } else if case .ready = viewModel.scannerImportPhase, !viewModel.showPendingScannerReview {
                Button {
                    viewModel.openPendingScannerReview()
                } label: {
                    Label(L10n.scannerReadyForReview, systemImage: "doc.text.magnifyingglass")
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .padding(.top, 8)
            }
        }
        // Deep links: widget button areas, widgetURL taps, and home-screen
        // quick actions (via `AppShortcutRouting`).
        .onOpenURL(perform: handleDeepLink)
        .onAppear {
            // Cold-start paths: a widget button tapped while the app was dead,
            // or a quick action that fired before this view mounted.
            viewModel.consumeWidgetActionIfNeeded()
            if let url = AppShortcutRouting.consumePendingURL() {
                handleDeepLink(url)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AppShortcutRouting.didRoute)) { note in
            if let url = note.object as? URL {
                handleDeepLink(url)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: WidgetActionBroadcaster.didReceiveAction)) { _ in
            viewModel.consumeWidgetActionIfNeeded()
        }
        // The Watch cannot present a share sheet itself — when it requests an export,
        // the phone generates the file and switches to Export so its own share sheet
        // (wired in `ExportView`) can present it.
        .onChange(of: viewModel.pendingWatchExport) { _, newValue in
            if newValue != nil {
                // Next runloop tick — never change tab selection inside the same frame
                // that delivered this change (avoids NavigationRequestObserver's
                // "tried to update multiple times per frame").
                DispatchQueue.main.async { selectedTab = .export }
            }
        }
        // First-launch onboarding — dismissed permanently once completed. Waits
        // until the Terms of Use / Privacy Policy are agreed (LegalConsentView).
        .fullScreenCover(
            isPresented: Binding(
                get: { !hasSeenOnboarding && legal.isAccepted },
                set: { if !$0 { hasSeenOnboarding = true } }
            )
        ) {
            OnboardingView(viewModel: viewModel)
        }
    }

    /// Nothing else is on screen asking for attention.
    private var canShowUpdatePrompt: Bool {
        hasSeenOnboarding && legal.isAccepted && !whatsNew.showPopup && announcements.current == nil
            && !supportInbox.promptVisible
    }

    /// Native bar is only shown with the 2027 design off.
    private var nativeTabBarVisibility: Visibility {
        DS.Design2027.isOn ? .hidden : .automatic
    }

    private var pillTabItems: [ExpandPillTabItem<AppTab>] {
        [
            ExpandPillTabItem(tab: .home, title: L10n.tabHome, systemImage: "clock.fill", identifier: "tab.home"),
            ExpandPillTabItem(tab: .history, title: L10n.tabHistory, systemImage: "list.bullet.rectangle", identifier: "tab.history"),
            ExpandPillTabItem(tab: .payslips, title: L10n.tabPayslips, systemImage: "doc.text.viewfinder", identifier: "tab.payslips"),
            ExpandPillTabItem(tab: .export, title: L10n.tabExport, systemImage: "square.and.arrow.up", identifier: "tab.export"),
            ExpandPillTabItem(tab: .settings, title: L10n.tabSettings, systemImage: "gearshape.fill", identifier: "tab.settings")
        ]
    }

    /// Tab taps go through here so leaving Settings with unsaved changes asks first.
    private var tabSelection: Binding<AppTab> {
        Binding(
            get: { selectedTab },
            set: { newTab in
                if selectedTab == .settings, newTab != .settings, unsavedSettings.hasChanges {
                    pendingTab = newTab
                } else {
                    selectedTab = newTab
                }
            }
        )
    }

    private func leaveSettings() {
        if let tab = pendingTab {
            selectedTab = tab
        }
        pendingTab = nil
    }

    // MARK: - Deep links

    private func handleDeepLink(_ url: URL) {
        guard url.scheme == "hourstracker" else { return }
        // Deep links arrive from `.onOpenURL`, `.onAppear`, and `.onReceive` — all of
        // which can fire during a SwiftUI update. Defer the tab-selection / navigation
        // state changes to the next runloop tick so they never mutate navigation state
        // twice within one frame ("NavigationRequestObserver tried to update multiple
        // times per frame").
        DispatchQueue.main.async {
            switch url.host {
            case "tab":
                if let tab = AppTab(rawValue: url.lastPathComponent) {
                    selectedTab = tab
                }
            case "widgetGuide":
                // The widget reminder was tapped: Settings, with the install guide open.
                selectedTab = .settings
                WidgetNudge.pendingGuide = true
                NotificationCenter.default.post(name: WidgetNudge.openGuide, object: nil)
            case "action":
                switch url.lastPathComponent {
                case "clockIn":
                    viewModel.clockIn()
                case "clockOut":
                    viewModel.clockOut()
                case "scan":
                    viewModel.showScannerSheet = true
                default:
                    break
                }
            default:
                break
            }
        }
    }
}
