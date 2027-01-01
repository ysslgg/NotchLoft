import Foundation

/// Variables d'environnement des essais (page ouverte, faux quotas, dossier à part…). Absentes de la version distribuée :
/// elle n'en lit aucune. Un essai de la version optimisée les ajoute avec `-Xswiftc -DNOTCHLOFT_TEST_SWITCHES`.
enum TestSwitch {
    static func value(_ name: @autoclosure () -> String) -> String? {
        #if DEBUG || NOTCHLOFT_TEST_SWITCHES
        return ProcessInfo.processInfo.environment["NOTCHLOFT_" + name()]
        #else
        return nil
        #endif
    }
}
