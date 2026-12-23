#if canImport(CloudKit)
    import CloudKit

    extension CKContainer {
        func metadata(_ url: URL, withRoot isRootWanted: Bool) -> AsyncThrowingStream<CKShare.Metadata, any Swift.Error> {
            AsyncThrowingStream { answers in
                let operation = CKFetchShareMetadataOperation(shareURLs: [url])
                operation.shouldFetchRootRecord = isRootWanted
                operation.perShareMetadataResultBlock = { _, result in
                    switch result {
                    case .success(let metadata): answers.yield(metadata)
                    case .failure(let error): answers.finish(throwing: error)
                    }
                }
                operation.fetchShareMetadataResultBlock = { result in
                    switch result {
                    case .success: answers.finish()
                    case .failure(let error): answers.finish(throwing: error)
                    }
                }
                answers.onTermination = { _ in operation.cancel() }
                add(operation)
            }
        }
    }
#endif
