import SwiftUI

/// Expression, arrow and answer on the raised surface.
struct CalculatorCard: View {
    let expression: String
    let result: String

    var body: some View {
        HStack(spacing: 20) {
            column(value: expression, caption: "Expression")
            Image(systemName: "arrow.right")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 22, height: 22)
            column(value: result, caption: "Press Return to copy")
        }
        .padding(.vertical, Theme.calculatorPaddingVertical)
        .padding(.horizontal, Theme.calculatorPaddingHorizontal)
        .background(
            RoundedRectangle(cornerRadius: Theme.calculatorRadius)
                .fill(Theme.raisedSurface)
        )
        .padding(.top, Theme.calculatorMargin)
        .padding(.horizontal, Theme.calculatorMargin)
    }

    private func column(value: String, caption: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: Theme.calculatorFontSize, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(caption)
                .font(.system(size: Theme.captionFontSize))
                .foregroundStyle(Theme.secondaryText)
        }
        .frame(maxWidth: .infinity)
    }
}
