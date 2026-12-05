//
//  HomeViewModel.swift
//  LitterReminder
//
//  Created by Tom Hartnett on 11/24/24.
//

import EventKit
import SwiftData
import SwiftUI

@Observable
final class HomeViewModel {
    var currentDate: Date

    var errorMessage: String?

    var cleanings = [Cleaning]()

    var completedCleanings: [Cleaning] {
        cleanings.filter({ $0.isComplete }).sorted(by: {
            let completed1 = $0.completedDate ?? Date.distantPast
            let completed2 = $1.completedDate ?? Date.distantPast

            return completed1 > completed2
        })
    }

    var reversedCleanings: [Cleaning] {
        cleanings.sorted(by: { $0.createdDate < $1.createdDate })
    }

    var hasCompletedCleanings: Bool {
        !completedCleanings.isEmpty
    }

    var hasScheduledCleaning: Bool {
        scheduledCleaning != nil
    }

    var scheduledCleaning: Cleaning? {
        cleanings
            .filter({ !$0.isComplete })
            .sorted(by: { $0.scheduledDate < $1.scheduledDate })
            .first
    }

    var nextScheduleDateFromNow: Date {
        dependencies.schedulingService.nextCleaningDate()
    }

    private let dependencies: Dependencies

    init(
        dependencies: Dependencies,
        currentDate: Date = .now
    ) {
        self.dependencies = dependencies
        self.currentDate = currentDate
        fetchData()
    }

    func addCleaning(_ currentDate: Date = .now) {
        Task { @MainActor in
            do {
                try await dependencies.addCleaningUseCase.execute(currentDate: currentDate)
                fetchData()
            } catch {
                // TODO: handle error
            }
        }
    }

    func addPastCleaning(completedDate: Date) {
        do {
            try dependencies.cleaningService.addPastCleaning(completedDate: completedDate)
        } catch {
            errorMessage = error.localizedDescription
        }
        fetchData()
    }

    func delete(_ cleaning: Cleaning) {
        dependencies.deleteUseCase.execute(cleaning)
        fetchData()
    }

    func edit(_ cleaning: Cleaning, scheduledDate: Date, completedDate: Date?) {
        Task { @MainActor in
            do {
                try await dependencies.editCleaningUseCase.execute(
                    cleaning,
                    scheduledDate: scheduledDate,
                    completedDate: completedDate
                )
            } catch {
                errorMessage = error.localizedDescription
            }
            fetchData()
        }
    }

    func fetchData() {
        do {
            cleanings = try dependencies.cleaningService.fetchAllCleanings()
        } catch {
            // TODO: handle error
        }

        reconcileNotifications()
    }

    // Cleanings can be completed, edited or deleted on another device and
    // synced here via CloudKit. The notification and badge on this device
    // were created locally, so they must be cleaned up locally.
    // This derives the desired state from the current data (rather than
    // diffing against previous state), because SwiftData model objects are
    // updated in place by CloudKit imports before this method runs.
    private func reconcileNotifications() {
        let notificationService = dependencies.notificationService

        // Remove pending and delivered notifications for completed cleanings.
        let completedNotificationIDs = cleanings
            .filter { $0.isComplete }
            .compactMap { $0.notificationID }
        notificationService.removeNotifications(withIdentifiers: completedNotificationIDs)

        // Keep the badge only while a cleaning is due. Notification triggers
        // only have minute precision, so they can fire up to a minute before
        // scheduledDate; allow for that so the badge isn't cleared early.
        let isCleaningDue = cleanings.contains {
            !$0.isComplete && $0.scheduledDate.addingTimeInterval(-60) <= .now
        }
        if !isCleaningDue {
            notificationService.removeAppBadge()
        }
    }

    func markComplete(_ currentDate: Date = .now, nextCleaningDate: Date?) {
        guard let scheduledCleaning else {
            return
        }

        Task { @MainActor in
            do {
                try await dependencies.markCompleteUseCase.execute(
                    for: scheduledCleaning,
                    completedDate: currentDate,
                    nextCleaningDate: nextCleaningDate
                )
                fetchData()
            } catch {
                // TODO: handle error
            }
        }
    }

    func updateCurrentDate() {
        currentDate = .now
    }
}
