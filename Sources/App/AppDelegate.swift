import AppKit
import Combine
import SwiftUI

final class SidePanel: NSPanel {
    override var canBecomeKey: Bool { false }   // nunca te quita el teclado
}
final class ClickThroughHost: NSHostingView<RootView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = Store()
    var panel: SidePanel!
    var watch: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ n: Notification) {
        BackgroundCursor.enable()
        panel = SidePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        let host = ClickThroughHost(rootView: RootView(store: store))
        host.sizingOptions = []
        panel.contentView = host
        place(animate: false)
        panel.orderFrontRegardless()

        store.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.place(animate: !self.store.dragging)
            }.store(in: &watch)
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.place(animate: false) }
        store.panelFrame = { [weak self] in self?.panel.frame ?? .zero }
        store.run()
    }

    func place(animate: Bool) {
        let area = store.area
        if area.isEmpty { return }
        let f = store.place.frame(size: store.size(store.place.edge), in: area)
        if f != panel.frame { panel.setFrame(f, display: true, animate: animate) }
    }
}
