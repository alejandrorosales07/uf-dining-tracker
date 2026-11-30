# UF Dining Tracker for iOS

This SwiftUI app supports iPhone and iPad on iOS or iPadOS 17 and later. Search by location or building, view today's or tomorrow's published menus, and log food with serving adjustments, daily goals, and history.

## Run in Xcode

1. Open UFDiningTracker.xcodeproj on a Mac with Xcode.
2. Select the UFDiningTracker scheme and an iPhone or iPad simulator.
3. Choose Run.

The iOS build workflow checks the app and provides a simulator download under Artifacts. To install on your own iPhone, select your Apple Account team in Signing & Capabilities and build from Xcode to the connected device. TestFlight or App Store distribution uses Apple Developer Program signing. [Apple distribution guide](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases)

## Menu data

The app reads dated JSON from the menu-data branch. The same scheduled feed also supports the web app. The app refreshes when it opens or returns to the foreground, checks periodically while active, and supports pull to refresh. Menu dates and food logs use Gainesville time. A saved copy remains available after a download. Food logs and goals stay in the app's local storage and are separate from browser logs.

The bundled directory contains 46 Florida Fresh Dining locations and 19 additional listings reviewed on November 30, 2026. The live feed can add or update its own locations as the public directory changes. The extra listings cover the three trucks in UF's public hours directory, UF Health and Health Science Center vendors, and event concessions by venue. The app checks Florida Fresh Dining for a published truck menu when you open the truck's listing. Each extra listing links to a public source. Manual logging is available where a menu or nutrition values are unavailable.

- Florida Fresh Dining and Reitz Union. [UF Business Services](https://businessservices.ufl.edu/services/dining/) · [Reitz Union dining](https://union.ufl.edu/visit/dining-retail/)
- UF Health and Health Science Center. [UF College of Medicine dining listings](https://biomed.med.ufl.edu/students/accepted-students/orientation-and-other-information/health-science-center-and-uf-health-shands-hospital/) · [Opus Coffee locations](https://opuscoffee.com/locations/)
- Game-day venues. [Florida Gators concessions](https://floridagators.com/sports/2021/9/3/ben-hill-griffin-stadium-concessions) · [O’Connell Center](https://www.oconnellcenter.ufl.edu/faq/)

## Test the data models

The suite checks Gainesville date rollover, missing nutrition, the directory merge, serving totals, and log history. Run it from the repository root.

~~~bash
swift test --package-path ios
~~~
