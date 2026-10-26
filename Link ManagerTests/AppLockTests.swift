import Foundation
import Testing
@testable import Link_Manager

@MainActor
final class FakeAuthenticator: Authenticator {
    var isAvailable = true
    var method: LockMethod = .faceID
    var succeeds = true
    private(set) var asks = 0

    func authenticate(reason: String) async -> Bool {
        asks += 1
        return succeeds
    }
}

@MainActor
struct AppLockTests {
    let auth = FakeAuthenticator()
    let defaults = UserDefaults(suiteName: "AppLockTests-\(UUID().uuidString)")!

    func makeLock() -> AppLock { AppLock(authenticator: auth, defaults: defaults) }

    @Test func offByDefaultAndNeverLocks() {
        let lock = makeLock()
        lock.appMovedToBackground()
        #expect(!lock.isEnabled)
        #expect(!lock.isLocked)
    }

    @Test func turningOnAsksFirst() async {
        let lock = makeLock()
        await lock.setEnabled(true)
        #expect(lock.isEnabled)
        #expect(auth.asks == 1)
        #expect(!lock.isLocked)
    }

    @Test func cancellingFaceIDLeavesItOff() async {
        auth.succeeds = false
        let lock = makeLock()
        await lock.setEnabled(true)
        #expect(!lock.isEnabled)
    }

    @Test func cantTurnOnWithoutAPasscode() async {
        auth.isAvailable = false
        let lock = makeLock()
        await lock.setEnabled(true)
        #expect(!lock.isEnabled)
        #expect(auth.asks == 0)
    }

    @Test func locksInTheBackgroundAndUnlocks() async {
        let lock = makeLock()
        await lock.setEnabled(true)

        lock.appMovedToBackground()
        #expect(lock.isLocked)

        await lock.unlock()
        #expect(!lock.isLocked)
    }

    @Test func failedUnlockStaysLocked() async {
        let lock = makeLock()
        await lock.setEnabled(true)
        lock.appMovedToBackground()
        auth.succeeds = false

        await lock.unlock()

        #expect(lock.isLocked)
    }

    @Test func startsLockedWhenTurnedOn() async {
        await makeLock().setEnabled(true)
        #expect(makeLock().isLocked)
    }

    /// Someone holding your unlocked phone can't just switch the lock off.
    @Test func turningOffAsksFirst() async {
        let lock = makeLock()
        await lock.setEnabled(true)
        auth.succeeds = false
        await lock.setEnabled(false)
        #expect(lock.isEnabled)
        #expect(auth.asks == 2)
    }

    @Test func turningOffUnlocks() async {
        let lock = makeLock()
        await lock.setEnabled(true)
        lock.appMovedToBackground()
        await lock.setEnabled(false)
        #expect(!lock.isLocked)
        #expect(!makeLock().isEnabled)
    }
}
