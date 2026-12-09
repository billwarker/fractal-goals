import FractalDesign
import SwiftUI

/// The web's StepHeader (Create Session): a numbered circle and the step's title, a line of help beneath.
/// @web createSession/StepHeader
struct FGStepHeader: View {
    var number: Int?
    let title: String
    var subtitle: String?

    var body: some View {
        let spec = ComponentSpecs.stepHeader
        let titleBox = spec[part: "title"] ?? spec.root
        let numberBox = spec[part: "number"] ?? spec.root
        let subtitleBox = spec[part: "subtitle"] ?? spec.root
        VStack(alignment: .leading, spacing: titleBox.space(to: subtitleBox)) {
            HStack(spacing: titleBox.gap ?? 0) {
                if let number {
                    Text("\(number)").specLabel(numberBox)
                        .frame(width: numberBox.width, height: numberBox.height)
                        .background(numberBox.background, in: Circle())
                }
                Text(title).specText(titleBox)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(number.map { "\($0) \(title)" } ?? title)
            .accessibilityAddTraits(.isHeader)
            if let subtitle {
                // Under the title, past the number when there is one.
                Text(subtitle).specText(subtitleBox).padding(.leading, number == nil ? 0 : subtitleBox.x)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
