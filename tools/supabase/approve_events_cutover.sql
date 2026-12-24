-- Explicit Eastern midnight cutover to layout 6. Do not run this until the
-- updated TestFlight client is available and verified, and only after
-- layout6_cutover.sql has been applied.
-- Replace the date with the first Eastern date that should publish
-- daily:YYYY-MM-DD:cv1:pv1:lv6. The date must be after today's Eastern date,
-- and that date must not already have a published challenge.
-- The already published challenge row is not rewritten.

select public.reefrun_approve_events_cutover('YYYY-MM-DD'::date);
