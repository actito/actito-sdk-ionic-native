import Capacitor
import Foundation

internal typealias NotifyListenersFunction = (_ eventName: String, _ data: [String: Any]?, _ retainUntilConsumed: Bool) -> Void

internal class EventBroker {
    private init() {}

    internal static let instance: EventBroker = .init()

    private var notifyListenersFunction: NotifyListenersFunction?
    private var queue: [Event] = []

    func setup(_ notifyListenersFunction: @escaping NotifyListenersFunction) {
        self.notifyListenersFunction = notifyListenersFunction

        if !queue.isEmpty {
            logger.debug("Processing event queue with \(queue.count) items.")
            queue.forEach { dispatchEvent($0.name, data: $0.data, retainUntilConsumed: $0.retainUntilConsumed) }
            queue.removeAll()
        }
    }

    internal func dispatchEvent(_ name: String, data: [String: Any]?, retainUntilConsumed: Bool = false) {
        guard let notifyListenersFunction = notifyListenersFunction else {
            queue.append(Event(name: name, data: data, retainUntilConsumed: retainUntilConsumed))
            return
        }

        notifyListenersFunction(name, data, retainUntilConsumed)
    }

    internal struct Event {
        let name: String
        let data: [String: Any]?
        let retainUntilConsumed: Bool
    }
}
