-- Two lives already started, plus two unstarted attempts for the race.
insert into auth.users (id)
values ('55555555-5555-4555-8555-555555555555')
on conflict (id) do nothing;

select set_config('reefrun.uid', '55555555-5555-4555-8555-555555555555', false);

select * from public.claim_daily_attempt('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee1'::uuid, 5);
select (public.start_daily_attempt(a.id)).reason
from public.daily_attempts as a
where a.idempotency_key = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee1';

select * from public.claim_daily_attempt('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee2'::uuid, 5);
select (public.start_daily_attempt(a.id)).reason
from public.daily_attempts as a
where a.idempotency_key = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee2';

-- Claim reuses one unstarted row, so the two racing attempts are inserted
-- directly. Both target the published challenge. The start function has to
-- allow only one of them once two lives are already started.
insert into public.daily_attempts (player_id, challenge_id, idempotency_key)
select '55555555-5555-4555-8555-555555555555', p.challenge_id, keys.key
from public.reefrun_publish_today() as p
cross join (values
	('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee3'::uuid),
	('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee4'::uuid)
) as keys(key);
