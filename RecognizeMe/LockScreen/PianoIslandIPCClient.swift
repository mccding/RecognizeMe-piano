// SPDX-License-Identifier: GPL-3.0-only
//
//  PianoIslandIPCClient.swift
//  RecognizeMe
//
//  Lightweight, fail-silent Unix Domain Socket client sending v1 Face ID presentation
//  events to `piano-island-faceid` (`~/Library/Caches/PianoIsland/s.sock`).
//
//  Protocol guarantees (per DOSSIER-12 v3 & REVIEW-12):
//    - Fixed path `~/Library/Caches/PianoIsland/s.sock` (< 72 B, well under sun_path 104 B limit).
//    - Non-blocking socket with `SO_NOSIGPIPE` on a dedicated serial queue (zero main-thread stalls).
//    - Single-line JSON frame <= 512 bytes:
//      `{"v":1,"src":"faceid","session":"<UUID>","seq":<uint64>,"state":"<enum>","ttl_ms":<500..4000>,"hint":"<enum>"}`
//    - Pure presentation channel: holds zero unlock authority; if server is absent or rejects,
//      fails silently without disrupting lock-screen authentication.
//

import Darwin
import Foundation
import Synchronization

nonisolated enum PianoIslandIPCState: String, Encodable, Sendable {
    case scanning
    case verifying
    case succeeded
    case failed
    case lockout
    case dismiss

    var isTerminal: Bool {
        switch self {
        case .succeeded, .failed, .lockout, .dismiss:
            return true
        case .scanning, .verifying:
            return false
        }
    }
}

nonisolated enum PianoIslandIPCHint: String, Encodable, Sendable {
    case look
    case retry
    case passcode
}

private nonisolated struct PianoIslandIPCPayload: Encodable, Sendable {
    let v: Int = 1
    let src: String = "faceid"
    let session: String
    let seq: UInt64
    let state: PianoIslandIPCState
    let ttl_ms: UInt32
    let hint: PianoIslandIPCHint?
}

nonisolated final class PianoIslandIPCClient: @unchecked Sendable {
    static let maxFrameBytes = 512
    static let minTTLMs: UInt32 = 500
    static let maxTTLMs: UInt32 = 4000

    private struct SessionState: Sendable {
        var sessionID: String = UUID().uuidString
        var sequence: UInt64 = 0
        var sessionTerminated: Bool = false
        var lastState: PianoIslandIPCState?
    }

    private let state = Mutex<SessionState>(SessionState())
    private let ipcQueue = DispatchQueue(label: "ryo.RecognizeMe.pianoIslandIPC", qos: .userInteractive)
    private let socketPath: String

    /// Returns `true` when an external Piano Island IPC socket (`~/Library/Caches/PianoIsland/s.sock`)
    /// is currently present on disk (`S_IFSOCK` inside a `0700` directory owned by the current user).
    /// Public builds without an external island helper automatically fall back to RecognizeMe's built-in island.
    static func isDefaultExternalServerAvailable() -> Bool {
        let sockPath = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches/PianoIsland/s.sock")
            .path
        let parentPath = URL(fileURLWithPath: sockPath).deletingLastPathComponent().path
        var dirStat = stat()
        guard lstat(parentPath, &dirStat) == 0,
              (dirStat.st_mode & S_IFMT) == S_IFDIR,
              dirStat.st_uid == geteuid(),
              (dirStat.st_mode & 0o077) == 0 else {
            return false
        }
        var sockStat = stat()
        return lstat(sockPath, &sockStat) == 0 && (sockStat.st_mode & S_IFMT) == S_IFSOCK
    }

    init(socketURL: URL? = nil) {
        if let socketURL {
            self.socketPath = socketURL.path
        } else {
            self.socketPath = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Caches/PianoIsland/s.sock")
                .path
        }
    }

    /// Starts a fresh session UUID with sequence reset to 0.
    @discardableResult
    func beginSession() -> String {
        let newID = UUID().uuidString
        state.withLock { s in
            s.sessionID = newID
            s.sequence = 0
            s.sessionTerminated = false
            s.lastState = nil
        }
        return newID
    }

    /// Sends a v1 JSON event frame asynchronously (100% fail-silent if server is offline).
    /// If the previous event in this session was terminal (`succeeded` / `failed` / `lockout` / `dismiss`),
    /// sending any state other than a redundant `dismiss` automatically rolls a new session UUID so the server accepts it.
    func send(
        state newState: PianoIslandIPCState,
        hint: PianoIslandIPCHint? = nil,
        ttlMs: UInt32? = nil,
        coalesceSameState: Bool = true
    ) {
        let defaultTTL: UInt32
        switch newState {
        case .scanning, .verifying:
            defaultTTL = 4000
        case .succeeded, .failed, .lockout:
            defaultTTL = 1500
        case .dismiss:
            defaultTTL = 500
        }
        let clampedTTL = max(Self.minTTLMs, min(Self.maxTTLMs, ttlMs ?? defaultTTL))

        let envelope: PianoIslandIPCPayload? = state.withLock { s in
            if s.sessionTerminated {
                if newState == .dismiss && (s.lastState == nil || s.lastState == .dismiss) {
                    return nil
                }
                s.sessionID = UUID().uuidString
                s.sequence = 0
                s.sessionTerminated = false
                s.lastState = nil
            }
            if coalesceSameState && s.lastState == newState && newState != .dismiss {
                return nil
            }
            s.sequence &+= 1
            s.lastState = newState
            if newState.isTerminal {
                s.sessionTerminated = true
            }
            return PianoIslandIPCPayload(
                session: s.sessionID,
                seq: s.sequence,
                state: newState,
                ttl_ms: clampedTTL,
                hint: hint
            )
        }

        guard let envelope else { return }

        guard var frameData = try? JSONEncoder().encode(envelope) else { return }
        frameData.append(0x0A) // '\n' frame delimiter
        guard frameData.count <= Self.maxFrameBytes else { return }

        let payload = frameData
        let targetPath = socketPath
        ipcQueue.async {
            Self.writeFrameFailSilent(payload, toSocketPath: targetPath)
        }
    }

    private static func writeFrameFailSilent(_ frame: Data, toSocketPath path: String) {
        let parentPath = URL(fileURLWithPath: path).deletingLastPathComponent().path
        var dirStat = stat()
        guard lstat(parentPath, &dirStat) == 0,
              (dirStat.st_mode & S_IFMT) == S_IFDIR,
              dirStat.st_uid == geteuid(),
              (dirStat.st_mode & 0o077) == 0 else {
            return
        }

        var sockStat = stat()
        guard lstat(path, &sockStat) == 0,
              (sockStat.st_mode & S_IFMT) == S_IFSOCK else {
            return
        }

        guard let (addr, addrLen) = makeUnixAddress(path: path) else {
            return
        }

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return }
        defer { _ = close(fd) }

        let flags = fcntl(fd, F_GETFL, 0)
        if flags >= 0 {
            _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        }

        var noSigPipe: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

        var tv = timeval(tv_sec: 0, tv_usec: 100_000) // 100 ms short timeout
        _ = setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        let connectRC = withUnsafePointer(to: addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockAddrPtr in
                connect(fd, sockAddrPtr, addrLen)
            }
        }
        guard connectRC == 0 else {
            return
        }

        frame.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var totalSent = 0
            while totalSent < rawBuf.count {
                let n = Darwin.send(fd, base.advanced(by: totalSent), rawBuf.count - totalSent, 0)
                if n <= 0 {
                    break
                }
                totalSent += n
            }
        }
    }

    private static func makeUnixAddress(path: String) -> (sockaddr_un, socklen_t)? {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let utf8 = Array(path.utf8)
        let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
        guard !utf8.isEmpty, utf8.count < maxLen,
              let pathOffset = MemoryLayout<sockaddr_un>.offset(of: \.sun_path) else {
            return nil
        }
        withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
            ptr.withMemoryRebound(to: UInt8.self, capacity: maxLen) { dst in
                dst.initialize(repeating: 0, count: maxLen)
                for i in 0..<utf8.count {
                    dst[i] = utf8[i]
                }
            }
        }
        return (addr, socklen_t(pathOffset + utf8.count + 1))
    }
}
