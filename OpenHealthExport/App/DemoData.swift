import Foundation

/// Sample state for screenshots (`-demo` launch argument). Never saved, never synced.
enum DemoData {
    struct Seed {
        var settings: AppSettings
        var destinations: [Destination]
        var log: [SyncLogEntry]
        var status: [UUID: DestinationStatus]
    }

    static func make(now: Date = Date()) -> Seed {
        var settings = AppSettings()
        settings.onboarded = true
        let since = Destination.defaultSince(now)
        var office = Destination.agentOffice(available: settings.types)
        office.url = "https://office.example.com/api/health/ingest"
        var hook = Destination(name: "Home server", kind: .webhook, types: Set(HealthType.allCases), since: since,
                               url: "https://nas.local:8443/health", batchSize: 500)
        hook.headers = [HTTPHeader(name: "Authorization", value: "Bearer ••••")]
        var files = Destination.files(types: [.workouts, .sleep, .bodyMass])
        files.name = "iCloud Drive"
        files.format = .csv
        files.folderName = "Health Exports"

        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        let log: [SyncLogEntry] = [
            .init(date: ago(2), destinationID: office.id, destinationName: office.name, success: true, trigger: .healthKit,
                  message: "Sent 1 workout, 412 active energy, 38 exercise minutes", records: 451),
            .init(date: ago(2), destinationID: hook.id, destinationName: hook.name, success: true, trigger: .healthKit,
                  message: "Sent 1 workout, 214 heart rate, 412 active energy", records: 627),
            .init(date: ago(3), destinationID: files.id, destinationName: files.name, success: true, trigger: .healthKit,
                  message: "Sent 1 workout", records: 1),
            .init(date: ago(68), destinationID: hook.id, destinationName: hook.name, success: false, trigger: .backgroundRefresh,
                  message: "The request timed out. Will retry on the next sync.", records: 0),
            .init(date: ago(410), destinationID: office.id, destinationName: office.name, success: true, trigger: .appOpened,
                  message: "Sent 1,204 steps, 1 resting heart rate", records: 1205),
            .init(date: ago(415), destinationID: files.id, destinationName: files.name, success: true, trigger: .appOpened,
                  message: "Sent 9 sleep, 1 body weight", records: 10),
        ]
        var status: [UUID: DestinationStatus] = [:]
        status[office.id] = DestinationStatus(lastSuccess: ago(2), lastMessage: log[0].message)
        status[hook.id] = DestinationStatus(lastSuccess: ago(2), lastFailure: ago(68), lastError: log[3].message, lastMessage: log[1].message)
        status[files.id] = DestinationStatus(lastSuccess: ago(3), lastMessage: log[2].message)
        return Seed(settings: settings, destinations: [office, hook, files], log: log, status: status)
    }
}
