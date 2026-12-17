import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// pages/CreateSession.jsx at phone width: Session Goals above; step 1 the source (a program, a template,
/// or a quick session); step 2 a program day, a template, or the quick session's activities (with recent
/// quick sessions to repeat); the footer starts the session or completes the quick one.
struct CreateSessionView: View {
    @State var model: CreateSessionModel
    @Binding var path: [Route]
    @Environment(AppModel.self) private var app
    @State private var pickingGoals = false
    @State private var addingActivity = false
    @State private var scopeGoalsToProgram = false
    @State private var planDate = ""
    @State private var message: String?
    @State private var failure: String?

    private enum Layout {
        static let sourceCardGap: CGFloat = 10 // web: client/src/components/createSession/SourceSelector.module.css @media (max-width: 768px) .grid
        static let sourceCardMinHeight: CGFloat = 76 // web: client/src/components/createSession/SourceSelector.module.css @media (max-width: 768px) .card
        static let sourceCardPadY: CGFloat = 11 // web: client/src/components/createSession/SourceSelector.module.css @media (max-width: 768px) .card
        static let sourceIconSize: CGFloat = 38 // web: client/src/components/createSession/SourceSelector.module.css .icon
        static let sourceDescLineSpacing: CGFloat = 4.5 // web: client/src/components/createSession/SourceSelector.module.css .description (line-height: 1.35)
        static let hiddenHeadingTopOffset: CGFloat = 22 // web: client/src/components/layout/PageHeader.module.css @media (max-width: 768px) .pageHeader
        static let selectablePad: CGFloat = 14 // web: client/src/components/common/SelectableCard.module.css .card
        static let templateCardMinHeight: CGFloat = 160 // web: client/src/components/createSession/TemplatePicker.module.css .card
        static let footerPadY: CGFloat = 10 // web: client/src/components/createSession/CreateSessionActions.module.css @media (max-width: 768px) .footerContainer
        static let footerButtonPadX: CGFloat = 18 // web: client/src/components/createSession/CreateSessionActions.module.css @media (max-width: 768px) .footerContainer .button
        static let footerButtonMinHeight: CGFloat = 44 // web: client/src/components/createSession/CreateSessionActions.module.css @media (max-width: 768px) .footerContainer .button
    }

    var body: some View {
        VStack(spacing: 0) {
            AppHeader(model: app.header(rootId: model.rootId), current: nil, path: $path)
            let waiting = !model.sourcesLoaded && model.chosenSource == nil
            if waiting || model.source == .quick { hiddenPageHeading } else { goalsBar }
            ScrollView {
                VStack(spacing: 14) {
                    if let message {
                        Text(message).font(Metric.font("sm")).foregroundStyle(Palette.success).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if waiting {
                        FGLoadingState(variant: .page)
                    } else {
                        sourceStep
                        switch model.source {
                        case .program: programStep
                        case .template: templateStep
                        case .quick: quickStep; recentQuick
                        case nil: EmptyView()
                        }
                    }
                }
                .padding(.horizontal, Metric.spacing("md")).padding(.top, Metric.spacing("md")).padding(.bottom, 120)
            }
            .gridPaper()
        }
        .background(Palette.appBackground)
        .overlay(alignment: .bottom) { if model.sourcesLoaded || model.chosenSource != nil { footer } }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .task { await model.observe() }
        .onChange(of: model.activeSession?["id"]?.string) { _, id in openActive(id) }
        .onAppear { openActive(model.activeSession?["id"]?.string) }
        .overlay {
            if pickingGoals {
                FGGoalPickerModal(variant: .associate, title: "Session Goals", options: goalOptions,
                                  levels: app.goalLevels(rootId: model.rootId), initial: model.goalIds,
                                  initialHideCompleted: true,
                                  apply: { model.goalIds = $0 }, close: { pickingGoals = false })
            }
        }
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    /// A session already running opens instead (Create Session redirects to it on the web).
    private func openActive(_ id: String?) {
        guard let id, path.last == .createSession(rootId: model.rootId, source: model.chosenSource?.rawValue) || path.last.map(isCreate) == true
        else { return }
        path.removeLast()
        swapPage { path.append(.session(rootId: model.rootId, sessionId: id)) }
    }

    private func isCreate(_ route: Route) -> Bool { if case .createSession = route { true } else { false } }

    private var goalOptions: [(goal: JSONValue, depth: Int)] {
        GoalTree(rootId: model.rootId, goals: model.goals, levels: app.goalLevels(rootId: model.rootId)).nodes.map { ($0.goal, $0.depth) }
    }

    // MARK: Session Goals

    /// PageHeader.jsx hides the h1 visually on mobile while keeping it in the accessibility tree at top-leading.
    private var hiddenPageHeading: some View {
        Text("Create Session")
            .font(Metric.font("lg", weight: .bold))
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 1)
            .padding(.top, Layout.hiddenHeadingTopOffset)
            .opacity(0.01)
            .accessibilityAddTraits(.isHeader)
    }

    private var goalsBar: some View {
        HStack {
            Button { pickingGoals = true } label: {
                HStack(spacing: Metric.spacing("xs")) {
                    Text("Session Goals").foregroundStyle(Palette.textPrimary)
                    if let program = model.programId.map(model.programName) ?? model.activePrograms.first?["name"]?.string {
                        Text("·").foregroundStyle(Palette.textSecondary)
                        Text(program).foregroundStyle(Palette.brand)
                    }
                    if !model.goalIds.isEmpty { Text("· \(model.goalIds.count) chosen").foregroundStyle(Palette.textSecondary) }
                }
                .font(Metric.font("sm")).lineLimit(1)
                .padding(.horizontal, Metric.spacing("md")).frame(minHeight: 44)
                .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(pickingGoals ? "Hide Session Goals" : "Show Session Goals")
            Spacer()
        }
        .padding(.horizontal, Metric.spacing("md")).padding(.vertical, Metric.spacing("md"))
        .background(Palette.appBackground)
        .overlay(alignment: .topLeading) { hiddenPageHeading }
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
    }

    // MARK: Steps

    private func step<Content: View>(_ number: Int, _ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
            FGStepHeader(number: number, title: title)
            content()
        }
        .padding(Metric.spacing("lg"))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.border, lineWidth: 1))
    }

    /// SelectableCard: bordered, green with a tick when chosen.
    private func selectable<Content: View>(_ selected: Bool, action: @escaping () -> Void, @ViewBuilder content: () -> Content) -> some View {
        Button(action: action) {
            content()
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(selected ? Palette.cardAlt : Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(selected ? Palette.success : Palette.border, lineWidth: selected ? 2 : 1.5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var sourceStep: some View {
        step(1, "Choose Session Source") {
            VStack(spacing: Layout.sourceCardGap) {
                ForEach(model.programIds, id: \.self) { id in
                    sourceCard(icon: "calendar", title: Text("From ") + Text(model.programName(id)).foregroundStyle(Palette.brand),
                               detail: "Select a day from your current training program",
                               selected: model.source == .program && model.programId == id) { model.choose(program: id) }
                }
                sourceCard(icon: "list.clipboard", title: Text("From Template"), detail: "Choose any template manually",
                           selected: model.source == .template) { model.choose(source: .template) }
                sourceCard(icon: "bolt", title: Text("Quick Session"), detail: "Log activities you've done, no template needed",
                           selected: model.source == .quick) { model.choose(source: .quick) }
            }
        }
    }

    private func sourceCard(icon: String, title: Text, detail: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Metric.spacing("md")) {
                Image(systemName: icon).font(Metric.font("lg")).foregroundStyle(Palette.brand)
                    .frame(width: Layout.sourceIconSize, height: Layout.sourceIconSize)
                    .background(Palette.brand.opacity(0.1), in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                    title.font(Metric.font("lg", weight: .bold)).foregroundStyle(Palette.textPrimary)
                    Text(detail).font(Metric.font("sm")).foregroundStyle(Palette.textSecondary)
                        .lineSpacing(Layout.sourceDescLineSpacing)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                if selected { Image(systemName: "checkmark").font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.success) }
            }
            .padding(.vertical, Layout.sourceCardPadY)
            .padding(.horizontal, Metric.spacing("md"))
            .frame(maxWidth: .infinity, minHeight: Layout.sourceCardMinHeight, alignment: .leading)
            .background(selected ? Palette.cardAlt : Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(selected ? Palette.success : Palette.border, lineWidth: selected ? 2 : 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var templateStep: some View {
        step(2, "Select a Template") {
            if model.templates.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("No session templates yet").font(Metric.font("lg", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                    Text("Create a reusable session template (or start with a quick session) so your workouts and practice blocks are one tap away.")
                        .font(Metric.font("md")).foregroundStyle(Palette.textSecondary)
                    HStack(spacing: 10) {
                        HeaderButton(title: "+ Create Starter Template", variant: .primary) {
                            swapPage { path.append(.templates(rootId: model.rootId)) }
                        }
                        HeaderButton(title: "Quick Session") { model.choose(source: .quick) }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            }
            ForEach(model.templates, id: \.self) { template in templateCard(template) }
        }
    }

    private func templateCard(_ template: JSONValue, badge: String? = nil) -> some View {
        let selected = model.selectedTemplate?["id"] == template["id"]
        let sections = template["template_data"]?["sections"]?.array?.count ?? 0
        let stats = template["stats"]
        let samples = Int(stats?["sample_count"]?.number ?? stats?["session_count"]?.number ?? 0)
        let average = samples > 1 ? CatalogueFormat.averageDuration(stats?["average_duration_seconds"]?.number).map { "Avg \($0)" } : nil
        let meta = ["\(sections) section\(sections == 1 ? "" : "s")", average, Self.lastUsed(stats?["last_used_at"]?.string)]
            .compactMap { $0 }.joined(separator: " • ")
        return selectable(selected, action: { model.choose(template: template) }) {
            VStack(alignment: .leading, spacing: 10) {
                TemplateNameBadge(name: template["name"]?.string ?? "Session",
                                  color: template["template_data"]?["template_color"]?.string ?? template["template_color"]?.string ?? TemplateDraft.defaultColor)
                HStack(spacing: 6) {
                    if template["is_used_in_active_program"]?.bool == true { pill("Active Program", Palette.success) }
                    if let badge { pill(badge, Palette.brand) }
                }
                Text(meta).font(Metric.font("md")).foregroundStyle(Palette.textSecondary)
                if let description = template["description"]?.string, !description.isEmpty {
                    Text(description).font(Metric.font("sm")).foregroundStyle(Palette.textSecondary)
                }
                Spacer(minLength: 0)
                if selected { Text("✓ Selected").font(Metric.font("xs", weight: .bold)).foregroundStyle(Palette.success) }
            }
            .frame(minHeight: Layout.templateCardMinHeight - Layout.selectablePad * 2, alignment: .topLeading)
        }
    }

    /// formatLastUsed.
    static func lastUsed(_ value: String?) -> String? {
        guard let value, let date = SessionCardContent.parseDate(value) else { return nil }
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: date),
                                                   to: Calendar.current.startOfDay(for: Date())).day ?? 0
        switch days {
        case 0: return "Last used today"
        case 1: return "Last used yesterday"
        case 2..<7: return "Last used \(days) days ago"
        default: return "Last used \(date.formatted(.dateTime.month(.abbreviated).day().year()))"
        }
    }

    private func pill(_ text: String, _ color: ThemeColor) -> some View {
        Text(text).font(Metric.font("xs", weight: .semibold)).foregroundStyle(color)
            .padding(.horizontal, 10).padding(.vertical, 3)
            .background(color.opacity(0.12), in: Capsule()).overlay(Capsule().strokeBorder(color.opacity(0.5), lineWidth: 1))
    }

    /// ProgramDayPicker: today's days for the program, then the chosen day's sessions.
    private var programStep: some View {
        let days = model.daysForProgram
        let previousDays = (model.dayOptions.value?["previous_days"]?.array ?? []).filter {
            $0["program_id"]?.string == model.programId
        }
        let stepTitle = days.isEmpty
            ? (previousDays.isEmpty ? "Select a Day from Your Program" : "Select a Previous Program Day")
            : "Select a Program Day"
        return step(2, stepTitle) {
            if days.isEmpty && previousDays.isEmpty {
                VStack(spacing: Metric.spacing("md")) {
                    Text("No program days today, and none before today.")
                        .font(Metric.font("md")).foregroundStyle(Palette.textSecondary)
                        .multilineTextAlignment(.center)
                    if !model.templates.isEmpty {
                        Button("Select Template Instead") { model.choose(source: .template) }
                            .buttonStyle(.fg(.primary))
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, Metric.spacing("lg"))
            }
            ForEach(days, id: \.self) { day in
                let selected = model.selectedDay?["day_id"] == day["day_id"]
                selectable(selected, action: { model.choose(day: day) }) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(day["day_name"]?.string ?? "Program day").font(Metric.font("lg", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                        Text([day["block_name"]?.string, "\(day["sessions"]?.array?.count ?? 0) session\((day["sessions"]?.array?.count ?? 0) == 1 ? "" : "s")",
                              (day["completed_session_count"]?.number ?? 0) > 0 ? "\(Int(day["completed_session_count"]?.number ?? 0)) done today" : nil]
                            .compactMap { $0 }.joined(separator: " • "))
                            .font(Metric.font("sm")).foregroundStyle(Palette.textSecondary)
                        if selected { Text("✓ Selected").font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.success) }
                    }
                }
            }
            if let sessions = model.selectedDay?["sessions"]?.array, sessions.count > 1 {
                Text("Which session?").font(Metric.font("base", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                ForEach(sessions, id: \.self) { session in
                    let template = CreateSessionModel.template(fromDaySession: session)
                    let done = (model.selectedDay?["completed_template_ids"]?.array ?? []).contains(session["template_id"] ?? .null)
                    templateCard(template, badge: done ? "Done today" : session["is_required"]?.bool == false ? "Optional" : "Required")
                        .simultaneousGesture(TapGesture().onEnded { model.choose(daySession: session) })
                }
            }
            if !previousDays.isEmpty {
                VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                    Text("PREVIOUS DAYS").font(Metric.font("2xs", weight: .bold)).tracking(0.5).foregroundStyle(Palette.textMuted)
                    ForEach(previousDays, id: \.self) { day in
                        let selected = model.selectedDay?["day_id"] == day["day_id"] && model.selectedDay?["date"] == day["date"]
                        selectable(selected, action: { model.choose(day: day) }) {
                            HStack {
                                VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                                    Text(day["day_name"]?.string ?? "Program day").font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                                    if let d = day["date"]?.string { Text(d).font(Metric.font("xs")).foregroundStyle(Palette.textMuted) }
                                }
                                Spacer()
                                if selected { Text("✓").foregroundStyle(Palette.success) }
                            }
                        }
                    }
                }
                .padding(.top, 6)
            }
            if model.selectedDay != nil {
                VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                    Toggle("Scope session goals to this program", isOn: $scopeGoalsToProgram)
                        .toggleStyle(CheckboxStyle())
                        .font(Metric.font("sm"))
                        .onChange(of: scopeGoalsToProgram) { _, on in
                            if on, let pid = model.programId,
                               let prog = model.programs.first(where: { $0["id"]?.string == pid }) {
                                let pGoals = (prog["goal_ids"]?.array ?? []).compactMap(\.string)
                                if !pGoals.isEmpty { model.goalIds = pGoals }
                            }
                        }
                    HStack(spacing: Metric.spacing("sm")) {
                        Text("Dated plan:").font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.textSecondary)
                        DateField(day: $planDate)
                    }
                }
                .padding(.top, 6)
            }
        }
    }

    // MARK: Quick session

    private var quickStep: some View {
        step(2, "Select Activities") {
            Text("Add what you did. Every activity is completed when you complete the session.")
                .font(Metric.font("base")).foregroundStyle(Palette.textSecondary)
            ForEach(Array(model.quick.items.enumerated()), id: \.element.id) { index, item in quickItem(item, index: index) }
            if model.quick.items.count < QuickDraft.maxActivities {
                if addingActivity {
                    FGActivitySelector(
                        activities: model.activities,
                        groups: model.groups,
                        selectedActivityIds: .constant([]),
                        allowGroupSelection: false,
                        onSelectActivity: { activity in
                            model.quick.add([(activity, nil)])
                            Haptics.add()
                            addingActivity = false
                        }
                    )
                    .padding(Metric.spacing("md"))
                    .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
                } else {
                    Button { addingActivity = true } label: {
                        Text("+ Add activity").font(Metric.font("md")).foregroundStyle(Palette.textPrimary)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func definition(_ item: QuickDraft.Item) -> JSONValue? { model.activities.first { $0["id"]?.string == item.activityId } }

    private func quickItem(_ item: QuickDraft.Item, index: Int) -> some View {
        let metrics = definition(item)?["metric_definitions"]?.array ?? []
        let binding = Binding<JSONValue>(get: { model.quick.items[safe: index]?.value ?? .null },
                                         set: { if model.quick.items.indices.contains(index) { model.quick.items[index].value = $0 } })
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(item.name).font(Metric.font("lg", weight: .semibold)).foregroundStyle(Palette.success)
                Spacer()
                Button("↑") { model.quick.move(index, by: -1); Haptics.tick() }.buttonStyle(SmallButtonStyle()).disabled(index == 0)
                    .accessibilityLabel("Move \(item.name) up")
                Button("↓") { model.quick.move(index, by: 1); Haptics.tick() }.buttonStyle(SmallButtonStyle()).disabled(index == model.quick.items.count - 1)
                    .accessibilityLabel("Move \(item.name) down")
                Button { model.quick.items.removeAll { $0.id == item.id }; Haptics.remove() } label: {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.textSecondary).frame(width: 32, height: 32)
                }
                .buttonStyle(.plain).accessibilityLabel("Remove \(item.name)")
            }
            if item.hasSets {
                let sets = binding.wrappedValue["sets"]?.array ?? []
                ForEach(Array(sets.indices), id: \.self) { setIndex in
                    HStack(alignment: .top, spacing: Metric.spacing("sm")) {
                        Text("Set \(setIndex + 1)").font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.textMuted).frame(width: 44, alignment: .leading)
                            .padding(.top, 10)
                        VStack(spacing: 6) {
                            ForEach(metrics, id: \.self) { metric in
                                metricField(metric, value: setMetricBinding(binding, set: setIndex, metric: metric),
                                            placeholder: item.previous?["sets"]?.array?[safe: setIndex]?["metrics"]?.array?
                                                .first { $0["metric_id"] == metric["id"] }?["value"])
                            }
                        }
                    }
                }
                Button("+ Add set") {
                    var value = binding.wrappedValue.object ?? [:]
                    value["sets"] = .array((value["sets"]?.array ?? []) + [["metrics": [], "notes": .null]])
                    binding.wrappedValue = .object(value)
                    Haptics.add()
                }
                .buttonStyle(SmallButtonStyle())
            } else {
                ForEach(metrics, id: \.self) { metric in
                    metricField(metric, value: flatMetricBinding(binding, metric: metric),
                                placeholder: item.previous?["metrics"]?.array?.first { $0["metric_id"] == metric["id"] }?["value"])
                }
            }
            WebTextField(placeholder: item.previous?["notes"]?.string ?? "Notes", text: Binding(
                get: { binding.wrappedValue["notes"]?.string ?? "" },
                set: { var value = binding.wrappedValue.object ?? [:]; value["notes"] = .string($0); binding.wrappedValue = .object(value) }))
        }
        .padding(Metric.spacing("md"))
        .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
    }

    private func metricField(_ metric: JSONValue, value: Binding<String>, placeholder: JSONValue?) -> some View {
        HStack(spacing: Metric.spacing("sm")) {
            Text(metric["name"]?.string ?? "Metric").font(Metric.font("md")).foregroundStyle(Palette.textPrimary).frame(maxWidth: .infinity, alignment: .leading)
            TextField(placeholder.map { $0.number.map { Prescription.format($0, precision: 2) } ?? $0.string ?? "" } ?? "", text: value)
                .multilineTextAlignment(.trailing).font(Metric.font("md")).frame(width: 90)
                .padding(.horizontal, Metric.spacing("sm")).frame(height: 36)
                .background(Palette.input, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
            Text(metric["unit"]?.string ?? "").font(Metric.font("sm")).foregroundStyle(Palette.textSecondary).frame(width: 44, alignment: .leading)
        }
    }

    static func entry(_ metrics: [JSONValue], _ id: JSONValue?) -> String {
        metrics.first { $0["metric_id"] == id }?["value"].map { $0.string ?? $0.number.map { Prescription.format($0, precision: 4) } ?? "" } ?? ""
    }

    static func setting(_ metrics: [JSONValue], _ id: JSONValue?, _ text: String) -> [JSONValue] {
        metrics.filter { $0["metric_id"] != id } + (text.isEmpty ? [] : [["metric_id": id ?? .null, "value": .string(text)]])
    }

    private func flatMetricBinding(_ value: Binding<JSONValue>, metric: JSONValue) -> Binding<String> {
        Binding(get: { Self.entry(value.wrappedValue["metrics"]?.array ?? [], metric["id"]) },
                set: { text in
                    var object = value.wrappedValue.object ?? [:]
                    object["metrics"] = .array(Self.setting(object["metrics"]?.array ?? [], metric["id"], text))
                    value.wrappedValue = .object(object)
                })
    }

    private func setMetricBinding(_ value: Binding<JSONValue>, set index: Int, metric: JSONValue) -> Binding<String> {
        Binding(get: { Self.entry(value.wrappedValue["sets"]?.array?[safe: index]?["metrics"]?.array ?? [], metric["id"]) },
                set: { text in
                    var object = value.wrappedValue.object ?? [:]
                    var sets = object["sets"]?.array ?? []
                    guard sets.indices.contains(index) else { return }
                    var row = sets[index].object ?? [:]
                    row["metrics"] = .array(Self.setting(row["metrics"]?.array ?? [], metric["id"], text))
                    sets[index] = .object(row)
                    object["sets"] = .array(sets)
                    value.wrappedValue = .object(object)
                })
    }

    @ViewBuilder private var recentQuick: some View {
        let recent = model.recentQuick
        VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            Text("Recent Quick Sessions").font(Metric.font("xl", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text("Your latest quick session for each distinct set of activities. Pick one to log the same activities, with last time's values in each field.")
                .font(Metric.font("md")).foregroundStyle(Palette.textSecondary)
            if recent.isEmpty {
                Text("No quick sessions yet.").font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
            }
            ForEach(recent, id: \.self) { session in
                let names = QuickDraft.ordered(session).map { instance in
                    model.activities.first { $0["id"] == instance["activity_definition_id"] }?["name"]?.string ?? instance["name"]?.string ?? "Activity"
                }
                Button {
                    let missing = model.repeatQuick(session)
                    if missing > 0 { failure = "\(missing) \(missing == 1 ? "activity no longer exists and was" : "activities no longer exist and were") left out." }
                } label: {
                    VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                        Text(names.joined(separator: ", ")).font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                            .multilineTextAlignment(.leading)
                        Text(CatalogueFormat.lastUsed(session["session_start"]?.string)).font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                    }
                    .padding(Metric.spacing("md")).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(Metric.spacing("lg"))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.border, lineWidth: 1))
    }

    // MARK: Footer (CreateSessionActions)

    private var footer: some View {
        let quick = model.source == .quick
        let ready = quick ? !model.quick.items.isEmpty : model.selectedTemplate != nil
        return HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                Text(quick ? "Complete Session" : "Create Session").font(Metric.font("lg", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                if quick {
                    Text(model.quick.items.isEmpty ? "Add an activity to complete" : "Quick session · \(model.quick.items.count) activit\(model.quick.items.count == 1 ? "y" : "ies")")
                        .font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                        .lineLimit(1)
                } else if let template = model.selectedTemplate {
                    HStack(spacing: Metric.spacing("xs")) {
                        Text("Creating:")
                            .font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                            .lineLimit(1).fixedSize()
                        TemplateNameBadge(name: template["name"]?.string ?? "", color: template["template_data"]?["template_color"]?.string
                                          ?? template["template_color"]?.string ?? TemplateDraft.defaultColor, size: .sm)
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: submit) {
                Text(model.working ? "Starting…" : quick ? "Complete Session" : "Create Session")
                    .lineLimit(1).fixedSize()
                    .padding(.horizontal, Metric.spacing("2xs"))
            }
            .buttonStyle(.fg(.success, size: .md, minHeight: Layout.footerButtonMinHeight))
            .disabled(!ready || model.working)
        }
        .padding(.horizontal, Metric.spacing("md")).padding(.vertical, Layout.footerPadY)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
        .padding(.horizontal, Metric.spacing("md")).padding(.vertical, Metric.spacing("sm"))
        .background(Palette.appBackground)
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
    }

    private func submit() {
        Task {
            do {
                failure = nil
                // Speed tests: from the tap to the new session on screen (SessionDetailView finishes it).
                if model.source != .quick { Perf.mark("create-session", "create-session") }
                if model.source == .quick {
                    let online = model.isOnline
                    try await model.completeQuick()
                    Haptics.add()
                    message = online ? "Quick session completed." : "Quick session saved on this device. It will sync when you're back online."
                } else if let id = try await model.start() {
                    Haptics.add()
                    if !path.isEmpty { path.removeLast() }
                    swapPage { path.append(.session(rootId: model.rootId, sessionId: id)) }
                }
            } catch {
                failure = "Error creating session: \(OnlineAction.message(error))"
            }
        }
    }
}
