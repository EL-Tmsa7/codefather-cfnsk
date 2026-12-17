-- Deletes every room and every anonymous player at once. The project, the
-- tables and real (non-anonymous) accounts stay. Since 18 December nothing
-- is recorded (migration 20261218000000_no_recording.sql deletes rooms after
-- each match); this file cleared the matches kept before that.
-- Run by Ahmed only (SQL editor, or:
-- supabase db query --remote --file supabase/sql/delete_match_data.sql).
begin;
delete from public.rooms;            -- every room table follows (on delete cascade)
delete from auth.users where is_anonymous;
commit;
