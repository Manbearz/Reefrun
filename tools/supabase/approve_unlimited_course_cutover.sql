-- Approve the Unlimited course cutover. NOT APPLIED.
-- Run only after unlimited_course_leaderboard.sql has been applied and build 34
-- is available. Replace the timestamp with a future UTC Monday 00:00, or with
-- a future UTC month start when waiting for that boundary is practical.
-- Historical weekly and monthly rows stay stored. After this instant the
-- active boards show only layout 7 and course version 26.

select public.reefrun_approve_unlimited_course_cutover('YYYY-MM-DD 00:00:00+00'::timestamptz);
