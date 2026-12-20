import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { AppState.shared.shutdown() }
}

@main
struct BoostXXApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    private let s = AppState.shared
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(s.monitor).environmentObject(s.optimizer).environmentObject(s.dj)
                .environmentObject(s.fan).environmentObject(s.cleaner).environmentObject(s.analysis)
                .frame(minWidth: 1040, minHeight: 720)
                .preferredColorScheme(.dark)
        }.windowStyle(.hiddenTitleBar)
    }
}

enum NavItem: String, CaseIterable, Identifiable {
    case dashboard = "Dashboard", performance = "XX Performance", dj = "DJ Mode", analysis = "Smart Analysis"
    case fan = "Fan Control", monitor = "System Monitor", cleaner = "Smart Cleaner", settings = "Settings"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .dashboard: return "square.grid.2x2"; case .performance: return "bolt.fill"; case .dj: return "music.note"
        case .analysis: return "waveform"; case .fan: return "wind"; case .monitor: return "chart.xyaxis.line"
        case .cleaner: return "trash"; case .settings: return "gearshape"
        }
    }
}

struct ContentView: View {
    @State private var sel: NavItem = .dashboard
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("BOOST XX").font(.system(size: 20, weight: .heavy)).kerning(2).foregroundColor(.white)
                Text("UNLOCK YOUR MAC.\nMAXIMIZE YOUR PERFORMANCE.").font(.system(size: 8, weight: .medium)).kerning(0.8).foregroundColor(T.blue).padding(.bottom, 22)
                ForEach(NavItem.allCases) { s in
                    Button(action: { sel = s }) {
                        HStack(spacing: 10) { Image(systemName: s.icon).frame(width: 18); Text(s.rawValue).font(.system(size: 13, weight: .medium)); Spacer() }
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .foregroundColor(sel == s ? .white : T.dim)
                            .background(RoundedRectangle(cornerRadius: 9).fill(sel == s ? T.blue.opacity(0.28) : Color.clear))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(sel == s ? T.blue.opacity(0.6) : Color.clear, lineWidth: 1))
                    }.buttonStyle(PlainButtonStyle())
                }
                Spacer()
            }
            .padding(.top, 34).padding(.horizontal, 14).padding(.bottom, 16).frame(width: 220).background(T.panel)
            ScrollView { Group {
                switch sel {
                case .dashboard: DashboardView()
                case .performance: PerformanceView()
                case .dj: DJView()
                case .analysis: AnalysisView()
                case .fan: FanView()
                case .monitor: MonitorView()
                case .cleaner: CleanerView()
                case .settings: SettingsView()
                }
            }.padding(26).padding(.top, 8) }
        }.background(T.bg.edgesIgnoringSafeArea(.all))
    }
}
