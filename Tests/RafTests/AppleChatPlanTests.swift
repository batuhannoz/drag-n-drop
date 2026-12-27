import Testing

@testable import Raf

struct AppleChatPlanTests {
    private let all = Set(ChatFolderTools.allToolNames)

    @Test("Plain chat gets no tools, requests get only the related ones")
    func toolSelection() {
        #expect(AppleChatPlan.tools(for: "test", hasFolders: false, enabled: all).isEmpty)
        #expect(
            AppleChatPlan.tools(for: "2 dakika sonra hatırlat", hasFolders: false, enabled: all)
                .contains("create_reminder"))
        #expect(AppleChatPlan.tools(for: "pilim yüzde kaç?", hasFolders: false, enabled: all) == ["battery_info"])
        let desktop = AppleChatPlan.tools(for: "masaustumdeki dosyalara bak", hasFolders: false, enabled: all)
        #expect(desktop.contains("list_directory"))
        #expect(desktop.count <= AppleChatPlan.maximumTools)
        #expect(AppleChatPlan.tools(for: "battery?", hasFolders: false, enabled: []).isEmpty)
    }

    @Test("History is trimmed from the oldest end")
    func history() {
        let earlier = [(isUser: true, text: "old " + String(repeating: "x", count: 500)), (isUser: false, text: "recent")]
        let prompt = AppleChatPlan.prompt(earlier: earlier, message: "now", historyLimit: 100)
        #expect(prompt.contains("recent") && !prompt.contains("old"))
        #expect(AppleChatPlan.prompt(earlier: [], message: "now", historyLimit: 100) == "now")
    }
}
