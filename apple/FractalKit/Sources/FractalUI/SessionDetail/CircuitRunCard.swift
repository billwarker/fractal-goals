import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// components/circuits/CircuitRunCard.jsx at phone width: the run's name and round count, its timer,
/// then each round's members and their metrics, + Add Round, and removing a round or the circuit.
struct CircuitRunCard: View {
    let model: SessionDetailModel
    let run: JSONValue
    let sectionIndex: Int
    let itemIndex: Int
    let itemCount: Int
    let position: Int?
    let run_: (@escaping () async throws -> Void) -> Void
    @Environment(AppModel.self) private var app
    @State private var editingDefinition = false
    @State private var roundNoteDrafts: [String: String] = [:]
    @State private var expandedRoundNotes: Set<String> = []

    private var id: String { run["id"]?.string ?? "" }
    private var status: String { run["status"]?.string ?? "planned" }
    private var slots: [JSONValue] { (run["slots"]?.array ?? []).sorted { ($0["sort_order"]?.number ?? 0) < ($1["sort_order"]?.number ?? 0) } }
    private var rounds: [JSONValue] { (run["rounds"]?.array ?? []).sorted { ($0["round_number"]?.number ?? 0) < ($1["round_number"]?.number ?? 0) } }
    private var disabled: Bool { model.completed }

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            header.padding(.horizontal, Metric.spacing("sm"))
            timer.padding(.horizontal, Metric.spacing("sm"))
            VStack(spacing: Metric.spacing("sm")) {
                ForEach(Array(rounds.enumerated()), id: \.offset) { _, round in roundCard(round) }
            }
            if !disabled {
                Button { run_ { try await model.addRound(id) } } label: {
                    Text("+ Add Round").font(Metric.font("xs", weight: .medium)).foregroundStyle(Palette.textSecondary)
                        .padding(.horizontal, 13).frame(minHeight: 44)
                        .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, Metric.spacing("sm"))
            }
        }
        .padding(.vertical, Metric.spacing("md"))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.cardAlt)
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
        .overlay(alignment: .topTrailing) {
            if !disabled {
                Menu {
                    Button("Duplicate circuit") {
                        run_ { try await model.addCircuit(section: sectionIndex, definition: run) }
                    }
                    Button("Edit circuit definition") { editingDefinition = true }
                    Button("Delete circuit", role: .destructive) { run_ { try await model.deleteCircuit(id) } }
                } label: {
                    Text("···").font(Metric.font("lg", weight: .bold)).foregroundStyle(Palette.textSecondary)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Circuit options for \(run["name"]?.string ?? "")")
                .padding(.top, -3).padding(.trailing, Metric.spacing("sm"))
            }
        }
        .sheet(isPresented: $editingDefinition) {
            let actModel = ActivitiesModel(app: app, rootId: model.rootId)
            CircuitBuilderSheet(model: actModel, circuit: run, copy: false, onCreated: {})
                .task { await actModel.observe() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Activity circuit \(run["name"]?.string ?? "")")
    }

    private var header: some View {
        HStack(alignment: .top, spacing: Metric.spacing("md")) {
            VStack(spacing: Metric.spacing("2xs")) {
                rail(up: true, enabled: itemIndex > 0)
                rail(up: false, enabled: itemIndex < itemCount - 1)
                Text("#\(position ?? 0)").font(Metric.font("2xs", weight: .bold)).foregroundStyle(Palette.textMuted).padding(.top, Metric.spacing("xs"))
            }
            .frame(width: 36)
            VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                Text(run["name"]?.string ?? "Circuit").font(Metric.font("lg", weight: .bold)).foregroundStyle(Palette.success)
                HStack(spacing: 6) {
                    Text("Circuit"); Text("•"); Text("\(rounds.count) \(rounds.count == 1 ? "round" : "rounds")")
                }
                .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                if let description = run["description"]?.string, !description.isEmpty {
                    Text(description).font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                }
                CircuitTagRow(model: model, runId: id, tags: run["tags"]?.array ?? [], editable: !disabled, run: run_)
                    .padding(.top, Metric.spacing("xs"))
            }
            Spacer(minLength: 0)
        }
        .padding(.trailing, 30)
    }

    private func rail(up: Bool, enabled: Bool) -> some View {
        Button { run_ { try await model.reorder(section: sectionIndex, item: itemIndex, up: up) } } label: {
            Image(systemName: up ? "chevron.up" : "chevron.down").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(enabled ? AnyShapeStyle(Palette.success) : AnyShapeStyle(ThemeColor("color-border-hover")))
                .frame(width: 36, height: 30)
                .background(enabled ? AnyShapeStyle(Palette.input) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 3))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Palette.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(up ? "Move up" : "Move down")
    }

    /// CircuitRunTimerControls: Start, Stop and Duration (read only; Start and Complete set them).
    private var timer: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            HStack(spacing: Metric.spacing("sm")) {
                field("Start", time(run["time_start"]?.string))
                field("Stop", time(run["time_stop"]?.string))
            }
            VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                label("Duration")
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(SessionTime.clock(model.seconds(run: run, at: context.date)))
                        .font(.system(size: 11, design: .monospaced)).monospacedDigit()
                        .foregroundStyle(status == "active" ? Palette.success : Palette.textMuted)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(Palette.input, in: RoundedRectangle(cornerRadius: 3))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Palette.border, lineWidth: 1))
                }
            }
            if !disabled {
                HStack(spacing: Metric.spacing("sm")) {
                    if status == "planned" {
                        Button { run_ { try await model.circuit(id, .start) } } label: {
                            HStack(spacing: Metric.spacing("xs")) { Image(systemName: "play.fill").font(.system(size: 11)); Text("Start") }
                                .font(Metric.font("md")).foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 36).background(Palette.brand, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button { run_ { try await model.circuit(id, .reset) } } label: {
                            Text("↺ Reset").font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
                                .frame(maxWidth: .infinity, minHeight: 36)
                                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Palette.textMuted, lineWidth: 1))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if status == "completed" {
                        Text("Completed").font(Metric.font("sm", weight: .medium)).foregroundStyle(Palette.success)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Palette.success, lineWidth: 1))
                    } else {
                        Button { run_ { try await model.circuit(id, .complete) } } label: {
                            Text("✓ Complete").font(Metric.font("sm", weight: .medium)).foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 36).background(Palette.success, in: RoundedRectangle(cornerRadius: 3))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Complete circuit")
                    }
                }
            }
        }
    }

    private func label(_ text: String) -> some View {
        Text(text.uppercased()).font(Metric.font(size: 9)).foregroundStyle(Palette.textMuted)
    }

    private func field(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
            label(title)
            Text(value.isEmpty ? "—" : value).font(.system(size: 12, design: .monospaced)).foregroundStyle(Palette.textPrimary)
                .lineLimit(1).minimumScaleFactor(0.8)
                .padding(.horizontal, 7).frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: 3))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Palette.border, lineWidth: 1))
        }
    }

    private func time(_ text: String?) -> String {
        guard let date = text.flatMap(SessionCardContent.parseDate) else { return "" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = model.timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }

    private func roundCard(_ round: JSONValue) -> some View {
        let number = Int(round["round_number"]?.number ?? 0)
        let laterRounds = rounds.filter { ($0["round_number"]?.number ?? 0) > Double(number) }
        return VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            HStack {
                Text("#\(number)").font(Metric.font("xs", weight: .bold)).foregroundStyle(Palette.textMuted)
                Text("Round \(number)").font(Metric.font("md", weight: .bold)).foregroundStyle(Palette.textPrimary)
                Spacer()
                if !disabled {
                    Button { run_ { try await model.removeRound(id, roundId: round["id"]?.string ?? "") } } label: {
                        CloseGlyph().stroke(Palette.textMuted, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .frame(width: 12, height: 12).frame(width: 40, height: 40).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(rounds.count <= 1)
                    .opacity(rounds.count <= 1 ? 0.4 : 1)
                    .accessibilityLabel(rounds.count <= 1 ? "A circuit must keep at least one round" : "Remove round \(number)")
                }
            }
            CircuitTagRow(model: model, runId: id, roundId: round["id"]?.string, tags: round["tags"]?.array ?? [], editable: !disabled, run: run_)
            let roundId = round["id"]?.string ?? "\(number)"
            let roundNote = round["notes"]?.string ?? ""
            if !roundNote.isEmpty || expandedRoundNotes.contains(roundId) {
                HStack(spacing: 6) {
                    TextField("Round \(number) note...", text: Binding(
                        get: { roundNoteDrafts[roundId] ?? roundNote },
                        set: { roundNoteDrafts[roundId] = $0 }
                    ))
                    .inputFont(12)
                    .padding(.horizontal, Metric.spacing("sm")).padding(.vertical, 6)
                    .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border))
                    Button("Save") {
                        let text = (roundNoteDrafts[roundId] ?? roundNote).trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !text.isEmpty else { return }
                        run_ { try await model.addNote("[\(run["name"]?.string ?? "Circuit") · Round \(number)] \(text)", instance: nil) }
                        roundNoteDrafts[roundId] = ""
                        expandedRoundNotes.remove(roundId)
                    }
                    .font(Metric.font("2xs", weight: .bold)).foregroundStyle(Palette.brand)
                }
            } else if !disabled {
                Button("+ Round note") { expandedRoundNotes.insert(roundId) }
                    .font(Metric.font("2xs", weight: .medium)).foregroundStyle(Palette.textMuted)
                    .buttonStyle(.plain)
            }
            ForEach(Array((round["members"]?.array ?? []).enumerated()), id: \.offset) { index, member in
                let slot = slots.first { $0["id"] == member["circuit_run_slot_id"] }
                let metrics = model.slotMetrics(slot)
                let memberTags = member["tags"]?.array ?? []
                VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                    HStack {
                        Text("\(number).\(index + 1)  \(slot?["activity_name"]?.string ?? "Activity")")
                            .font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.success)
                        Spacer()
                        if !memberTags.isEmpty {
                            HStack(spacing: Metric.spacing("xs")) {
                                ForEach(memberTags, id: \.self) { tag in
                                    Text(tag["name"]?.string ?? "").font(Metric.font(size: 10))
                                        .padding(.horizontal, 5).padding(.vertical, Metric.spacing("2xs"))
                                        .background(Palette.cardAlt, in: Capsule())
                                }
                            }
                        }
                    }
                    ForEach(metrics, id: \.self) { metric in
                        let metricId = metric["id"]?.string ?? ""
                        let value = MetricValues.value(member["metrics"]?.array ?? [], metricId: metricId, splitId: nil)
                        HStack(spacing: Metric.spacing("sm")) {
                            Text(metric["name"]?.string ?? "").font(Metric.font("sm")).foregroundStyle(Palette.textSecondary)
                                .frame(width: 80, alignment: .leading)
                            MetricField(definition: metric, value: value, commit: { typed in
                                run_ { try await model.setMemberMetric(id, member: member, metric: metric, split: nil, typed: typed) }
                            }, focus: {})
                            Text(metric["unit"]?.string ?? "").font(Metric.font("sm")).foregroundStyle(Palette.textMuted).fixedSize()
                        }
                        if let value, !MetricValues.isEmpty(value), !disabled, !laterRounds.isEmpty {
                            Button {
                                run_ { try await model.cascadeMember(id, memberId: member["id"]?.string ?? "", metricId: metricId, split: nil) }
                            } label: {
                                Text("↓ \(MetricValues.inputText(metric, value)) \(metric["unit"]?.string ?? "") to later rounds")
                                    .font(Metric.font("2xs")).foregroundStyle(Palette.textSecondary)
                                    .padding(.horizontal, Metric.spacing("sm")).frame(minHeight: 28)
                                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if metrics.isEmpty {
                        Text("Done when the circuit is.").font(Metric.font("xs")).italic().foregroundStyle(Palette.textMuted)
                    }
                }
                .padding(Metric.spacing("sm"))
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
            }
        }
        .padding(Metric.spacing("sm"))
        .background(Palette.input)
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
    }
}

/// CircuitScopeTagEditor: a run's or round's tags, and "+ Tag" to pick from the catalog or name a new one.
struct CircuitTagRow: View {
    let model: SessionDetailModel
    let runId: String
    var roundId: String?
    let tags: [JSONValue]
    let editable: Bool
    let run: (@escaping () async throws -> Void) -> Void
    @State private var picking = false

    var body: some View {
        if editable || !tags.isEmpty {
            FlowLayout(spacing: Metric.spacing("xs"), lineSpacing: 4) {
                if editable {
                    Button { picking = true } label: {
                        Text("+ Tag").font(Metric.font("2xs", weight: .medium)).foregroundStyle(Palette.textSecondary)
                            .padding(.horizontal, 7).frame(minHeight: 22)
                            .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
                            .frame(minHeight: 44).contentShape(Rectangle()).padding(.vertical, -11)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(roundId == nil ? "Add circuit tag" : "Add round tag")
                }
                ForEach(Array(tags.enumerated()), id: \.offset) { _, tag in TagChip(tag: tag) }
            }
            .sheet(isPresented: $picking) { CircuitTagPicker(model: model, runId: runId, roundId: roundId, tags: tags, run: run) }
        }
    }
}

struct CircuitTagPicker: View {
    let model: SessionDetailModel
    let runId: String
    let roundId: String?
    let tags: [JSONValue]
    let run: (@escaping () async throws -> Void) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var catalog: CachedRead?
    @State private var name = ""

    var body: some View {
        NavigationStack {
            List {
                let assigned = Set(tags.compactMap { $0["definition_id"]?.string })
                ForEach((catalog?.value?["tags"]?.array ?? []).filter { $0["archived"]?.bool != true }, id: \.self) { tag in
                    let id = tag["id"]?.string ?? ""
                    let on = assigned.contains(id)
                    Button {
                        run {
                            try await model.setCircuitTag(runId, roundId: roundId, name: tag["name"]?.string ?? "", color: tag["color"]?.string,
                                                          definitionId: id, assigned: !on)
                        }
                    } label: {
                        HStack { TagChip(tag: tag); Spacer(); if on { Image(systemName: "checkmark").foregroundStyle(Palette.brand) } }
                    }
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
                Section {
                    HStack {
                        TextField("Create a tag", text: $name)
                        Button("Add") {
                            let typed = name.trimmingCharacters(in: .whitespaces)
                            name = ""
                            run { try await model.setCircuitTag(runId, roundId: roundId, name: typed, color: nil, definitionId: nil, assigned: true) }
                        }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .navigationTitle(roundId == nil ? "Circuit tags" : "Round tags")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .task {
            let read = model.makeTagCatalog()
            catalog = read
            await read.load()
        }
        .presentationDetents([.medium, .large])
    }
}
