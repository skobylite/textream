import Foundation
import Observation

enum PromptNavigationCommand {
    case beginning
    case backSentence
    case forwardSentence
    case forwardOneScreen
    case backOneScreen
    case backWord
    case forwardWord
}

extension Notification.Name {
    static let navigatePrompter = Notification.Name("navigatePrompter")
}

enum PromptNavigation {
    /// Uses the complete wrapped layout, including rows outside the viewport.
    static func targetWord(for command: PromptNavigationCommand, currentWord: Int,
                           viewportHeight: CGFloat, wordPositions: [Int: CGFloat], words: [String] = []) -> Int {
        if command == .beginning { return 0 }
        if command == .backWord { return max(0, currentWord - 1) }
        if command == .forwardWord {
            // Stay on the last word instead of finishing the page.
            guard !words.isEmpty else { return currentWord }
            return max(currentWord, min(currentWord + 1, words.count - 1))
        }
        if command == .backSentence || command == .forwardSentence {
            guard !words.isEmpty else { return 0 }
            let current = max(0, min(currentWord, words.count))
            let text = words.joined(separator: " ")
            var offset = 0
            let wordStarts = words.map { word -> Int in
                defer { offset += word.count + 1 }
                return offset
            }
            var sentenceStarts: [Int] = []
            text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: .bySentences) { _, range, _, _ in
                guard let firstCharacter = text[range].firstIndex(where: { !$0.isWhitespace }) else { return }
                let sentenceStart = text.distance(from: text.startIndex, to: firstCharacter)
                guard let startWord = wordStarts.firstIndex(where: { $0 >= sentenceStart }) else { return }
                sentenceStarts.append(startWord)
            }
            if command == .forwardSentence {
                return sentenceStarts.first(where: { $0 > current }) ?? min(current, words.count - 1)
            }
            return sentenceStarts.last(where: { $0 < current }) ?? 0
        }
        guard let currentY = wordPositions[currentWord], viewportHeight > 0 else {
            return currentWord
        }
        if command == .forwardOneScreen {
            let targetY = currentY + viewportHeight
            let following = wordPositions.filter { $0.value >= targetY }
            guard let lineY = following.values.min() ?? wordPositions.values.max() else { return currentWord }
            let firstWord = wordPositions.filter { abs($0.value - lineY) < 0.5 }.keys.min() ?? currentWord
            return max(currentWord, firstWord)
        }
        let targetY = currentY - viewportHeight
        let preceding = wordPositions.filter { $0.value <= targetY }
        guard let lineY = preceding.values.max() else { return 0 }
        return preceding.filter { abs($0.value - lineY) < 0.5 }.keys.min() ?? 0
    }

    static func positionsForTracking(layout: [Int: CGFloat], measured: [Int: CGFloat]) -> [Int: CGFloat] {
        measured.merging(layout, uniquingKeysWith: { _, layout in layout })
    }

    static func centeredOffset(wordY: CGFloat, viewportHeight: CGFloat) -> CGFloat {
        viewportHeight * 0.5 - wordY
    }
}

/// All local prompter windows share the same position and pause state.
///
/// In this build the state itself lives in SharedScrollProgress (hold owner,
/// look-around peek, feed to the remote view). This type is the upstream
/// name for it: every property forwards there, so upstream code and local
/// code read and write one clock.
@Observable final class PrompterPlayback {
    @ObservationIgnored let shared = SharedScrollProgress()
    @ObservationIgnored private let facadeHoldID = UUID()

    var wordProgress: Double {
        get { shared.wordProgress }
        set { shared.wordProgress = newValue }
    }
    var isPaused: Bool {
        get { shared.isPaused }
        set { shared.isPaused = newValue }
    }
    var isUserScrolling: Bool {
        get { shared.isUserScrolling }
        set {
            if newValue {
                shared.beginHold(by: facadeHoldID)
            } else {
                shared.endAnyHold()
            }
        }
    }
    var positionRevision = 0

    func seek(to progress: Double) {
        shared.jump(to: max(0, progress))
        positionRevision &+= 1
    }
}
