import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

public enum ZipError: Error, Equatable {
    /// No list of contents: not a ZIP, or one that was cut off.
    case notAZip
    /// What is there is wrong: cut off, changed or not what the list says.
    case damaged
    /// Packed or locked in a way that is not read.
    case unsupported
    case tooLarge
}

/// A part of a file, read where asked.
public struct FileSlice: Sendable {
    private let file: Descriptor
    private let start: Int
    public let count: Int

    public init(contentsOf url: URL) throws {
        let descriptor = open(url.path(percentEncoded: false), O_RDONLY)
        guard descriptor >= 0 else { throw CocoaError(.fileReadNoSuchFile) }
        file = Descriptor(descriptor)
        var status = stat()
        guard fstat(descriptor, &status) == 0 else { throw CocoaError(.fileReadUnknown) }
        start = 0
        count = Int(status.st_size)
    }

    private init(_ file: Descriptor, start: Int, count: Int) {
        (self.file, self.start, self.count) = (file, start, count)
    }

    public func slice(at: Int, count: Int) throws -> FileSlice {
        guard at >= 0, count >= 0, count <= self.count - at else { throw ZipError.damaged }
        return FileSlice(file, start: start + at, count: count)
    }

    public func bytes(at: Int, count: Int) throws -> [UInt8] {
        guard at >= 0, count >= 0, count <= self.count - at else { throw ZipError.damaged }
        return try [UInt8](unsafeUninitializedCapacity: count) { buffer, filled in
            try read(into: UnsafeMutableRawBufferPointer(buffer), at: at)
            filled = count
        }
    }

    /// Fills the whole buffer from `at` on; the caller keeps it inside the slice.
    func read(into buffer: UnsafeMutableRawBufferPointer, at: Int) throws {
        var done = 0
        while done < buffer.count {
            let got = pread(file.number, buffer.baseAddress! + done, buffer.count - done, off_t(start + at + done))
            if got < 0, errno == EINTR { continue }
            guard got > 0 else { throw CocoaError(.fileReadUnknown) }
            done += got
        }
    }

    private final class Descriptor: Sendable {
        let number: Int32
        init(_ number: Int32) { self.number = number }
        deinit { close(number) }
    }
}
