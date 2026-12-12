# Codefather: Night of the Serial Killer

A Mafia game (15 players, 3 Mafia, one Detective, one Doctor) with a Dart simulation engine, a family of "judges" that help the village, and an Arabic Flutter app that plays a match on one phone or in an online room.

- `core/` the game engine, bots, judges, simulations and experiment runners, with tests.
- `app/` the Flutter app. See [`app/README.md`](app/README.md) for what it does and how to run it.
- `online/` the online-room package (Supabase), and `supabase/` the database, row-level security and its tests.
- `slides/` the discussion slides (CS313, discussion 123): [PDF](slides/Codefather_discussion_deck.pdf) and [PowerPoint](slides/Codefather_discussion_deck.pptx).
- `results/` the numbers behind every table of the report. `results/final/` holds the two summary CSV files (`experiments_7_judges_13_styles.csv`, `all_stages_summary.csv`) and the script that builds them.

## Test the game engine

From `core/`:

```powershell
dart pub get
dart test
```

## Run the app

From `app/` (an emulator or a phone, or `flutter run -d chrome`):

```powershell
flutter pub get
flutter run
```

## Reproduce the experiments

From `core/`, for example the final test of the judges over 13 Mafia styles:

```powershell
dart run bin/j5_experiments.dart final F5 --final
```

The commands, seeds and start sets of each table are written under the table in the report. Start sets never used for tuning are used for every final number.
