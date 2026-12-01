import Foundation
import GameController

enum BBAction: Equatable, Sendable {
    case up, down, left, right, pageUp, pageDown
    case select, back, info, favorite
    case prevCategory, nextCategory
}

/// GameController.framework front end: d-pad + left stick with accelerating repeat,
/// face/shoulder buttons, connect/disconnect handling.
@MainActor
final class BBControllerHub {
    var onAction: (@MainActor (BBAction) -> Void)?
    var onConnectionChange: (@MainActor (String?) -> Void)?

    private var tokens: [NSObjectProtocol] = []
    private var active: GCController?
    private var dpad: (x: Float, y: Float) = (0, 0)
    private var stick: (x: Float, y: Float) = (0, 0)
    private var held: BBAction?
    private var repeatTask: Task<Void, Never>?
    private var running = false

    func start() {
        guard !running else { return }
        running = true
        let center = NotificationCenter.default
        tokens.append(center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] note in
            let controller = note.object as? GCController
            MainActor.assumeIsolated { self?.connected(controller) }
        })
        tokens.append(center.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] note in
            let controller = note.object as? GCController
            MainActor.assumeIsolated { self?.disconnected(controller) }
        })
        for controller in GCController.controllers() where active == nil {
            attach(controller)
        }
    }

    func stop() {
        guard running else { return }
        running = false
        for token in tokens { NotificationCenter.default.removeObserver(token) }
        tokens.removeAll()
        detachHandlers()
        active = nil
        repeatTask?.cancel()
        repeatTask = nil
        held = nil
    }

    // MARK: Connection

    private func connected(_ controller: GCController?) {
        guard let controller, active == nil else { return }
        attach(controller)
    }

    private func disconnected(_ controller: GCController?) {
        guard let controller, controller === active else { return }
        detachHandlers()
        active = nil
        if let next = GCController.controllers().first(where: { $0 !== controller }) {
            attach(next)
        } else {
            onConnectionChange?(nil)
        }
    }

    private func attach(_ controller: GCController) {
        guard let pad = controller.extendedGamepad else { return }
        detachHandlers()
        active = controller
        dpad = (0, 0)
        stick = (0, 0)

        pad.dpad.valueChangedHandler = { [weak self] _, x, y in
            Task { @MainActor in
                self?.dpad = (x, y)
                self?.recompute()
            }
        }
        pad.leftThumbstick.valueChangedHandler = { [weak self] _, x, y in
            Task { @MainActor in
                self?.stick = (x, y)
                self?.recompute()
            }
        }
        bind(pad.buttonA, .select)
        bind(pad.buttonB, .back)
        bind(pad.buttonX, .favorite)
        bind(pad.buttonY, .info)
        bind(pad.leftShoulder, .prevCategory)
        bind(pad.rightShoulder, .nextCategory)
        bind(pad.leftTrigger, .pageUp)
        bind(pad.rightTrigger, .pageDown)
        bind(pad.buttonMenu, .back)
        bind(pad.buttonOptions, .info)

        onConnectionChange?(controller.vendorName ?? "Controller")
    }

    private func bind(_ button: GCControllerButtonInput?, _ action: BBAction) {
        button?.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            Task { @MainActor in self?.onAction?(action) }
        }
    }

    private func detachHandlers() {
        guard let pad = active?.extendedGamepad else { return }
        pad.dpad.valueChangedHandler = nil
        pad.leftThumbstick.valueChangedHandler = nil
        let buttons: [GCControllerButtonInput?] = [
            pad.buttonA, pad.buttonB, pad.buttonX, pad.buttonY, pad.leftShoulder, pad.rightShoulder,
            pad.leftTrigger, pad.rightTrigger, pad.buttonMenu, pad.buttonOptions
        ]
        for button in buttons { button?.pressedChangedHandler = nil }
        repeatTask?.cancel()
        repeatTask = nil
        held = nil
    }

    // MARK: Direction + repeat

    private func recompute() {
        let dMag = abs(dpad.x) + abs(dpad.y)
        let sMag = abs(stick.x) + abs(stick.y)
        let v = dMag >= sMag ? dpad : stick
        let threshold: Float = 0.55
        var dir: BBAction?
        if abs(v.y) >= abs(v.x) {
            if v.y > threshold { dir = .up } else if v.y < -threshold { dir = .down }
        } else {
            if v.x > threshold { dir = .right } else if v.x < -threshold { dir = .left }
        }
        setHeld(dir)
    }

    private func setHeld(_ dir: BBAction?) {
        guard dir != held else { return }
        held = dir
        repeatTask?.cancel()
        repeatTask = nil
        guard let dir else { return }
        onAction?(dir)
        let horizontal = (dir == .left || dir == .right)
        repeatTask = Task { @MainActor [weak self] in
            var interval: Double = horizontal ? 0.30 : 0.15
            let floorInterval: Double = horizontal ? 0.30 : 0.04
            try? await Task.sleep(for: .milliseconds(380))
            while !Task.isCancelled {
                guard let self, self.held == dir else { return }
                self.onAction?(dir)
                try? await Task.sleep(for: .seconds(interval))
                interval = max(floorInterval, interval * 0.9)
            }
        }
    }
}
