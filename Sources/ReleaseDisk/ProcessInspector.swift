import Darwin
import Foundation

struct ProcessInspector: Sendable {
    func identity(for pid: Int32) -> ProcessIdentity? {
        var info = proc_bsdinfo()
        let expectedSize = Int32(MemoryLayout<proc_bsdinfo>.size)
        let returnedSize = proc_pidinfo(
            pid,
            PROC_PIDTBSDINFO,
            0,
            &info,
            expectedSize
        )

        guard returnedSize == expectedSize else {
            return nil
        }

        var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let pathLength = proc_pidpath(
            pid,
            &pathBuffer,
            UInt32(pathBuffer.count)
        )

        guard pathLength > 0 else {
            return nil
        }

        return ProcessIdentity(
            pid: pid,
            parentPID: Int32(info.pbi_ppid),
            userID: info.pbi_uid,
            startSeconds: info.pbi_start_tvsec,
            startMicroseconds: info.pbi_start_tvusec,
            executablePath: String(cString: pathBuffer),
            isSystemProcess: (info.pbi_flags & UInt32(PROC_FLAG_SYSTEM)) != 0
        )
    }
}
