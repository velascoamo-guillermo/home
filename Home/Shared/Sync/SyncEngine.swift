import Foundation

enum SyncError: LocalizedError {
    case requiresConnection
    var errorDescription: String? { "This action requires an internet connection." }
}

/// Orchestrates push (drain outbox) and pull (reconcile) between LocalStore and Supabase.
actor SyncEngine {
    private let local: LocalStore
    private let gateway: any RemoteGateway
    private var isSyncing = false
    private var isPushing = false
    private var pushWaiters: [CheckedContinuation<Void, Never>] = []

    /// Time the last full pass (push + pull of every `syncedTables` entry) both
    /// completed without error. Nil until then; a partial `sync(tables:)` call, a
    /// skipped single-flight overlap, or a pass with a push/pull failure never sets it.
    private(set) var lastFullSyncAt: Date?

    init(local: LocalStore, gateway: any RemoteGateway) {
        self.local = local
        self.gateway = gateway
    }

    /// Push then pull. Single-flight: overlapping calls are ignored.
    func sync(tables: [String]) async {
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        var succeeded = true
        do {
            try await push()
        } catch {
            succeeded = false
        }
        for table in tables {
            do {
                try await pull(table: table)
            } catch {
                succeeded = false
            }
        }
        if succeeded, Set(Self.syncedTables).isSubset(of: Set(tables)) {
            lastFullSyncAt = .now
        }
    }

    /// Drain the outbox in order. Each op: push to gateway; on success delete it,
    /// on failure record the error and continue. Serialized: a caller arriving mid-drain
    /// waits its turn (FIFO) and then drains whatever is still pending, so two loops never
    /// interleave or push the same op twice. The actor is reentrant across awaits, hence the explicit gate.
    func push() async throws {
        await acquirePushGate()
        defer { releasePushGate() }
        for op in try await local.pendingOps() {
            do {
                let payload = try normalize(table: op.tableName, payload: op.payload)
                try await gateway.push(kind: op.kind, table: op.tableName, payload: payload)
                try await local.deleteOp(seq: op.seq)
            } catch {
                try? await local.recordOpFailure(seq: op.seq, error: error.localizedDescription)
            }
        }
    }

    private func acquirePushGate() async {
        if isPushing {
            await withCheckedContinuation { pushWaiters.append($0) }
        } else {
            isPushing = true
        }
    }

    private func releasePushGate() {
        if pushWaiters.isEmpty {
            isPushing = false
        } else {
            pushWaiters.removeFirst().resume()
        }
    }

    /// Re-encode an outbox payload through its model. Blobs enqueued by an earlier
    /// build carry an `icon` key the Supabase schema no longer has, so PostgREST
    /// rejects them forever; decoding tolerates the legacy key and re-encoding emits
    /// the current shape. Current blobs round-trip unchanged.
    private func normalize(table: String, payload: Data) throws -> Data {
        switch table {
        case "pets":             return try normalizeTyped(Pet.self, payload)
        case "veterinarian":     return try normalizeTyped(Veterinarian.self, payload)
        case "appointments":     return try normalizeTyped(Appointment.self, payload)
        case "clinical_entries": return try normalizeTyped(ClinicalEntry.self, payload)
        case "pet_events":       return try normalizeTyped(PetEvent.self, payload)
        case "task_sections":    return try normalizeTyped(TaskSection.self, payload)
        case "household_tasks":  return try normalizeTyped(HouseholdTask.self, payload)
        case "stock_products":   return try normalizeTyped(StockProduct.self, payload)
        case "meals":            return try normalizeTyped(Meal.self, payload)
        case "meal_products":    return try normalizeTyped(MealProduct.self, payload)
        case "weight_entries":   return try normalizeTyped(WeightEntry.self, payload)
        case "menu_entries":     return try normalizeTyped(MenuEntry.self, payload)
        case "budget_members":    return try normalizeTyped(BudgetMember.self, payload)
        case "budget_categories": return try normalizeTyped(BudgetCategory.self, payload)
        case "budget_incomes":    return try normalizeTyped(BudgetIncome.self, payload)
        case "budget_recurring":  return try normalizeTyped(RecurringExpense.self, payload)
        case "budget_expenses":   return try normalizeTyped(BudgetExpense.self, payload)
        default:                 return payload
        }
    }

    private func normalizeTyped<T: SyncableEntity>(_ type: T.Type, _ payload: Data) throws -> Data {
        let entity = try SyncDateCoding.makeDecoder().decode(T.self, from: payload)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(entity)
    }

    /// Seconds re-read behind the cursor, so a write committed with an earlier server
    /// timestamp than an already-pulled row is still picked up. Re-applied rows are idempotent.
    static let pullOverlap: TimeInterval = 5

    static let syncedTables: [String] = [
        Pet.tableName, Veterinarian.tableName, Appointment.tableName,
        ClinicalEntry.tableName, PetEvent.tableName, TaskSection.tableName,
        HouseholdTask.tableName, StockProduct.tableName, Meal.tableName,
        MealProduct.tableName, WeightEntry.tableName, MenuEntry.tableName,
        BudgetMember.tableName, BudgetCategory.tableName, BudgetIncome.tableName,
        RecurringExpense.tableName, BudgetExpense.tableName
    ]

    private var pulledTables: Set<String> = []

    func pull(table: String) async throws {
        let cursor = try await local.cursor(for: table)
        let since = cursor?.addingTimeInterval(-Self.pullOverlap)
        let blobs = try await gateway.pull(table: table, since: since)
        if !blobs.isEmpty {
            let maxUpdated = try await reconcile(table: table, blobs: blobs)
            if let maxUpdated, maxUpdated > cursor ?? .distantPast {
                try await local.setCursor(maxUpdated, for: table)
            }
        }
        pulledTables.insert(table)
    }

    /// Whether a pull of `table` has completed successfully since launch. Gates one-time
    /// local seeding so a fresh install never seeds over rows that exist remotely.
    func hasPulled(_ table: String) -> Bool {
        pulledTables.contains(table)
    }

    private func reconcile(table: String, blobs: [Data]) async throws -> Date? {
        switch table {
        case "pets":             return try await reconcileTyped(Pet.self, blobs)
        case "veterinarian":     return try await reconcileTyped(Veterinarian.self, blobs)
        case "appointments":     return try await reconcileTyped(Appointment.self, blobs)
        case "clinical_entries": return try await reconcileTyped(ClinicalEntry.self, blobs)
        case "pet_events":       return try await reconcileTyped(PetEvent.self, blobs)
        case "task_sections":    return try await reconcileTyped(TaskSection.self, blobs)
        case "household_tasks":  return try await reconcileTyped(HouseholdTask.self, blobs)
        case "stock_products":   return try await reconcileTyped(StockProduct.self, blobs)
        case "meals":            return try await reconcileTyped(Meal.self, blobs)
        case "meal_products":    return try await reconcileTyped(MealProduct.self, blobs)
        case "weight_entries":   return try await reconcileTyped(WeightEntry.self, blobs)
        case "menu_entries":     return try await reconcileTyped(MenuEntry.self, blobs)
        case "budget_members":    return try await reconcileTyped(BudgetMember.self, blobs)
        case "budget_categories": return try await reconcileTyped(BudgetCategory.self, blobs)
        case "budget_incomes":    return try await reconcileTyped(BudgetIncome.self, blobs)
        case "budget_recurring":  return try await reconcileTyped(RecurringExpense.self, blobs)
        case "budget_expenses":   return try await reconcileTyped(BudgetExpense.self, blobs)
        default:
            assertionFailure("reconcile: unhandled table '\(table)'")
            return nil
        }
    }

    private func reconcileTyped<T: SyncableEntity>(_ type: T.Type, _ blobs: [Data]) async throws -> Date? {
        let decoder = SyncDateCoding.makeDecoder()
        var maxUpdated: Date?
        let localById = try await local.indexByID(T.self)
        var toUpsert: [T] = []
        for blob in blobs {
            let remote = try decoder.decode(T.self, from: blob)
            maxUpdated = maxUpdated.map { max($0, remote.updatedAt) } ?? remote.updatedAt
            if let localUpdated = localById[remote.id], localUpdated > remote.updatedAt { continue }
            toUpsert.append(remote)
        }
        if !toUpsert.isEmpty { try await local.upsert(toUpsert, enqueue: false) }
        return maxUpdated
    }
}
