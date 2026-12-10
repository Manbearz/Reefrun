-- One slot left on the rate limit. Two sessions then call reefrun_rate_allow.
insert into auth.users (id)
values ('66666666-6666-4666-8666-666666666666')
on conflict (id) do nothing;

insert into public.profiles (id, display_name)
values ('66666666-6666-4666-8666-666666666666', 'RATE')
on conflict (id) do nothing;

insert into public.reefrun_write_log (player_id, action)
values
	('66666666-6666-4666-8666-666666666666', 'rate_probe'),
	('66666666-6666-4666-8666-666666666666', 'rate_probe');
