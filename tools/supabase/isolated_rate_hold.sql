begin;
select set_config('reefrun.uid', '66666666-6666-4666-8666-666666666666', true);
select public.reefrun_rate_allow(
	'66666666-6666-4666-8666-666666666666'::uuid,
	'rate_probe',
	3,
	interval '10 minutes'
);
select pg_sleep(8);
commit;
