import Foundation
@testable import ThematicAnalysis

enum TestProjectFactory {
    static func makeProject() -> AnalysisProject {
        let deneyimler = ThemeNode(name: "Experiences", parentID: nil, colorIndex: 0)
        let etkilesim = ThemeNode(name: "Learning through AI interaction", parentID: deneyimler.id, colorIndex: 0)
        let duygusal = ThemeNode(name: "Emotional responses", parentID: etkilesim.id, colorIndex: 0)
        let stratejiler = ThemeNode(name: "Interaction strategies", parentID: deneyimler.id, colorIndex: 0)
        let normlar = ThemeNode(name: "Social attributions and norms", parentID: nil, colorIndex: 1)
        let tutum = ThemeNode(name: "Attitudes and beliefs", parentID: nil, colorIndex: 2)
        let bilgi = ThemeNode(name: "Knowledge", parentID: nil, colorIndex: 3)
        let themes = [
            deneyimler, etkilesim, duygusal,
            ThemeNode(name: "Distrust", parentID: duygusal.id, colorIndex: 0),
            ThemeNode(name: "Admiration", parentID: duygusal.id, colorIndex: 0),
            ThemeNode(name: "Verification", parentID: stratejiler.id, colorIndex: 0),
            stratejiler, normlar,
            ThemeNode(name: "Privacy concern", parentID: normlar.id, colorIndex: 1),
            tutum, ThemeNode(name: "Expectations", parentID: tutum.id, colorIndex: 2),
            bilgi, ThemeNode(name: "Professional practices", parentID: bilgi.id, colorIndex: 3)
        ]
        let segments = [
            TranscriptSegment(order: 1, part: 1, speaker: "A", start: "00:00", end: "00:01", text: "Started."),
            TranscriptSegment(order: 2, part: 1, speaker: "B", start: "00:02", end: "00:02", text: "Hmm."),
            TranscriptSegment(order: 3, part: 1, speaker: "A", start: "00:03", end: "00:06", text: "Welcome back. Thank you very much for coming."),
            TranscriptSegment(order: 4, part: 1, speaker: "A", start: "00:06", end: "00:09", text: "A quick reminder."),
            TranscriptSegment(order: 5, part: 1, speaker: "A", start: "00:09", end: "00:13", text: "You may leave any question unanswered or skip it."),
            TranscriptSegment(order: 6, part: 1, speaker: "B", start: "00:17", end: "00:18", text: "Okay, thank you.")
        ]
        return AnalysisProject(name: "Untitled Project", interviews: [Interview(name: "Sample Interview", participant: "Participant 01", participantDetails: nil, segments: segments)], themes: themes)
    }
}
