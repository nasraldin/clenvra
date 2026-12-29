public import Foundation
public import Observation

/// What a cleanup did, for the result sheet and the Activity view.
public struct CleanupSummary: Sendable, Equatable {
    public struct Problem: Sendable, Equatable {
        public let path: String
        public let reason: ActivityRecord.Outcome
    }

    public struct CommandOutcome: Sendable, Equatable {
        public let command: String
        public let succeeded: Bool
    }
    public var commands: [CommandOutcome] = []
    public var previewCommands: [String] = []
    public var movedToTrashCount = 0
    /// Items deleted for good (emptying the Trash).
    public var removedPermanentlyCount = 0
    /// Dry run only: items that passed every check.
    public var wouldRemoveCount = 0
    /// Estimated bytes freed by items actually moved or removed (what the user reviewed, clone- and hard-link-aware).
    public var freedBytes: Int64 = 0
    public private(set) var trashedBytes: Int64 = 0
    public var permanentlyRemovedBytes: Int64 { freedBytes - trashedBytes }
    /// Items skipped, failed or not attempted, each with its reason.
    public var problems: [Problem] = []

    public init() {}

    public mutating func addMissingBackup(_ path: String) {
        problems.append(Problem(path: path, reason: .notAttempted))
    }

    /// The summary of one deletion run. Every section builds its result sheet this way.
    public init(results: [DeletionResult]) {
        self.init()
        add(results)
    }

    /// Counts moved, previewed and problem items; anything skipped, failed or not attempted keeps its reason.
    public mutating func add(_ results: [DeletionResult]) {
        for result in results {
            switch result.outcome {
            case .movedToTrash:
                movedToTrashCount += 1
                trashedBytes += result.item.freedBytes
                freedBytes += result.item.freedBytes
            case .wouldDelete:
                wouldRemoveCount += 1
            case .removedPermanently:
                removedPermanentlyCount += 1
                freedBytes += result.item.freedBytes
            case .intent, .restored:
                break
            case .skipped, .failed, .anomaly, .notAttempted:
                problems.append(Problem(path: result.item.path, reason: result.outcome))
            }
        }
    }
}

/// The review-and-clean workflow for a set of cleanup rules (Cleanup and Developer sections).
///
/// The UI binds to this model; all filesystem work happens off the main actor in the scanner and deletion executor.
@MainActor
@Observable
public final class CleanupSession {
    public enum Phase: Sendable, Equatable {
        case idle
        case scanning(completed: Int, total: Int)
        case ready
        case cleaning
    }

    /// Candidates of one category, largest first; only categories that exist on this Mac are present.
    public struct Group: Sendable, Identifiable {
        public var id: CleanupCategory { category }
        public let category: CleanupCategory
        public let candidates: [CleanupCandidate]
        public let skipped: [SkippedPath]
        public internal(set) var commands: [ToolStorage] = []
    }

    public private(set) var phase = Phase.idle
    public private(set) var groups: [Group] = []
    public private(set) var selection: Set<String> = []
    public private(set) var lastSummary: CleanupSummary?
    /// When the last scan finished. Pages show it ("Scanned 5 minutes ago") instead of scanning on every visit.
    public private(set) var lastScanned: Date?
    /// Whether the privileged helper is installed and answering; system items can be selected only then.
    public var helperAvailable = false {
        didSet { if !helperAvailable { selection = selection.filter { !isElevated($0) } } }
    }

    // Commands have their own IDs and never become file deletion targets.
    private var tools: ToolStorageSession?
    private var toolPolicy: PolicyProvider?
    public private(set) var commands: [ToolStorage] = []
    public private(set) var checkedCommands: Set<String> = []
    private var seenCommands: Set<String> = []
    public var selectedCommands: [ToolStorage] { commands.filter { checkedCommands.contains($0.id) } }
    public var usesRecommendations: Bool {
        selection == recommendedPaths && checkedCommands == Set(commands.map(\.id))
    }

    public func configureSmartTools(_ session: ToolStorageSession, policy: PolicyProvider) {
        guard recommendOnlyReclaimable else { return }
        tools = session
        toolPolicy = policy
    }

    public func setCommands(_ ids: Set<String>) {
        guard phase == .ready else { return }
        checkedCommands = ids.intersection(commands.map(\.id))
    }

    private func allowed(_ row: ToolStorage) -> Bool {
        guard row.cleanup?.risk == .safe, (row.size ?? 0) > 0, let path = row.location,
            path.hasPrefix(home + "/"), let toolPolicy,
            toolPolicy.current.protection(for: path) == nil
        else { return false }
        return (try? SafeWalk.openDirectory(StorageScanner.normalize(path))) != nil
    }

    private func updateCommands() {
        guard let tools else { return }
        commands = tools.rows.filter(allowed)
        let ids = Set(commands.map(\.id))
        checkedCommands = checkedCommands.intersection(ids).union(ids.subtracting(seenCommands))
        seenCommands.formUnion(ids)
        // A package manager owns its store. Never also offer its enclosing cache as a file target.
        let stores = commands.compactMap(\.location).map(StorageScanner.normalize)
        groups = groups.map { group in
            let files = group.candidates.filter { file in
                !stores.contains { $0 == file.path || $0.hasPrefix(file.path + "/") || file.path.hasPrefix($0 + "/") }
            }
            return Group(category: group.category, candidates: files, skipped: group.skipped)
        }
        candidatesByPath = Dictionary(
            groups.flatMap(\.candidates).map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        selection.formIntersection(candidatesByPath.keys)
    }

    private let recommendOnlyReclaimable: Bool
    private var rules: [CleanupRule]
    /// Rules that depend on the moment (the Trash of each mounted drive), read again at every scan.
    private let extraRules: @Sendable () -> [CleanupRule]
    private var actionsByRule: [String: CleanupAction] = [:]
    private var elevatedRules: Set<String> = []
    private let privileged: (any PrivilegedOperations)?
    private let ownerBundlePath: @Sendable (String) -> String?
    private let section: ActivityRecord.Section
    private let home: String
    private let policy: ProtectionPolicy
    private let ownerState: @Sendable (String) -> OwnerState
    private let deleter: DeletionExecutor
    private let executor: FSExecutor
    private var candidatesByPath: [String: CleanupCandidate] = [:]
    /// Every item ever shown in this session, so rescans respect earlier selection choices.
    private var seenPaths: Set<String> = []

    public init(
        rules: [CleanupRule], section: ActivityRecord.Section, home: String, policy: ProtectionPolicy,
        ownerState: @escaping @Sendable (String) -> OwnerState, deleter: DeletionExecutor,
        executor: FSExecutor = .shared, privileged: (any PrivilegedOperations)? = nil,
        ownerBundlePath: @escaping @Sendable (String) -> String? = { _ in nil },
        recommendOnlyReclaimable: Bool = false, extraRules: @escaping @Sendable () -> [CleanupRule] = { [] }
    ) {
        self.recommendOnlyReclaimable = recommendOnlyReclaimable
        self.rules = rules
        self.extraRules = extraRules
        self.privileged = privileged
        self.ownerBundlePath = ownerBundlePath
        self.section = section
        self.home = home
        self.policy = policy
        self.ownerState = ownerState
        self.deleter = deleter
        self.executor = executor
    }

    /// Replaces the rules (for example after the user edits custom rules in Settings); the next scan uses them.
    public func setRules(_ newRules: [CleanupRule]) {
        rules = newRules
    }

    private var trashRuleIDs: Set<String> = []

    private func indexRules(_ all: [CleanupRule]) {
        trashRuleIDs = Set(all.filter { $0.category == .trash && $0.action == .removePermanently }.map(\.id))
        actionsByRule = Dictionary(all.map { ($0.id, $0.action) }, uniquingKeysWith: { first, _ in first })
        elevatedRules = Set(all.filter { $0.elevation == .helper }.map(\.id))
    }

    // MARK: - Scanning

    public func scan() async {
        guard phase == .idle || phase == .ready else { return }
        await refresh()
    }

    private func refresh(toolsAlreadyInspected: Bool = false) async {
        let previous = selection
        let base = rules
        phase = .scanning(completed: 0, total: base.count)
        let scanned = base + (await Self.evaluate(extraRules))
        indexRules(scanned)
        let total = scanned.count + (tools == nil ? 0 : 1)
        phase = .scanning(completed: 0, total: total)
        var results: [RuleScanResult] = []
        await withTaskGroup(of: RuleScanResult.self) { group in
            for rule in scanned {
                group.addTask { @concurrent [home, policy, ownerState, executor] in
                    await RuleScanner.scan(
                        rule, home: home, policy: policy, ownerState: ownerState, executor: executor)
                }
            }
            for await result in group {
                results.append(result)
                // Show each rule's results as soon as it finishes; slow rules (large project folders) don't block.
                apply(results, previous: previous)
                phase = .scanning(completed: results.count, total: total)
            }
        }
        apply(results, previous: previous)
        if !toolsAlreadyInspected { await tools?.inspect() }
        updateCommands()
        // A blocked item has never been offered for selection. Apply its default once it becomes available.
        seenPaths.formUnion(candidatesByPath.values.filter(canSelect).map(\.path))
        lastScanned = Date()
        phase = .ready
    }

    /// Reads the extra rules off the main actor: listing mounted drives touches the file system.
    @concurrent
    nonisolated private static func evaluate(_ extraRules: @Sendable () -> [CleanupRule]) async -> [CleanupRule] {
        extraRules()
    }

    private func apply(_ results: [RuleScanResult], previous: Set<String>) {
        let byCategory = Dictionary(grouping: results.filter(\.rootExists), by: \.rule.category)
        groups = CleanupCategory.allCases.compactMap { category in
            guard let results = byCategory[category] else { return nil }
            let candidates = results.flatMap(\.candidates).sorted(by: CleanupCandidate.largestFreedFirst)
            return Group(category: category, candidates: candidates, skipped: results.flatMap(\.skipped))
        }
        candidatesByPath = Dictionary(
            groups.flatMap(\.candidates).map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        // Keep the user's choices for items already shown; only items seen for the first time get their default.
        var updated = Set<String>()
        for candidate in candidatesByPath.values where canSelect(candidate) {
            let isNew = !seenPaths.contains(candidate.path)
            let initial = recommendOnlyReclaimable ? isRecommended(candidate) : candidate.isSelectedByDefault
            if isNew ? initial : previous.contains(candidate.path) {
                updated.insert(candidate.path)
            }
        }
        selection = updated
    }

    // MARK: - Selection

    /// Items outside the home folder that only the privileged helper may remove.
    public func requiresHelper(_ candidate: CleanupCandidate) -> Bool { elevatedRules.contains(candidate.ruleID) }

    // Empty folders and zero-byte files still need to be removable when emptying Trash.
    private func includedInReview(_ candidate: CleanupCandidate) -> Bool {
        !recommendOnlyReclaimable || candidate.reclaimableSize > 0
            || trashRuleIDs.contains(candidate.ruleID)
    }

    /// Available, and for system items, the helper is there to remove them.
    public func canSelect(_ candidate: CleanupCandidate) -> Bool {
        includedInReview(candidate) && candidate.status == .available
            && (!requiresHelper(candidate) || (helperAvailable && privileged != nil))
    }

    /// Smart Clean keeps blocked items for inspection without counting them toward cleanup.
    public var reviewGroups: [Group] {
        guard recommendOnlyReclaimable else { return groups }
        var result = filteredGroups(available: true)
        if !commands.isEmpty {
            result.append(Group(category: .packageCaches, candidates: [], skipped: [], commands: commands))
        }
        return result
    }

    public var unavailableGroups: [Group] {
        guard recommendOnlyReclaimable else { return [] }
        return filteredGroups(available: false)
    }

    private func filteredGroups(available: Bool) -> [Group] {
        groups.compactMap { group in
            let items = group.candidates.filter { includedInReview($0) && canSelect($0) == available }
            guard !items.isEmpty else { return nil }
            return Group(category: group.category, candidates: items, skipped: group.skipped)
        }
    }

    private func isElevated(_ path: String) -> Bool { candidatesByPath[path].map(requiresHelper) ?? false }

    public var recommendedBytes: Int64 {
        candidatesByPath.values.reduce(0) { $0 + (isRecommended($1) ? $1.reclaimableSize : 0) }
            + commands.reduce(0) { $0 + ($1.size ?? 0) }
    }

    private func isRecommended(_ item: CleanupCandidate) -> Bool {
        guard canSelect(item) else { return false }
        // Only Smart Clean recommends Trash. Keep the review risk and permanent confirmation.
        if recommendOnlyReclaimable && trashRuleIDs.contains(item.ruleID) { return true }
        return item.isSelectedByDefault && item.reclaimableSize > 0
    }

    public var recommendedPaths: Set<String> {
        Set(candidatesByPath.values.filter(isRecommended).map(\.path))
    }

    public func restoreRecommendations() {
        guard phase == .ready else { return }
        selection = recommendedPaths
        setCommands(Set(commands.map(\.id)))
    }

    public var selectedCount: Int { selection.count + checkedCommands.count }

    /// Estimated bytes the selection frees.
    public var selectedBytes: Int64 {
        selection.reduce(0) { $0 + (candidatesByPath[$1]?.reclaimableSize ?? 0) }
            + selectedCommands.reduce(0) { $0 + ($1.size ?? 0) }
    }

    /// Selects or deselects one item; items that are protected, in use or managed by macOS cannot be selected.
    public func toggle(_ path: String) {
        guard phase == .ready else { return }
        if selection.contains(path) {
            selection.remove(path)
        } else if let candidate = candidatesByPath[path], canSelect(candidate) {
            selection.insert(path)
        }
    }

    public func setSelected(_ selected: Bool, category: CleanupCategory) {
        guard phase == .ready else { return }
        let paths =
            groups.first { $0.category == category }?.candidates.filter { canSelect($0) }
            .map(\.path) ?? []
        if selected { selection.formUnion(paths) } else { selection.subtract(paths) }
    }

    // MARK: - Cleaning

    /// True when the selection holds items that are deleted for good (Trash contents), so the confirmation must
    /// say it cannot be undone.
    public var selectionIncludesPermanentRemoval: Bool {
        selection.contains { action(for: $0) == .removePermanently }
    }

    public var selectionIncludesTrashableItems: Bool {
        selection.contains { action(for: $0) == .moveToTrash }
    }

    public var canDeletePermanently: Bool {
        !selection.contains { isElevated($0) && action(for: $0) == .moveToTrash }
    }

    private func action(for path: String) -> CleanupAction? {
        candidatesByPath[path].flatMap { actionsByRule[$0.ruleID] }
    }

    /// Moves the selection to the Trash and empties selected Trash items (or checks both, when `dryRun`), then
    /// rescans. Reveal-only items are never acted on.
    @discardableResult
    public func clean(mode: DeletionMode = .moveToTrash, dryRun: Bool = false) async -> CleanupSummary {
        guard phase == .ready else { return CleanupSummary() }
        let paths = selection.sorted()
        let reviewed = selectedCommands
        func items(_ action: CleanupAction, elevated: Bool) -> [DeletionItem] {
            paths.filter { self.action(for: $0) == action && isElevated($0) == elevated }
                .compactMap { candidatesByPath[$0]?.deletionItem(section: section) }
        }
        phase = .cleaning
        let operationID = UUID()
        var results = await deleter.run(
            items(.moveToTrash, elevated: false), mode: mode, dryRun: dryRun, operationID: operationID)
        let toRemove = items(.removePermanently, elevated: false)
        if !toRemove.isEmpty {
            results += await deleter.run(toRemove, mode: .irreversible, dryRun: dryRun, operationID: operationID)
        }
        for (action, mode) in [
            (CleanupAction.moveToTrash, mode == .irreversible ? HelperRequest.Mode.irreversible : .moveToTrash),
            (.removePermanently, .irreversible),
        ] {
            let elevated = items(action, elevated: true)
            guard !elevated.isEmpty else { continue }
            results += await runThroughHelper(elevated, mode: dryRun ? .dryRun : mode, operationID: operationID)
        }

        var summary = CleanupSummary(results: results)
        if dryRun {
            summary.previewCommands = reviewed.compactMap { $0.cleanup?.summary }
        } else if !reviewed.isEmpty, let tools {
            // Recheck exclusions and the exact reviewed actions before dispatch.
            let eligible = reviewed.filter { allowed($0) && tools.rows.contains($0) }
            tools.setChecked(Set(eligible.map(\.id)))
            let runs = await tools.runCheckedCleanups()
            summary.commands = reviewed.map { row in
                let result = runs.first { $0.rowID == row.id }?.result
                return .init(
                    command: row.cleanup?.summary ?? row.id,
                    succeeded: result?.terminationReason == .exited && result?.exitStatus == 0)
            }
        }
        lastSummary = summary
        if dryRun {
            phase = .ready
        } else {
            await refresh(toolsAlreadyInspected: !reviewed.isEmpty)
        }
        return summary
    }

    /// Sends system items to the privileged helper, which checks every one again itself. If it cannot be reached,
    /// nothing is removed and each item is reported.
    private func runThroughHelper(_ items: [DeletionItem], mode: HelperRequest.Mode, operationID: UUID) async
        -> [DeletionResult]
    {
        let plan = await deleter.partition(items)
        let items = plan.items
        let owners = Dictionary(
            items.compactMap { item in item.ownerBundleID.flatMap { id in ownerBundlePath(id).map { (id, $0) } } },
            uniquingKeysWith: { first, _ in first })
        let request = HelperRequest(operationID: operationID, mode: mode, items: items, ownerBundlePaths: owners)
        let outcomes: [ActivityRecord.Outcome]
        do {
            guard let privileged, helperAvailable else { throw HelperClientError.unavailable }
            outcomes = try await privileged.perform(request).outcomes
        } catch {
            outcomes = Array(repeating: .notAttempted, count: items.count)
        }
        let results = plan.kept + zip(items, outcomes).map { DeletionResult(item: $0, outcome: $1) }
        if mode != .dryRun { await deleter.recordPrivileged(results, operationID: operationID) }
        return results
    }
}
