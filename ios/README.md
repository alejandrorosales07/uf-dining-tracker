# UF Dining Tracker for iOS

The SwiftUI app supports iOS and iPadOS 17 or later. The Today dashboard tracks calories and macros by serving. Campus lets you browse today’s and tomorrow’s menus, search across dishes, and save favorite locations. The food log supports editing, past dates, repeating a meal, and entries with unknown nutrition. Settings includes daily goals and a portable JSON backup.

## Install for testing

1. Open `ios/UFDiningTracker.xcodeproj` on a Mac with Xcode 26 or later.
2. Pick the `UFDiningTracker` scheme and an iPhone simulator, then click Run.
3. For a physical iPhone, select your Apple Account team under Signing & Capabilities. Connect the phone, select it as the run destination, and run the app again.

GitHub Actions tests the main flows on an iPhone simulator and produces the simulator app and screenshots. The screenshots use a deterministic test menu. The release archive check builds for iOS devices without signing. A signed archive and an active Apple Developer Program account are required for TestFlight or App Store distribution. Add the published privacy policy URL to the App Store Connect listing before submission. [Apple distribution guide](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases)

## Menus and storage

The app fetches dated data from the public `menu-data` branch. It refreshes on launch, when it returns to the foreground, and periodically while active. Campus also supports pull to refresh. Dates use Gainesville time. Failed downloads can display a previously saved copy for the same date. Official venue links provide service information for listings without a published menu.

The app bundles 65 locations and merges them with the current campus directory. Food truck schedules, UF Health dining, and game-day concessions are included. The app stores diary entries, goals, and saved places on the device. Backup import adds missing entries and preserves current edits.

- [Florida Fresh Dining](https://businessservices.ufl.edu/services/dining/) · [Reitz Union dining](https://union.ufl.edu/visit/dining-retail/)
- [UF Health and Health Science Center](https://biomed.med.ufl.edu/students/accepted-students/orientation-and-other-information/health-science-center-and-uf-health-shands-hospital/) · [Opus Coffee](https://opuscoffee.com/locations/)
- [Florida Gators concessions](https://floridagators.com/sports/2021/9/3/ben-hill-griffin-stadium-concessions) · [O’Connell Center](https://www.oconnellcenter.ufl.edu/faq/)
- [Privacy policy](PRIVACY.md)

## Run the tests

Run `swift test --package-path ios` from the repository root for the data tests. In Xcode, choose Product → Test with an iPhone simulator to run the signed-out UI tests. Those tests use separate temporary storage and a fixture menu in Debug builds.
