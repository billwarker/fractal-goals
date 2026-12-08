import FractalDesign
import SwiftUI

/// The status pill shared by programs and their blocks: Active, Upcoming, Completed, or Inactive.
/// @web programs/ProgramStatusBadge
struct ProgramStatusBadge: View {
    enum Variant: String {
        case active, upcoming, completed, inactive

        init(raw: String?) {
            switch raw?.lowercased() {
            case "active", "current": self = .active
            case "upcoming": self = .upcoming
            case "completed", "finished": self = .completed
            default: self = .inactive
            }
        }

        var label: String {
            switch self {
            case .active: "Active"
            case .upcoming: "Upcoming"
            case .completed: "Completed"
            case .inactive: "Inactive"
            }
        }
    }

    let variant: Variant

    init(status: String?) {
        self.variant = Variant(raw: status)
    }

    init(variant: Variant) {
        self.variant = variant
    }

    var body: some View {
        FGText(variant.label, size: .xxs, tone: textTone, weight: .bold)
            .lineLimit(1)
            .padding(.horizontal, Metric.spacing("sm"))
            .frame(minHeight: ProgramsWeb.statusMarkHeight)
            .background(backgroundFill, in: Capsule())
            .overlay(Capsule().strokeBorder(borderColor, lineWidth: ProgramsWeb.hairline))
    }

    private var textTone: FGText.Tone {
        switch variant {
        case .active, .upcoming: .primary
        case .completed, .inactive: .muted
        }
    }

    private var borderColor: ColorMix {
        switch variant {
        case .active: ColorMix("color-brand-success", 62, "color-border")
        case .upcoming: ColorMix("color-brand-primary", 62, "color-border")
        case .completed: ColorMix("color-text-muted", 62, "color-border")
        case .inactive: ColorMix("color-border", 100, "color-border")
        }
    }

    private var backgroundFill: ColorMix {
        switch variant {
        case .active: ColorMix("color-brand-success", 12, "transparent")
        case .upcoming: ColorMix("color-brand-primary", 12, "transparent")
        case .completed, .inactive: ColorMix("color-bg-card", 72, "transparent")
        }
    }
}
