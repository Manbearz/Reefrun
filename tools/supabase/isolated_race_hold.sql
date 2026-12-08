begin;
select set_config('reefrun.uid', '55555555-5555-4555-8555-555555555555', true);
select (public.start_daily_attempt(a.id)).reason
from public.daily_attempts as a
where a.idempotency_key = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee3';
select pg_sleep(8);
commit;
