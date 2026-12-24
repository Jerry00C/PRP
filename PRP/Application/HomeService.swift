import Foundation
struct HomeService:Sendable {
    let database:DatabaseStore
    let profile:ProfileID
    let clock:any AppClock
    let timezone:TimeZone
    private var repository:HomeRepository{HomeRepository(database:database,profile:profile,clock:clock,timezone:timezone)}
    var today:LocalDate{repository.today}
    func saveMood(_ mood:Mood)async throws{try await repository.saveMood(mood)}
    func mood()async throws->Mood?{try await repository.mood()}
}
