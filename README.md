# Solace Nutrition

An iPhone-first nutrition journal with a conversational coach and flexible meal logging. Solace helps people reduce food noise, notice portion sizes, and focus on the nutrition goals that matter to them.

<p align="center"><img src="AppIcon.png" width="112" alt="Solace app icon"></p>

## What it does

- **Conversational coaching** — discuss food, cooking, portions and nutrition, or log and revise meals in chat.
- **Daily dashboard** — track estimated calories, protein, fiber and saturated fat against personal goals.
- **Meal journal** — browse previous days on a calendar and edit meal details. Explicit meal names take priority over the time of logging.
- **Weekly check-ins** — reflect on energy, hunger and optional weight.
- **Local persistence** — journal data stays on the device in this prototype.

## Implementation

| Area | Technology |
| --- | --- |
| Interface | SwiftUI, iOS 17+ |
| Domain model | Swift, Codable, Foundation |
| Persistence | Atomic local JSON writes |
| Coach | Structured OpenAI Responses API integration, offline fallback |
| Credentials | iOS Keychain for personal testing |
| Tests | XCTest and Swift Package Manager |

Browse [SolaceApp.swift](SolaceApp.swift) for the SwiftUI interface, [Journal.swift](Journal.swift) for the domain model and estimation logic, and [JournalTests.swift](JournalTests.swift) for the tests. The complete Xcode project is included in the downloadable archive. Meal corrections update an existing record and its estimated nutrition. The coach receives recent daily context when AI mode is enabled.

## Run locally

1. Download and unzip `Solace-Nutrition-Xcode.zip`, then open `Solace.xcodeproj` in Xcode and select the Solace scheme and an iPhone simulator.
2. Build and run with Command–R. For a physical device, select your own development team and a unique bundle identifier in Signing & Capabilities.
3. The offline coach works without a key. For personal AI testing, enter your own OpenAI API key under Settings → AI coach connection. API usage is billed separately.

The personal mode is for individual testing. A distributed app should use an authenticated backend with server-side credentials, usage controls and appropriate privacy protections.

## Tests

```bash
cd Solace-Nutrition
swift test
```

Tests cover nutrition estimates, fractional portions, corrections, explicit meal labels and coaching intent.

## Project status

This is a working prototype. Accounts, cloud synchronization, image-based food recognition and production billing are not implemented. Nutrition values are estimates and the coach is not a medical professional.
