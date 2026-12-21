# flightfriend

A personal electronic flight bag for iPad and iPhone, written in SwiftUI.

**Status: phase 1, design mockup.** Every screen runs on one fictional demo flight, marked "DEMO DATA" in the app. Live GPS, openAIP, weather and calculations follow in phase 2.

## Build

Requires Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
xcodegen generate
open Flightfriend.xcodeproj
```

Set your bundle ID in `Config/App.xcconfig`, or as the `BUNDLE_ID` repository variable for GitHub Actions.

## Screenshots

The `Screenshots` workflow renders all design states in the iPad simulator and uploads them as the `screenshots` artifact.
