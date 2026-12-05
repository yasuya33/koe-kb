//
//  KoeStandardFlickKeys.swift
//  KoeStyle: フリック（日本語かな・英字・数字）を iOS 26 の標準のキーボードに合わせる。
//  左の列は azooKey の元のまま「☆123 / ABC / あいう」（いまの入力が暗く出る）で、いちばん下だけ「絵文字」にする
//

import CustardKit
import Foundation

extension CustardInterfaceCustomKey {
    /// 絵文字（Face ID の iPhone では、地球儀は画面の下に iOS が出す）
    static let koeStandardEmoji = CustardInterfaceCustomKey(
        design: .init(label: .systemImage("face.smiling"), color: .special),
        press_actions: [.moveTab(.system(.emoji_tab))],
        longpress_actions: .none,
        variations: []
    )
}

extension Custard {
    /// 左の列のいちばん下を iOS 標準と同じにする
    /// - Parameters:
    ///   - needsGlobe: 地球儀キーが要る端末（ホームボタンのある iPhone）なら、絵文字の代わりに地球儀
    ///   - nextCandidate: 空白を入力中「次候補」にするか（日本語かなは iOS と同じく常に。英字・数字で常にすると単語の間に空白を入れられない）
    func koeStandardFlick(needsGlobe: Bool, nextCandidate: Bool) -> Custard {
        var custard = self
        var interface = custard.interface
        interface.keys[.gridFit(.init(x: 0, y: 3))] = needsGlobe ? .system(.changeKeyboard) : .custom(.koeStandardEmoji)
        if nextCandidate {
            interface.keys[.gridFit(.init(x: 4, y: 1))] = .system(.nextCandidate)
        }
        custard.interface = interface
        return custard
    }
}
