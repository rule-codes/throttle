# throttle

Use this package when you must limit how often something happens: for example, to allow a caller ten requests a minute, or to wait twice as long after each failed attempt.

Class: atom.

Licence: AGPL 3.0 only, or the [commercial licence](https://rule.codes/licence), from €1,000 a year.

## Install

- `.package(url: "https://github.com/rule-codes/throttle", branch: "main")`
- `.product(name: "Throttle", package: "throttle")`

Module `Tagged` here has the same name as the one of pointfreeco/swift-tagged; to use both, write:

`.product(name: "Tagged", package: "swift-tagged", moduleAliases: ["Tagged": "PointFreeTagged"])`

## Products

- `Throttle` (library)

## Platforms

- macOS 27
- iOS 27
- tvOS 27
- watchOS 27
- visionOS 27

## Interface

### Throttle

- `Throttle` (struct)
- `Throttle.Backoff` (struct)
- `Throttle.Decision` (struct)
- `Throttle.Error` (enum)
- `Throttle.State` (struct)
- `Throttle.Table` (struct)
- `Throttle.Verdict` (enum)
