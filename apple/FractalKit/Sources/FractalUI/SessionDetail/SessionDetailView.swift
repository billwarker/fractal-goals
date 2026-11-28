import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// pages/SessionDetail.jsx at phone width: the session's sections and their activities, and the dock
/// that opens the side pane (Details | Progress) as a sheet.
struct SessionDetailView: View {
    @State var model: SessionDetailModel
    @Environment(AppModel.self) private var app
    @Binding var path: [Route]
    @State private var failure: String?
    @State private var conflict: (instanceId: String, running: JSONValue, target: Double?)?

    var body: some View {
        GeometryReader { screen in
            // --mobile-sidebar-height: min(82dvh, 760px, the viewport less the navigation).
            let full = screen.size.height
            VStack(spacing: 0) {
                ZStack {
                    VStack(spacing: 0) {
                        AppHeader(model: HeaderModel(app: app, rootId: model.rootId), current: nil, path: $path)
                        ScrollView {
                            VStack(spacing: 16) {
                                SyncIndicator(model: SyncStatusModel(app: app, scope: model.sessionId))
                                if model.session == nil {
                                    if model.loaded {
                                        Text("This session isn't on this phone yet.").font(Metric.font(size: 13)).foregroundStyle(Palette.textMuted)
                                            .padding(.top, 40)
                                    } else {
                                        ProgressView().padding(.top, 40)
                                    }
                                }
                                if model.isQuick {
                                    QuickSessionWorkspace(model: model, run: run)
                                } else {
                                    ForEach(model.sections) { section in
                                        SessionSectionView(model: model, section: section, run: run, startTimer: startTimer)
                                    }
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 12)
                        }
                        .background(Palette.appBackground)
                    }
                    // The side pane opens over the page and under the dock, as the mobile sidebar does.
                    BottomSheet(isPresented: Binding(get: { model.pane != nil }, set: { if !$0 { model.pane = nil } }),
                                height: min(full * 0.82, 760, full - 56)) {
                        if let pane = model.pane {
                            SessionSidePane(model: model, pane: pane, run: run, path: $path, close: { model.pane = nil })
                        }
                    }
                }
                // A quick session has no side pane.
                if !model.isQuick { dock }
            }
        }
        .background(Palette.appBackground)
        .task { await model.observe() }
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .confirmationDialog(conflictTitle, isPresented: Binding(get: { conflict != nil }, set: { if !$0 { conflict = nil } }),
                            titleVisibility: .visible) {
            if let conflict {
                Button("Complete it and start this one") {
                    run { try await model.start(conflict.instanceId, target: conflict.target, switching: true) }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    private var conflictTitle: String {
        let name = conflict?.running["name"]?.string ?? conflict?.running["definition_name"]?.string ?? "Another activity"
        return "\(name) is still running"
    }

    /// Runs a change, showing why it couldn't be made.
    private func run(_ action: @escaping () async throws -> Void) {
        Task {
            do { try await action() } catch { failure = error.localizedDescription }
        }
    }

    /// startTimerWithConflict: another running item asks whether to switch.
    private func startTimer(_ instanceId: String, _ target: Double?) {
        Task {
            do {
                try await model.start(instanceId, target: target)
            } catch let error as SessionDetailModel.Failure {
                if let running = error.running { conflict = (instanceId, running, target) } else { failure = error.message }
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    /// SessionDetailMobileDock: Details and Progress, the open one filled.
    private var dock: some View {
        HStack(spacing: 8) {
            ForEach(SessionDetailModel.Pane.allCases, id: \.self) { pane in
                let on = model.pane == pane || (model.pane == nil && pane == .details)
                Button { withAnimation(.easeOut(duration: 0.25)) { model.pane = model.pane == pane ? nil : pane } } label: {
                    Text(pane.rawValue).font(Metric.font(size: 14, weight: .semibold))
                        .foregroundStyle(on ? ThemeColor("color-text-inverse") : Palette.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(on ? AnyShapeStyle(Palette.brand) : AnyShapeStyle(Palette.card), in: RoundedRectangle(cornerRadius: 4))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(on ? Palette.brand : Palette.border, lineWidth: 1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(EdgeInsets(top: 8, leading: 12, bottom: 12, trailing: 12))
        .background(ThemeColor("color-bg-sidebar"))
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
    }
}

/// SessionSection: the section's name, its time so far and average, then its items.
struct SessionSectionView: View {
    let model: SessionDetailModel
    let section: SessionDetailModel.Section
    let run: (@escaping () async throws -> Void) -> Void
    let startTimer: (String, Double?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 16) {
                Text(section.name).font(Metric.font(size: 18, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 10) {
                    Text("Duration").font(Metric.font(size: 11)).foregroundStyle(Palette.textMuted)
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        HStack(spacing: 8) {
                            Text(SessionTime.clock(model.duration(section, at: context.date)))
                                .font(Metric.font(size: 13, weight: .bold)).foregroundStyle(Palette.success).monospacedDigit()
                            if let average = model.average(section) {
                                Text("Avg \(average)").font(Metric.font(size: 13)).foregroundStyle(Palette.textMuted)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 8)
            VStack(spacing: 16) {
                let positions = model.positions
                ForEach(Array(section.items.enumerated()), id: \.element.id) { index, item in
                    switch item {
                    case .activity(let instance):
                        SessionActivityCard(model: model, instance: instance, sectionIndex: section.index, itemIndex: index,
                                            itemCount: section.items.count, position: positions[item.id], run: run, startTimer: startTimer)
                    case .circuit(let circuit):
                        CircuitRunCard(model: model, run: circuit, sectionIndex: section.index, itemIndex: index,
                                       itemCount: section.items.count, position: positions[item.id], run_: run)
                    }
                }
                if !model.completed {
                    SessionAddActivityButton(model: model, sectionIndex: section.index, run: run)
                        .padding(.horizontal, 8)
                }
            }
        }
        .padding(.vertical, 16)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ThemeColor("color-border-card"), lineWidth: 1))
    }
}

/// SessionAddActivityButton and the section's activity selector: pick an activity for this section.
struct SessionAddActivityButton: View {
    let model: SessionDetailModel
    let sectionIndex: Int
    let run: (@escaping () async throws -> Void) -> Void
    @State private var picking = false
    @State private var search = ""
    @State private var circuits: CachedRead?

    var body: some View {
        Button { picking = true } label: {
            Text("+ Add Activity").font(Metric.font(size: 13, weight: .medium)).foregroundStyle(Palette.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Palette.input, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $picking) {
            NavigationStack {
                List {
                    let query = search.trimmingCharacters(in: .whitespaces).lowercased()
                    let definitions = model.definitions.values
                        .filter { query.isEmpty || ($0["name"]?.string ?? "").lowercased().contains(query) }
                        .sorted { ($0["name"]?.string ?? "").localizedCompare($1["name"]?.string ?? "") == .orderedAscending }
                    let circuitDefinitions = (circuits?.value?.array ?? circuits?.value?["items"]?.array ?? [])
                        .filter { $0["archived_at"].present == nil && (query.isEmpty || ($0["name"]?.string ?? "").lowercased().contains(query)) }
                    if !circuitDefinitions.isEmpty {
                        Section("Circuits") {
                            ForEach(circuitDefinitions, id: \.self) { definition in
                                Button {
                                    picking = false
                                    run { try await model.addCircuit(section: sectionIndex, definition: definition) }
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(definition["name"]?.string ?? "").font(Metric.font(size: 15, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                                        Text("\((definition["slots"]?.array ?? []).count) activities").font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted)
                                    }
                                }
                            }
                        }
                    }
                    ForEach(definitions, id: \.self) { definition in
                        Button {
                            picking = false
                            run { _ = try await model.addActivity(section: sectionIndex, definition: definition) }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(definition["name"]?.string ?? "").font(Metric.font(size: 15, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                                if let group = definition["group_id"]?.string {
                                    Text(ActivityCardContent.breadcrumb(group, groups: model.groups)).font(Metric.font(size: 12))
                                        .foregroundStyle(Palette.textMuted)
                                }
                            }
                        }
                    }
                }
                .searchable(text: $search, prompt: "Search activities...")
                .task {
                    let read = model.makeCircuitDefinitions()
                    circuits = read
                    await read.load()
                }
                .navigationTitle("Add Activity")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { picking = false } } }
            }
        }
    }
}
