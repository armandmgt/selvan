import CoreData
import Foundation

/// The Core Data stack for in-progress recordings.
///
/// Thin wrapper over an `NSPersistentContainer` loaded from the bundled
/// `Recording.momd`. Everything runs on the `viewContext` (main queue): at the
/// recording's ~1 Hz cadence the writes are trivial, and a single context keeps
/// the live stats and the store trivially consistent.
///
/// Durability — surviving a force-quit — comes from saving after
/// every appended point — each `save()` flushes the SQLite WAL, so a kill loses
/// at most the in-flight fix.
final class RecordingStore {
    let container: NSPersistentContainer

    var viewContext: NSManagedObjectContext { container.viewContext }

    /// `inMemory` swaps SQLite for an ephemeral store, so tests exercise the real
    /// bundled model without touching (or inheriting) the app's recordings.
    /// Loaded once per process: with several model instances alive (the app's
    /// store plus in-memory test stores), Core Data can't resolve which entity
    /// `RecordingSession(context:)` means and inserts nil.
    private static let model: NSManagedObjectModel = {
        guard let modelURL = Bundle(for: RecordingStore.self).url(forResource: "Recording", withExtension: "momd"),
              let model = NSManagedObjectModel(contentsOf: modelURL) else {
            fatalError("[RecordingStore] Recording.momd not found in bundle")
        }
        return model
    }()

    init(inMemory: Bool = false) {
        container = NSPersistentContainer(name: "Recording", managedObjectModel: Self.model)
        if inMemory {
            container.persistentStoreDescriptions = [NSPersistentStoreDescription(url: URL(fileURLWithPath: "/dev/null"))]
        }
        container.loadPersistentStores { _, error in
            if let error {
                // A corrupt/incompatible store is unrecoverable here; fail loudly
                // in development rather than silently dropping recordings.
                fatalError("[RecordingStore] failed to load store: \(error)")
            }
        }
        container.viewContext.automaticallyMergesChangesFromParent = true
    }

    /// Resolves the entity through this store's model, not `T(context:)`'s
    /// class lookup, which is ambiguous while another model instance of the same
    /// classes is loaded (the migration test loads the old and new versions).
    private func insert<T: NSManagedObject>(_ type: T.Type) -> T {
        let name = String(describing: type)
        guard let entity = container.managedObjectModel.entitiesByName[name] else {
            fatalError("[RecordingStore] no \(name) entity in the model")
        }
        return T(entity: entity, insertInto: viewContext)
    }

    // MARK: - Sessions

    /// Start a fresh active session (`.recording`, lap 1).
    @discardableResult
    func createSession(startedAt: Date = Date(), sport: Sport? = nil) -> RecordingSession {
        let session = insert(RecordingSession.self)
        session.id = UUID()
        session.startedAt = startedAt
        session.recordingState = .recording
        session.lapCount = 1
        session.sport = sport?.rawValue
        save()
        return session
    }

    /// Arrêter: store the totals the handoff carries, so the review can be
    /// rebuilt from the store after the app is gone.
    func finish(_ session: RecordingSession, stats: RecordingStats, at stoppedAt: Date = Date()) {
        session.elapsed = stats.elapsed
        session.distance = stats.distance
        session.movingTime = stats.movingTime
        session.averageSpeed = stats.averageSpeed
        session.stoppedAt = stoppedAt
        session.recordingState = .stopped
        save()
    }

    /// Stopped sessions still on the device, newest first. A session is only
    /// deleted once the review commits or the rider discards it, so these are
    /// the recordings that never reached the server. One with no points has
    /// nothing to send, so it isn't one.
    func stoppedSessions() -> [RecordingSession] {
        let request = Self.stoppedSessionsRequest()
        request.sortDescriptors = [NSSortDescriptor(key: "startedAt", ascending: false)]
        return (try? viewContext.fetch(request)) ?? []
    }

    func stoppedSessionCount() -> Int {
        (try? viewContext.count(for: Self.stoppedSessionsRequest())) ?? 0
    }

    static func stoppedSessionsRequest() -> NSFetchRequest<RecordingSession> {
        let request = NSFetchRequest<RecordingSession>(entityName: "RecordingSession")
        request.predicate = NSPredicate(format: "state == %d AND points.@count > 0", RecordingState.stopped.rawValue)
        return request
    }

    /// The single non-`.stopped` session, if one exists (e.g. orphaned by a kill).
    func activeSession() -> RecordingSession? {
        let request = NSFetchRequest<RecordingSession>(entityName: "RecordingSession")
        request.predicate = NSPredicate(format: "state != %d", RecordingState.stopped.rawValue)
        request.fetchLimit = 1
        return (try? viewContext.fetch(request))?.first
    }

    // MARK: - Points

    /// Append one fix to a session. Heart rate is set only when the strap had a
    /// fresh reading; cadence and power stay absent.
    @discardableResult
    func appendPoint(
        to session: RecordingSession,
        timestamp: Date,
        latitude: Double,
        longitude: Double,
        elevation: Double?,
        speed: Double,
        horizontalAccuracy: Double,
        lap: Int16,
        heartRate: Int? = nil
    ) -> RecordingPoint {
        let point = insert(RecordingPoint.self)
        point.timestamp = timestamp
        point.latitude = latitude
        point.longitude = longitude
        if let elevation {
            point.elevation = elevation
            point.hasElevation = true
        }
        point.speed = speed
        point.horizontalAccuracy = horizontalAccuracy
        point.lap = lap
        if let heartRate {
            point.heartRate = Int16(clamping: heartRate)
            point.hasHeartRate = true
        }
        point.session = session
        save()
        return point
    }

    // MARK: - Laps

    /// Close a lap: snapshot the cumulative totals at the instant Tour was tapped
    /// `LapSplits` differences consecutive rows into splits.
    @discardableResult
    func appendLap(
        to session: RecordingSession,
        ordinal: Int16,
        endedAt: Date,
        cumulativeDistance: Double,
        cumulativeElapsed: TimeInterval
    ) -> RecordingLap {
        let lap = insert(RecordingLap.self)
        lap.ordinal = ordinal
        lap.endedAt = endedAt
        lap.cumulativeDistance = cumulativeDistance
        lap.cumulativeElapsed = cumulativeElapsed
        lap.session = session
        save()
        return lap
    }

    /// Delete a finalized session (its points cascade away) — used to clear the
    /// local recording after a successful upload.
    func delete(_ session: RecordingSession) {
        viewContext.delete(session)
        save()
    }

    // MARK: - Persistence

    func save() {
        guard viewContext.hasChanges else { return }
        do {
            try viewContext.save()
        } catch {
            NSLog("[RecordingStore] save failed: \(error.localizedDescription)")
        }
    }
}
