import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// components/sessions/SessionsQuerySidebar.jsx in its phone sheet: the heatmap, time range, duration,
/// sort, and the activity and goal filters.
struct SessionsFilterPane: View {
    @Bindable var model: SessionsModel
    let hide: () -> Void
    @Binding var picker: SessionsView.Picker?
    @State private var minutes = ""
    @FocusState private var typing: Bool

    private enum Web {
        static let checkboxGap: CGFloat = 10 // web: client/src/components/sessions/SessionsQuerySidebar.css .sessions-query-checkbox-row
        static let checkboxSize: CGFloat = 16 // web: client/src/components/sessions/SessionsQuerySidebar.css .sessions-query-checkbox-row input
        static let checkboxScale: CGFloat = 0.8 // web: client/src/components/sessions/SessionsQuerySidebar.css .sessions-query-checkbox-row input (16/20)
        static let checkboxRowHeight: CGFloat = 19 // web: client/src/components/sessions/SessionsQuerySidebar.css .sessions-query-checkbox-row-compact
        static let heatmapPadY: CGFloat = 13 // web: client/src/components/sessions/SessionCalendarHeatmap.css .session-heatmap (--spacing-md + 1px border)
    }

    var body: some View {
        VStack(spacing: 0) {
            SidePaneHeader(title: "Filters", subtitle: model.paneSubtitle, canReset: model.query.hasActiveFilters,
                           reset: { model.query = SessionQuery(); minutes = "" }, hide: hide)
            ScrollView {
                VStack(spacing: 0) {
                    heatmapSection
                    rangeSection
                    durationSection
                    sortSection
                    PaneSection {
                        FilterPickerField(title: "Activities", chooseLabel: "Choose Activities", count: model.query.activityIds.count,
                                          disabled: model.activities.isEmpty) { picker = .activities }
                    }
                    PaneSection(last: true) {
                        FilterPickerField(title: "Goals Via Activity", chooseLabel: "Choose Goals", count: model.query.goalIds.count,
                                          disabled: model.goals.isEmpty) { picker = .goals }
                    }
                }
                .padding(.horizontal, Metric.spacing("lg"))
                .padding(.bottom, Metric.spacing("xl"))
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear { minutes = model.query.durationMinutes }
    }

    private var heatmapSection: some View {
        PaneSection {
            PaneSectionHeader(title: "Session Heatmap") {
                Button { model.query.heatmapByDuration.toggle() } label: {
                    HStack(spacing: Web.checkboxGap) {
                        PickerCheck(checked: model.query.heatmapByDuration).scaleEffect(Web.checkboxScale).frame(width: Web.checkboxSize, height: Web.checkboxSize)
                        Text("Heat by Session Duration").font(Metric.font("2xs")).foregroundStyle(Palette.textMuted)
                    }
                    .frame(minHeight: Web.checkboxRowHeight)
                }
                .buttonStyle(.plain)
                // A checkbox on the web: a toggle to VoiceOver.
                .accessibilityAddTraits(model.query.heatmapByDuration ? [.isToggle, .isSelected] : .isToggle)
            }
            if let day = model.query.day {
                HStack {
                    Text("Showing \(NoteCardContent.literalDate(day))").font(Metric.font("xs")).foregroundStyle(Palette.textPrimary)
                    Spacer()
                    Button("Show all days") { model.query.day = nil }
                        .font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.brand)
                        .frame(minHeight: 28)
                }
                .padding(.bottom, 10)
            }
            if let heatmap = model.heatmap, !heatmap.days.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    Text(heatmap.subtitle).font(Metric.font("2xs")).foregroundStyle(Palette.textMuted)
                    let byDate = Dictionary(heatmap.days.map { ($0.date, $0) }, uniquingKeysWith: { first, _ in first })
                    CalendarHeatmapView(
                        days: heatmap.days.map(\.date),
                        level: { byDate[$0].map(heatmap.level) ?? 0 },
                        label: { byDate[$0].map(heatmap.label) ?? $0 },
                        selected: model.query.day,
                        select: { date in
                            // A day with no sessions, or the chosen day again, shows every day.
                            model.query.day = date == model.query.day || (byDate[date]?.count ?? 0) == 0 ? nil : date
                        },
                        scrollToLatest: true)
                }
                .padding(.horizontal, Metric.spacing("md"))
                .padding(.vertical, Web.heatmapPadY)
                .background(Palette.cardAlt)
                .overlay(Rectangle().strokeBorder(Palette.border, lineWidth: 1))
            } else {
                Text("No sessions in this range.").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                    .frame(maxWidth: .infinity).padding(.vertical, 20)
            }
        }
    }

    private var rangeSection: some View {
        PaneSection {
            PaneSectionHeader(title: "Time Range")
            FlowLayout(spacing: Metric.spacing("sm"), lineSpacing: 8) {
                ForEach(SessionQuery.Preset.allCases, id: \.self) { preset in
                    FilterChip(title: preset.label, active: model.query.preset == preset) { model.query.choose(preset) }
                }
            }
            if model.query.preset == .custom {
                let range = model.query.range(today: model.today)
                VStack(alignment: .leading, spacing: 10) {
                    dateField("Start", value: range.start ?? model.today) { model.query.setCustom(start: $0) }
                    dateField("End", value: range.end ?? model.today) { model.query.setCustom(end: $0) }
                }
                .padding(.top, Metric.spacing("md"))
            }
        }
    }

    private func dateField(_ label: String, value: String, set: @escaping (String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(Metric.font("2xs")).foregroundStyle(Palette.textMuted)
            DatePicker(label, selection: Binding(
                get: { CalendarHeatmapView.date(value) ?? Date() },
                set: { set(CalendarHeatmapView.format($0)) }), displayedComponents: .date)
                .labelsHidden()
                .environment(\.timeZone, TimeZone(identifier: "UTC")!)
        }
    }

    private var durationSection: some View {
        PaneSection {
            PaneSectionHeader(title: "Session Duration")
            HStack(spacing: 10) {
                BrandToggle(title: model.query.durationOperator == "gt" ? "Greater" : "Less", minWidth: 88) {
                    model.query.durationOperator = model.query.durationOperator == "gt" ? "lt" : "gt"
                }
                .accessibilityLabel("Duration operator: \(model.query.durationOperator == "gt" ? "greater than" : "less than")")
                Text("than").font(Metric.font("xs", weight: .medium)).foregroundStyle(Palette.textMuted)
                ZStack(alignment: .trailing) {
                    TextField("Any", text: $minutes)
                        .accessibilityLabel("minutes")
                        .inputFont(12)
                        .numberKeyboard()
                        .focused($typing)
                        .padding(.leading, 11).padding(.trailing, 72)
                        .frame(height: 34)
                        .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(typing ? Palette.brand : Palette.border, lineWidth: 1))
                        .onChange(of: minutes) { _, text in
                            let digits = text.filter(\.isNumber)
                            if digits != text { minutes = digits }
                            model.query.durationMinutes = digits
                        }
                    Text("minutes").font(Metric.font("2xs")).foregroundStyle(Palette.textMuted).padding(.trailing, 10)
                        .allowsHitTesting(false)
                }
                Button { minutes = "" } label: {
                    Text("Clear").font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.textMuted)
                        .padding(.vertical, Metric.spacing("sm")).padding(.horizontal, 11)
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(minutes.isEmpty)
                .opacity(minutes.isEmpty ? 0.5 : 1)
            }
            .padding(.top, Metric.spacing("xs"))
        }
    }

    private var sortSection: some View {
        PaneSection {
            PaneSectionHeader(title: "Sort")
            HStack(spacing: 10) {
                BrandToggle(title: model.query.sortBy == "session_start" ? "Session Date" : "Last Modified") {
                    model.query.sortBy = model.query.sortBy == "session_start" ? "updated_at" : "session_start"
                }
                .accessibilityLabel("Sort field: \(model.query.sortBy == "session_start" ? "session date" : "last modified")")
                Text("by").font(Metric.font("xs", weight: .medium)).foregroundStyle(Palette.textMuted)
                BrandToggle(title: model.query.sortOrder == "desc" ? "Newest First" : "Oldest First") {
                    model.query.sortOrder = model.query.sortOrder == "desc" ? "asc" : "desc"
                }
                .accessibilityLabel("Sort order: \(model.query.sortOrder == "desc" ? "newest first" : "oldest first")")
            }
            .padding(.top, Metric.spacing("xs"))
        }
    }
}

extension View {
    /// The number pad, where there is one.
    func numberKeyboard() -> some View {
        #if os(iOS)
        keyboardType(.numberPad)
        #else
        self
        #endif
    }
}
