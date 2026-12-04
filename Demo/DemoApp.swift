import SkillSupplyChain
import SwiftUI

/// Launch with `-screen rules` to open the generated deny rules; anything else opens the audit.
@main
struct DemoApp: App {
    @State private var tab = UserDefaults.standard.string(forKey: "screen") == "rules" ? 1 : 0

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                NavigationStack { SkillAuditView() }
                    .tabItem { Label("Audit", systemImage: "checklist") }
                    .tag(0)
                NavigationStack { DenyRulesView() }
                    .tabItem { Label("Deny rules", systemImage: "nosign") }
                    .tag(1)
            }
        }
    }
}
