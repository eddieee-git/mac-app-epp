import Foundation

/// 기록 창에서 여러 개를 골라 한꺼번에 붙여 넣을 때의 차례(순수 계산, 자체 점검 있음).
/// 이미지·파일은 하나씩 붙여 넣고, 이어진 글은 줄바꿈으로 이어 한 번에 붙여 넣는다
/// (글마다 Return을 보내면 채팅 앱에서는 메시지가 보내지므로 보내지 않는다).
enum PasteBatch {
    enum Step: Equatable {
        /// 기록 항목 하나 그대로(이미지·파일, 또는 혼자인 글 — 서식 유지)
        case item(ClipItem)
        /// 이어서 고른 글 여러 개를 줄바꿈으로 이은 것(서식 없음)
        case text(String)
    }

    static func steps(_ items: [ClipItem]) -> [Step] {
        var steps: [Step] = []
        var run: [ClipItem] = []
        func flush() {
            if run.count == 1 {
                steps.append(.item(run[0]))
            } else if run.count > 1 {
                steps.append(.text(run.map { $0.text.trimmingCharacters(in: .newlines) }.joined(separator: "\n")))
            }
            run = []
        }
        for item in items {
            if item.kind == .text {
                run.append(item)
            } else {
                flush()
                steps.append(.item(item))
            }
        }
        flush()
        return steps
    }
}
