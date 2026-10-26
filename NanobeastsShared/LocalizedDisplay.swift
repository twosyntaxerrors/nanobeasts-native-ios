import Foundation

extension String {
    /// Text that is saved or exchanged in English (workout names, enum labels,
    /// onboarding answers) stays English in storage and is translated through
    /// the string catalog only when it is shown.
    var localizedForDisplay: String {
        Bundle.main.localizedString(forKey: self, value: self, table: nil)
    }
}
