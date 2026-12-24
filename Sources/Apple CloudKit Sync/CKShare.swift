#if Sync && canImport(CloudKit)
    import Apple_CloudKit
    import Sync

    extension CKShare {
        var access: Sync.Access { publicPermission == .readWrite || currentUserParticipant?.permission == .readWrite ? .write : .read }

        func share(of root: Sync.Record.ID) -> Sync.Share {
            let archiver = NSKeyedArchiver(requiringSecureCoding: true)
            encodeSystemFields(with: archiver)
            return Sync.Share(root: root, access: access, data: [Byte](bitPatterns: archiver.encodedData))
        }
    }
#endif
