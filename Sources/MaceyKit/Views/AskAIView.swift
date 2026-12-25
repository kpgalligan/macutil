import MaceyCore
import SwiftUI

/// Body of the Ask AI screen: the API-key card, or the notice bar, the turns and the follow-up bar.
struct AskAIView: View {
    let model: LauncherModel
    let screen: AskAIScreenModel
    @State private var keyDraft = ""

    private static let bottomID = "ask-ai-bottom"

    var body: some View {
        if screen.needsAPIKey {
            keyCard
        } else {
            VStack(spacing: 0) {
                noticeBar
                if !screen.turns.isEmpty {
                    Rectangle().fill(Theme.divider).frame(height: 1)
                    answerArea
                    Rectangle().fill(Theme.divider).frame(height: 1)
                    followUpBar
                }
            }
        }
    }

    // MARK: - API key

    private var keyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Add your Anthropic API key")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
            Text("Cut and Run stores it in your Keychain and sends it only to api.anthropic.com.")
                .font(.system(size: Theme.captionFontSize))
                .foregroundStyle(Theme.secondaryText)
            AuxTextField(
                model: model,
                text: keyDraft,
                placeholder: "sk-ant-...",
                secure: true,
                wantsFocus: !model.actionsVisible && screen.focus == .apiKey,
                onChange: { keyDraft = $0 },
                onSubmit: {
                    screen.saveAPIKey(keyDraft)
                    if !screen.needsAPIKey {
                        keyDraft = ""
                    }
                }
            )
            .frame(height: 28)
            .padding(.horizontal, 8)
            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.panelFill))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Theme.chipBorder, lineWidth: 1)
            )
            if let notice = screen.keyNotice {
                Text(notice)
                    .font(.system(size: Theme.captionFontSize))
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Theme.calculatorPaddingVertical)
        .padding(.horizontal, Theme.calculatorPaddingHorizontal)
        .background(RoundedRectangle(cornerRadius: Theme.calculatorRadius).fill(Theme.raisedSurface))
        .padding(Theme.calculatorMargin)
    }

    // MARK: - Notice bar

    private var noticeBar: some View {
        HStack(spacing: 16) {
            HStack(spacing: 7) {
                Image(systemName: "clock")
                    .font(.system(size: 12))
                Text("This chat is not saved. It clears when you close the bar.")
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .foregroundStyle(Theme.secondaryText)
            Spacer(minLength: 0)
            modelMenu
        }
        .font(.system(size: Theme.aiNoticeFontSize))
        .padding(.leading, 18)
        .padding(.trailing, 12)
        .frame(height: Theme.aiNoticeHeight)
    }

    private var modelMenu: some View {
        Menu {
            ForEach(AIModelCatalog.all) { option in
                Button {
                    screen.perform(command: AskAICommand.modelPrefix + option.id)
                } label: {
                    if option.id == screen.selectedModel.id {
                        Label(option.name, systemImage: "checkmark")
                    } else {
                        Text(option.name)
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text("Model")
                    .foregroundStyle(Theme.secondaryText)
                Text(screen.selectedModel.name)
                    .fontWeight(.medium)
                    .foregroundStyle(Theme.primaryText)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Theme.secondaryText)
            }
            .font(.system(size: Theme.aiNoticeFontSize))
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.raisedSurface))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Theme.chipBorder, lineWidth: 1)
            )
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    // MARK: - Turns

    private var answerArea: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: Theme.aiAnswerGap) {
                    ForEach(Array(screen.turns.enumerated()), id: \.element.id) { index, turn in
                        turnView(turn, isFirst: index == 0)
                    }
                    Color.clear.frame(height: 1).id(Self.bottomID)
                }
                .padding(.top, Theme.aiAnswerPaddingTop)
                .padding(.horizontal, Theme.aiAnswerPaddingHorizontal)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: Theme.aiAnswerHeight)
            .onChange(of: screen.turns) {
                proxy.scrollTo(Self.bottomID, anchor: .bottom)
            }
            .onAppear {
                proxy.scrollTo(Self.bottomID, anchor: .bottom)
            }
        }
    }

    @ViewBuilder
    private func turnView(_ turn: AITurn, isFirst: Bool) -> some View {
        let waiting = turn.state == .waiting
        if isFirst {
            if waiting {
                Text(waitingText)
                    .font(.system(size: Theme.aiAnswerFontSize))
                    .foregroundStyle(Theme.secondaryText)
            }
        } else {
            HStack(spacing: 10) {
                Text("You")
                    .foregroundStyle(Theme.secondaryText)
                Text(turn.question)
                    .foregroundStyle(Theme.primaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if waiting {
                    Text(waitingText)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .font(.system(size: Theme.aiYouFontSize))
            .padding(.horizontal, 12)
            .frame(height: Theme.aiYouRowHeight)
            .background(RoundedRectangle(cornerRadius: Theme.aiYouRowRadius).fill(Theme.raisedSurface))
        }
        if !turn.answer.isEmpty {
            AnswerView(screen: screen, answer: turn.answer, streaming: turn.state == .streaming)
        }
        if case .failed(let message) = turn.state {
            Text(message)
                .font(.system(size: Theme.aiAnswerFontSize))
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var waitingText: String {
        "Waiting for \(screen.selectedModel.name)"
    }

    // MARK: - Follow-up

    private var canSend: Bool {
        !screen.isStreaming && !screen.followUp.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var followUpBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.turn.down.right")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
            AuxTextField(
                model: model,
                text: screen.followUp,
                placeholder: "Ask a follow-up",
                wantsFocus: !model.actionsVisible && screen.focus == .followUp,
                onChange: { screen.followUp = $0 },
                onSubmit: { screen.submitFollowUp() }
            )
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            Button {
                if canSend {
                    screen.submitFollowUp()
                }
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: Theme.aiSendSize, height: Theme.aiSendSize)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.aiSendRadius)
                            .fill(canSend ? Theme.accent : Theme.aiSendDisabled)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Send follow-up")
        }
        .padding(.leading, 18)
        .padding(.trailing, 10)
        .frame(height: Theme.aiFollowUpHeight)
    }
}
