import SwiftUI
import UIKit

/// The iOS system dictionary (the same one used by "Look Up").
enum SystemDictionary {
    static func hasDefinition(_ term: String) -> Bool {
        UIReferenceLibraryViewController.dictionaryHasDefinition(forTerm: term)
    }
}

/// Presents UIReferenceLibraryViewController. When no dictionary covers the term it offers
/// "Manage", where the learner can download a Vietnamese–English dictionary.
struct ReferenceLibraryView: UIViewControllerRepresentable {
    var term: String

    func makeUIViewController(context: Context) -> UIReferenceLibraryViewController {
        UIReferenceLibraryViewController(term: term)
    }

    func updateUIViewController(_ controller: UIReferenceLibraryViewController, context: Context) {}
}
