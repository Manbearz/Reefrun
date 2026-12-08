-- ReefRun release migration draft. Not a production migration.
-- Running this file stops before it changes anything.
-- Do not apply it until live_function_diagnostic.sql section 14 has been reviewed,
-- and do not apply the ghost section until section 1 has been reviewed.

do $$
begin
	raise exception
		'ReefRun release_migration_draft.sql is not a production migration. Do not apply it.';
end
$$;

-- The statements below are the design to merge into the live function bodies.
-- They are not final SQL. The live claim, finalize, and mission functions win
-- where this draft disagrees with them.

-- Daily identity, after the next Eastern midnight.
-- Keep course version 1, physics version 1, and derive_seed(date, course version).
-- The new challenge id is daily:<eastern date>:cv1:pv1:lv5.
-- Today's published row stays on daily:<date>:cv1:pv1 until that midnight.
-- Historical leaderboard rows stay on their existing period_key.
-- Pending attempts and finalized rows for the old id stay valid.
-- The one-argument claim must return incompatibility and insert nothing once
-- the published challenge id contains :lv5. A client that rejects the course
-- must not burn one of the three lives.
-- The replacement claim takes the layout version from the client and rejects
-- any value other than 5 before insert or start.
-- leaderboard_scores uniqueness for a daily row has to include challenge_id
-- before two challenge ids can share one Eastern date. Retrieval has to
-- filter on that challenge id. Confirm the live index in diagnostic section 7
-- before writing the replacement index.

-- Daily score bound, from the client course. Pipe spacing does not tighten.
-- First pipe at 1.8 seconds. Every later pipe at 1.5 seconds.
-- Deep Dive time is inside the server clock and scores no swim pipes.
-- A 24-hour scroll scores at most 57,599 pipes. A longer server-observed
-- attempt can score more. Do not apply a 24-hour absolute ceiling or the
-- 20,000 Daily Mission pipe cap.
-- Server rule for the first finalize of a daily attempt:
--   started_at is the server clock from start_daily_attempt, never the client
--   elapsed = now() - started_at
--   cap = floor(extract(epoch from elapsed) / 1.5) + 1
--   reject a missing started_at, a negative elapsed, score < 0, or score > cap
-- A later retry of that attempt returns the stored score and does not raise it.
-- The cap grows if finalization is delayed, so the delay does not reject a
-- score that was legal when the run ended. A modified client can still submit
-- any score inside the cap.
-- The extra pipe is slack for the server clock versus the first scored pipe.
-- A finalized row stays immutable. The same attempt id returns the stored
-- score and does not raise it.
-- A score inside the cap can still be submitted by a modified client.
-- Weekly and monthly rows have no server start clock. Use the same 7-day
-- per-run ceiling there until a start timestamp exists. That ceiling rejects
-- a single run longer than 7 days.
-- After section 13, revoke execute on obsolete overloads of claim, start,
-- finalize, and submit so an old signature cannot skip the layout or the cap.
-- Add a per-user submission rate limit on those writes. The exact limit waits
-- on the live function bodies so it does not cut off the three daily lives
-- or a legitimate finalize retry.

-- Ghosts. Run diagnostic section 1 first.
-- If a ghost relation exists, inspect its columns before changing it.
-- If none exists, the replacement for the open REST insert is a table the
-- client cannot write directly, plus one RPC:
--   player_id is auth.uid(), never the body
--   client_run_id is required and unique per player
--   the same client_run_id with the same payload returns the stored row
--   the same client_run_id with a different payload is rejected
--   flap_ticks must be non-decreasing, within the run, and bounded in length
--   score, seed, course version, and physics version must match the run
--   dive taps stay out of flap_ticks
-- Do not replay a quarantined upload that has no server run id.
-- Local ghost files stay on the device either way.

-- Deletion receipts. Create this only with the reviewed deletion migration.
-- The game does not get select, insert, update, or delete on it.
-- create table public.account_deletion_receipts (
--   receipt_key text primary key,
--   user_id uuid not null,
--   confirmed_at timestamptz,
--   created_at timestamptz not null default now()
-- );
-- revoke all on public.account_deletion_receipts from public, anon, authenticated;
--
-- Stale access tokens. deleteUser removes the auth user and cascades through
-- profiles. A JWT that was already issued can still pass PostgREST until it
-- expires, and auth.uid() still returns its subject.
-- After diagnostic section 8 lists every foreign key, add this predicate to
-- each player insert and update policy:
--   exists (select 1 from auth.users where id = auth.uid())
-- A missing auth user then cannot insert a replacement row.
-- Do not attach that predicate until section 8 and section 9 are reviewed,
-- because storage objects and any table without a cascading foreign key are
-- not confirmed.
