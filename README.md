# apple-cloudkit

An unofficial interface for the Apple API. Not affiliated with Apple.

Call CloudKit through one interface whose calls can be replaced one by one: the account, records, zones and shares of the private, shared and public database, with a bounded retry and an in-memory cloud for tests.

Class: composition.

## Install

- `.package(url: "https://github.com/rule-interfaces/apple-cloudkit", branch: "main")`
- `.product(name: "Apple CloudKit", package: "apple-cloudkit")`
- `.product(name: "Apple CloudKit Test Support", package: "apple-cloudkit")`
- `.product(name: "Apple CloudKit Sync", package: "apple-cloudkit")`, with the trait `Sync`
- `.product(name: "Apple CloudKit Sync UIKit", package: "apple-cloudkit")`, with the trait `Sync`
- `.product(name: "Apple CloudKit Sync Test Support", package: "apple-cloudkit")`, with the trait `Sync`

## Products

- `Apple CloudKit` (library)
- `Apple CloudKit Test Support` (library)
- `Apple CloudKit Sync` (library, trait `Sync`): `CKSyncEngine` over a local store of [sync](https://github.com/rule-codes/sync)
- `Apple CloudKit Sync UIKit` (library, trait `Sync`): on iOS, sends the changes when the app leaves the front
- `Apple CloudKit Sync Test Support` (library, trait `Sync`)

## Platforms

- macOS 27
- iOS 27
- tvOS 27
- watchOS 27
- visionOS 27

## Interface

### Apple_CloudKit

- `Apple.CloudKit` (struct)
- `Apple.CloudKit.Account` (struct)
- `Apple.CloudKit.Account.Interface` (protocol)
- `Apple.CloudKit.Database` (struct)
- `Apple.CloudKit.Database.Interface` (protocol)
- `Apple.CloudKit.Failure` (enum)
- `Apple.CloudKit.Interface` (protocol)
- `Apple.CloudKit.Outcome` (struct)
- `Apple.CloudKit.Records` (struct)
- `Apple.CloudKit.Records.Interface` (protocol)
- `Apple.CloudKit.Share` (enum)
- `Apple.CloudKit.Share.Link` (enum)
- `Apple.CloudKit.Share.Metadata` (struct)
- `Apple.CloudKit.Shares` (struct)
- `Apple.CloudKit.Shares.Interface` (protocol)
- `Apple.CloudKit.Zones` (struct)
- `Apple.CloudKit.Zones.Interface` (protocol)

## Operations

### `Apple.CloudKit.Account`

- `status()`
- `user()`

### `Apple.CloudKit.Memory.Files`

- `load(_:)`
- `keep(_:)`

### `Apple.CloudKit.Records`

- `find(_:)`
- `list(_:keys:)`
- `modify(saving:deleting:policy:atomically:)`

### `Apple.CloudKit.Shares`

- `metadata(_:withRoot:)`
- `accept(_:)`

### `Apple.CloudKit.Zones`

- `modify(saving:deleting:)`
