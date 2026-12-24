-- Explicit Eastern midnight cutover from layout 5 to layout 7.
-- Do not run this until the updated client is available and verified, and only
-- after layout6_cutover.sql and event_ghost_runs.sql have been applied.
-- Replace the date with the first Eastern date that should publish
-- daily:YYYY-MM-DD:cv1:pv1:lv7. The date must be after today's Eastern date.
-- Layout 6 is not published. :lv7 is the wide-pipe board. Ghost uploads for it
-- need course version 26 and layout version 7.
-- The date must not already have a published challenge.
-- The already published challenge row is not rewritten.

select public.reefrun_approve_events_cutover('YYYY-MM-DD'::date);
