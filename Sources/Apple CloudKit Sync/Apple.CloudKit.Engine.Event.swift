#if Sync && canImport(CloudKit)
    package import Apple_CloudKit
    import Sync

    extension Apple.CloudKit.Engine {
        package enum Event: Sendable {
            case account(Account)
            case begins(Activity)
            case ends(Activity)
            case fetched([CKRecord], deleted: [Deletion])
            case lost([CKRecordZone.ID: CKDatabase.DatabaseChange.Deletion.Reason])
            case sent(Sent)
            case state(Data)
        }
    }

    extension Apple.CloudKit.Engine.Event {
        package enum Account: Hashable, Sendable {
            case signedIn(CKRecord.ID)
            case signedOut(CKRecord.ID)
            case switched(from: CKRecord.ID, to: CKRecord.ID)
        }

        package enum Activity: Hashable, Sendable {
            case fetching
            case sending
        }

        package struct Deletion: Hashable, Sendable {
            package let id: CKRecord.ID
            package let type: CKRecord.RecordType

            package init(id: CKRecord.ID, type: CKRecord.RecordType) {
                self.id = id
                self.type = type
            }
        }

        package struct Sent: Sendable {
            package let saved: [CKRecord]
            package let refused: [CKRecord.ID: CKError]
            package let deleted: [CKRecord.ID]
            package let kept: [CKRecord.ID: CKError]

            package init(saved: [CKRecord] = [], refused: [CKRecord.ID: CKError] = [:], deleted: [CKRecord.ID] = [], kept: [CKRecord.ID: CKError] = [:]) {
                self.saved = saved
                self.refused = refused
                self.deleted = deleted
                self.kept = kept
            }
        }
    }

    extension Apple.CloudKit.Engine.Event {
        init?(_ event: CKSyncEngine.Event) throws(Apple.CloudKit.Failure) {
            switch event {
            case .stateUpdate(let update):
                self = .state(try Apple.CloudKit.Engine.Position.data(of: update.stateSerialization))

            case .accountChange(let change):
                switch change.changeType {
                case .signIn(let user): self = .account(.signedIn(user))
                case .signOut(let user): self = .account(.signedOut(user))
                case .switchAccounts(let last, let user): self = .account(.switched(from: last, to: user))
                @unknown default: return nil
                }

            case .fetchedDatabaseChanges(let changes):
                self = .lost(Dictionary(changes.deletions.map { ($0.zoneID, $0.reason) }) { _, last in last })

            case .fetchedRecordZoneChanges(let changes):
                self = .fetched(
                    changes.modifications.map(\.record),
                    deleted: changes.deletions.map { Deletion(id: $0.recordID, type: $0.recordType) }
                )

            case .sentRecordZoneChanges(let changes):
                self = .sent(
                    Sent(
                        saved: changes.savedRecords,
                        refused: Dictionary(changes.failedRecordSaves.map { ($0.record.recordID, $0.error) }) { _, last in last },
                        deleted: changes.deletedRecordIDs,
                        kept: changes.failedRecordDeletes
                    )
                )

            case .willFetchChanges: self = .begins(.fetching)
            case .didFetchChanges: self = .ends(.fetching)
            case .willSendChanges: self = .begins(.sending)
            case .didSendChanges: self = .ends(.sending)
            case .sentDatabaseChanges, .willFetchRecordZoneChanges, .didFetchRecordZoneChanges: return nil
            @unknown default: return nil
            }
        }
    }
#endif
