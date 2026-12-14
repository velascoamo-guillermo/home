// Home/Shared/Services/SupabaseStore.swift
import Foundation
import Observation
import Supabase

@Observable
final class SupabaseStore {
    let client: SupabaseClient
    nonisolated let localURLOverride: URL?
    nonisolated let syncEnabled: Bool
    nonisolated let gatewayOverride: (any RemoteGateway)?

    var pets: [Pet] = []
    var veterinarians: [Veterinarian] = []
    var appointments: [Appointment] = []
    var clinicalEntries: [ClinicalEntry] = []
    var events: [PetEvent] = []
    var files: [PetFile] = []
    var householdTasks: [HouseholdTask] = []
    var customSections: [TaskSection] = []
    var stockProducts: [StockProduct] = []
    var weightEntries: [WeightEntry] = []

    var shoppingList: [StockProduct] {
        stockProducts.filter(\.isOnShoppingList)
    }

    var meals: [Meal] = []
    var mealProducts: [MealProduct] = []
    var menuEntries: [MenuEntry] = []
    var budgetMembers: [BudgetMember] = []
    var budgetCategories: [BudgetCategory] = []
    var budgetIncomes: [BudgetIncome] = []
    var recurringExpenses: [RecurringExpense] = []
    var budgetExpenses: [BudgetExpense] = []
    var isLoading = false
    var loadError: String? = nil
    /// Transient, user-visible failure from a background action (e.g. a failed undo/redo).
    /// Unlike `loadError`, it does not block the UI — callers surface it as a dismissible alert.
    var actionError: String? = nil
    private(set) var lastSyncAt: Date?

    private var localURL: URL {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: "group.com.guillermovelasco.home")?
            .appendingPathComponent("home.sqlite")
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("home.sqlite")
    }
    var _local: LocalStore?
    var _sync: SyncEngine?
    var seedInFlight = false
    var seedCompleted = false
    private var reconnectTask: Task<Void, Never>?
    private var localOpen: Task<LocalStore, any Error>?
    private(set) var localOpenCount = 0
    private(set) var isHydrated = false
    var isObservingReconnect: Bool { reconnectTask != nil }
    let reachability = Reachability()
    /// Set on iOS only; nil means notifications are off (macOS, #178).
    var notificationScheduler: NotificationScheduler?
    var notificationPreferences: NotificationPreferences?

    init() {
        self.client = SupabaseClient(
            supabaseURL: SupabaseConfig.url,
            supabaseKey: SupabaseConfig.anonKey,
            options: .init(auth: .init(emitLocalSessionAsInitialSession: true))
        )
        self.localURLOverride = nil
        self.syncEnabled = true
        self.gatewayOverride = nil
    }

    /// For unit tests — accepts a pre-built client so tests can inject a
    /// non-connecting stub without triggering Keychain access.
    init(client: SupabaseClient, localURL: URL? = nil, syncEnabled: Bool = true,
         gateway: (any RemoteGateway)? = nil) {
        self.client = client
        self.localURLOverride = localURL
        self.syncEnabled = syncEnabled
        self.gatewayOverride = gateway
    }

    /// Released off the main actor. An isolated (`@MainActor`) deinit routes
    /// teardown through `swift_task_deinitOnExecutorImpl`, which crashes with a
    /// libmalloc double-free when stores are created and destroyed rapidly
    /// (unit tests). All stored properties release safely off-main, so opt out
    /// of the executor hop. In production the store lives for the app lifetime
    /// and never deinits.
    nonisolated deinit {}

    #if DEBUG
    /// Returns a store backed by a local-only, non-connecting Supabase client.
    /// Use in tests to avoid Keychain access and network calls.
    static func makeTest() -> SupabaseStore {
        SupabaseStore(client: SupabaseClient(
            supabaseURL: URL(string: "http://127.0.0.1")!,
            supabaseKey: "test",
            options: .init(auth: .init(autoRefreshToken: false, emitLocalSessionAsInitialSession: false))
        ))
    }
    #endif

    // MARK: - Bootstrap

    func loadAll() async {
        isLoading = true
        loadError = nil
        do {
            _ = try await openLocal()
            try await hydrate()
            isLoading = false
            if syncEnabled {
                if reconnectTask == nil { startReconnectObserver() }
                await syncAll()
                try? await hydrate()
                await seedBudgetIfNeeded()
                if loadError == nil { WidgetSnapshotWriter.write(from: self) }
            }
            await replanNotifications()
        } catch {
            loadError = error.localizedDescription
            isLoading = false
        }
    }

    /// Local-only hydrate for App Intents running in a fresh process: no network,
    /// no `isLoading`/`loadError`, no reconnect observer (a later `loadAll` starts it).
    func prepareForIntent() async throws {
        guard !isHydrated else { return }
        _ = try await openLocal()
        try await hydrate()
    }

    /// Concurrent callers await one task so only one `LocalStore` is created.
    /// A failed open clears itself so the next call retries.
    private func openLocal() async throws -> LocalStore {
        if let localOpen { return try await localOpen.value }
        if let _local { return _local }
        let task = Task { @MainActor [self] () throws -> LocalStore in
            do {
                let store = try await LocalStore(url: localURLOverride ?? localURL)
                if syncEnabled {
                    _sync = SyncEngine(local: store,
                                       gateway: gatewayOverride ?? SupabaseGateway(client: client))
                }
                _local = store
                localOpenCount += 1
                return store
            } catch {
                localOpen = nil
                throw error
            }
        }
        localOpen = task
        return try await task.value
    }

    func refreshFromLocal() async {
        guard !isLoading, _local != nil else { return }
        try? await hydrate()
        await syncAll()
        try? await hydrate()
        await seedBudgetIfNeeded()
        await replanNotifications()
    }

    func replanNotifications() async {
        await notificationScheduler?.replan(
            tasks: householdTasks, appointments: appointments,
            stockProducts: stockProducts, pets: pets,
            settings: notificationPreferences?.settings ?? NotificationSettings(),
            taskReminderIDs: notificationPreferences?.taskReminderIDs ?? [])
    }

    func pendingChangeCount() async -> Int {
        (try? await _local?.pendingOps().count) ?? 0
    }

    private func syncAll() async {
        guard let sync = _sync else { return }
        await sync.sync(tables: SyncEngine.syncedTables)
        lastSyncAt = await sync.lastFullSyncAt
    }

    func hydrate() async throws {
        guard let local = _local else { return }
        pets            = try await local.fetchAll(Pet.self)
        veterinarians   = try await local.fetchAll(Veterinarian.self)
        appointments    = try await local.fetchAll(Appointment.self)
        clinicalEntries = try await local.fetchAll(ClinicalEntry.self)
        events          = try await local.fetchAll(PetEvent.self)
        householdTasks  = try await local.fetchAll(HouseholdTask.self)
        notificationPreferences?.pruneTaskReminders(keeping: Set(householdTasks.lazy.filter { $0.deletedAt == nil }.map(\.id)))
        customSections  = try await local.fetchAll(TaskSection.self)
        stockProducts   = try await local.fetchAll(StockProduct.self)
        meals           = try await local.fetchAll(Meal.self)
        mealProducts    = try await local.fetchAll(MealProduct.self)
        weightEntries   = try await local.fetchAll(WeightEntry.self)
        menuEntries     = try await local.fetchAll(MenuEntry.self)
        budgetMembers     = try await local.fetchAll(BudgetMember.self)
            .sorted { ($0.sortOrder, $0.name) < ($1.sortOrder, $1.name) }
        budgetCategories  = try await local.fetchAll(BudgetCategory.self)
            .sorted { ($0.sortOrder, $0.name) < ($1.sortOrder, $1.name) }
        budgetIncomes     = try await local.fetchAll(BudgetIncome.self)
        recurringExpenses = try await local.fetchAll(RecurringExpense.self)
        budgetExpenses    = try await local.fetchAll(BudgetExpense.self)
        isHydrated = true
    }

    private func startReconnectObserver() {
        reconnectTask?.cancel()
        reconnectTask = Task { @MainActor [weak self] in
            guard let stream = self?.reachability.changes else { return }
            for await online in stream where online {
                guard let self else { return }
                await self.syncAll()
                try? await self.hydrate()
                await self.seedBudgetIfNeeded()
                await self.replanNotifications()
            }
        }
    }

    // MARK: - Pets

    func addPet(_ pet: Pet) async throws {
        var p = pet; p.updatedAt = .now
        try await _local?.upsert([p], enqueue: true)
        pets.append(p)
        await _sync?.sync(tables: [Pet.tableName])
    }

    func updatePet(_ pet: Pet) async throws {
        var p = pet; p.updatedAt = .now
        try await _local?.upsert([p], enqueue: true)
        if let i = pets.firstIndex(where: { $0.id == p.id }) { pets[i] = p }
        await _sync?.sync(tables: [Pet.tableName])
    }

    func updatePetPhoto(_ pet: Pet, imageData: Data) async throws {
        guard reachability.isOnline else { throw SyncError.requiresConnection }
        let storagePath = "\(pet.id)/photo.jpg"
        try await client.storage.from("pet-files").upload(
            storagePath,
            data: imageData,
            options: FileOptions(contentType: "image/jpeg", upsert: true)
        )
        let photoUrl = try client.storage.from("pet-files").getPublicURL(path: storagePath)
        var updated = pet
        updated.photoUrl = "\(photoUrl.absoluteString)?t=\(Int(Date().timeIntervalSince1970))"
        do {
            try await updatePet(updated)
        } catch {
            try? await client.storage.from("pet-files").remove(paths: [storagePath])
            throw error
        }
    }

    func deletePet(_ pet: Pet) async throws {
        let petFiles = files(for: pet.id)
        if !petFiles.isEmpty {
            guard reachability.isOnline else { throw SyncError.requiresConnection }
            let paths = petFiles.map(\.storagePath)
            try await client.storage.from("pet-files").remove(paths: paths)
        }
        for appt in appointments(for: pet.id) { try await _local?.softDelete(appt, enqueue: true) }
        for ce in clinicalEntries(for: pet.id) { try await _local?.softDelete(ce, enqueue: true) }
        for ev in events(for: pet.id) { try await _local?.softDelete(ev, enqueue: true) }
        for we in weightEntries(for: pet.id) { try await _local?.softDelete(we, enqueue: true) }
        try await _local?.softDelete(pet, enqueue: true)
        pets.removeAll { $0.id == pet.id }
        appointments.removeAll { $0.petId == pet.id }
        clinicalEntries.removeAll { $0.petId == pet.id }
        events.removeAll { $0.petId == pet.id }
        files.removeAll { $0.petId == pet.id }
        weightEntries.removeAll { $0.petId == pet.id }
        await _sync?.sync(tables: [Pet.tableName, Appointment.tableName, ClinicalEntry.tableName, PetEvent.tableName, WeightEntry.tableName])
    }

    // MARK: - Vet

    func addVet(_ vet: Veterinarian) async throws {
        var v = vet; v.updatedAt = .now
        try await _local?.upsert([v], enqueue: true)
        veterinarians.append(v)
        await _sync?.sync(tables: [Veterinarian.tableName])
    }

    func updateVet(_ vet: Veterinarian) async throws {
        var v = vet; v.updatedAt = .now
        try await _local?.upsert([v], enqueue: true)
        if let i = veterinarians.firstIndex(where: { $0.id == v.id }) { veterinarians[i] = v }
        await _sync?.sync(tables: [Veterinarian.tableName])
    }

    func deleteVet(_ vet: Veterinarian) async throws {
        try await _local?.softDelete(vet, enqueue: true)
        veterinarians.removeAll { $0.id == vet.id }
        await _sync?.sync(tables: [Veterinarian.tableName])
    }

    // MARK: - Appointments

    func addAppointment(_ appt: Appointment) async throws {
        var a = appt; a.updatedAt = .now
        try await _local?.upsert([a], enqueue: true)
        appointments.append(a)
        await _sync?.sync(tables: [Appointment.tableName])
    }

    func updateAppointmentStatus(_ appt: Appointment, status: AppointmentStatus) async throws {
        var a = appt; a.status = status; a.updatedAt = .now
        try await _local?.upsert([a], enqueue: true)
        if let i = appointments.firstIndex(where: { $0.id == a.id }) { appointments[i] = a }
        await _sync?.sync(tables: [Appointment.tableName])
    }

    func deleteAppointment(_ appt: Appointment) async throws {
        try await _local?.softDelete(appt, enqueue: true)
        appointments.removeAll { $0.id == appt.id }
        await _sync?.sync(tables: [Appointment.tableName])
    }

    // MARK: - Clinical Entries

    func addClinicalEntry(_ entry: ClinicalEntry) async throws {
        var e = entry; e.updatedAt = .now
        try await _local?.upsert([e], enqueue: true)
        clinicalEntries.append(e)
        await _sync?.sync(tables: [ClinicalEntry.tableName])
    }

    func deleteClinicalEntry(_ entry: ClinicalEntry) async throws {
        let linked = files(for: entry.petId, linkedToType: "clinicalEntry", linkedToId: entry.id)
        if !linked.isEmpty {
            guard reachability.isOnline else { throw SyncError.requiresConnection }
            try await client.storage.from("pet-files").remove(paths: linked.map(\.storagePath))
        }
        try await _local?.softDelete(entry, enqueue: true)
        clinicalEntries.removeAll { $0.id == entry.id }
        files.removeAll { $0.linkedToId == entry.id && $0.linkedToType == "clinicalEntry" }
        await _sync?.sync(tables: [ClinicalEntry.tableName])
    }

    // MARK: - Weight Entries

    func addWeightEntry(_ entry: WeightEntry) async throws {
        var e = entry; e.updatedAt = .now
        try await _local?.upsert([e], enqueue: true)
        weightEntries.append(e)
        await _sync?.sync(tables: [WeightEntry.tableName])
    }

    func deleteWeightEntry(_ entry: WeightEntry) async throws {
        try await _local?.softDelete(entry, enqueue: true)
        weightEntries.removeAll { $0.id == entry.id }
        await _sync?.sync(tables: [WeightEntry.tableName])
    }

    // MARK: - Events

    func addEvent(_ event: PetEvent) async throws {
        var e = event; e.updatedAt = .now
        try await _local?.upsert([e], enqueue: true)
        events.append(e)
        await _sync?.sync(tables: [PetEvent.tableName])
    }

    func deleteEvent(_ event: PetEvent) async throws {
        let linked = files(for: event.petId, linkedToType: "event", linkedToId: event.id)
        if !linked.isEmpty {
            guard reachability.isOnline else { throw SyncError.requiresConnection }
            try await client.storage.from("pet-files").remove(paths: linked.map(\.storagePath))
        }
        try await _local?.softDelete(event, enqueue: true)
        events.removeAll { $0.id == event.id }
        files.removeAll { $0.linkedToId == event.id && $0.linkedToType == "event" }
        await _sync?.sync(tables: [PetEvent.tableName])
    }

    // MARK: - Files (online-only)

    @discardableResult
    func uploadFile(data: Data, ext: String, petId: UUID,
                    linkedToType: String, linkedToId: UUID?) async throws -> PetFile {
        guard reachability.isOnline else { throw SyncError.requiresConnection }
        let fileId = UUID()
        let storagePath = "\(petId)/\(fileId).\(ext)"
        let sourceType: FileSourceType = ext == "pdf" ? .document : .photo

        try await client.storage.from("pet-files").upload(storagePath, data: data)

        let file = PetFile(
            id: fileId, petId: petId, storagePath: storagePath,
            sourceType: sourceType, linkedToType: linkedToType,
            linkedToId: linkedToId, createdAt: .now
        )
        try await client.from("pet_files").insert(file).execute()
        files.append(file)
        return file
    }

    func deleteFile(_ file: PetFile) async throws {
        guard reachability.isOnline else { throw SyncError.requiresConnection }
        try await client.storage.from("pet-files").remove(paths: [file.storagePath])
        try await client.from("pet_files").delete().eq("id", value: file.id).execute()
        files.removeAll { $0.id == file.id }
    }

    func updateFileLink(_ file: PetFile) async throws {
        guard reachability.isOnline else { throw SyncError.requiresConnection }
        try await client.from("pet_files")
            .update(["linked_to_type": file.linkedToType, "linked_to_id": file.linkedToId?.uuidString])
            .eq("id", value: file.id)
            .execute()
        if let i = files.firstIndex(where: { $0.id == file.id }) {
            files[i] = file
        }
    }

    func analyzeFile(file: PetFile, petName: String) async throws -> ExtractionResult {
        guard reachability.isOnline else { throw SyncError.requiresConnection }
        let ext = (file.storagePath as NSString).pathExtension.lowercased()
        let mediaType = ext == "pdf" ? "application/pdf" : "image/jpeg"

        nonisolated struct RequestBody: Encodable {
            let storagePath: String
            let mediaType: String
            let petName: String
        }

        nonisolated struct ResponseBody: Decodable {
            let success: Bool
            let visitDate: String?
            let diagnosis: String?
            let testResults: [String: String]?
            let medications: [String]?
            let recommendations: String?
            let error: String?
        }

        let body = RequestBody(storagePath: file.storagePath, mediaType: mediaType, petName: petName)

        do {
            let response: ResponseBody = try await client.functions
                .invoke("analyze-pet-file", options: FunctionInvokeOptions(body: body))

            guard response.success else {
                throw ExtractionError.invalidResponse(0)
            }

            let dateFormatter = DateFormatter()
            dateFormatter.locale = Locale(identifier: "en_US_POSIX")
            dateFormatter.timeZone = TimeZone(identifier: "UTC")
            dateFormatter.dateFormat = "yyyy-MM-dd"
            var visitDate: Date? = nil
            if let dateStr = response.visitDate { visitDate = dateFormatter.date(from: dateStr) }

            return ExtractionResult(
                visitDate: visitDate,
                diagnosis: response.diagnosis ?? "",
                testResults: response.testResults ?? [:],
                medications: response.medications ?? [],
                recommendations: response.recommendations ?? ""
            )
        } catch let fnError as FunctionsError {
            switch fnError {
            case .httpError(let code, _):
                throw ExtractionError.invalidResponse(code)
            case .relayError:
                throw ExtractionError.networkError(fnError)
            }
        } catch let extractionError as ExtractionError {
            throw extractionError
        } catch {
            throw ExtractionError.networkError(error)
        }
    }

    func fileUrl(for file: PetFile) -> URL {
        // storagePath is always a valid path we constructed — getPublicURL only throws on malformed input
        try! client.storage.from("pet-files").getPublicURL(path: file.storagePath)
    }

    // MARK: - In-memory filters

    var homeTimeline: [HomeItem] {
        let today = Calendar.current.startOfDay(for: .now)
        let appts = appointments
            .filter { $0.status == .upcoming }
            .compactMap { appt -> HomeItem? in
                guard let pet = pets.first(where: { $0.id == appt.petId }) else { return nil }
                return .appointment(appt, pet)
            }
        let tasks = householdTasks.map { HomeItem.task($0) }
        let petEvents = events
            .filter { $0.date >= today }
            .compactMap { event -> HomeItem? in
                guard let pet = pets.first(where: { $0.id == event.petId }) else { return nil }
                return .event(event, pet)
            }
        return (appts + tasks + petEvents).sorted { $0.dueDate < $1.dueDate }
    }

    func appointments(for petId: UUID) -> [Appointment] {
        appointments.filter { $0.petId == petId }
    }

    func clinicalEntries(for petId: UUID) -> [ClinicalEntry] {
        clinicalEntries.filter { $0.petId == petId }.sorted { $0.date > $1.date }
    }

    func weightEntries(for petId: UUID) -> [WeightEntry] {
        weightEntries.filter { $0.petId == petId }.sorted { $0.date > $1.date }
    }

    func events(for petId: UUID) -> [PetEvent] {
        events.filter { $0.petId == petId }.sorted { $0.date > $1.date }
    }

    func files(for petId: UUID, linkedToType: String? = nil, linkedToId: UUID? = nil) -> [PetFile] {
        files.filter { f in
            guard f.petId == petId else { return false }
            if let type = linkedToType, f.linkedToType != type { return false }
            if let id = linkedToId, f.linkedToId != id { return false }
            return true
        }
    }

    // MARK: - Custom Sections

    func addCustomSection(_ section: TaskSection) async throws {
        var s = section; s.updatedAt = .now
        try await _local?.upsert([s], enqueue: true)
        customSections.append(s)
        await _sync?.sync(tables: [TaskSection.tableName])
    }

    func deleteCustomSection(_ section: TaskSection) async throws {
        try await _local?.softDelete(section, enqueue: true)
        customSections.removeAll { $0.id == section.id }
        for i in householdTasks.indices where householdTasks[i].sectionId == section.id {
            householdTasks[i].sectionId = nil
        }
        await _sync?.sync(tables: [TaskSection.tableName])
    }

    // MARK: - Household Tasks

    func addTask(_ task: HouseholdTask) async throws {
        var t = task; t.updatedAt = .now
        try await _local?.upsert([t], enqueue: true)
        householdTasks.append(t)
        await _sync?.sync(tables: [HouseholdTask.tableName])
    }

    func updateTask(_ task: HouseholdTask) async throws {
        var t = task; t.updatedAt = .now
        try await _local?.upsert([t], enqueue: true)
        if let i = householdTasks.firstIndex(where: { $0.id == t.id }) { householdTasks[i] = t }
        await _sync?.sync(tables: [HouseholdTask.tableName])
    }

    func deleteTask(_ task: HouseholdTask) async throws {
        try await _local?.softDelete(task, enqueue: true)
        householdTasks.removeAll { $0.id == task.id }
        notificationPreferences?.pruneTaskReminders(keeping: Set(householdTasks.map(\.id)))
        await _sync?.sync(tables: [HouseholdTask.tableName])
        await replanNotifications()
    }

    // MARK: - Stock

    typealias CompletionResult = TaskCompletion.Result
    typealias CompletionPlan = TaskCompletion.Plan

    func completionPlan(for task: HouseholdTask) -> CompletionPlan {
        TaskCompletion.plan(for: task, stockProducts: stockProducts)
    }

    @discardableResult
    func completeTask(_ task: HouseholdTask) async throws -> CompletionResult {
        let plan = completionPlan(for: task)
        try await updateTask(plan.updatedTask)
        if let product = plan.updatedProduct {
            try await updateProduct(product)
        }
        return plan.result
    }

    func addProduct(_ product: StockProduct) async throws {
        var p = product; p.updatedAt = .now
        try await _local?.upsert([p], enqueue: true)
        stockProducts.append(p)
        await _sync?.sync(tables: [StockProduct.tableName])
    }

    func updateProduct(_ product: StockProduct) async throws {
        var p = product; p.updatedAt = .now
        try await _local?.upsert([p], enqueue: true)
        if let i = stockProducts.firstIndex(where: { $0.id == p.id }) { stockProducts[i] = p }
        await _sync?.sync(tables: [StockProduct.tableName])
    }

    func replenish(_ product: StockProduct) async throws {
        try await updateProduct(product.replenished())
    }

    /// Replenishes all products in one transaction, one in-memory mutation and one background sync,
    /// so list rows leave together. All-or-nothing: on throw nothing has changed.
    func replenish(_ products: [StockProduct]) async throws {
        guard !products.isEmpty else { return }
        let now = Date.now
        let updated = products.map { product -> StockProduct in
            var p = product.replenished(); p.updatedAt = now
            return p
        }
        try await _local?.upsert(updated, enqueue: true)
        let byId = Dictionary(updated.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        stockProducts = stockProducts.map { byId[$0.id] ?? $0 }
        // Success is the local commit; sync is not awaited so feedback never waits on the network.
        if let sync = _sync {
            Task { await sync.sync(tables: [StockProduct.tableName]) }
        }
    }

    func deleteProduct(_ product: StockProduct) async throws {
        try await _local?.softDelete(product, enqueue: true)
        stockProducts.removeAll { $0.id == product.id }
        for i in householdTasks.indices where householdTasks[i].productId == product.id {
            householdTasks[i].productId = nil
        }
        await _sync?.sync(tables: [StockProduct.tableName])
    }
}
