import Foundation

// Shadow: «Ускорение отправки медиа» (AyuGramSettings.mediaUploadAccelerator).
// Pure decisions, Foundation only (test: Tests/ShadowSettings/UploadTuningTests.swift).
// Everything here answers "stock or accelerated?": with the toggle off every
// function returns what Telegram does, so the switch is a no-op by construction.
//
// What the code does without the toggle (read, not guessed; docs/media-upload-accelerator.md):
//  - a finished file up to 10 MB without a size hint goes up in 16 KB parts, 3 at a
//    time (MultipartUploadManager.checkState), 48 KB in flight;
//  - one peer uploads one media message at a time (PendingMessageManager.
//    canBeginUploadingMessage), so an album's files go one after another, and each
//    file's video conversion starts only when its own upload does;
//  - all upload parts and all downloads of an account share `MultiplexedRequestManager`'s
//    main target: 3 requests per worker, 4 workers = 12 requests in flight.
public enum ShadowUploadTuning {
    /// MultiplexedRequestManager's `.main` limit (3 requests x 4 workers), shared with downloads.
    /// More parts than this only queue; it is the ceiling, not a target.
    public static let sharedRequestBudget = 12

    public static let stockSmallFilePartSize: Int64 = 16 * 1024
    public static let acceleratedSmallFilePartSize: Int64 = 256 * 1024

    public static let stockParallelParts = 3
    public static let acceleratedParallelParts = 8
    /// The history import's own value (`increaseParallelParts`), kept as it is.
    public static let increasedParallelParts = 30

    /// How many files of one album may upload at once. Two conversions run at a time
    /// (`fetchVideoLimit` in FetchVideoMediaResource), so a third file only needs its
    /// data once one of them has finished.
    public static let maxConcurrentAlbumUploads = 3

    /// Part size of a finished file that is not a "big" one (<= 10 MB or `forceNoBigParts`).
    /// Valid sizes for `upload.saveFilePart` divide 524288 by a whole number and are a
    /// multiple of 1024; 256 KB is what the history import already uses.
    public static func smallFilePartSize(accelerated: Bool, useLargerParts: Bool) -> Int64 {
        if useLargerParts || accelerated {
            return acceleratedSmallFilePartSize
        }
        return stockSmallFilePartSize
    }

    public static func parallelParts(accelerated: Bool, increaseParallelParts: Bool) -> Int {
        if increaseParallelParts {
            return increasedParallelParts
        }
        return accelerated ? acceleratedParallelParts : stockParallelParts
    }

    /// May another file of the album start uploading? `uploadingInGroup` counts the files of
    /// the same album that are already uploading; `otherUploading` counts earlier messages of
    /// the peer that are not part of this album (they keep the old rule: wait for them, so
    /// separate messages still leave in order).
    public static func canStartUpload(accelerated: Bool, isAlbumMember: Bool, uploadingInGroup: Int, otherUploading: Int) -> Bool {
        if otherUploading > 0 {
            return false
        }
        if uploadingInGroup == 0 {
            return true
        }
        return accelerated && isAlbumMember && uploadingInGroup < maxConcurrentAlbumUploads
    }

    /// Upper bound of a file's throughput from its requests in flight: the bytes that can be
    /// on the wire divided by a round trip. Used by the test and the docs, not by the upload.
    public static func inFlightThroughput(partSize: Int64, parallelParts: Int, roundTripSeconds: Double) -> Double {
        guard roundTripSeconds > 0 else {
            return Double.infinity
        }
        return Double(partSize) * Double(min(parallelParts, sharedRequestBudget)) / roundTripSeconds
    }

    /// One line per finished upload for the app log (tag "ShadowUpload"). No names, no paths.
    public static func logLine(fileId: Int64, size: Int64, partSize: Int64, parallelParts: Int, bigParts: Bool, accelerated: Bool, waitForDataMs: Int, uploadMs: Int, totalMs: Int, ok: Bool) -> String {
        let seconds = Double(max(uploadMs, 1)) / 1000.0
        let rate = Double(size) / 1048576.0 / seconds
        let rateText = String(format: "%.2f", rate)
        return "file=\(String(fileId, radix: 16)) ok=\(ok) size=\(size) part=\(partSize / 1024)K parallel=\(parallelParts) big=\(bigParts) accel=\(accelerated) waitData=\(waitForDataMs)ms upload=\(uploadMs)ms total=\(totalMs)ms rate=\(rateText)MB/s"
    }
}
