# HelloPhone

A minimal multiplatform SwiftUI app that runs natively on macOS, iPhone, and iPad.

The screen shows a **Hello, World!** greeting, a slider from **-1.0** to **1.0** with quarter-unit tick marks, and a **Play Sound** button that plays a short synthesized chime.

## Requirements

- macOS with **Xcode 27** (Swift 6.4)
- Deployment targets: **macOS 27.0**, **iOS 27.0**, and **iPadOS 27.0**

## Open and run in Xcode

1. Open `HelloPhone.xcodeproj` in Xcode 27.
2. Select the shared **HelloPhone** scheme.
3. Choose a run destination: My Mac, an iPhone simulator, or an iPad simulator.
4. Press Run.

The same target builds for all three platforms (`TARGETED_DEVICE_FAMILY = 1,2`).

## Build from the command line

```bash
# macOS
xcodebuild -project HelloPhone.xcodeproj -scheme HelloPhone \
  -destination 'generic/platform=macOS' \
  CODE_SIGNING_ALLOWED=NO build

# iPhone or iPad simulator (replace the destination as needed)
xcodebuild -project HelloPhone.xcodeproj -scheme HelloPhone \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  CODE_SIGNING_ALLOWED=NO build
```

## Continuous integration

GitHub Actions workflow `.github/workflows/build.yml` runs on `xcode-27` for pushes, pull requests, and manual dispatch. It builds the app for macOS, an iPhone simulator, and an iPad simulator with code signing disabled.
