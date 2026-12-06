import Darwin
import Foundation
import SwiftUI

struct ProcessMetricsView: View {
    let traceController: TraceController

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var model: ProcessMetricsModel

    init(process: TraceProcess, capturedAt: Date?, traceController: TraceController) {
        self.traceController = traceController
        _model = State(
            initialValue: ProcessMetricsModel(
                process: process,
                capturedAt: capturedAt
            )
        )
    }

    var body: some View {
        let process = model.process

        GeometryReader { geometry in
            let usesColumns = !dynamicTypeSize.isAccessibilitySize && geometry.size.width >= 300

            VStack(spacing: 0) {
                if let issue = model.snapshotIssue {
                    Label(issue, systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(TraceTablePalette.chrome)
                        .overlay(alignment: .bottom) { TraceTableRule() }
                }

                if usesColumns {
                    MetricTableColumns {
                        Text("Field")
                    } value: {
                        Text("Value")
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.vertical, 8)
                    .background(TraceTablePalette.chrome)
                    .overlay(alignment: .bottom) { TraceTableRule() }
                    .accessibilityHidden(true)
                }

                ScrollView {
                    LazyVStack(spacing: 0) {
                        ProcessIdentitySection(
                            processIdentifier: process.pid,
                            uniqueProcessIdentifier: process.uniquePID,
                            parentProcessIdentifier: process.parentPID,
                            uid: process.uid,
                            gid: process.gid,
                            executablePath: process.executablePath,
                            executableUUID: process.executableUUID,
                            startDate: process.snapshot.startDate
                        )
                        ProcessSnapshotSection(snapshot: process.snapshot)
                        if let ioStatistics = process.ioStatistics {
                            ProcessIOSection(statistics: ioStatistics)
                        }
                        ProcessThreadSummarySection(
                            processName: process.name,
                            summary: process.threadSummary,
                            threads: process.threads
                        )
                        LiveMetricAvailabilitySection(
                            status: model.liveStatus,
                            sampledAt: model.liveSampledAt,
                            retry: { Task { await refresh() } }
                        )
                        ForEach(model.sections) { section in
                            ProcessMetricSamplesSection(section: section)
                        }
                    }
                    .labeledContentStyle(MetricTableLabeledContentStyle())
                }
                .refreshable {
                    await refresh()
                }
            }
            .environment(\.metricColumnWidth, usesColumns ? geometry.size.width * 0.44 : nil)
        }
        .background(TraceTablePalette.surface)
        .navigationTitle(process.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(TraceTablePalette.surface, for: .navigationBar)
        .toolbarBackgroundVisibility(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 1) {
                    Text(process.name)
                        .font(.headline)
                        .lineLimit(1)
                    if let capturedAt = model.capturedAt {
                        Text("Snapshot \(capturedAt, format: .dateTime.hour().minute().second())")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
            ToolbarItem(placement: .topBarTrailing) {
                if model.isRefreshingSnapshot {
                    ProgressView()
                        .accessibilityLabel("Refreshing snapshot")
                } else {
                    Button("Refresh Metrics", systemImage: "arrow.clockwise") {
                        Task { await refresh() }
                    }
                }
            }
        }
        .task(id: process.uniquePID) {
            await model.loadLiveMetrics()
        }
    }

    private func refresh() async {
        if await model.refreshSnapshot(using: traceController.capture) {
            await model.loadLiveMetrics()
        }
    }
}

private extension EnvironmentValues {
    @Entry var metricColumnWidth: CGFloat? = nil
}

private struct MetricTableColumns<Label: View, Value: View>: View {
    @Environment(\.metricColumnWidth) private var labelWidth
    @ViewBuilder let label: Label
    @ViewBuilder let value: Value

    var body: some View {
        if let labelWidth {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                label
                    .padding(.horizontal, 12)
                    .frame(width: labelWidth, alignment: .leading)
                value
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .overlay(alignment: .leading) {
                TraceTableRule(axis: .vertical)
                    .padding(.leading, labelWidth)
            }
        } else {
            VStack(alignment: .leading, spacing: 3) {
                label
                value
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct MetricTableLabeledContentStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        MetricTableColumns {
            configuration.label
                .foregroundStyle(.secondary)
        } value: {
            configuration.content
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote)
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

private struct MetricTableSection<Content: View>: View {
    let title: LocalizedStringResource
    let note: LocalizedStringResource?
    let content: Content

    init(
        _ title: LocalizedStringResource,
        note: LocalizedStringResource? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.note = note
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(TraceTablePalette.chrome)
                .overlay(alignment: .bottom) { TraceTableRule() }
                .accessibilityAddTraits(.isHeader)

            Group(subviews: content) { subviews in
                ForEach(Array(subviews.enumerated()), id: \.element.id) { index, row in
                    row
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(TraceTablePalette.row(at: index))
                        .overlay(alignment: .bottom) { TraceTableRule() }
                }
            }

            if let note {
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private struct ProcessIdentitySection: View {
    let processIdentifier: Int32
    let uniqueProcessIdentifier: UInt64
    let parentProcessIdentifier: Int32?
    let uid: UInt32?
    let gid: UInt32?
    let executablePath: String?
    let executableUUID: UUID?
    let startDate: Date?

    var body: some View {
        MetricTableSection("Process") {
            if let executablePath {
                LabeledContent("Executable") {
                    Text(executablePath)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
            }
            LabeledContent("Process ID", value: processIdentifier.formatted(.number.grouping(.never)))
            LabeledContent("Unique PID", value: uniqueProcessIdentifier.formatted(.number.grouping(.never)))
            if let parentProcessIdentifier {
                LabeledContent("Parent PID", value: parentProcessIdentifier.formatted(.number.grouping(.never)))
            }
            if let uid {
                LabeledContent("UID", value: uid.formatted(.number.grouping(.never)))
            }
            if let gid {
                LabeledContent("GID", value: gid.formatted(.number.grouping(.never)))
            }
            if let startDate {
                LabeledContent("Started") {
                    Text(startDate, format: .dateTime.year().month().day().hour().minute().second())
                }
            }
            if let executableUUID {
                LabeledContent("Executable UUID") {
                    Text(executableUUID.uuidString)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
            }
        }
    }
}

private struct ProcessSnapshotSection: View {
    let snapshot: TraceTaskSnapshot

    var body: some View {
        MetricTableSection("Stackshot Snapshot") {
            ByteValueRow("Physical Footprint", bytes: snapshot.physicalFootprintBytes)
            ByteValueRow("Peak Resident Size", bytes: snapshot.maximumResidentBytes)
            LabeledContent("Faults", value: snapshot.faults.formatted())
            LabeledContent("Page-ins", value: snapshot.pageIns.formatted())
            LabeledContent("Copy-on-write Faults", value: snapshot.copyOnWriteFaults.formatted())
            LabeledContent("Suspend Count", value: snapshot.suspendCount.formatted())
            LabeledContent("Latency QoS") {
                Text(TraceQoS.title(for: UInt8(clamping: snapshot.latencyQoS)))
            }
            LabeledContent("Was Throttled") {
                BooleanValueText(value: snapshot.wasThrottled)
            }
            LabeledContent("Did Throttle") {
                BooleanValueText(value: snapshot.didThrottle)
            }
        }
    }
}

private struct ProcessIOSection: View {
    let statistics: TraceIOStatistics

    var body: some View {
        MetricTableSection("Stackshot I/O", note: "Counters are cumulative for the lifetime of this process.") {
            CountAndBytesRow(title: "Disk Reads", count: statistics.diskReadsCount, bytes: statistics.diskReadsBytes)
            CountAndBytesRow(title: "Disk Writes", count: statistics.diskWritesCount, bytes: statistics.diskWritesBytes)
            CountAndBytesRow(title: "Paging I/O", count: statistics.pagingCount, bytes: statistics.pagingBytes)
            CountAndBytesRow(title: "Non-paging I/O", count: statistics.nonPagingCount, bytes: statistics.nonPagingBytes)
            CountAndBytesRow(title: "Data I/O", count: statistics.dataCount, bytes: statistics.dataBytes)
            CountAndBytesRow(title: "Metadata I/O", count: statistics.metadataCount, bytes: statistics.metadataBytes)
            ForEach(TraceIOPriority.allCases) { priority in
                CountAndBytesRow(
                    title: priority.title,
                    count: statistics.priorityCounts[priority.rawValue],
                    bytes: statistics.priorityBytes[priority.rawValue]
                )
            }
        }
    }
}

private struct ProcessThreadSummarySection: View {
    let processName: String
    let summary: TraceThreadSummary
    let threads: [TraceThread]

    var body: some View {
        MetricTableSection("Threads") {
            LabeledContent("Thread Count", value: summary.count.formatted())
            LabeledContent("User CPU Time") {
                MachTimeValueText(ticks: summary.totalUserTime)
            }
            LabeledContent("System CPU Time") {
                MachTimeValueText(ticks: summary.totalSystemTime)
            }
            LabeledContent("System Calls", value: summary.totalSystemCalls.formatted())
            if let minimum = summary.minimumBasePriority,
               let maximum = summary.maximumBasePriority {
                PriorityRangeRow(title: "Base Priority", minimum: minimum, maximum: maximum)
            }
            if let minimum = summary.minimumScheduledPriority,
               let maximum = summary.maximumScheduledPriority {
                PriorityRangeRow(title: "Scheduled Priority", minimum: minimum, maximum: maximum)
            }
            ForEach(summary.stateCounts) { stateCount in
                LabeledContent {
                    Text(stateCount.count, format: .number)
                } label: {
                    Text(stateCount.state.title)
                }
            }
            ForEach(summary.qosCounts) { qosCount in
                LabeledContent {
                    Text(qosCount.count, format: .number)
                } label: {
                    Text(TraceQoS.title(for: qosCount.qos))
                }
            }
            NavigationLink {
                ProcessThreadsView(processName: processName, threads: threads)
            } label: {
                LabeledContent {
                    HStack {
                        Text(threads.count, format: .number)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                } label: {
                    Text("Thread Details")
                        .foregroundStyle(Color.accentColor)
                }
                .frame(minHeight: 44)
            }
            .buttonStyle(TraceTableButtonStyle())
        }
    }
}

private struct ProcessThreadsView: View {
    let processName: String
    let threads: [TraceThread]

    var body: some View {
        Group {
            if threads.isEmpty {
                ContentUnavailableView("No Threads in Trace", systemImage: "list.bullet")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(threads.enumerated()), id: \.element.id) { index, thread in
                            ProcessThreadRow(thread: thread)
                                .background(TraceTablePalette.row(at: index))
                                .overlay(alignment: .bottom) { TraceTableRule() }
                        }
                    }
                }
            }
        }
        .background(TraceTablePalette.surface)
        .navigationTitle("\(processName) Threads")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(TraceTablePalette.surface, for: .navigationBar)
        .toolbarBackgroundVisibility(.visible, for: .navigationBar)
    }
}

private struct ProcessThreadRow: View {
    let thread: TraceThread

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let name = thread.name {
                Text(name)
                    .font(.subheadline.weight(.medium))
                Text("ID \(thread.threadID, format: .number.grouping(.never))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            } else {
                Text("Thread \(thread.threadID, format: .number.grouping(.never))")
                    .font(.subheadline.weight(.medium).monospacedDigit())
                    .textSelection(.enabled)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    threadStatus
                }
                VStack(alignment: .leading, spacing: 2) {
                    threadStatus
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            if thread.waitEvent != 0 {
                Text("Wait Event \(thread.waitEventHex)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var threadStatus: some View {
        if let state = thread.primaryState {
            Text(state.title)
        }
        Text(TraceQoS.title(for: thread.effectiveQoS))
        Text("Priority \(thread.basePriority)/\(thread.scheduledPriority)")
    }
}

private struct LiveMetricAvailabilitySection: View {
    let status: LiveMetricStatus
    let sampledAt: Date?
    let retry: () -> Void

    var body: some View {
        MetricTableSection("Live Metrics") {
            LabeledContent("Status") {
                statusLabel
            }
            if let sampledAt {
                LabeledContent("Last Sampled") {
                    Text(sampledAt, format: .dateTime.hour().minute().second())
                }
            }
            if case .unavailable(let reason) = status {
                LabeledContent("Details", value: reason)
                Button("Try Again", action: retry)
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
            }
        }
    }

    @ViewBuilder
    private var statusLabel: some View {
        switch status {
        case .notRequested:
            Label("Not Requested", systemImage: "minus.circle")
                .foregroundStyle(.secondary)
        case .loading:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Fetching Metrics")
            }
        case .available:
            Label("Available", systemImage: "checkmark.circle.fill")
                .foregroundStyle(Color.accentColor)
        case .unavailable:
            Label("Unavailable", systemImage: "lock.circle")
                .foregroundStyle(.secondary)
        }
    }
}

private struct ProcessMetricSamplesSection: View {
    let section: ProcessMetricSection

    var body: some View {
        MetricTableSection(
            section.kind.title,
            note: section.kind.usesCumulativeCounters ? "Counters are cumulative. Refresh to observe changes." : nil
        ) {
            if section.samples.isEmpty {
                Text("No samples returned")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
            } else {
                ForEach(section.samples) { sample in
                    ProcessMetricSampleRow(
                        name: sample.displayName,
                        value: sample.formattedValue,
                        isCumulative: sample.isCumulative
                    )
                }
            }
        }
    }
}

private struct ProcessMetricSampleRow: View {
    let name: String
    let value: String
    let isCumulative: Bool

    var body: some View {
        LabeledContent {
            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .textSelection(.enabled)
                if isCumulative {
                    Text("Cumulative")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        } label: {
            Text(name)
        }
    }
}

private struct ByteValueRow: View {
    let title: LocalizedStringResource
    let bytes: UInt64

    init(_ title: LocalizedStringResource, bytes: UInt64) {
        self.title = title
        self.bytes = bytes
    }

    var body: some View {
        LabeledContent {
            Text(Int64(clamping: bytes), format: .byteCount(style: .memory))
                .monospacedDigit()
        } label: {
            Text(title)
        }
    }
}

private struct CountAndBytesRow: View {
    let title: LocalizedStringResource
    let count: UInt64
    let bytes: UInt64

    var body: some View {
        LabeledContent {
            VStack(alignment: .leading, spacing: 2) {
                Text(Int64(clamping: bytes), format: .byteCount(style: .memory))
                    .monospacedDigit()
                Text("\(count, format: .number) operations")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        } label: {
            Text(title)
        }
    }
}

private struct PriorityRangeRow: View {
    let title: LocalizedStringResource
    let minimum: Int16
    let maximum: Int16

    var body: some View {
        LabeledContent {
            if minimum == maximum {
                Text(minimum, format: .number)
            } else {
                Text("\(minimum, format: .number)–\(maximum, format: .number)")
            }
        } label: {
            Text(title)
        }
    }
}

private struct BooleanValueText: View {
    let value: Bool

    var body: some View {
        if value {
            Text("Yes")
        } else {
            Text("No")
        }
    }
}

private struct MachTimeValueText: View {
    let ticks: UInt64

    var body: some View {
        Text("\(TraceMachTime.seconds(ticks), format: .number.precision(.fractionLength(0...3))) seconds")
            .monospacedDigit()
    }
}

@MainActor
@Observable
private final class ProcessMetricsModel {
    private(set) var process: TraceProcess
    private(set) var capturedAt: Date?
    private(set) var snapshotIssue: String?
    private(set) var isRefreshingSnapshot = false
    private(set) var sections: [ProcessMetricSection] = []
    private(set) var liveStatus = LiveMetricStatus.notRequested
    private(set) var liveSampledAt: Date?

    init(process: TraceProcess, capturedAt: Date?) {
        self.process = process
        self.capturedAt = capturedAt
    }

    func refreshSnapshot(using capture: @MainActor () async throws -> CapturedTrace) async -> Bool {
        guard !isRefreshingSnapshot else { return false }
        isRefreshingSnapshot = true
        snapshotIssue = nil
        defer { isRefreshingSnapshot = false }

        do {
            let trace = try await capture()
            try Task.checkCancellation()
            guard let updatedProcess = trace.processes.first(where: {
                $0.uniquePID == process.uniquePID && $0.pid == process.pid
            }) else {
                snapshotIssue = String(localized: "The latest capture omitted this process. Showing the previous snapshot.")
                return false
            }
            process = updatedProcess
            capturedAt = trace.capturedAt
            return true
        } catch is CancellationError {
            return false
        } catch {
            snapshotIssue = error.localizedDescription
            return false
        }
    }

    func loadLiveMetrics() async {
        guard liveStatus != .loading else { return }
        let previousStatus = liveStatus
        liveStatus = .loading

        do {
            let samples = try await ProcessMetricClient.fetch(processIdentifier: process.pid)
            try Task.checkCancellation()
            sections = samples
            liveSampledAt = .now
            liveStatus = .available
        } catch is CancellationError {
            liveStatus = previousStatus
        } catch {
            liveStatus = Task.isCancelled ? previousStatus : .unavailable(error.localizedDescription)
        }
    }
}

private enum LiveMetricStatus: Equatable {
    case notRequested
    case loading
    case available
    case unavailable(String)
}

private struct ProcessMetricSection: Identifiable, Equatable, Sendable {
    let kind: ProcessMetricKind
    let samples: [ProcessMetricSample]

    var id: ProcessMetricKind { kind }
}

private struct ProcessMetricSample: Identifiable, Equatable, Sendable {
    let tag: String
    let value: Double
    let unit: String

    var id: String { tag }

    var displayName: String {
        tag
            .replacingOccurrences(of: "utilization.", with: "")
            .split(separator: ".")
            .map { component in
                switch component {
                case "cpu": "CPU"
                case "io": "I/O"
                case "qos": "QoS"
                default: component.capitalized
                }
            }
            .joined(separator: " · ")
    }

    var isCumulative: Bool {
        tag.hasPrefix("utilization.cpu.") || tag.hasPrefix("utilization.io.")
    }

    var formattedValue: String {
        switch unit {
        case "byte":
            return Int64(value).formatted(.byteCount(style: .memory))
        case "ns":
            return (value / 1_000_000_000).formatted(
                .number.precision(.fractionLength(0...3))
            ) + " s"
        default:
            let formatted = value.formatted(
                .number.notation(.compactName).precision(.significantDigits(3))
            )
            return unit.isEmpty ? formatted : "\(formatted) \(unit)"
        }
    }
}

private enum ProcessMetricKind: String, Identifiable, Equatable, Sendable {
    case cpu
    case memory
    case disk
    case network

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .cpu: "CPU"
        case .memory: "Memory"
        case .disk: "Disk I/O"
        case .network: "Network"
        }
    }

    var usesCumulativeCounters: Bool {
        switch self {
        case .cpu, .disk, .network: true
        case .memory: false
        }
    }
}

private enum TraceIOPriority: Int, CaseIterable, Identifiable {
    case priority0
    case priority1
    case priority2
    case priority3

    var id: Int { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .priority0: "Priority 0 I/O"
        case .priority1: "Priority 1 I/O"
        case .priority2: "Priority 2 I/O"
        case .priority3: "Priority 3 I/O"
        }
    }
}

private enum TraceQoS {
    static func title(for value: UInt8) -> LocalizedStringResource {
        switch value {
        case 1: "Maintenance"
        case 2: "Background"
        case 3: "Utility"
        case 4: "Legacy"
        case 5: "User Initiated"
        case 6: "User Interactive"
        default: "Unspecified"
        }
    }
}

private enum TraceMachTime {
    private static let timebase: mach_timebase_info_data_t = {
        var value = mach_timebase_info_data_t()
        mach_timebase_info(&value)
        return value
    }()

    static func seconds(_ ticks: UInt64) -> Double {
        guard timebase.denom != 0 else { return 0 }
        let nanoseconds = Double(ticks) * Double(timebase.numer) / Double(timebase.denom)
        return nanoseconds / 1_000_000_000
    }
}

private extension TraceThreadState {
    var title: LocalizedStringResource {
        switch self {
        case .waiting: "Waiting"
        case .suspended: "Suspended"
        case .running: "Running"
        case .uninterruptible: "Uninterruptible"
        case .terminating: "Terminating"
        case .idle: "Idle"
        }
    }
}

private extension TraceThread {
    var primaryState: TraceThreadState? {
        TraceThreadState.allCases.first { (state & $0.rawValue) != 0 }
    }

    var waitEventHex: String {
        String(format: "0x%016llX", waitEvent)
    }
}

private enum ProcessMetricClient {
    static func fetch(processIdentifier: Int32) async throws -> [ProcessMetricSection] {
        try await withCheckedThrowingContinuation { continuation in
            ProcessMetricSampler.fetch(forProcessIdentifier: processIdentifier) { sections, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }

                do {
                    continuation.resume(returning: try decode(sections ?? []))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func decode(_ rawSections: [[String: Any]]) throws -> [ProcessMetricSection] {
        try rawSections.map { rawSection in
            guard
                let identifier = rawSection["identifier"] as? String,
                let kind = ProcessMetricKind(rawValue: identifier),
                let rawSamples = rawSection["samples"] as? [[String: Any]]
            else {
                throw DecodeError.invalidSection
            }

            let samples = try rawSamples.map { rawSample in
                guard
                    let tag = rawSample["tag"] as? String,
                    let value = rawSample["value"] as? NSNumber,
                    let unit = rawSample["unit"] as? String
                else {
                    throw DecodeError.invalidSample
                }
                return ProcessMetricSample(tag: tag, value: value.doubleValue, unit: unit)
            }
            return ProcessMetricSection(kind: kind, samples: samples)
        }
    }

    private enum DecodeError: LocalizedError {
        case invalidSection
        case invalidSample

        var errorDescription: String? {
            String(localized: "MetricMeasurement returned malformed metric data.")
        }
    }
}
