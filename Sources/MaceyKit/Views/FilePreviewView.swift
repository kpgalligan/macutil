import Quartz
import SwiftUI

struct FilePreviewView: View {
    let url: URL

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text("Esc to close preview").foregroundStyle(Theme.secondaryText)
            }
            InlinePreview(url: url)
                .allowsHitTesting(false)
                .frame(height: 300)
        }
        .padding()
    }
}

private struct InlinePreview: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> QLPreviewView {
        let view = QLPreviewView(frame: .zero, style: .normal)!
        view.autostarts = false
        return view
    }

    func updateNSView(_ view: QLPreviewView, context: Context) {
        view.previewItem = url as NSURL
    }

    static func dismantleNSView(_ view: QLPreviewView, coordinator: ()) {
        view.previewItem = nil
        view.close()
    }
}
