import Foundation

extension ProviderState {
    /// Keep source identity and live readings intact when changing presentation.
    func presented(privacyMode: Bool, among states: [ProviderState]) -> Self {
        guard privacyMode else { return self }
        var copy = self
        copy.isMasked = true
        if let account {
            let siblings = states.filter { $0.provider == provider && $0.account != nil }
            let index = siblings.firstIndex { $0.id == id } ?? 0
            copy.account = AccountTag(id: account.id, name: "#\(index + 1)")
        }
        copy.failure?.message = ""
        guard var value = snapshot else { return copy }
        value.account = copy.account
        value.planName = nil
        value.balance = nil
        value.reportedCosts = nil
        value.totals = []
        value.modelActivity = value.modelActivity.withoutCosts
        value.activity.estimatedCostToday = nil
        value.activity.creditsToday = nil
        if var history = value.activity.history {
            history.estimatedCost = nil
            history.credits = nil
            if history.metric == .credits { history.metric = .requests }
            history.days = history.days.map { day in
                var day = day
                day.estimatedCost = nil
                day.credits = nil
                day.models = day.models.withoutCosts
                return day
            }
            value.activity.history = history
        }
        copy.snapshot = value
        return copy
    }
}

private extension Array where Element == ModelActivity {
    var withoutCosts: [ModelActivity] {
        map { model in
            var model = model
            model.estimatedCost = nil
            return model
        }
    }
}

extension AccountSets {
    func displayTitle(for set: AccountSet, privacyMode: Bool) -> String {
        guard privacyMode else { return set.title }
        return "#\((sets.firstIndex { $0.id == set.id } ?? 0) + 1)"
    }
}
