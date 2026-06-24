import SwiftUI

struct RootView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var appModel: AppModel
    @EnvironmentObject var calendar: CalendarService
    @AppStorage("headstart.theme") private var themeRaw = AppTheme.system.rawValue

    @State private var selection: Tab = .week
    @State private var didFirstLoad = false

    enum Tab: Hashable { case week, today, signals, patterns, settings }

    private var theme: AppTheme { AppTheme(rawValue: themeRaw) ?? .system }

    var body: some View {
        TabView(selection: $selection) {
            ThisWeekView()
                .tabItem { Label("This Week", systemImage: "exclamationmark.triangle") }
                .tag(Tab.week)

            TodayView()
                .tabItem { Label("Today", systemImage: "sun.max") }
                .tag(Tab.today)

            SignalsView()
                .tabItem { Label("Signals", systemImage: "dot.radiowaves.left.and.right") }
                .tag(Tab.signals)

            PatternsView()
                .tabItem { Label("Patterns", systemImage: "chart.line.uptrend.xyaxis") }
                .tag(Tab.patterns)

            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(Tab.settings)
        }
        .tint(.headstartAccent)
        .preferredColorScheme(theme.colorScheme)
        .task {
            guard !didFirstLoad else { return }
            didFirstLoad = true
            calendar.refreshAccessStatus()
            await calendar.loadNext7Days()
            // Only auto-generate if we have something and nothing fresh yet.
            if appModel.currentWeek() == nil && appModel.hasAnySignal {
                await appModel.generate()
            }
        }
        #if DEBUG
        .onAppear {
            switch ProcessInfo.processInfo.environment["HEADSTART_SCREEN"] {
            case "today": selection = .today
            case "signals": selection = .signals
            case "patterns": selection = .patterns
            case "settings": selection = .settings
            default: break
            }
        }
        #endif
    }
}
