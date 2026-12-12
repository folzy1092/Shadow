import Foundation

private func check(_ condition: @autoclosure () -> Bool, _ message: String, file: StaticString = #file, line: UInt = #line) {
    if !condition() {
        FileHandle.standardError.write(Data("FAILED \(message) (\(file):\(line))\n".utf8))
        exit(1)
    }
}

@main
struct UploadTuningTests {
    static func main() {
        // Toggle off: exactly what Telegram does.
        check(ShadowUploadTuning.smallFilePartSize(accelerated: false, useLargerParts: false) == 16 * 1024, "stock part size is 16 KB")
        check(ShadowUploadTuning.smallFilePartSize(accelerated: false, useLargerParts: true) == 256 * 1024, "useLargerParts keeps 256 KB")
        check(ShadowUploadTuning.parallelParts(accelerated: false, increaseParallelParts: false) == 3, "stock parallel parts is 3")
        check(ShadowUploadTuning.parallelParts(accelerated: false, increaseParallelParts: true) == 30, "history import keeps 30")
        for uploadingInGroup in 0 ... 5 {
            for otherUploading in 0 ... 2 {
                let expected = uploadingInGroup == 0 && otherUploading == 0
                check(ShadowUploadTuning.canStartUpload(accelerated: false, isAlbumMember: true, uploadingInGroup: uploadingInGroup, otherUploading: otherUploading) == expected, "stock: one upload at a time (\(uploadingInGroup), \(otherUploading))")
            }
        }

        // Toggle on.
        check(ShadowUploadTuning.smallFilePartSize(accelerated: true, useLargerParts: false) == 256 * 1024, "accelerated part size is 256 KB")
        check(ShadowUploadTuning.parallelParts(accelerated: true, increaseParallelParts: false) == 8, "accelerated parallel parts is 8")
        check(ShadowUploadTuning.parallelParts(accelerated: true, increaseParallelParts: true) == 30, "the import's value is not lowered")

        // A part size must stay a legal one: a multiple of 1024 that divides 512 KB.
        for size in [ShadowUploadTuning.stockSmallFilePartSize, ShadowUploadTuning.acceleratedSmallFilePartSize] {
            check(size % 1024 == 0 && (512 * 1024) % size == 0, "part size \(size) is legal for saveFilePart")
        }
        check(ShadowUploadTuning.acceleratedParallelParts <= ShadowUploadTuning.sharedRequestBudget, "one file never asks for more than the shared budget")

        // Album: the first file starts, then up to the cap, never past it.
        check(ShadowUploadTuning.canStartUpload(accelerated: true, isAlbumMember: true, uploadingInGroup: 0, otherUploading: 0), "first file starts")
        check(ShadowUploadTuning.canStartUpload(accelerated: true, isAlbumMember: true, uploadingInGroup: 1, otherUploading: 0), "second file starts beside the first")
        check(ShadowUploadTuning.canStartUpload(accelerated: true, isAlbumMember: true, uploadingInGroup: 2, otherUploading: 0), "third file starts")
        check(!ShadowUploadTuning.canStartUpload(accelerated: true, isAlbumMember: true, uploadingInGroup: 3, otherUploading: 0), "the fourth waits")
        // Separate messages keep their order: an earlier upload of another message blocks.
        check(!ShadowUploadTuning.canStartUpload(accelerated: true, isAlbumMember: true, uploadingInGroup: 0, otherUploading: 1), "an earlier foreign upload blocks an album file")
        check(!ShadowUploadTuning.canStartUpload(accelerated: true, isAlbumMember: false, uploadingInGroup: 0, otherUploading: 1), "an earlier upload blocks a single message")
        check(!ShadowUploadTuning.canStartUpload(accelerated: true, isAlbumMember: false, uploadingInGroup: 1, otherUploading: 0), "a single message never uploads beside another")

        // The model the docs quote: 16 KB x 3 against 256 KB x 8, 80 ms round trip.
        let stock = ShadowUploadTuning.inFlightThroughput(partSize: 16 * 1024, parallelParts: 3, roundTripSeconds: 0.08)
        let accelerated = ShadowUploadTuning.inFlightThroughput(partSize: 256 * 1024, parallelParts: 8, roundTripSeconds: 0.08)
        check(abs(stock - 614400) < 1, "stock ceiling is 0.6 MB/s at 80 ms")
        check(accelerated / stock > 40, "accelerated ceiling is more than 40 times higher")
        check(ShadowUploadTuning.inFlightThroughput(partSize: 512 * 1024, parallelParts: 30, roundTripSeconds: 0.1) == 512.0 * 1024.0 * 12.0 / 0.1, "30 parts are capped by the shared budget")

        let line = ShadowUploadTuning.logLine(fileId: 255, size: 8 * 1048576, partSize: 262144, parallelParts: 8, bigParts: false, accelerated: true, waitForDataMs: 1200, uploadMs: 2000, totalMs: 3300, ok: true)
        check(line.contains("file=ff ") && line.contains("part=256K") && line.contains("rate=4.00MB/s") && line.contains("waitData=1200ms"), "log line: \(line)")
        print("OK")
    }
}
