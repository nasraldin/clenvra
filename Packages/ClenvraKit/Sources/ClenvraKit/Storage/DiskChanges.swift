import DiskArbitration
import Foundation

/// Physical devices can arrive without mounting a volume, or disappear after the last unmount.
/// Keep the callback context alive until the main run loop stops delivering notifications.
@MainActor
public enum DiskChanges {
    private final class Observer {
        let events: AsyncStream<Void>.Continuation

        init(_ events: AsyncStream<Void>.Continuation) {
            self.events = events
        }
    }

    public static func observe(_ changed: @MainActor () -> Void) async {
        guard let session = DASessionCreate(nil) else { return }
        let (events, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let observer = Observer(continuation)
        let context = Unmanaged.passUnretained(observer).toOpaque()
        let notify: DADiskAppearedCallback = { _, context in
            guard let context else { return }
            Unmanaged<Observer>.fromOpaque(context).takeUnretainedValue().events.yield()
        }
        let whole = [kDADiskDescriptionMediaWholeKey as String: true] as CFDictionary
        DARegisterDiskAppearedCallback(
            session, whole, notify, context)
        DARegisterDiskDisappearedCallback(
            session, whole, notify, context)
        DASessionScheduleWithRunLoop(session, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        defer {
            DASessionUnscheduleFromRunLoop(session, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            withExtendedLifetime(observer) {}
        }
        for await _ in events {
            guard !Task.isCancelled else { break }
            changed()
        }
    }
}
