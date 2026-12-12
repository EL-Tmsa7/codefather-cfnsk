-- Deletes every room, match record and anonymous player (ط-1: the matches
-- are recorded for the experiment and deleted after the discussion).
-- Run by Ahmed only, after the discussion, in the SQL editor of the
-- project (or: supabase db query --file supabase/sql/delete_match_data.sql).
begin;
delete from public.rooms;            -- every room table follows (on delete cascade)
delete from auth.users where is_anonymous;
commit;
