import BikeComponentsCore
import BikeComponentsTestSupport
@testable import BikeComponentsUI
import Foundation
import Testing

/// Holds the sheet's model for a fake's hook, built before the model is.
private final class ConnectModelBox {
    var model: ConnectStravaModel?
}

/// Fakes for a device that isn't connected yet, whose connect fails with `failure` if given.
private func notConnected(connectFailure failure: SourceError? = nil) -> Fakes {
    var fakes = Fakes()
    fakes.connection = FakeSourceConnection(
        status: .notConnected,
        failures: failure.map { [.connect: $0] } ?? [:],
    )
    return fakes
}

struct `Connect Strava model` {
    private let fakes = notConnected()

    private func makeModel(_ fakes: Fakes) -> ConnectStravaModel {
        ConnectStravaModel(connection: fakes.connection, syncModel: fakes.model())
    }

    @Test func `asking for the sign-in shows the sheet connecting`() async {
        let model = makeModel(fakes)

        let request = await model.authorizationRequest()

        #expect(request == FakeSourceConnection.request)
        #expect(model.isConnecting)
        #expect(model.failure == nil)
    }

    @Test func `a callback connects, the sheet closes, and a sync follows`() async {
        var fakes = fakes
        // A recent sync, so becoming active alone wouldn't sync.
        fakes.cache = cache(lastSynced: hour)
        let syncModel = fakes.model()
        let model = ConnectStravaModel(connection: fakes.connection, syncModel: syncModel)
        let request = await model.authorizationRequest()

        let closes = await model.connect(.callback(callback), request: request)
        // Returns once the sync the connect asked for has run, so nothing outlives the test.
        await syncModel.appBecameActive()

        #expect(closes)
        #expect(fakes.connection.calls == [.connect])
        #expect(await fakes.connection.status() == .connected)
        #expect(model.failure == nil)
        #expect(!model.isConnecting)
        #expect(fakes.bikes.callCount == 1)
    }

    @Test func `a cancelled sign-in stays open with no failure`() async {
        let model = makeModel(fakes)
        let request = await model.authorizationRequest()

        let closes = await model.connect(.cancelled, request: request)

        #expect(!closes)
        #expect(fakes.connection.calls.isEmpty)
        #expect(model.failure == nil)
        #expect(!model.isConnecting)
    }

    @Test func `a failed sign-in shows its detail`() async {
        let model = makeModel(fakes)
        let request = await model.authorizationRequest()

        let closes = await model.connect(.failed(detail: "invented (1)"), request: request)

        #expect(!closes)
        #expect(fakes.connection.calls.isEmpty)
        #expect(model.failure == .signInFailed(detail: "invented (1)"))
        #expect(!model.isConnecting)
    }

    @Test(arguments: [
        SourceError.invalidCallback, .missingScopes, .offline, .unavailable(detail: "invented"),
        .authorizationRejected,
    ])
    func `a refused connect shows why`(error: SourceError) async {
        let fakes = notConnected(connectFailure: error)
        let model = makeModel(fakes)
        let request = await model.authorizationRequest()

        let closes = await model.connect(.callback(callback), request: request)

        #expect(!closes)
        #expect(model.failure == .source(error))
        #expect(!model.isConnecting)
    }

    @Test func `a cancelled connect stays open with no failure`() async {
        let fakes = notConnected(connectFailure: .cancelled)
        let model = makeModel(fakes)
        let request = await model.authorizationRequest()

        let closes = await model.connect(.callback(callback), request: request)

        #expect(!closes)
        #expect(model.failure == nil)
        #expect(!model.isConnecting)
    }

    @Test func `a connect during a disconnect says the disconnect is running`() async {
        // Connected, so the disconnect has tokens to revoke.
        let fakes = Fakes()
        let syncModel = fakes.model()
        let model = ConnectStravaModel(connection: fakes.connection, syncModel: syncModel)
        let request = await model.authorizationRequest()
        let box = ConnectModelBox()
        box.model = model
        let closed = Closed()
        fakes.connection.whileRevoking {
            guard let model = await box.model else { return }
            await closed.note(model.connect(.callback(callback), request: request))
        }

        _ = await syncModel.disconnect()

        #expect(closed.values == [false])
        #expect(model.failure == .disconnecting)
        #expect(fakes.connection.calls == [.revoke, .deleteTokens])
    }

    @Test func `asking for the sign-in again clears the last failure`() async {
        let fakes = notConnected(connectFailure: .missingScopes)
        let model = makeModel(fakes)
        _ = await model.connect(.callback(callback), request: model.authorizationRequest())

        _ = await model.authorizationRequest()

        #expect(model.failure == nil)
    }

    @Test func `dismissing the failure clears it`() async {
        let model = makeModel(fakes)
        _ = await model.connect(.failed(detail: "invented (1)"), request: model.authorizationRequest())

        model.dismissFailure()

        #expect(model.failure == nil)
    }
}

/// What each `connect` returned, from a fake's hook.
private final class Closed {
    private(set) var values: [Bool] = []

    func note(_ value: Bool) {
        values.append(value)
    }
}
