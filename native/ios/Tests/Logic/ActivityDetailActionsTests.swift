import Foundation
import Testing

private func golden(_ name: String) throws -> Data {
    let url = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appending(path: "../../../../test/fixtures/api/\(name).json")
        .standardized
    return try Data(contentsOf: url)
}

private func detail(_ edit: (inout [String: Any]) -> Void = { _ in }) throws -> ActivityDetail {
    var json = try #require(try JSONSerialization.jsonObject(with: golden("activity_show")) as? [String: Any])
    edit(&json)
    return try ActivityDetail.decode(JSONSerialization.data(withJSONObject: json))
}

@Suite("Activity detail efforts and sharing decoding")
struct ActivityDetailEffortsDecodingTests {
    @Test("decodes best efforts, with their rank, Retiré state and range")
    func bestEfforts() throws {
        let efforts = try ActivityDetail.decode(golden("activity_show")).bestEfforts

        #expect(efforts.map(\.id) == [9201, 9203, 9202])
        #expect(efforts[0] == ActivityDetail.BestEffort(
            id: 9201, key: "10k", kind: "distance", meters: 10000, elapsedSeconds: 1500,
            averagePower: nil, rank: 1, removed: false, startS: 5, endS: 60
        ))
        #expect(efforts[1].removed)
        #expect(efforts[2].kind == "power")
        #expect(efforts[2].averagePower == 210)
        #expect(efforts[2].startS == nil)
    }

    @Test("decodes segment efforts")
    func segmentEfforts() throws {
        let efforts = try ActivityDetail.decode(golden("activity_show")).segmentEfforts

        #expect(efforts == [ActivityDetail.SegmentEffort(
            id: 9301, segmentId: 9101, name: "Montée test", elapsedSeconds: 90, rank: 1,
            isPrivate: false, startS: 10, endS: 50
        )])
    }

    @Test("decodes the visibility and the share URL")
    func sharing() throws {
        let activity = try ActivityDetail.decode(golden("activity_show"))

        #expect(activity.visibility == .shareable)
        #expect(activity.shareUrl?.hasPrefix("http://www.example.com/a/") == true)
    }

    @Test("decodes a best effort update")
    func bestEffortUpdate() throws {
        let removed = try BestEffortUpdate.decode(golden("best_effort_update_removed"))
        let restored = try BestEffortUpdate.decode(golden("best_effort_update_restored"))

        #expect(removed == BestEffortUpdate(id: 177863741, rank: 1, removed: true))
        #expect(restored.removed == false)
    }

    @Test("decodes an activity update's visibility and share URL")
    func activityUpdate() throws {
        let shareable = try ActivityUpdate.decode(golden("activity_update_visibility"))
        let hidden = try ActivityUpdate.decode(golden("activity_update_visibility_private"))

        #expect(shareable.visibility == .shareable)
        #expect(shareable.shareUrl != nil)
        #expect(hidden.visibility == .private)
        #expect(hidden.shareUrl == nil)
    }

    @Test("an error envelope yields its message")
    func envelope() throws {
        #expect(APIRequestError(status: 404, body: try golden("error_not_found")).message == "Cet élément est introuvable.")
        #expect(APIRequestError(status: 502, body: Data("<html>".utf8)).message == nil)
    }
}

@Suite("Activity detail efforts format")
struct ActivityDetailEffortsFormatTests {
    @Test("a distance effort reads its distance, time and speed, a power one its duration and watts")
    func bestEffortRows() throws {
        let efforts = try ActivityDetail.decode(golden("activity_show")).bestEfforts

        #expect(EffortFormat.label(efforts[0]) == "10 km")
        #expect(EffortFormat.value(efforts[0]) == "25:00")
        #expect(EffortFormat.rate(efforts[0], running: false) == "24,0 km/h")
        #expect(EffortFormat.rate(efforts[0], running: true) == "2:30 /km")
        #expect(EffortFormat.label(efforts[2]) == "Puissance 5 min")
        #expect(EffortFormat.value(efforts[2]) == "210 W")
        #expect(EffortFormat.rate(efforts[2], running: false) == nil)
    }

    @Test("ranks read PR, 2e and 3e")
    func ranks() {
        #expect(EffortFormat.rank(1) == "PR")
        #expect(EffortFormat.rank(2) == "2e")
        #expect(EffortFormat.rank(3) == "3e")
        #expect(EffortFormat.rank(nil) == nil)
    }

    @Test("times read m:ss, then h:mm:ss from an hour")
    func times() {
        #expect(EffortFormat.time(90) == "1:30")
        #expect(EffortFormat.time(3725.4) == "1:02:05")
    }

    @Test("an effort's elapsed seconds map to the stream indices they span")
    func streamRange() {
        let streams = ActivityStreams.fixture(speed: [1, 1, 1, 1, 1, 1])
        // elapsedS is 0...5

        #expect(EffortFormat.streamRange(startS: 1, endS: 3, in: streams) == 1...3)
        #expect(EffortFormat.streamRange(startS: nil, endS: 3, in: streams) == nil)
        #expect(EffortFormat.streamRange(startS: 9, endS: 12, in: streams) == nil)
        #expect(EffortFormat.streamRange(startS: 1, endS: 3, in: nil) == nil)
    }

    @Test("segments can be created from a cycling or running activity with GPS")
    func canCreateSegment() throws {
        #expect(EffortFormat.canCreateSegment(try detail()))
        #expect(!EffortFormat.canCreateSegment(try detail { $0["sport_category"] = "other" }))
        #expect(!EffortFormat.canCreateSegment(try detail { $0["track"] = NSNull() }))
    }

    @Test("visibilities read like the web picker")
    func visibilities() {
        #expect(ActivityVisibility.allCases.map(\.label) == ["Privée", "Partageable", "Publique"])
    }
}

@Suite("ActivityDetailModel actions")
@MainActor
struct ActivityDetailActionsTests {
    private let api = ActionsFakeAPI()
    private let router = ActionsFakeRouter()

    private func loaded(_ detail: ActivityDetail? = nil) async throws -> ActivityDetailModel {
        api.detail = .success(try detail ?? ActivityDetail.decode(golden("activity_show")))
        api.streams = .success(.fixture(speed: Array(repeating: 1, count: 100)))
        let model = ActivityDetailModel(activityID: 9001, api: api, router: router)
        model.appeared()
        await model.settle()
        api.calls = []
        return model
    }

    @Test("tapping an effort highlights its range on the map, tapping it again clears it")
    func effortHighlight() async throws {
        let model = try await loaded()
        let effort = try #require(model.detail?.bestEfforts.first)

        model.effortTapped(effort)
        #expect(model.highlightedRange == 5...60)
        #expect(model.isHighlighted(effort))

        model.effortTapped(effort)
        #expect(model.highlightedRange == nil)
    }

    @Test("a segment effort highlights its range too")
    func segmentHighlight() async throws {
        let model = try await loaded()
        model.effortTapped(try #require(model.detail?.segmentEfforts.first))
        #expect(model.highlightedRange == 10...50)
    }

    @Test("an effort without a range highlights nothing")
    func rangelessEffort() async throws {
        let model = try await loaded()
        model.effortTapped(try #require(model.detail?.bestEfforts.last))
        #expect(model.highlightedRange == nil)
    }

    @Test("Retirer asks first, then PATCHes removed and marks the row Retiré")
    func removeEffort() async throws {
        let model = try await loaded()
        api.effortUpdate = .success(BestEffortUpdate(id: 9201, rank: 1, removed: true))

        model.removalTapped(try #require(model.detail?.bestEfforts.first))
        #expect(model.pendingConfirmation == .removeEffort(9201))
        #expect(api.calls.isEmpty)

        model.confirm()
        await model.settle()

        #expect(api.calls == ["effort 9201 removed=true"])
        #expect(model.pendingConfirmation == nil)
        #expect(model.detail?.bestEfforts.first?.removed == true)
    }

    @Test("Rétablir asks first, then PATCHes removed: false")
    func restoreEffort() async throws {
        let model = try await loaded()
        api.effortUpdate = .success(BestEffortUpdate(id: 9203, rank: 2, removed: false))

        model.removalTapped(try #require(model.detail?.bestEfforts[1]))
        #expect(model.pendingConfirmation == .restoreEffort(9203))
        model.confirm()
        await model.settle()

        #expect(api.calls == ["effort 9203 removed=false"])
        #expect(model.detail?.bestEfforts[1].removed == false)
        #expect(model.detail?.bestEfforts[1].rank == 2)
    }

    @Test("cancelling the confirm calls nothing")
    func cancel() async throws {
        let model = try await loaded()
        model.removalTapped(try #require(model.detail?.bestEfforts.first))
        model.cancelConfirmation()
        model.confirm()
        await model.settle()

        #expect(model.pendingConfirmation == nil)
        #expect(api.calls.isEmpty)
    }

    @Test("a failed removal shows the envelope's message and leaves the row")
    func removeFails() async throws {
        let model = try await loaded()
        api.effortUpdate = .failure(APIRequestError(status: 404, message: "Cet élément est introuvable."))

        model.removalTapped(try #require(model.detail?.bestEfforts.first))
        model.confirm()
        await model.settle()

        #expect(model.actionError == "Cet élément est introuvable.")
        #expect(model.detail?.bestEfforts.first?.removed == false)

        model.dismissActionError()
        #expect(model.actionError == nil)
    }

    @Test("a failure without an envelope shows a generic message")
    func networkFailure() async throws {
        let model = try await loaded()
        api.visibilityUpdate = .failure(URLError(.notConnectedToInternet))

        model.visibilityPicked(.public)
        await model.settle()

        #expect(model.actionError == ActivityDetailModel.genericActionError)
    }

    @Test("picking a visibility PATCHes it and takes the new share URL")
    func visibility() async throws {
        let model = try await loaded()
        api.visibilityUpdate = .success(ActivityUpdate(visibility: .private, shareUrl: nil))
        #expect(model.shareURL != nil)

        model.visibilityPicked(.private)
        await model.settle()

        #expect(api.calls == ["visibility 9001 private"])
        #expect(model.detail?.visibility == .private)
        #expect(model.shareURL == nil)
    }

    @Test("picking the current visibility calls nothing")
    func sameVisibility() async throws {
        let model = try await loaded()
        model.visibilityPicked(.shareable)
        await model.settle()
        #expect(api.calls.isEmpty)
    }

    @Test("a failed visibility change shows the message and keeps the old one")
    func visibilityFails() async throws {
        let model = try await loaded()
        api.visibilityUpdate = .failure(APIRequestError(status: 422, message: "Les informations envoyées ne sont pas valides."))

        model.visibilityPicked(.public)
        await model.settle()

        #expect(model.actionError == "Les informations envoyées ne sont pas valides.")
        #expect(model.detail?.visibility == .shareable)
    }

    @Test("the share URL is offered only while the activity is shareable or public")
    func shareURL() async throws {
        #expect(try await loaded().shareURL?.absoluteString.hasPrefix("http://www.example.com/a/") == true)
        let hidden = try await loaded(try detail {
            $0["visibility"] = "private"
            $0["share_url"] = NSNull()
        })
        #expect(hidden.shareURL == nil)
    }

    @Test("Modifier opens the edit form, and its dismissal refetches the detail")
    func edit() async throws {
        let model = try await loaded()

        model.editTapped()
        #expect(router.routed == ["/activities/9001/edit"])

        api.detail = .success(try detail { $0["name"] = "Renommée" })
        model.modalDismissed()
        await model.settle()

        #expect(api.calls.sorted() == ["show 9001", "streams 9001"])
        #expect(model.detail?.name == "Renommée")
        #expect(model.phase == .content)
    }

    @Test("a modal dismissed without Modifier refetches nothing")
    func otherModal() async throws {
        let model = try await loaded()
        model.modalDismissed()
        await model.settle()
        #expect(api.calls.isEmpty)
    }

    @Test("a failed refetch keeps the content showing")
    func refetchFails() async throws {
        let model = try await loaded()
        model.editTapped()
        api.detail = .failure(URLError(.timedOut))
        model.modalDismissed()
        await model.settle()

        #expect(model.phase == .content)
        #expect(model.detail?.name == "Sortie 9001")
    }

    @Test("Supprimer asks first, then DELETEs and pops back to the list")
    func delete() async throws {
        let model = try await loaded()
        api.deletion = .success(())

        model.deleteTapped()
        #expect(model.pendingConfirmation == .delete)
        #expect(api.calls.isEmpty)

        model.confirm()
        await model.settle()

        #expect(api.calls == ["delete 9001"])
        #expect(router.pops == 1)
    }

    @Test("a failed delete shows the message and stays")
    func deleteFails() async throws {
        let model = try await loaded()
        api.deletion = .failure(APIRequestError(status: 404, message: "Cet élément est introuvable."))

        model.deleteTapped()
        model.confirm()
        await model.settle()

        #expect(model.actionError == "Cet élément est introuvable.")
        #expect(router.pops == 0)
    }

    @Test("Classement pushes the segment's leaderboard")
    func leaderboard() async throws {
        let model = try await loaded()
        model.leaderboardTapped(try #require(model.detail?.segmentEfforts.first))
        #expect(router.routed == ["/segments/9101"])
    }

    @Test("Créer un segment opens its form")
    func createSegment() async throws {
        let model = try await loaded()
        model.createSegmentTapped()
        #expect(router.routed == ["/activities/9001/segments/new"])
    }
}

// MARK: - Fakes

private final class ActionsFakeRouter: NativeRouter {
    var routed: [String] = []
    var pops = 0
    func route(_ path: String) { routed.append(path) }
    func pop() { pops += 1 }
}

@MainActor
private final class ActionsFakeAPI: ActivityDetailAPI, @unchecked Sendable {
    var detail: Result<ActivityDetail, Error> = .failure(URLError(.badURL))
    var streams: Result<ActivityStreams, Error> = .failure(URLError(.badURL))
    var effortUpdate: Result<BestEffortUpdate, Error> = .failure(URLError(.badURL))
    var visibilityUpdate: Result<ActivityUpdate, Error> = .failure(URLError(.badURL))
    var deletion: Result<Void, Error> = .failure(URLError(.badURL))
    var calls: [String] = []

    func activity(_ id: Int) async throws -> ActivityDetail {
        calls.append("show \(id)")
        return try detail.get()
    }

    func streams(_ id: Int) async throws -> ActivityStreams {
        calls.append("streams \(id)")
        return try streams.get()
    }

    func setBestEffortRemoved(_ id: Int, removed: Bool) async throws -> BestEffortUpdate {
        calls.append("effort \(id) removed=\(removed)")
        return try effortUpdate.get()
    }

    func updateVisibility(_ id: Int, to visibility: ActivityVisibility) async throws -> ActivityUpdate {
        calls.append("visibility \(id) \(visibility.rawValue)")
        return try visibilityUpdate.get()
    }

    func deleteActivity(_ id: Int) async throws {
        calls.append("delete \(id)")
        try deletion.get()
    }
}
