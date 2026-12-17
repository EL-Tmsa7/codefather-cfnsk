# Supabase: the online rooms

The database of the online rooms. The host's phone runs the match; the database only passes the room between the phones while it is played.

| File | What it does | Test |
|---|---|---|
| `migrations/20261212000000_rooms.sql` | File 1: the room tables, row-level security (each phone reads only what its player may see), create, join, start, host hand-over, cancel, finish. | `tests/rooms_test.sql` |
| `migrations/20261218000000_no_recording.sql` | File 2: nothing is recorded. Display name instead of a real name, the host deletes the room after the end, the clean-up every 5 minutes. | `tests/purge_test.sql` |
| `sql/delete_match_data.sql` | Deletes every room and every anonymous player at once (run by hand; the tables and the project stay). | none |

## No recording

Online matches are not kept:

- The name a player types is a display name, stored only inside its room.
- About 20 seconds after the end, the host's phone deletes the room (`delete_room`); every room table goes with it (`on delete cascade`).
- `purge_rooms()` runs every 5 minutes (`pg_cron` job `purge-rooms`) and each time a room is created. It deletes an ended or cancelled room one minute after it closed, any room older than 3 hours (a phone was closed in the middle), and any anonymous player id with no room and no sign-in for 3 hours. Real (non-anonymous) accounts are never touched.

## Run locally

```powershell
npx supabase start
npx supabase test db
```

The live test of the online package (`../online/test/rooms_live_test.dart`) plays a whole room against this local server and checks the room is deleted after the end.
