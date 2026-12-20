import Foundation
import Combine
import AppKit

final class AppState {
    static let shared = AppState()
    let monitor = SystemMonitor()
    let fan = FanController()
    let optimizer: Optimizer
    let dj = DJMode()
    let cleaner = Cleaner()
    let analysis = MusicAnalysis()
    private var bag = Set<AnyCancellable>()

    private init() {
        optimizer = Optimizer(monitor: monitor, fan: fan)
        dj.bind(optimizer)
        cleaner.bind { [weak self] t in self?.optimizer.addLog(t) }
        monitor.$procs.sink { [weak self] procs in
            guard let s = self else { return }
            DispatchQueue.main.async {
                s.dj.update(procs: procs, monitor: s.monitor)
                s.cleaner.track(procs: procs)
                s.analysis.sample(monitor: s.monitor, interval: s.monitor.interval)
            }
        }.store(in: &bag)
        monitor.start()
        optimizer.addLog("BOOST XX iniciado · macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
    }

    func shutdown() { optimizer.shutdown() }
}
