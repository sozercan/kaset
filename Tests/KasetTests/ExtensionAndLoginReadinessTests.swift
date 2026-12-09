import Foundation
import Testing
@testable import Kaset

@Suite("Extension lifecycle & login cookie readiness")
@MainActor
struct ExtensionAndLoginReadinessTests {
    @Test("Restart helper arguments avoid shell interpolation for special paths")
    func restartHelperArgumentsAreSafe() {
        let specialURL = URL(fileURLWithPath: "/Applications/Kaset's \"Beta\" $(id)/Kaset.app")
        let args = ExtensionsSettingsView.restartHelperArguments(pid: 4242, bundleURL: specialURL)

        #expect(args.count == 5)
        #expect(args[0] == "-c")
        #expect(!args[1].contains(specialURL.path))
        #expect(args[1].contains("kill -0"))
        #expect(args[3] == "4242")
        #expect(args[4] == specialURL.path)
    }

    @Test("Login cookie readiness waits for spread-out delivery and respects attempt replacement")
    func loginCookieReadinessObserver() async throws {
        let webKitManager = MockWebKitManager()
        let authService = AuthService(webKitManager: webKitManager)
        authService.startLogin()
        let attemptID = try #require(authService.activeLoginAttemptID)
        let backup = await webKitManager.beginLoginCookieBackup()
        let transaction = try #require(backup)

        let observer = LoginCookieReadinessObserver(
            webKitManager: webKitManager,
            authService: authService
        )

        let firstCookie = try #require(HTTPCookie(properties: [
            .domain: ".youtube.com",
            .path: "/",
            .name: "SAPISID",
            .value: "test-cookie",
        ]))
        let secondCookie = try #require(HTTPCookie(properties: [
            .domain: ".youtube.com",
            .path: "/",
            .name: "SID",
            .value: "test-sid",
        ]))
        let thirdCookie = try #require(HTTPCookie(properties: [
            .domain: ".youtube.com",
            .path: "/",
            .name: "HSID",
            .value: "test-hsid",
        ]))

        webKitManager.getSAPISIDGate = { @MainActor in
            switch webKitManager.getSAPISIDCallCount {
            case 1:
                webKitManager.sapisidValue = "test-cookie"
                webKitManager.loginCookieSnapshotChanged = true
                webKitManager.allCookies = [firstCookie]
            case 2:
                webKitManager.allCookies = [firstCookie, secondCookie]
            case 3:
                webKitManager.allCookies = [firstCookie, secondCookie, thirdCookie]
            default:
                break
            }
        }

        let ready = await observer.waitUntilReady(
            expectedAttemptID: attemptID,
            transaction: transaction,
            timeout: .seconds(2),
            pollInterval: .milliseconds(5)
        )
        #expect(ready == true)
        #expect(webKitManager.getSAPISIDCallCount == 4)
        #expect(webKitManager.allCookies.count == 3)
        webKitManager.getSAPISIDGate = nil
    }

    enum ConfirmingReadOutcome: CaseIterable {
        case unchanged, replaced, cancelled
    }

    @Test("Login readiness rechecks the attempt after the confirming cookie read", arguments: ConfirmingReadOutcome.allCases)
    func confirmingCookieRead(outcome: ConfirmingReadOutcome) async throws {
        let manager = MockWebKitManager()
        let auth = AuthService(webKitManager: manager)
        auth.startLogin()
        let attemptID = try #require(auth.activeLoginAttemptID)
        let backup = await manager.beginLoginCookieBackup()
        let transaction = try #require(backup)
        manager.sapisidValue = "test-cookie"
        manager.allCookies = try ["SAPISID", "SID"].map { name in
            try #require(HTTPCookie(properties: [.domain: ".youtube.com", .path: "/", .name: name, .value: "test-cookie"]))
        }
        let entered = AsyncGate()
        let release = AsyncGate()
        var reads = 0
        manager.getAllCookiesGate = {
            reads += 1
            if reads == 2 {
                await entered.open()
                await release.wait()
            }
        }
        let observer = LoginCookieReadinessObserver(webKitManager: manager, authService: auth)
        let task = Task {
            await observer.waitUntilReady(
                expectedAttemptID: attemptID,
                transaction: transaction,
                timeout: .seconds(2),
                pollInterval: .milliseconds(5)
            )
        }
        await entered.wait()
        switch outcome {
        case .unchanged:
            break
        case .replaced:
            auth.cancelLoginIfNeeded(expectedAttemptID: attemptID)
            auth.startLogin()
            #expect(auth.activeLoginAttemptID != attemptID)
        case .cancelled:
            task.cancel()
        }
        await release.open()
        let ready = await task.value
        #expect(ready == (outcome == .unchanged))
    }

    @Test("Login cookie readiness handles gated attempt replacement, cancellation, and unchanged-baseline timeout")
    func loginCookieReadinessInterruptionAndTimeout() async throws {
        let webKitManager = MockWebKitManager()
        let authService = AuthService(webKitManager: webKitManager)
        authService.startLogin()
        let firstAttemptID = try #require(authService.activeLoginAttemptID)
        let backup = await webKitManager.beginLoginCookieBackup()
        let transaction = try #require(backup)
        let observer = LoginCookieReadinessObserver(
            webKitManager: webKitManager,
            authService: authService
        )
        let firstCookie = try #require(HTTPCookie(properties: [
            .domain: ".youtube.com",
            .path: "/",
            .name: "SAPISID",
            .value: "test-cookie",
        ]))
        let secondCookie = try #require(HTTPCookie(properties: [
            .domain: ".youtube.com",
            .path: "/",
            .name: "SID",
            .value: "test-sid",
        ]))
        webKitManager.sapisidValue = "test-cookie"
        webKitManager.loginCookieSnapshotChanged = true
        webKitManager.allCookies = [firstCookie, secondCookie]

        let enteredSecondRead = AsyncGate()
        let releaseSecondRead = AsyncGate()
        let baseCalls = webKitManager.getSAPISIDCallCount
        webKitManager.getSAPISIDGate = { @MainActor in
            if webKitManager.getSAPISIDCallCount == baseCalls + 2 {
                await enteredSecondRead.open()
                await releaseSecondRead.wait()
            }
        }
        let replacementTask = Task {
            await observer.waitUntilReady(
                expectedAttemptID: firstAttemptID,
                transaction: transaction,
                timeout: .seconds(2),
                pollInterval: .milliseconds(5)
            )
        }
        await enteredSecondRead.wait()
        authService.cancelLoginIfNeeded(expectedAttemptID: firstAttemptID)
        authService.startLogin()
        let secondAttemptID = try #require(authService.activeLoginAttemptID)
        await releaseSecondRead.open()
        let staleReady = await replacementTask.value
        webKitManager.getSAPISIDGate = nil
        #expect(staleReady == false)
        #expect(authService.activeLoginAttemptID == secondAttemptID)

        let cancelEntered = AsyncGate()
        let cancelRelease = AsyncGate()
        webKitManager.getSAPISIDGate = { @MainActor in
            await cancelEntered.open()
            await cancelRelease.wait()
        }
        let cancelledTask = Task {
            await observer.waitUntilReady(
                expectedAttemptID: secondAttemptID,
                transaction: transaction,
                timeout: .seconds(2),
                pollInterval: .milliseconds(5)
            )
        }
        await cancelEntered.wait()
        cancelledTask.cancel()
        await cancelRelease.open()
        let cancelledReady = await cancelledTask.value
        webKitManager.getSAPISIDGate = nil
        #expect(cancelledReady == false)
        #expect(authService.activeLoginAttemptID == secondAttemptID)

        webKitManager.loginCookieSnapshotChanged = false
        let timedOutReady = await observer.waitUntilReady(
            expectedAttemptID: secondAttemptID,
            transaction: transaction,
            timeout: .milliseconds(25),
            pollInterval: .milliseconds(5)
        )
        #expect(timedOutReady == false)
    }

    @Test("Playlist refinement batch removals handle duplicates, partial retries, library reload, and account cancellation")
    @available(macOS 26.0, *)
    func playlistRefinementBatchRemovals() async throws {
        let mockClient = MockYTMusicClient()
        let libraryViewModel = LibraryViewModel(client: mockClient)
        await libraryViewModel.load()
        let initialLibraryLoads = mockClient.getLibraryContentCallCount

        let playlist = Playlist(
            id: "VL-refine",
            title: "Refine Me",
            description: nil,
            thumbnailURL: nil,
            trackCount: 3,
            canDelete: true
        )
        let dup1 = Song(id: "s1", title: "Dup", artists: [], videoId: "vid-dup", playlistSetVideoId: "set-1")
        let dup2 = Song(id: "s2", title: "Dup", artists: [], videoId: "vid-dup", playlistSetVideoId: "set-2")
        let other = Song(id: "s3", title: "Other", artists: [], videoId: "vid-other", playlistSetVideoId: "set-3")
        mockClient.playlistDetails[playlist.id] = PlaylistDetail(
            playlist: playlist,
            tracks: [dup1, dup2, other],
            duration: nil
        )

        let viewModel = PlaylistDetailViewModel(playlist: playlist, client: mockClient)
        await viewModel.load()
        let initialDetail = try #require(viewModel.playlistDetail)

        var shouldFailSet3 = true
        mockClient.removeSongFromPlaylistHandler = { _, setVideoId, _ in
            if setVideoId == "set-3", shouldFailSet3 {
                throw YTMusicError.networkError(underlying: URLError(.notConnectedToInternet))
            }
        }

        let partial = await PlaylistDetailView.applyPlaylistRefinementRemovals(
            ["vid-dup", "vid-other"],
            detail: initialDetail,
            viewModel: viewModel,
            libraryViewModel: libraryViewModel
        )
        #expect(partial.removedAny == true)
        #expect(partial.cancelled == false)
        #expect(partial.remainingRemovals == ["vid-other"])
        #expect(partial.errorMessage != nil)
        #expect(mockClient.removeSongFromPlaylistCalls == [
            MockYTMusicClient.RemoveSongFromPlaylistCall(videoId: "vid-dup", setVideoId: "set-1", playlistId: "VL-refine"),
            MockYTMusicClient.RemoveSongFromPlaylistCall(videoId: "vid-other", setVideoId: "set-3", playlistId: "VL-refine"),
        ])
        #expect(viewModel.playlistDetail?.tracks.map(\.playlistSetVideoId) == ["set-2", "set-3"])

        await libraryViewModel.reloadIfNeededOnActivation()
        #expect(mockClient.getLibraryContentCallCount == initialLibraryLoads + 1)

        shouldFailSet3 = false
        let retryDetail = try #require(viewModel.playlistDetail)
        let retried = await PlaylistDetailView.applyPlaylistRefinementRemovals(
            partial.remainingRemovals,
            detail: retryDetail,
            viewModel: viewModel,
            libraryViewModel: libraryViewModel
        )
        #expect(retried.removedAny == true)
        #expect(retried.remainingRemovals.isEmpty)
        #expect(retried.errorMessage == nil)
        #expect(viewModel.playlistDetail?.tracks.map(\.playlistSetVideoId) == ["set-2"])

        let gateEntered = AsyncGate()
        let gateRelease = AsyncGate()
        mockClient.removeSongFromPlaylistHandler = { _, _, _ in
            await gateEntered.open()
            await gateRelease.wait()
        }
        let remainingDetail = try #require(viewModel.playlistDetail)
        let cancelTask = Task {
            await PlaylistDetailView.applyPlaylistRefinementRemovals(
                ["vid-dup"],
                detail: remainingDetail,
                viewModel: viewModel,
                libraryViewModel: libraryViewModel
            )
        }
        await gateEntered.wait()
        LibraryMutationActions.beginAccountBoundary()
        defer { LibraryMutationActions.endAccountBoundary() }
        await gateRelease.open()
        let cancelled = await cancelTask.value
        #expect(cancelled.cancelled == true)
        #expect(cancelled.errorMessage == nil)
    }
}
