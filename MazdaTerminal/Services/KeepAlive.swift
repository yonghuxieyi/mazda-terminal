import AVFoundation
import Foundation

/// 后台保活（2.0 第 1 条，老板定最关键）：召唤连接切后台/
/// 来微信电话/锁屏不断。侧载走后台音频路：Info.plist 声明
/// UIBackgroundModes=audio，循环播放一段静音（音量 0、
/// mixWithOthers 不抢别的声音），进程不被系统挂起，
/// WebSocket 与重连定时器在后台照常跑。
/// 出处 apple_hig references/apple-hig-guidelines.md 音频节
/// （AVAudioSession 选对类别、后台持续声明 UIBackgroundModes、
/// 中断要恢复）；apple_design_skill 同查。未真机验（R28）：
/// 切后台十分钟、来电话、锁屏三场景待老板实测。
@MainActor
final class KeepAlive {
    static let shared = KeepAlive()

    private var player: AVAudioPlayer?
    private(set) var isRunning = false

    private init() {
        // 电话/微信语音中断结束后自动恢复静音循环，
        // 不然中断一次保活就没了（老板点名来电话场景）。
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil, queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[
                    AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .ended
            else { return }
            Task { @MainActor in
                guard let self, self.isRunning else { return }
                self.startPlayer()
            }
        }
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        startPlayer()
    }

    func stop() {
        isRunning = false
        player?.stop()
        player = nil
        try? AVAudioSession.sharedInstance()
            .setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func startPlayer() {
        let session = AVAudioSession.sharedInstance()
        do {
            // playback 类别才能后台播；mixWithOthers 不打断
            // 音乐/导航/通话，静音本身不出声。
            try session.setCategory(.playback, mode: .default,
                                    options: [.mixWithOthers])
            try session.setActive(true)
            if player == nil {
                player = try AVAudioPlayer(data: Self.silentWAV())
                player?.numberOfLoops = -1
                player?.volume = 0
                player?.prepareToPlay()
            }
            player?.play()
        } catch {
            // 保活起不来不崩：连接仍按前台逻辑跑，
            // 回前台自动重连兜底。失败原因进操作记录。
            OperationLog.append(title: "后台保活",
                                detail: "启动失败："
                                    + error.localizedDescription,
                                state: "失败")
        }
    }

    /// 1 秒 8kHz 单声道 16bit 静音 WAV，内存生成不占包体积。
    private static func silentWAV() -> Data {
        let sampleRate = 8000
        let samples = sampleRate // 1 秒
        var data = Data()
        func append32(_ v: UInt32) {
            var x = v.littleEndian
            withUnsafeBytes(of: &x) { data.append(contentsOf: $0) }
        }
        func append16(_ v: UInt16) {
            var x = v.littleEndian
            withUnsafeBytes(of: &x) { data.append(contentsOf: $0) }
        }
        let byteCount = UInt32(samples * 2)
        data.append(contentsOf: Array("RIFF".utf8))
        append32(36 + byteCount)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        append32(16)
        append16(1)                 // PCM
        append16(1)                 // 单声道
        append32(UInt32(sampleRate))
        append32(UInt32(sampleRate * 2))
        append16(2)
        append16(16)
        data.append(contentsOf: Array("data".utf8))
        append32(byteCount)
        data.append(Data(count: Int(byteCount))) // 全零=静音
        return data
    }
}
