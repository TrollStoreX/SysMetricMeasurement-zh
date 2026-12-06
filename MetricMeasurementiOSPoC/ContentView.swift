import SwiftUI

@main
struct MetricMeasurementiOSPoCApp: App {
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                ContentView()
            }
        }
    }
}

struct ContentView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var controller = TraceController()
    @State private var isSearchPresented = false
    @State private var sortColumn = ProcessColumn.pid
    @State private var sortOrder = SortOrder.forward
    @State private var captureError: String?
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if dynamicTypeSize.isAccessibilitySize {
                SystemTelemetryHeader(capturedAt: controller.trace?.capturedAt)
                    .padding(8)
            }
            if isSearchPresented {
                searchBar
            }
            ProcessTable(
                processes: controller.visibleProcesses.sorted(using: [
                    sortColumn.comparator(order: sortOrder),
                    KeyPathComparator(\.pid),
                    KeyPathComparator(\.uniquePID)
                ]),
                capturedAt: controller.trace?.capturedAt,
                sortColumn: sortColumn,
                sortOrder: sortOrder,
                onSort: sort
            ) {
                emptyState
            }
            totals
        }
        .background(TraceTablePalette.surface)
        .navigationDestination(for: ProcessSelection.self) { selection in
            ProcessMetricsView(
                process: selection.process,
                capturedAt: selection.capturedAt,
                traceController: controller
            )
        }
        .navigationTitle("Processes")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(TraceTablePalette.surface, for: .navigationBar)
        .toolbarBackgroundVisibility(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    Button("Find Process", systemImage: "magnifyingglass") {
                        isSearchPresented = true
                        isSearchFocused = true
                    }

                    if let traceURL = controller.trace?.url {
                        ShareLink(item: traceURL) {
                            Label("Share Trace", systemImage: "square.and.arrow.up")
                        }
                        .disabled(controller.isCapturing)
                    }
                } label: {
                    Label("Process List Options", systemImage: "line.3.horizontal")
                }
            }
            ToolbarItem(placement: .principal) {
                if dynamicTypeSize.isAccessibilitySize {
                    Text("Processes")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                } else {
                    SystemTelemetryHeader(capturedAt: controller.trace?.capturedAt)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if controller.isCapturing {
                    ProgressView()
                } else {
                    Button("Capture Trace", systemImage: "arrow.clockwise", action: capture)
                }
            }
        }
        .alert(
            "Capture Failed",
            isPresented: Binding(
                get: { captureError != nil },
                set: { if !$0 { captureError = nil } }
            ),
            presenting: captureError
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(error)
        }
    }

    private var searchBar: some View {
        @Bindable var controller = controller

        return HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Name, PID, or executable path", text: $controller.searchText)
                    .accessibilityLabel("Search Processes")
                    .focused($isSearchFocused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit { isSearchFocused = false }
                if !controller.searchText.isEmpty {
                    Button {
                        controller.searchText = ""
                        isSearchFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear Search")
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, controller.searchText.isEmpty ? 12 : 0)
            .frame(minHeight: 44)
            .background(TraceTablePalette.row(at: 1), in: .rect(cornerRadius: 8))

            Button("Done") {
                isSearchFocused = false
                isSearchPresented = false
                controller.searchText = ""
            }
            .frame(minWidth: 44, minHeight: 44)
        }
        .font(.subheadline)
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .task { isSearchFocused = true }
    }

    @ViewBuilder
    private var emptyState: some View {
        if controller.processes.isEmpty {
            if controller.isCapturing {
                ProgressView("Capturing Trace..")
            } else {
                ContentUnavailableView {
                    Label("No Trace Captured", systemImage: "list.bullet.rectangle")
                } description: {
                    Text("Capture a trace to list processes")
                } actions: {
                    Button("Capture Trace", action: capture)
                        .buttonStyle(.glass)
                }
            }
        } else {
            ContentUnavailableView(
                "No Matching Processes",
                systemImage: "magnifyingglass",
                description: Text("Try a different name, PID, or path.")
            )
        }
    }

    private var totals: some View {
        let visibleCount = controller.visibleProcesses.count
        let totalCount = controller.processes.count
        let threadCount = controller.visibleProcesses.reduce(0) { $0 + $1.threadSummary.count }

        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            if visibleCount == totalCount {
                Text("Processes \(totalCount)")
            } else {
                Text("Processes \(visibleCount) / \(totalCount)")
            }
            Spacer(minLength: 0)
            Text("Threads \(threadCount)")
                .foregroundStyle(.secondary)
        }
        .font(.caption.weight(.medium).monospacedDigit())
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background {
            TraceTablePalette.chrome.ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) { TraceTableRule() }
        .accessibilityElement(children: .combine)
    }

    private func capture() {
        Task {
            do {
                _ = try await controller.capture()
            } catch {
                captureError = error.localizedDescription
            }
        }
    }

    private func sort(by column: ProcessColumn) {
        if sortColumn == column {
            sortOrder = sortOrder == .forward ? .reverse : .forward
        } else {
            sortColumn = column
            sortOrder = column.initialOrder
        }
    }
}

private struct SystemTelemetryHeader: View {
    let capturedAt: Date?

    @Environment(\.scenePhase) private var scenePhase
    @State private var reading: SystemTelemetryReading?

    var body: some View {
        VStack(spacing: 1) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    usedMemoryLabel
                    cpuLabel
                }
                VStack(spacing: 2) {
                    usedMemoryLabel
                    cpuLabel
                }
            }
            .font(.subheadline.weight(.semibold))

            if let capturedAt {
                Text("Captured \(capturedAt, format: .dateTime.hour().minute().second())")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .monospacedDigit()
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            let sampler = SystemTelemetrySampler()
            while !Task.isCancelled {
                let sample = await sampler.sample()
                guard !Task.isCancelled else { return }
                reading = sample
                do {
                    try await Task.sleep(for: .seconds(1))
                } catch {
                    return
                }
            }
        }
    }

    private var usedMemoryLabel: some View {
        let value = reading?.usedMemoryBytes.map { Text($0, format: .byteCount(style: .memory)) }
            ?? Text("—")
        return Text("RAM \(value)")
    }

    private var cpuLabel: some View {
        let value = reading?.cpuUsage.map { Text($0, format: .percent.precision(.fractionLength(1))) }
            ?? Text("—")
        return Text("CPU \(value)")
    }
}

private enum ProcessColumn: CaseIterable, Identifiable {
    case command, pid, threads, footprint

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .command: "Command line"
        case .pid: "PID"
        case .threads: "Threads"
        case .footprint: "Footprint"
        }
    }

    var initialOrder: SortOrder {
        switch self {
        case .command, .pid: .forward
        case .threads, .footprint: .reverse
        }
    }

    func comparator(order: SortOrder) -> KeyPathComparator<TraceProcess> {
        switch self {
        case .command: KeyPathComparator(\.name, comparator: .localizedStandard, order: order)
        case .pid: KeyPathComparator(\.pid, order: order)
        case .threads: KeyPathComparator(\.threadSummary.count, order: order)
        case .footprint: KeyPathComparator(\.snapshot.physicalFootprintBytes, order: order)
        }
    }
}

private struct ProcessSelection: Hashable {
    let process: TraceProcess
    let capturedAt: Date?

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.process.uniquePID == rhs.process.uniquePID && lhs.process.pid == rhs.process.pid
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(process.uniquePID)
        hasher.combine(process.pid)
    }
}

private struct ProcessTable<EmptyState: View>: View {
    let processes: [TraceProcess]
    let capturedAt: Date?
    let sortColumn: ProcessColumn
    let sortOrder: SortOrder
    let onSort: (ProcessColumn) -> Void
    @ViewBuilder let emptyState: EmptyState

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .caption) private var columnScale: CGFloat = 1

    var body: some View {
        GeometryReader { geometry in
            let columns = ProcessTableColumns(width: geometry.size.width, scale: columnScale)
            let usesColumns = !dynamicTypeSize.isAccessibilitySize && columns.commandWidth >= 120

            VStack(spacing: 0) {
                Group {
                    if usesColumns {
                        HStack(spacing: 0) {
                            ForEach(ProcessColumn.allCases) { column in
                                sortHeader(column)
                                    .frame(width: columns.width(for: column))
                                    .overlay(alignment: .trailing) {
                                        if column != .footprint {
                                            TraceTableRule(axis: .vertical)
                                        }
                                    }
                            }
                        }
                    } else {
                        sortMenu
                    }
                }
                .background(TraceTablePalette.chrome)
                .overlay(alignment: .bottom) { TraceTableRule() }

                if processes.isEmpty {
                    emptyState
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(processes.enumerated()), id: \.element.id) { index, process in
                                NavigationLink(value: ProcessSelection(process: process, capturedAt: capturedAt)) {
                                    ProcessTableRow(process: process, columns: usesColumns ? columns : nil)
                                }
                                .buttonStyle(TraceTableButtonStyle())
                                .background(TraceTablePalette.row(at: index))
                                .overlay(alignment: .bottom) { TraceTableRule() }
                            }
                        }
                    }
                    .scrollDismissesKeyboard(.interactively)
                }
            }
        }
    }

    private var sortIcon: String {
        sortOrder == .forward ? "chevron.up" : "chevron.down"
    }

    private var sortDirection: LocalizedStringResource {
        sortOrder == .forward ? "Ascending" : "Descending"
    }

    private func sortHeader(_ column: ProcessColumn) -> some View {
        let alignment: Alignment = column == .command ? .leading : .trailing
        let isSelected = sortColumn == column

        return Button {
            onSort(column)
        } label: {
            HStack(spacing: 4) {
                Text(column.title)
                    .lineLimit(1)
                if isSelected {
                    Image(systemName: sortIcon)
                        .font(.system(size: 8, weight: .semibold))
                        .accessibilityHidden(true)
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(isSelected ? Color.accentColor : .primary)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: alignment)
        }
        .buttonStyle(TraceTableButtonStyle())
        .accessibilityAddTraits(isSelected ? [.isHeader, .isSelected] : .isHeader)
        .accessibilityValue(isSelected ? Text(sortDirection) : Text(""))
        .accessibilityHint("Sort by this column")
    }

    private var sortMenu: some View {
        Menu {
            ForEach(ProcessColumn.allCases) { column in
                Button {
                    onSort(column)
                } label: {
                    if column == sortColumn {
                        Label { Text(column.title) } icon: { Image(systemName: sortIcon) }
                    } else {
                        Text(column.title)
                    }
                }
            }
        } label: {
            Label { Text(sortColumn.title) } icon: { Image(systemName: sortIcon) }
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Sort Processes")
        .accessibilityValue(Text("\(Text(sortColumn.title)), \(Text(sortDirection))"))
    }
}

private struct ProcessTableColumns {
    let commandWidth: CGFloat
    let pidWidth: CGFloat
    let threadsWidth: CGFloat
    let footprintWidth: CGFloat

    init(width: CGFloat, scale: CGFloat) {
        pidWidth = max(54 * scale, width * 0.14)
        threadsWidth = max(66 * scale, width * 0.16)
        footprintWidth = max(88 * scale, width * 0.22)
        commandWidth = width - pidWidth - threadsWidth - footprintWidth
    }

    func width(for column: ProcessColumn) -> CGFloat {
        switch column {
        case .command: commandWidth
        case .pid: pidWidth
        case .threads: threadsWidth
        case .footprint: footprintWidth
        }
    }
}

private struct ProcessTableRow: View {
    let process: TraceProcess
    let columns: ProcessTableColumns?

    var body: some View {
        Group {
            if let columns {
                HStack(spacing: 0) {
                    command
                        .frame(width: columns.commandWidth, alignment: .leading)
                        .overlay(alignment: .trailing) { TraceTableRule(axis: .vertical) }
                    numberCell(Text(process.pid, format: .number.grouping(.never)), width: columns.pidWidth)
                        .accessibilityLabel("PID \(process.pid, format: .number.grouping(.never))")
                        .overlay(alignment: .trailing) { TraceTableRule(axis: .vertical) }
                    numberCell(Text(process.threadSummary.count, format: .number), width: columns.threadsWidth)
                        .accessibilityLabel("Thread count \(process.threadSummary.count)")
                        .overlay(alignment: .trailing) { TraceTableRule(axis: .vertical) }
                    numberCell(
                        Text(footprint, format: .byteCount(style: .memory)),
                        width: columns.footprintWidth
                    )
                    .accessibilityLabel("Physical footprint \(footprint, format: .byteCount(style: .memory))")
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    command
                    VStack(alignment: .leading, spacing: 2) {
                        Text("PID \(process.pid, format: .number.grouping(.never))")
                        Text("\(process.threadSummary.count) threads")
                        Text("Footprint \(footprint, format: .byteCount(style: .memory))")
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding([.horizontal, .bottom], 8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .foregroundStyle(.primary)
        .accessibilityElement(children: .combine)
    }

    private var footprint: Int64 { Int64(clamping: process.snapshot.physicalFootprintBytes) }

    private var command: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(process.name)
                .font(.subheadline.weight(.medium))
                .lineLimit(columns == nil ? nil : 1)
            if let executablePath = process.executablePath {
                Text(executablePath)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(columns == nil ? 2 : 1)
                    .truncationMode(.middle)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(minHeight: 44, alignment: .leading)
    }

    private func numberCell(_ text: Text, width: CGFloat) -> some View {
        text
            .font(.caption.monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 8)
            .frame(width: width, alignment: .trailing)
            .frame(minHeight: 44)
    }
}

enum TraceTablePalette {
    static let surface = Color(uiColor: .systemBackground)
    static let chrome = Color(uiColor: .systemGray5)
    static let rule = Color(uiColor: .separator).opacity(0.7)

    static func row(at index: Int) -> Color {
        index.isMultiple(of: 2) ? surface : Color(uiColor: .secondarySystemBackground)
    }
}

struct TraceTableRule: View {
    var axis = Axis.horizontal
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Rectangle()
            .fill(TraceTablePalette.rule)
            .frame(
                width: axis == .vertical ? 1 / displayScale : nil,
                height: axis == .horizontal ? 1 / displayScale : nil
            )
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct TraceTableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .background {
                if configuration.isPressed {
                    Color(uiColor: .systemFill)
                }
            }
    }
}

struct CapturedTrace: Sendable {
    let url: URL
    let capturedAt: Date
    let processes: [TraceProcess]
}

@MainActor
@Observable
final class TraceController {
    private var captureTask: Task<CapturedTrace, Error>?
    private(set) var trace: CapturedTrace?
    private(set) var visibleProcesses: [TraceProcess] = []

    var isCapturing: Bool { captureTask != nil }
    var processes: [TraceProcess] { trace?.processes ?? [] }

    var searchText = "" {
        didSet { recomputeVisibleProcesses() }
    }

    func capture() async throws -> CapturedTrace {
        if let captureTask { return try await captureTask.value }

        let task = Task<CapturedTrace, Error> {
            defer { captureTask = nil }
            let url = try await TraceCaptureClient.capture()
            let capturedAt = Date.now
            let parsedProcesses = try await Task.detached(priority: .userInitiated) {
                try ATRCProcessParser.parse(url: url)
            }.value

            let capturedTrace = CapturedTrace(url: url, capturedAt: capturedAt, processes: parsedProcesses)
            trace = capturedTrace
            recomputeVisibleProcesses()
            return capturedTrace
        }
        captureTask = task
        return try await task.value
    }

    private func recomputeVisibleProcesses() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            visibleProcesses = processes
            return
        }

        visibleProcesses = processes.filter { process in
            process.name.localizedCaseInsensitiveContains(query) ||
                String(process.pid).localizedCaseInsensitiveContains(query) ||
                process.executablePath?.localizedCaseInsensitiveContains(query) == true
        }
    }
}

private enum TraceCaptureClient {
    static func capture() async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            TraceCapture.capture { url, error in
                if let url {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(throwing: error ?? makeErr())
                }
            }
        }
    }
    
    static func makeErr() -> NSError {
        NSError(
            domain: "MetricMeasurementiOSPoC", code: 1,
            userInfo: [NSLocalizedDescriptionKey: String(localized: "Trace capture failed")]
        )
    }
}
