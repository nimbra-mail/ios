import SwiftUI

/// Rows standing in for a list's threads while it first loads: each a thread row's shape
/// (the avatar, the sender and time, the subject, two lines of text) in quiet bars that
/// breathe. They come in after a moment, so a quick load never flashes them, and stay
/// still with Reduce Motion.
struct LoadingRows: View {
    var count = 7

    var body: some View {
        LoadingPlaceholder {
            VStack(spacing: 0) {
                ForEach(0..<count, id: \.self) { row($0) }
            }
        }
        .accessibilityLabel(Text("Loading mail"))
    }

    /// One row, at the thread row's measures (`ThreadRow`: a 40 pt avatar, 20 pt in, 12 pt
    /// above and below). The bars' lengths vary from row to row, as text would.
    private func row(_ index: Int) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Circle()
                .fill(Color.surfaceHover)
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    LoadingBar(width: Self.senders[index % Self.senders.count], height: 12)
                    Spacer(minLength: 16)
                    LoadingBar(width: 40, height: 10)
                }
                LoadingBar(width: Self.subjects[index % Self.subjects.count], height: 11)
                LoadingBar(height: 9)
                LoadingBar(height: 9)
                    .padding(.trailing, Self.lastLines[index % Self.lastLines.count])
            }
            .padding(.top, 3)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private static let senders: [CGFloat] = [118, 92, 140, 104, 126, 86, 132]
    private static let subjects: [CGFloat] = [190, 230, 160, 210, 176, 240, 150]
    private static let lastLines: [CGFloat] = [48, 96, 24, 72, 120, 40, 88]
}

/// A thread standing in for the one about to show while the list beside it first loads:
/// the subject, the people on it, and a few lines of a message, as `LoadingRows` draws
/// rows.
struct LoadingThread: View {
    var body: some View {
        LoadingPlaceholder {
            VStack(alignment: .leading, spacing: 0) {
                LoadingBar(width: 320, height: 20)
                LoadingBar(width: 200, height: 11)
                    .padding(.top, 18)
                HStack(spacing: 10) {
                    Circle()
                        .fill(Color.surfaceHover)
                        .frame(width: 36, height: 36)
                    VStack(alignment: .leading, spacing: 7) {
                        LoadingBar(width: 120, height: 12)
                        LoadingBar(width: 170, height: 9)
                    }
                }
                .padding(.top, 28)
                VStack(alignment: .leading, spacing: 12) {
                    LoadingBar(height: 11)
                    LoadingBar(height: 11)
                    LoadingBar(height: 11).padding(.trailing, 80)
                    LoadingBar(height: 11).padding(.top, 14)
                    LoadingBar(height: 11).padding(.trailing, 140)
                }
                .padding(.top, 24)
            }
            .frame(maxWidth: 680, alignment: .leading)
            .padding(.horizontal, 48)
            .padding(.top, 34)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .accessibilityLabel(Text("Loading mail"))
    }
}

/// A few lines standing in for a message's text while it loads, under its header.
struct LoadingLines: View {
    var body: some View {
        LoadingPlaceholder {
            VStack(alignment: .leading, spacing: 12) {
                LoadingBar(height: 11)
                LoadingBar(height: 11)
                LoadingBar(height: 11).padding(.trailing, 90)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityLabel(Text("Loading message"))
    }
}

/// One bar of a placeholder: a capsule the given height, `width` long or as wide as it may.
struct LoadingBar: View {
    var width: CGFloat?
    let height: CGFloat

    var body: some View {
        Capsule()
            .fill(Color.surfaceHover)
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
    }
}

/// Fades its placeholder in after a moment (a quick load shows nothing), then lets it
/// breathe, slowly, until the content takes its place; still with Reduce Motion.
private struct LoadingPlaceholder<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown = false
    @State private var isDim = false

    var body: some View {
        content
            .opacity(isDim ? 0.45 : 1)
            .opacity(isShown ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .task {
                try? await Task.sleep(for: Self.delay)
                withAnimation(.easeOut(duration: 0.35)) { isShown = true }
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { isDim = true }
            }
    }

    private static var delay: Duration { .milliseconds(250) }
}
