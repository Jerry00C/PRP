import Foundation
import Combine
import WidgetKit
import CloudCore
import WidgetModel
import WidgetBuilder

/// Keeps the home-screen widget's JSON (App Group, README §4) up to date. Whenever something it shows may have
/// changed — training finished, meals logged or edited, bills saved or deleted, mood, display currency, weight
/// unit, a new day — the snapshot is rebuilt; when its content differs the file is rewritten and the widget reloaded.
@MainActor
final class WidgetSync {
    private var bag = Set<AnyCancellable>()
    private let store: SharedStore
    private weak var app: AppModel?
    private weak var health: HealthController?
    private weak var finance: FinanceController?
    private var task: Task<Void, Never>?
    /// The Health part last read from the backend (kept for when only 钱袋 or the mood changed).
    private var healthPart: HealthPart?

    init(store: SharedStore = .shared) { self.store = store }

    func start(app: AppModel, health: HealthController, finance: FinanceController) {
        self.app = app; self.health = health; self.finance = finance
        bag.removeAll()
        let changes: [AnyPublisher<Void, Never>] = [
            health.$version.map { _ in () }.eraseToAnyPublisher(),
            health.$today.map { _ in () }.eraseToAnyPublisher(),
            health.$weightUnit.map { _ in () }.eraseToAnyPublisher(),
            finance.$state.map { _ in () }.eraseToAnyPublisher(),
            finance.$today.map { _ in () }.eraseToAnyPublisher(),
            app.$mood.map { _ in () }.eraseToAnyPublisher(),
        ]
        Publishers.MergeMany(changes)
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] in self?.write() }
            .store(in: &bag)
        // Midnight while the App is open: move to the new day (which rewrites the snapshot).
        NotificationCenter.default.publisher(for: .NSCalendarDayChanged)
            .receive(on: RunLoop.main)
            .sink { [weak health, weak finance] _ in health?.refreshToday(); finance?.refreshToday() }
            .store(in: &bag)
        write()
    }

    /// `GET /v1/health/widget`: today's training, today's diet and tomorrow, as the widget shows them.
    struct HealthPart: Decodable {
        var train: WidgetSnapshot.Train?
        var diet: WidgetSnapshot.Diet
        var tomorrow: WidgetSnapshot.Tomorrow
    }

    func write() {
        guard let health else { return }
        task?.cancel()
        let api = health.api
        task = Task { [weak self] in
            // Offline or signed out: the widget keeps its last data; nothing in the App depends on this file.
            if let part = try? await api.get("v1/health/widget", as: HealthPart.self) { self?.healthPart = part }
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    private func save() {
        guard let app, let health, let finance, let part = healthPart else { return }
        let f = ISO8601DateFormatter(); f.timeZone = .current
        let mood = app.mood.rawValue
        let snapshot = WidgetSnapshot(mood: WidgetTheme.moods.contains(mood) ? mood : "calm", date: health.today, train: part.train,
                                      diet: part.diet, finance: SnapshotBuilder.finance(finance.state, today: finance.today),
                                      tomorrow: part.tomorrow, updatedAt: f.string(from: Date()))
        do {
            if try store.write(snapshot) { WidgetCenter.shared.reloadAllTimelines() }
        } catch {}
    }
}
