#if os(macOS)
import Foundation

/// Edit-menu names for undoable deletions. The system localizes the "Undo"/"Redo" prefix, so
/// the action name must be localized too or the menu reads "Deshacer Delete Task".
enum UndoName: CaseIterable {
    case deleteTask, deleteProduct, deleteShoppingItem, deleteMeal, deleteExpense

    /// Catalog key (the English value) in `UndoNames.xcstrings`.
    var key: String {
        switch self {
        case .deleteTask: "Delete Task"
        case .deleteProduct: "Delete Product"
        case .deleteShoppingItem: "Delete Shopping Item"
        case .deleteMeal: "Delete Meal"
        case .deleteExpense: "Delete Expense"
        }
    }

    var title: String {
        switch self {
        case .deleteTask: String(localized: "Delete Task", table: "UndoNames")
        case .deleteProduct: String(localized: "Delete Product", table: "UndoNames")
        case .deleteShoppingItem: String(localized: "Delete Shopping Item", table: "UndoNames")
        case .deleteMeal: String(localized: "Delete Meal", table: "UndoNames")
        case .deleteExpense: String(localized: "Delete Expense", table: "UndoNames")
        }
    }
}
#endif
