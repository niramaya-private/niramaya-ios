# Niramaya iOS

The patient app of Niramaya, a clinic assistant built as a capstone project at TIET Patiala (CPG 2026-28). Patients see their medicines and records, share their data with a clinician by QR code, ask questions about their own record and sync Apple Health.

## How it fits

Niramaya is a set of repositories under [github.com/niramaya-private](https://github.com/niramaya-private).

| Repo | Role |
|---|---|
| niramaya-api | Backend and system of record (FastAPI, Postgres, Neo4j) |
| niramaya-web | Doctor dashboard (Next.js) |
| niramaya-admin | Admin and management console (Next.js) |
| **niramaya-ios** | **Patient app (this repo)** |
| niramaya-bot | Telegram patient bot |
| niramaya-firmware | Desk device and simulator (ESP32-S3) |
| niramaya-infra | AWS infrastructure (Terraform) |
| niramaya-docs | Spec, API contract, demo script |

This app is a thin client. It holds no clinical logic: every decision, answer and safety check comes from the API under the `/api` prefix, and the response envelope is `{data, error, meta}`.

## Stack

- Swift and SwiftUI, `@Observable` view models, async/await
- HealthKit (read only), Speech and AVFoundation for voice
- No third-party packages
- Project generated from `project.yml` with xcodegen
- Tokens in the Keychain, server address from a build setting

## Features

- **Five tabs:** Today, Medicines, Records, Messages, More. Ask is not a tab: it is the "Ask Nirmaya" card on Today and opens full screen.
- **Sign in and onboarding:** one time code by email, sign up and sign in share the flow, and onboarding resumes where it stopped.
- **QR consent:** the patient creates a QR code with chosen scopes and a duration, sees active access grants, and can revoke the code or any grant.
- **Medicines:** the current list, dose tracking, reminders and stopping a medicine.
- **Records:** results, documents and prescriptions, visit summaries, and adding a lab report or prescription from the camera or photo library.
- **Ask with citations:** answers stream from the API with the steps shown as they run. Answers show numbered citations that open the exact source text. When the record cannot support an answer the app shows a calm refusal, and an emergency shows a Call 112 button. Machine output is marked Draft until a clinician confirms it, and Unknown is never shown as OK.
- **Voice:** speech goes to the API voice endpoint, with Apple Speech on the phone as a fallback. Hands free mode listens, answers aloud and listens again.
- **Messages:** updates from the doctor, refreshed while the app is active. Plain text only.
- **Apple Health:** reads steps, heart rate, sleep, blood pressure, glucose and weight, with observer queries and background delivery, and syncs to the API. It never writes.
- **Languages:** English, Hindi, Malayalam, Tamil, Telugu, Kannada, Bengali and Marathi.

Ask history is stored on the phone only, with file protection, and is wiped on sign out. The app is light only.

## Requirements

- macOS with Xcode (the project targets iOS 26.0, see `deploymentTarget` in `project.yml`)
- [xcodegen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- A running niramaya-api (see its README, `docker compose up`)
- A physical iPhone for real Apple Health data and a signing team. The simulator runs everything else and can be filled with sample readings from the Health app.

## Build and run

```
xcodegen generate
xcodebuild -scheme Niramaya -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -derivedDataPath build CODE_SIGN_IDENTITY="-" build
xcrun simctl boot "iPhone 18 Pro"
xcrun simctl install booted build/Build/Products/Debug-iphonesimulator/Niramaya.app
xcrun simctl launch booted app.niramaya.patient
```

Or open the generated `Niramaya.xcodeproj` in Xcode and run the `Niramaya` scheme. The `.xcodeproj` is not committed.

To run on a device, pick your own signing team in Xcode and set `API_BASE_URL` to an address the phone can reach.

With the API seeded with its demo data, sign in with a seeded patient address. The demo server returns the login code and the app fills it in.

## Configuration

Set in `project.yml` as build settings and read through `Info.plist`:

- `API_BASE_URL`: the API address. The default is the local development server. Change it and rebuild for a phone or a deployed API.
- `MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`: app version.

No secrets are stored in this repo. The only runtime credentials are the session tokens, which live in the Keychain.

## Localization

`i18n/<lang>.json` is the source of strings and English is complete. Run `python3 tools/gen_strings.py` to write `Niramaya/Resources/Localizable.xcstrings`. A language may be partial, and missing keys fall back to English. Never hard-code user-facing text. `i18n/hi.unreviewed.json` holds Hindi strings that still need a native review.

## Project structure

```
project.yml            xcodegen spec (build settings, Info.plist keys, fonts)
Niramaya/
  Core/                API client, session, Keychain, app state, dose store, config
  Design/              Tokens (colour, type), Kit, Components, Mascot
  Features/            Assistant, Health, Login, Medicines, Messages, Onboarding,
                       Prescriptions, Privacy, QR, Records, Safety, Settings,
                       Today, Appointments, Launch
  Resources/           Fonts (OFL), assets, generated Localizable.xcstrings
i18n/                  String sources per language
tools/                 gen_strings.py, gen_avatars.py
```

Fonts are Fraunces, Geist and Noto (Devanagari), all under the SIL OFL, with licences included. Onboarding illustrations come from DiceBear Lorelei (CC0).

DEBUG builds accept launch arguments that drive the app for manual checks, for example `-autologin`, `-tab`, `-open` and `-askdemo`. They are compiled out of release builds.

## Team

Om Rajpal, Jasvin Taneja, Dhruv Gupta, Mudrika Kumawat and Jasleen Kaur. Mentor: Dr. Payal Mittal. Thapar Institute of Engineering and Technology, Patiala.

---

Niramaya is decision support only and uses synthetic data only.
