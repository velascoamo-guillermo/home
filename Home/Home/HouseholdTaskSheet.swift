import SwiftUI

struct HouseholdTaskSheet: View {
    @Environment(SupabaseStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let existing: HouseholdTask?

    @State private var title = ""
    @State private var section: TaskSection.Predefined = .general
    @State private var sectionId: UUID? = nil
    @State private var intervalValue = 1
    @State private var intervalUnit  = IntervalUnit.months
    @State private var nextDueDate = HouseholdTask.defaultDueDate(
        intervalDays: IntervalUnit.months.toDays(1))
    @State private var dateTouched = false
    @State private var notes = ""
    @State private var productId: UUID? = nil
    @State private var showSectionPicker = false
    @State private var remindMe = false

    private var isEditing: Bool { existing != nil }
    private var reminders: NotificationPreferences? { store.notificationPreferences }

    init(existing: HouseholdTask? = nil) {
        self.existing = existing
        if let t = existing {
            _title         = State(initialValue: t.title)
            _section       = State(initialValue: t.section)
            _sectionId     = State(initialValue: t.sectionId)
            _nextDueDate   = State(initialValue: t.nextDueDate)
            _notes         = State(initialValue: t.notes)
            let (val, unit) = IntervalUnit.decompose(days: t.intervalDays)
            _intervalValue = State(initialValue: val)
            _intervalUnit  = State(initialValue: unit)
            _productId     = State(initialValue: t.productId)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Task") {
                    TextField("Name", text: $title)

                    Button {
                        showSectionPicker = true
                    } label: {
                        HStack {
                            Text("Section")
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(sectionLabel)
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Schedule") {
                    DatePicker("Due date", selection: $nextDueDate, displayedComponents: .date)
                    HStack {
                        Text("Repeat every")
                        Spacer()
                        Stepper("\(intervalValue)", value: $intervalValue, in: 1...99)
                    }
                    ChipGroup(
                        items: IntervalUnit.allCases,
                        selection: $intervalUnit,
                        fill: Palette.tasks,
                        title: \.label
                    )
                }

                if reminders?.remindersEnabled == true {
                    Section {
                        Toggle(isOn: $remindMe) {
                            Label { Text("Remind me", tableName: "Notifications") } icon: { Image(systemName: "bell") }
                        }
                    } footer: {
                        Text("Notifies this device on the due date at the daily summary time.", tableName: "Notifications")
                    }
                }

                Section("Linked product") {
                    Picker("Product", selection: $productId) {
                        Text("None").tag(UUID?.none)
                        ForEach(store.stockProducts) { product in
                            Text(product.name).tag(UUID?.some(product.id))
                        }
                    }
                }

                Section("Notes") {
                    TextField("Optional", text: $notes, axis: .vertical)
                        .lineLimit(3, reservesSpace: true)
                }
            }
            .scrollContentBackground(.hidden)
            .gradientCanvas()
            .inspectorAwareNavigationTitle(isEditing ? "Edit Task" : "New Task")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .sheet(isPresented: $showSectionPicker) {
                TaskSectionPicker(selectedSection: $section, selectedSectionId: $sectionId)
            }
            .onAppear {
                if let existing { remindMe = reminders?.isTaskReminderOn(existing.id) ?? false }
            }
            .onChange(of: intervalValue) { syncDerivedDueDate() }
            .onChange(of: intervalUnit) { syncDerivedDueDate() }
            .onChange(of: nextDueDate) { _, newValue in
                if !Calendar.current.isDate(newValue, inSameDayAs: derivedDueDate) {
                    dateTouched = true
                }
            }
        }
        .platformSheet()
    }

    private var sectionLabel: String {
        if let id = sectionId,
           let custom = store.customSections.first(where: { $0.id == id }) {
            return custom.name
        }
        return section.name
    }

    private var derivedDueDate: Date {
        HouseholdTask.defaultDueDate(intervalDays: intervalUnit.toDays(intervalValue))
    }

    private func syncDerivedDueDate() {
        guard !isEditing, !dateTouched else { return }
        nextDueDate = derivedDueDate
    }

    private func save() {
        var task = existing ?? HouseholdTask(title: "", intervalDays: 1, nextDueDate: nextDueDate)
        task.title        = title.trimmingCharacters(in: .whitespaces)
        task.section      = section
        task.sectionId    = sectionId
        task.intervalDays = intervalUnit.toDays(intervalValue)
        task.nextDueDate  = nextDueDate
        task.notes        = notes.trimmingCharacters(in: .whitespaces)
        task.productId    = productId

        Task {
            if isEditing {
                try? await store.updateTask(task)
            } else {
                try? await store.addTask(task)
            }
            if let reminders, reminders.isTaskReminderOn(task.id) != remindMe {
                await reminders.setTaskReminder(task.id, on: remindMe)
            }
            dismiss()
        }
    }
}

// MARK: - IntervalUnit

private enum IntervalUnit: String, CaseIterable, Identifiable {
    case days, weeks, months

    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    func toDays(_ value: Int) -> Int {
        switch self {
        case .days:   return value
        case .weeks:  return value * 7
        case .months: return value * 30
        }
    }

    static func decompose(days: Int) -> (Int, IntervalUnit) {
        if days % 30 == 0 { return (days / 30, .months) }
        if days % 7  == 0 { return (days / 7,  .weeks)  }
        return (days, .days)
    }
}
