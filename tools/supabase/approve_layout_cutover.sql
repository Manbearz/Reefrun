-- Explicit Eastern midnight cutover. Do not run this with the migration.
-- Replace the date below with the first Eastern date that should publish
-- daily:YYYY-MM-DD:cv1:pv1:lv5. The date must be after today's Eastern date.
-- The already published challenge row is not rewritten.
-- Course version 1, physics version 1, and the pipe seed stay the same.

select public.reefrun_approve_layout_cutover('YYYY-MM-DD'::date);
