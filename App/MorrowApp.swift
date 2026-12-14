import MorrowKit
import SwiftUI

@main
struct MorrowApp: App {
    @StateObject private var model: AppModel
    @Environment(\.scenePhase) private var phase
    private let args = ProcessInfo.processInfo.arguments

    init() {
        let a = ProcessInfo.processInfo.arguments
        let demo = a.contains("-demo") || UserDefaults.standard.bool(forKey: "demoMode")
        let m = AppModel(demo: demo)
        if demo && a.contains("-making") {
            Demo.populate(m.store, making: true)
            m.reload()
            m.making[Show.dailyID] = "demo-214"
        }
        if let i = a.firstIndex(of: "-tab"), i + 1 < a.count, let t = AppModel.Tab(rawValue: a[i + 1]) { m.tab = t }
        if demo && a.contains("-player"), let e = m.today {
            m.player.rate = 1.2
            m.player.load(e, autoplay: true, at: 192)
            m.showPlayer = true
        }
        _model = StateObject(wrappedValue: m)
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if args.contains("-landscape") {
                    // Screenshots: draw the landscape player sideways inside the portrait simulator.
                    GeometryReader { geo in
                        NowPlayingView(forceLandscape: true)
                            .frame(width: geo.size.height, height: geo.size.width)
                            .rotationEffect(.degrees(90))
                            .position(x: geo.size.width / 2, y: geo.size.height / 2)
                    }
                    .ignoresSafeArea()
                    .background(Palette.night.ignoresSafeArea())
                } else {
                    RootView()
                }
            }
            .environmentObject(model)
            .environmentObject(model.player)
            .environmentObject(model.listener)
        }
        .onChange(of: phase) { p in
            if p == .active { model.becameActive() }
        }
    }
}
