//
//  KoeLive.swift
//  KoeStyle: 録音しながら、この iPhone の中で文字起こしを進めておく（止めてから録音全体を読み直すと、長く話すほど待つので）。
//  録音ファイルは今までどおり別に書く。ここで失敗・取りこぼしがあれば nil を返し、呼び出し側がファイルから文字にし直す
//

import AVFoundation
import Foundation

final class KoeLive: @unchecked Sendable {
    /// マイクの音のかたまり（モノラル）。作った後は書き換えないので、音声スレッドから渡してよい
    struct Piece: @unchecked Sendable { let buffer: AVAudioPCMBuffer }

    private let feed: AsyncStream<Piece>.Continuation
    private let job: Task<String, any Error>
    private let lock = NSLock()
    private var dropped = false  // 渡せなかった音がある（文が欠けるので使わない）

    @available(iOS 26, *)
    init() {
        // 認識が追いつかないときにメモリを使い切らないよう、約 90 秒分（1 つ約 0.09 秒）でためるのをやめる
        let (pieces, feed) = AsyncStream<Piece>.makeStream(bufferingPolicy: .bufferingOldest(1000))
        self.feed = feed
        job = Task.detached(priority: .userInitiated) { try await KoeDevice.recognize(live: pieces) }
    }

    /// 音声スレッドから呼ぶ。元のバッファは OS が使い回しうるので写しを渡す
    func append(_ buf: AVAudioPCMBuffer) {
        guard buf.frameLength > 0 else { return }
        guard let src = buf.floatChannelData?[0], buf.format.channelCount == 1 || !buf.format.isInterleaved,
              let mono = AVAudioFormat(standardFormatWithSampleRate: buf.format.sampleRate, channels: 1),
              let copy = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: buf.frameLength),
              let dst = copy.floatChannelData?[0] else { return markDropped() }
        dst.update(from: src, count: Int(buf.frameLength))
        copy.frameLength = buf.frameLength
        guard case .enqueued = feed.yield(Piece(buffer: copy)) else { return markDropped() }  // あふれた・認識が先に終わっていた
    }

    private func markDropped() { lock.withLock { dropped = true } }

    /// もう音は来ない（録音を止めた直後に呼ぶ。残りの認識がすぐ仕上げに入る）
    func close() { feed.finish() }

    /// 残りを仕上げて全文を返す。使えなければ nil（空のときも、念のためファイルから確かめ直せるように nil）
    @available(iOS 26, *)
    func finish(seconds: Double) async -> String? {
        close()
        let job = self.job
        guard !lock.withLock({ dropped }) else {
            await stop()
            return nil
        }
        // ほとんどは録音中に済んでいるので、待つのは短く。遅ければファイルからやり直す
        guard let text = try? await KoeDevice.within(5 + seconds / 10, { try await job.value }), !text.isEmpty else {
            await stop()
            return nil
        }
        return text
    }

    /// やめて、認識が片付くまで少し待つ（同時に動かせる認識の数は限られるので、ファイルからのやり直しとぶつからないように）
    @available(iOS 26, *)
    private func stop() async {
        cancel()
        let job = self.job
        _ = try? await KoeDevice.within(2) { _ = await job.result }
    }

    func cancel() {
        feed.finish()
        job.cancel()
    }
}
