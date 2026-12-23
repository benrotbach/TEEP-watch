import AppIntents

/// The orange action button of the Ultra: starts the workout, and then one press is one step forward.
enum WorkoutKind: String, AppEnum {
    case strength
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "סוג אימון"
    static let caseDisplayRepresentations: [WorkoutKind: DisplayRepresentation] = [.strength: "אימון כוח"]
}

struct StartTeepWorkout: StartWorkoutIntent {
    static let title: LocalizedStringResource = "האימון של היום"
    static let openAppWhenRun = true
    static var suggestedWorkouts: [StartTeepWorkout] { [StartTeepWorkout(kind: .strength)] }

    @Parameter(title: "סוג אימון") var workoutStyle: WorkoutKind

    init() { workoutStyle = .strength }
    init(kind: WorkoutKind) { workoutStyle = kind }

    var displayRepresentation: DisplayRepresentation { "האימון של היום" }

    @MainActor
    func perform() async throws -> some IntentResult {
        Store.shared.forward()
        return .result(actionButtonIntent: NextStep())
    }
}

struct NextStep: AppIntent {
    static let title: LocalizedStringResource = "הצעד הבא באימון"
    static let isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        Store.shared.forward()
        return .result(actionButtonIntent: NextStep())
    }
}
