# Codefather app (Flutter)

The Arabic game app for **Codefather: Night of the Serial Killer**: 15 players, 3 Mafia, one Detective, one Doctor. A human or bot "judge" can help the village. The app plays a whole match on one phone, in an online room, or as an experiment.

It uses the Dart engine in [`../core`](../core) (rules, bots, judges) and the online package in [`../online`](../online).

## What is in the app

| Part | Where | What it does |
|---|---|---|
| Home and settings | `lib/screens/home.dart`, `settings.dart` | Start a one-phone match, create or join an online room, open the experiments, sound and vibration switches. |
| One-phone match | `lib/one_phone/` | Humans and bots on one phone: pick a character, role card, night, morning, 5-minute discussion with the closed sentences, ask the judge, vote, prison ballot after «مسكتكم», end with the real names. |
| Online rooms | `lib/online/`, `lib/screens/online_screens.dart`, `../supabase/` | Room with a 6-letter code, lobby, bots fill the room to 15, the host's phone runs the match, reconnect, host hand-over, spectators with emoji. Nothing is recorded: see [Privacy](#privacy-online-matches-are-not-recorded). |
| Experiments screen | `lib/screens/experiments.dart` | Three tabs: the saved table of seven judges over 13 Mafia styles, a live run on this device, and a replay that shows the judge's suspicion of every player. This is the only place where suspicion percentages are shown. |
| Judges in the game | `../core/lib/` | Scout, Informant and Codefather can be chosen in a room. Rookie, Mentor, Boss and Blind exist only for the comparison. |

## Run it

Needs Flutter (stable) and, for Android, an emulator or a phone.

```powershell
cd app
flutter pub get
flutter run                      # one-phone and experiments work with no setup
```

Web build (used for quick checks):

```powershell
flutter build web --release
```

Release APK for a phone:

```powershell
flutter build apk --release --split-per-abi --dart-define-from-file=.env
```

Windows desktop build (needs Visual Studio with the C++ desktop workload). The output is the whole `build/windows/x64/runner/Release` folder; keep the `.exe` beside its `data` folder and DLLs. The two `.ogg` ambience sounds do not play on Windows (the system player has no Ogg support); everything else works.

```powershell
flutter build windows --release --dart-define-from-file=.env
```

### Online rooms (optional)

Online rooms need a Supabase project. Copy `.env.example` to `.env` (never commit it), fill in `SUPABASE_URL` and `SUPABASE_KEY` (the publishable key), and build with `--dart-define-from-file=.env`. Without `.env` the app talks to a local server started with `npx supabase start` in the repository root (see [`../supabase/README.md`](../supabase/README.md)). Anonymous sign-in must be on.

### Privacy: online matches are not recorded

The app does not keep any online match:

- A player types a display name only (not a real name). It is shown in the lobby and at the end of the match, and it is stored only inside the room.
- The database holds a room only while it is played, so the phones stay in step. About 20 seconds after the end the host's phone deletes the room with everything in it (players, names, picks, inputs, match state, log, reactions).
- If a phone is closed in the middle, a clean-up on the server (every 5 minutes, and each time a room is created) deletes any ended or cancelled room after one minute and any room older than 3 hours.
- Each phone signs in anonymously (no account, no e-mail). An anonymous id with no room and no sign-in for 3 hours is deleted by the same clean-up.

The one-phone mode and the experiments screen send nothing to a server.

## Test

```powershell
cd ../core ; dart test           # engine, judges, bots
cd ../app  ; flutter analyze ; flutter test
```

At the end of Goal G5 the evidence was 138 core tests and 19 app tests passing and `flutter analyze` clean. Re-run them to confirm on your machine.

## Reproduce the numbers

The experiments screen shows saved results. They come from `../core/bin/j5_experiments.dart` and the files in `../results/j5/`. `../results/final/make_final_csv.py` builds the two summary CSV files, and `../results/j5/g5_export_table.py` regenerates `lib/screens/experiments_data.dart`. The commands and start sets behind each table are in the project report.

## Assets and licenses

Art, fonts, sounds and voices are listed with their licenses in [`assets/LICENSES.md`](assets/LICENSES.md).
