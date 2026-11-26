# niramaya-ios

Patient app for the Niramaya capstone. SwiftUI, iOS 17+, no third party packages. Decision support only, synthetic data only.

## Run on the simulator
```
cd ../niramaya-api && docker compose up -d      # the backend, see its README
xcodegen generate
xcodebuild -scheme Niramaya -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -derivedDataPath build CODE_SIGN_IDENTITY="-" build
xcrun simctl boot "iPhone 18 Pro"; xcrun simctl install booted build/Build/Products/Debug-iphonesimulator/Niramaya.app
xcrun simctl launch booted app.niramaya.patient
```
Sign in with `sita.<id>@example.com` (create the demo story with `docker compose exec -T api python -m scripts.seed_demo`). The demo server returns the login code and the app fills it in.

## Server address
It is the `API_BASE_URL` build setting in `project.yml` (default `http://localhost:8000`). For a real phone, set it to your Mac's address or the AWS URL and rebuild.

## Strings
`i18n/<lang>.json` is the source. `python3 tools/gen_strings.py` writes `Niramaya/Resources/Localizable.xcstrings`. English is complete, other languages fall back to English for keys they lack.

## Design system and screens (phase 17)
The look is a port of the owner's finance tracker app (warm cream canvas, ink, pink, green and blue fields, flat strokes and no shadows). Tokens, fonts and shared components live in `Niramaya/Design/`: `Tokens/` (colour, type, spacing, motion), `Components/` (chips, notices, empty states, sheets, toasts, fields), `Kit/` (panels, colour fields, buttons, capsule tabs, rows, tiles, rise-in motion) and `Mascot/` (the Nirmaya mascot, ported from the reference mascot engine). Fonts (Bricolage Grotesque, Geist, Geist Mono, all OFL, licences included) are bundled in `Niramaya/Resources/Fonts` and registered through `UIAppFonts` in `project.yml`. The app targets iOS 26 and uses the system tab bar: Today, Medicines, Ask, Records, More. Amber and red only ever mean clinical risk. Draft is a dashed chip, Confirmed a solid chip, Unknown a dash. Ask streams from `/api/patients/me/ask` and uses `/api/voice/turn` (Sarvam speech) for voice, with on device Apple Speech as the fallback. Apple Health is read only, with observer queries and background delivery, and a sync every time the app opens.

## Debug launch arguments (DEBUG builds only)
Also: `-skipwelcome 1` (go straight to sign in), `-welcome 1 -welcomepage 0..3` (the welcome pages). Phase 16 added: `-signout 1`, `-state offline`, `-fakeflags 1` (sample safety questions, send will be refused by the API), `-listening 1` (shows the listening screen), `-seg results|documents|prescriptions`, and `-open` now takes `today, medicine, visit, qr, appointments, privacy, health, healthdenied, safety, safetyinfo, emergency, logincode`.

`-autologin <identifier>`, `-tab 0..4` (Today, Medicines, Ask, Records, More), `-open settings|rx|rxpdf`, `-take <medicine>`, `-ask "<question>"`, `-autovoice "<phrase>"` (fake speech), `-autoqr [record]` (also writes the code to Documents/last_qr.txt), `-book`, `-autosync -fakehealth 1`, `-seedhealth` (writes sample data into Apple Health), `-lang <code>`, `-noreminders 1`. They call the same code the buttons call, so a script can drive and check the app.

## Messages (phase 18)
Updates the doctor sends from the web app arrive in Messages (More, or the banner on Today). `GET /api/patients/me/messages` every 60 seconds while the app is active, on open and on pull to refresh; opening one marks it read (`POST .../read`, optimistic, rolled back quietly on failure). The text is plain text only, never markup or a link. More has the unread count and the tab bar badge. Debug arguments: `-open messages` (the list), `-open messagedetail [-msgindex N]` (one message), `-fakemessages N` (N made up messages, 0, 3, 5 or 100, including a very long one, Hindi and Malayalam; nothing is sent to the API), `-signinid <identifier> -signincode <code>` (sign in with a code planted in the database, never asks the server to send one).

## Health data
Needs a real iPhone for real data. The app only reads six types (steps, heart rate, sleep, blood pressure, glucose, weight) and never writes. Apple Health authorization is a system sheet that must be tapped. The simulator can be filled with the debug `-seedhealth` or the Health app.

## Sign up and onboarding (phase 19)
Create account and I already have an account are on Welcome. Sign up is the same one time code as sign in; a new address gets a patient account and the API's `next_step` says which step comes next (about, body, avatar, health, notifications, done), so a killed app resumes in place. Illustrations are bundled SVGs from DiceBear Lorelei (CC0), made by `tools/gen_avatars.py`. Debug launch arguments: `-signup 1`, `-onbstep 1..6`, `-onbdraft "name,age,sex,height,weight"`, `-onbauto about,body,avatar,health-connect,health-notnow,notify-allow,notify-notnow,done` (presses those buttons itself), `-apidown 1` (profile fetch fails), `-open editprofile`, `-tab 4`.
