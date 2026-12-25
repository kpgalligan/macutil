import MaceyCore
import SwiftUI

struct ScriptListView: View {
    let model: LauncherModel
    let screen: ScriptListScreenModel

    var body: some View {
        if let status = screen.status {
            Text(status)
                .foregroundStyle(Theme.secondaryText)
                .padding()
        } else {
            ResultList(
                sections: [ResultSection(title: "Local Scripts", results: screen.results)],
                selection: screen.selection,
                onSelect: { index in
                    model.actionsVisible = false
                    screen.select(index)
                },
                onActivate: { index in
                    guard model.top === screen, screen.results.indices.contains(index) else { return }
                    model.actionsVisible = false
                    screen.select(index)
                    model.performPrimary()
                }
            )
        }
    }
}

struct ScriptInputView: View {
    let screen: ScriptInputScreenModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let entry = screen.entry {
                Text(entry.url.path)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(2)
                    .truncationMode(.middle)
            } else {
                Text("This script is unavailable. Go back and choose a current script.")
            }
            if screen.isRunning {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Running… Press Esc to cancel.")
                }
            } else if let error = screen.errorMessage {
                Text(error).foregroundStyle(.orange)
            } else if let output = screen.output {
                Text(status(output.end)).bold()
            } else if screen.entry != nil {
                Text("Press Return to run this script.")
            }
            if let input = screen.submittedInput {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(input.isEmpty ? "Empty argument" : "Argument  \(input)")
                            .foregroundStyle(Theme.secondaryText)
                        if let output = screen.output {
                            Text(output.text.isEmpty ? "No output" : output.text)
                            if output.truncated {
                                Text("Output truncated after 65,536 bytes.")
                                    .foregroundStyle(Theme.secondaryText)
                            }
                        }
                    }
                    .font(.system(size: 14, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                }
                .frame(height: 220)
            }
        }
        .foregroundStyle(Theme.primaryText)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }

    private func status(_ end: ScriptOutput.End) -> String {
        switch end {
        case .exited(0): return "Completed"
        case .exited(let code): return "Failed with exit code \(code)"
        case .signaled(let signal): return "Stopped by signal \(signal)"
        case .timedOut: return "Timed out after 30 seconds"
        }
    }
}
