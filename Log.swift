import Foundation

let REPEAT_WINDOW = 0.5
let OVERLAY_SECONDS = 1.6
let MIC_OVERLAY_SECONDS = 1.2
let PTT_RELEASE_SECONDS = 0.6
let PTT_HOLD = 0.6   // a normal tap is about 0.25–0.4 s; 0.3 s treated those taps as holds
let MINIMIZE_DELAY = 0.3

let logURL = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Logs/GrokVoice.log")

func log(_ msg: String) {
    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
    let line = "\(f.string(from: Date())) \(msg)\n"
    if SNAPSHOT != nil { return }
    FileHandle.standardError.write(line.data(using: .utf8)!)
    if let h = try? FileHandle(forWritingTo: logURL) {
        h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close()
    } else {
        try? line.write(to: logURL, atomically: true, encoding: .utf8)
    }
}
