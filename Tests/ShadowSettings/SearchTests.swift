import Foundation

@main
struct SearchTests {
    static func main() {
        func finds(_ query: String, _ destination: ShadowSettingsSearchDestination, _ entryId: Int32) -> Bool {
            return ShadowSettingsSearchIndex.search(query).contains { $0.destination == destination && $0.entryId == entryId }
        }
        precondition(ShadowSettingsSearchIndex.search("").isEmpty)
        precondition(ShadowSettingsSearchIndex.search(" \n\t ").isEmpty)
        precondition(finds("призрак", .ghost, 1))
        precondition(finds("GHOST MODE", .ghost, 1))
        precondition(finds("ＧＨＯＳＴ", .ghost, 1))
        precondition(finds("удаленные", .spy, 1))
        precondition(finds("удалённые", .spy, 1))
        precondition(finds("read receipts", .ghost, 4))
        precondition(finds("нижняя компактная", .customization, 17))
        precondition(finds("снег", .customization, 144))
        precondition(finds("snow", .customization, 144))
        precondition(finds("интенсивность снега", .customization, 145))
        precondition(finds("export", .backup, 0))
        precondition(finds("импортировать", .backup, 1))
        precondition(ShadowSettingsSearchIndex.search("неттакогопункта123").isEmpty)
        let all = ShadowSettingsSearchIndex.items
        precondition(Set(all.map { $0.id }).count == all.count)
        precondition(all == all.sorted { $0.id < $1.id })
        precondition(all.first { $0.destination == .customization && $0.entryId == 6 }?.parentEntryId == 5)
        precondition(finds("бот", .customization, 95))
        precondition(all.first { $0.destination == .customization && $0.entryId == 95 }?.parentEntryId == 94)

        // Either keyboard layout, including the й key, mixed queries and transliteration.
        precondition(ShadowSettingsSearchIndex.search("GHBPHFR") == ShadowSettingsSearchIndex.search("призрак"))
        precondition(ShadowSettingsSearchIndex.search("прщые") == ShadowSettingsSearchIndex.search("ghost"))
        precondition(finds("cytu интенсивность", .customization, 145))
        precondition(finds("йгшсл replies", .quickReplies, 0))
        precondition(finds("prizrak", .ghost, 1))
        precondition(finds("shablony otvetov", .quickReplies, 0))
        precondition(finds("itogi chatov", .chatStats, 0))
        precondition(ShadowSettingsSearchIndex.search(String(repeating: "sneg ", count: 50)) == ShadowSettingsSearchIndex.search("снег"))
        precondition(ShadowSettingsSearchIndex.search("пpизрак123").isEmpty)
        precondition(finds("gh", .ghost, 1))
        precondition(!finds("gh", .customization, 111))
        precondition(!finds("cy", .customization, 144))
        precondition(ShadowSettingsSearchIndex.search("❄️") == ShadowSettingsSearchIndex.search("❄"))
        precondition(finds(" ❄️ ", .customization, 144))
        precondition(finds("👻", .ghost, 1))
        precondition(finds("📎", .customization, 133))
        precondition(ShadowSettingsSearchIndex.search("🎲 снег").isEmpty)

        let featured = all.filter { $0.shortcut != nil }
        precondition(featured.count >= 6)
        for item in featured {
            precondition(item.parentEntryId == nil)
            precondition(ShadowSettingsSearchIndex.search(item.shortcut!) == [item])
        }
        // A whole rotation across both daylight saving changes, even on a UTC runner.
        func checkRotation(zone: String, month: Int) {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: zone)!
            var midnight = calendar.date(from: DateComponents(year: 2026, month: month, day: 23))!
            var previous = Set<Int32>()
            var seen = Set<Int32>()
            for _ in featured.indices {
                let next = calendar.date(byAdding: .day, value: 1, to: midnight)!
                let evening = next.addingTimeInterval(-1)
                let picks = ShadowSettingsSearchIndex.search("🎲", now: midnight, timeZone: calendar.timeZone)
                precondition(picks == ShadowSettingsSearchIndex.search(" УДИВИ меня ", now: evening, timeZone: calendar.timeZone))
                precondition(picks == ShadowSettingsSearchIndex.search("удиви", now: evening, timeZone: calendar.timeZone))
                let ids = picks.map(\.id)
                precondition(ids == ids.sorted() && ids.count == 3 && Set(ids).count == 3)
                precondition(previous.isDisjoint(with: ids))
                seen.formUnion(ids)
                previous = Set(ids)
                midnight = next
            }
            precondition(seen == Set(featured.map(\.id)))
        }
        checkRotation(zone: "Europe/London", month: 3)
        checkRotation(zone: "Europe/Riga", month: 10)
        print("Shadow settings search: catalog, layouts, shortcuts and daily picks passed")
    }
}
