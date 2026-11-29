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

## Design system and screens (phase 21 redesign)
The look is the product theme of the web app and the landing page: paper background, deep pine ink, mint, with saffron and rose as accents, flat 2D, serif titles. All colours are in `Niramaya/Design/Tokens/NirColor.swift` (the values of `niramaya-web/src/app/tokens.css`), the type in `NirFonts.swift` and `NirType.swift`, and shared components in `Design/Components`, `Design/Kit` and `Design/Mascot` (the Nirmaya mascot: mint body, pine eyes, saffron ring, flat). Fonts (Fraunces for titles, Geist for text and figures, Noto Serif and Noto Sans Devanagari as the Hindi and Marathi cascade, all OFL, licences included) are bundled in `Niramaya/Resources/Fonts` and registered through `UIAppFonts` in `project.yml`. The app is light only (`UIUserInterfaceStyle` Light).

Structure: five tabs, Today, Medicines, Records, Messages, More. Ask is not a tab and is in no bar: it is the pine "Ask Nirmaya" card on Today and opens full screen (the title and one Close button). The profile has one entry, the first row of More. Tab roots have no navigation bar. Amber and red only ever mean clinical risk (so the Messages tab has no red badge). Draft is a dashed chip, Confirmed a solid chip, Unknown a dash. The decision support and synthetic data text is on the About page only.

Ask is a chat (phase 63): a header with Nirmaya's face and a state line (Online, Thinking, Listening, Speaking), pine bubbles on the right, layered answer cards on the left with a Confirmed or Draft chip, source chips that open the source sheet, a Show English toggle for translated answers, suggestion chips, copy on long press, and the last three turns sent as history. It runs `POST /api/agent/run` (events: step with status running or done, answer, saved, done) and shows a small chip such as "Checking your medicines" while a tool runs. The words appear one after another (Reduce Motion shows them whole). Voice: the recording (16 kHz mono wav) goes to `/api/agent/transcribe?lang=auto|code`, the transcript becomes the question, the reply comes back in the language spoken, and `spoken_sentences` are read with Sarvam speech from `/api/agent/speak/stream`, all sentences asked for at once and played in order. Tapping the microphone stops the voice. A voice question plays even with the silent switch on, a typed one read aloud (the speaker toggle in the header, remembered) follows it. Apple Speech and the phone's own voice are the fallbacks. Apple Health is read only, with observer queries and background delivery, and a sync every time the app opens.

## Debug launch arguments (DEBUG builds only)
Also: `-skipwelcome 1` (go straight to sign in), `-welcomepage 0..3` (start the welcome cards on that card), `-splashat <ms>` (freeze the splash at that moment), `-autosignout <s>` and `-autoexpire <s>` (sign out, or end the session as if it could not be renewed, after that many seconds), `-wrongcode 1` (the code page with the wrong code message). Phase 16 added: `-signout 1`, `-state offline`, `-fakeflags 1` (sample safety questions, send will be refused by the API), `-listening 1` (shows the listening screen), `-seg results|documents|prescriptions`, and `-open` now takes `today, medicine, visit, qr, appointments, privacy, health, healthdenied, safety, safetyinfo, emergency, logincode`.

`-autologin <identifier>`, `-tab 0..4` (Today, Medicines, Records, Messages, More; `-open` picks the tab by itself), `-open ask` (the assistant), `-opensource 1` (with `-ask`, opens the first source), `-forceonb 1` (shows onboarding for a finished profile), `-open settings|rx|rxpdf`, `-take <medicine>`, `-ask "<question>"`, `-autovoice "<phrase>"` (fake speech), `-autoqr [record]` (also writes the code to Documents/last_qr.txt), `-book`, `-autosync -fakehealth 1`, `-seedhealth` (writes sample data into Apple Health), `-lang <code>`, `-noreminders 1`. They call the same code the buttons call, so a script can drive and check the app.

## Messages (phase 18)
Updates the doctor sends from the web app arrive in Messages (the Messages tab, or the banner on Today). `GET /api/patients/me/messages` every 60 seconds while the app is active, on open and on pull to refresh; opening one marks it read (`POST .../read`, optimistic, rolled back quietly on failure). The text is plain text only, never markup or a link. More has the unread count and the tab bar badge. Debug arguments: `-open messages` (the list), `-open messagedetail [-msgindex N]` (one message), `-fakemessages N` (N made up messages, 0, 3, 5 or 100, including a very long one, Hindi and Malayalam; nothing is sent to the API), `-signinid <identifier> -signincode <code>` (sign in with a code planted in the database, never asks the server to send one).

## Health data
Needs a real iPhone for real data. The app only reads six types (steps, heart rate, sleep, blood pressure, glucose, weight) and never writes. Apple Health authorization is a system sheet that must be tapped. The simulator can be filled with the debug `-seedhealth` or the Health app.

## Sign up and onboarding (phase 19)
Create account and I already have an account are on Welcome. Sign up is the same one time code as sign in; a new address gets a patient account and the API's `next_step` says which step comes next (about, body, avatar, health, notifications, done), so a killed app resumes in place. Illustrations are bundled SVGs from DiceBear Lorelei (CC0), made by `tools/gen_avatars.py`. Debug launch arguments: `-signup 1`, `-onbstep 1..6`, `-onbdraft "name,age,sex,height,weight"`, `-onbauto about,body,avatar,health-connect,health-notnow,notify-allow,notify-notnow,done` (presses those buttons itself), `-apidown 1` (profile fetch fails), `-open editprofile`, `-tab 4`.

## Ask Nirmaya (phase 21, spec 0036 section B)
Full screen: History, the serif title, Close. Empty state: the mascot, a greeting with your first name, "Talk hands free" and suggestion cards drawn from your own record (only groups you have data for). A conversation has pine bubbles on the right, white Nirmaya cards on the left (steps, Draft chip, Translated chip with Show English, numbered citation badges, Sources chips that open a sheet with the exact text), calm refusal cards, a rose emergency card with a large Call 112 button, and a floating composer (language, text, mic, send or hands free). The mic opens a dark pill with the live waveform, pause, cross and tick; hold also works. Hands free mode is the mascot and the waveform only, it listens, answers aloud and listens again. History is kept on the phone only (Application Support, file protection, wiped on sign out). Debug launch arguments: `-askdemo conv|long|steps|stepsdone|refusal|advice|emergency|translated|error|speaking|listening|voicemode|voicemodespeak|history|sources|empty` loads a canned conversation without calling the API, `-asktype "text"` fills the composer, `-asksheet source|history|historyreal` opens a sheet. Phase 63 adds the demos `punjabi` and `streaming` and the flags `-autovoicewav <path>` (a recorded 16 kHz mono wav goes through the real transcribe and run path) and `-readaloud 1`.

## Redesign (phase 60)
Design system: `Niramaya/Design/Kit/NirDepth.swift` (layered cards `nirLayered`, `NirHero`, `NirRing`, `NirSpark` and `NirBars` on Swift Charts, `NirMetricTile`, shimmer skeletons, the one bottom sheet `nirSheet` with `nirSheetFit`). Every colour in `NirColor` has a light and a dark value, the app follows the system appearance. The icon and the launch mark are drawn by `python3 tools/gen_icon.py` (Pillow). The static launch screen (`LaunchPine` plus `LaunchMark`) matches the first frame of `SplashView`.

Messages are conversations only (`GET /api/me/messages`, with the older per doctor list as a fallback); system items are the bell on Today (`NotificationsSheet`). Threads follow `RealtimeClient.events()`.

Debug launch arguments added: `-open dosesheet`, `-open notifications`, `-open thread` (with `-tab 3`), `-metric steps|heart_rate|sleep_hours|blood_pressure|blood_glucose|weight` (with `-open health`), `-fakeconvo 1` and `-fakenotifs 1` (in memory conversation and notifications, no server), `-injectmsg <s>`, `-injectseen <s>` and `-injectnotif <s>` (deliver a doctor message, a read receipt or a notification through the real event path after s seconds).

## Polish (phase 64)
Doses: any number can be ticked in any order, each with its own 5 second Undo timer (`DoseStore.pendingSends`); the toast only shows the latest. Swipe a dose right to take, left to skip (`nirSwipe`); swipe an unread notification right to mark it read. Today is hero, today's medicines, three quick actions, then the rest; Connections (desk devices) is gone from the patient app, who has access is under More > Who can see my data. More is grouped: Health and records, Sharing and access, Account. Debug launch arguments added: `-fakedoses N` (N made up doses, nothing goes to the server) and `-slowapi <ms>` (delay every dose call).

## Page templates (phase 66)
Every internal page is built from `Niramaya/Design/Kit/PageKit.swift`: `PageHeader` (title, one plain line, pine icon tile, chips), `SummaryHero` (the page's headline on deep pine, optional ring), `PageSection` and `RichRow` (icon tile, title, one line, state pill or chevron), `StatusStepper` (Sent, Accepted, Seen; Requested, Confirmed, Completed; Sent, Approved or Declined), `FriendlyEmpty` (drawn picture, one line of why, one button), plus `WrapLayout` (chips that wrap) and `pageStickyAction`. `NirGroup` headers now use the serif section style. Vaccinations show no due or overdue state on purpose: the API owns that, so the page shows dates and Draft or Confirmed only.

## Final pass (phase 68)
Lists on the emergency card and safety info are de-duplicated for display only (`Dedupe`, highest severity kept). Care plan is its own page (`-open careplan`). Document upload shows Choose, Uploading, Reading your report, Done, and what it read stays a Draft. Doses can be skipped with the same 5 second Undo as Taken. Debug launch arguments added: `-motionscale N` (slows page entrance animations so a screenshot can catch them) and `-printchanges 1` (logs why Today and Trends re-evaluate).
