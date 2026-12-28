import CoreGraphics
import Foundation

/// Resolves macOS Space membership and Mission Control ordering using dynamic SkyLight lookup with graceful fallback.
public final class SpaceOrderService: @unchecked Sendable {
    public static let shared = SpaceOrderService()

    private typealias CGSMainConnectionIDFn = @convention(c) () -> UInt32
    private typealias CGSCopyManagedDisplaySpacesFn = @convention(c) (UInt32) -> CFArray?
    private typealias CGSCopySpacesForWindowsFn = @convention(c) (UInt32, Int32, CFArray) -> CFArray?

    private let mainConnFn: CGSMainConnectionIDFn?
    private let copyDisplaySpacesFn: CGSCopyManagedDisplaySpacesFn?
    private let copySpacesForWindowsFn: CGSCopySpacesForWindowsFn?

    private init() {
        let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
        if let handle {
            mainConnFn = dlsym(handle, "CGSMainConnectionID").map { unsafeBitCast($0, to: CGSMainConnectionIDFn.self) }
            copyDisplaySpacesFn = dlsym(handle, "CGSCopyManagedDisplaySpaces").map { unsafeBitCast($0, to: CGSCopyManagedDisplaySpacesFn.self) }
            copySpacesForWindowsFn = dlsym(handle, "CGSCopySpacesForWindows").map { unsafeBitCast($0, to: CGSCopySpacesForWindowsFn.self) }
        } else {
            mainConnFn = nil
            copyDisplaySpacesFn = nil
            copySpacesForWindowsFn = nil
        }
    }

    public func currentSpaceIDs() -> Set<Int> {
        guard let mainConnFn, let copyDisplaySpacesFn else { return [] }
        let conn = mainConnFn()
        guard let displays = copyDisplaySpacesFn(conn) as? [[String: Any]] else { return [] }
        var ids = Set<Int>()
        for display in displays {
            if let current = display["Current Space"] as? [String: Any],
               let spaceID = current["ManagedSpaceID"] as? Int {
                ids.insert(spaceID)
            }
        }
        return ids
    }

    /// Returns ordered list of Space IDs per display in Mission Control order.
    public func orderedSpaceIDs() -> [Int] {
        guard let mainConnFn, let copyDisplaySpacesFn else { return [] }
        let conn = mainConnFn()
        guard let displays = copyDisplaySpacesFn(conn) as? [[String: Any]] else { return [] }
        var result: [Int] = []
        for display in displays {
            if let spaces = display["Spaces"] as? [[String: Any]] {
                for space in spaces {
                    if let sid = space["ManagedSpaceID"] as? Int {
                        result.append(sid)
                    }
                }
            }
        }
        return result
    }

    /// Returns `(spaceID, spaceOrdinal)` for a window ID when available.
    public func spaceInfo(for windowID: CGWindowID) -> (spaceID: Int, ordinal: Int)? {
        guard let mainConnFn, let copySpacesForWindowsFn else { return nil }
        let conn = mainConnFn()
        let windowArray = [NSNumber(value: windowID)] as CFArray
        // kCGSAllSpacesMask = 0x7
        guard let spaces = copySpacesForWindowsFn(conn, 0x7, windowArray) as? [Int],
              let first = spaces.first else {
            return nil
        }
        let ordered = orderedSpaceIDs()
        let ordinal = ordered.firstIndex(of: first).map { $0 + 1 } ?? 1
        return (first, ordinal)
    }
}
