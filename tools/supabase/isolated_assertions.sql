-- Behavioral checks against the disposable database after the migration.
-- Raises at the end if any row is not ok. Does not touch a production project.

create temp table isolated_results (
	name text primary key,
	ok boolean not null,
	detail text not null default ''
);

insert into auth.users (id) values
	('11111111-1111-4111-8111-111111111111'),
	('22222222-2222-4222-8222-222222222222'),
	('44444444-4444-4444-8444-444444444444');

select set_config('reefrun.uid', '11111111-1111-4111-8111-111111111111', false);

insert into isolated_results (name, ok, detail)
select 'pgcrypto_digest',
	to_regprocedure('extensions.digest(bytea, text)') is not null,
	coalesce(to_regprocedure('extensions.digest(bytea, text)')::text, 'missing');

insert into isolated_results (name, ok, detail)
select 'submit_overload',
	to_regprocedure('public.submit_leaderboard_score(integer, text, text)') is not null
		and to_regprocedure('public.submit_leaderboard_score(integer, text)') is null,
	coalesce(to_regprocedure('public.submit_leaderboard_score(integer, text, text)')::text, 'missing');

insert into isolated_results (name, ok, detail)
select 'mission_recorder_kept',
	pg_get_functiondef('public.record_unlimited_mission_run(text, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer)'::regprocedure)
		like '%reefrun-isolated-mission-sentinel%',
	'body still contains the pre-migration sentinel';

insert into isolated_results (name, ok, detail)
select 'daily_index_replaced',
	to_regclass('public.leaderboard_scores_daily_challenge') is not null
		and to_regclass('public.leaderboard_scores_daily_period') is null
		and to_regclass('public.leaderboard_scores_player_period') is null
		and to_regclass('public.leaderboard_scores_unlimited_period') is not null,
	'four-column daily index is the only daily unique index';

insert into isolated_results (name, ok, detail)
select 'write_log_cascades_from_profile',
	exists (
		select 1
		from pg_constraint
		where conrelid = 'public.reefrun_write_log'::regclass
			and contype = 'f'
			and confrelid = 'public.profiles'::regclass
			and confdeltype = 'c'
	),
	'player_id references profiles on delete cascade';

insert into isolated_results (name, ok, detail)
select 'cutover_not_approved',
	(select layout_cutover_date is null from public.reefrun_release_config where id = 1),
	coalesce((select layout_cutover_date::text from public.reefrun_release_config where id = 1), 'null');

insert into isolated_results (name, ok, detail)
select 'unversioned_board',
	(select challenge_id not like '%:lv5' from public.reefrun_publish_today() limit 1),
	(select challenge_id from public.reefrun_publish_today() limit 1);

insert into isolated_results (name, ok, detail)
select 'authenticated_daily_select_only',
	has_table_privilege('authenticated', 'public.daily_challenges', 'select')
		and not has_table_privilege('authenticated', 'public.daily_challenges', 'insert')
		and not has_table_privilege('authenticated', 'public.daily_challenges', 'update')
		and not has_table_privilege('authenticated', 'public.daily_challenges', 'delete')
		and not has_table_privilege('anon', 'public.daily_challenges', 'select')
		and not has_table_privilege('anon', 'public.daily_challenges', 'insert'),
	'authenticated select, no client writes';

insert into isolated_results (name, ok, detail)
select 'client_cannot_execute_helpers',
	not has_function_privilege('authenticated', 'public.reefrun_require_user()', 'execute')
		and not has_function_privilege('anon', 'public.reefrun_publish_today()', 'execute')
		and has_function_privilege('authenticated', 'public.submit_leaderboard_score(integer, text, text)', 'execute')
		and not has_function_privilege('anon', 'public.submit_leaderboard_score(integer, text, text)', 'execute')
		and not has_table_privilege('authenticated', 'public.account_deletion_receipts', 'select')
		and not has_table_privilege('authenticated', 'public.ghost_runs', 'insert'),
	'approved RPCs only';

insert into isolated_results (name, ok, detail)
select 'rate_allow_locks_player_action',
	pg_get_functiondef('public.reefrun_rate_allow(uuid, text, integer, interval)'::regprocedure) like '%reefrun-rate%'
		and pg_get_functiondef('public.reefrun_rate_allow(uuid, text, integer, interval)'::regprocedure) like '%pg_advisory_xact_lock%',
	'transaction advisory lock';

insert into isolated_results (name, ok, detail)
select 'receipt_grants_match_roles',
	has_table_privilege('service_role', 'public.account_deletion_receipts', 'select')
		and has_table_privilege('service_role', 'public.account_deletion_receipts', 'insert')
		and has_table_privilege('service_role', 'public.account_deletion_receipts', 'update')
		and has_table_privilege('service_role', 'public.account_deletion_receipts', 'delete')
		and not has_table_privilege('anon', 'public.account_deletion_receipts', 'select')
		and not has_table_privilege('anon', 'public.account_deletion_receipts', 'insert')
		and not has_table_privilege('anon', 'public.account_deletion_receipts', 'update')
		and not has_table_privilege('anon', 'public.account_deletion_receipts', 'delete')
		and not has_table_privilege('authenticated', 'public.account_deletion_receipts', 'select')
		and not has_table_privilege('authenticated', 'public.account_deletion_receipts', 'insert')
		and not has_table_privilege('authenticated', 'public.account_deletion_receipts', 'update')
		and not has_table_privilege('authenticated', 'public.account_deletion_receipts', 'delete'),
	'local stand-in service_role; hosted role is the postflight on that project';

do $score$
declare
	v_week text;
	v_stored integer;
begin
	perform set_config('reefrun.uid', '11111111-1111-4111-8111-111111111111', true);
	perform public.submit_leaderboard_score(12, 'REEF');
	insert into isolated_results values (
		'first_submit_creates_profile_and_log',
		exists (
			select 1 from public.profiles
			where id = '11111111-1111-4111-8111-111111111111' and display_name = 'YOU'
		)
		and exists (
			select 1 from public.reefrun_write_log
			where player_id = '11111111-1111-4111-8111-111111111111'
				and action = 'submit_leaderboard_score'
		),
		'auth user had no profile before the submit'
	);
	select score into v_stored
	from public.leaderboard_scores
	where player_id = '11111111-1111-4111-8111-111111111111'::uuid
		and period = 'weekly';
	insert into isolated_results values ('two_argument_submit', v_stored = 12, coalesce(v_stored::text, 'none'));

	insert into auth.users (id) values ('33333333-3333-4333-8333-333333333333');
	insert into public.profiles (id, display_name)
	values ('33333333-3333-4333-8333-333333333333', 'KEPT');
	perform set_config('reefrun.uid', '33333333-3333-4333-8333-333333333333', true);
	perform public.submit_leaderboard_score(8, 'EEL');
	insert into isolated_results values (
		'existing_profile_unchanged_by_rate_log',
		(select display_name = 'KEPT' from public.profiles where id = '33333333-3333-4333-8333-333333333333')
		and exists (
			select 1 from public.reefrun_write_log
			where player_id = '33333333-3333-4333-8333-333333333333'
				and action = 'submit_leaderboard_score'
		),
		'display name stayed KEPT'
	);
	perform set_config('reefrun.uid', '11111111-1111-4111-8111-111111111111', true);

	perform public.submit_leaderboard_score(10, 'KELP');
	select score into v_stored
	from public.leaderboard_scores
	where player_id = '11111111-1111-4111-8111-111111111111'::uuid
		and period = 'weekly';
	insert into isolated_results values ('lower_score_does_not_replace', v_stored = 12, coalesce(v_stored::text, 'none'));

	begin
		perform public.submit_leaderboard_score(100, 'REEF', 'run-missing01');
		insert into isolated_results values ('named_run_must_exist', false, 'did not raise');
	exception when others then
		insert into isolated_results values ('named_run_must_exist', sqlerrm = 'mission run not recorded', sqlerrm);
	end;

	insert into public.daily_mission_run_log (player_id, run_id, pipes)
	values ('11111111-1111-4111-8111-111111111111', 'run-00000040', 40);

	begin
		perform public.submit_leaderboard_score(41, 'REEF', 'run-00000040');
		insert into isolated_results values ('score_cannot_exceed_recorded_pipes', false, 'did not raise');
	exception when others then
		insert into isolated_results values ('score_cannot_exceed_recorded_pipes', sqlerrm = 'score exceeds recorded run', sqlerrm);
	end;

	perform public.submit_leaderboard_score(40, 'REEF', 'run-00000040');
	select score into v_stored
	from public.leaderboard_scores
	where player_id = '11111111-1111-4111-8111-111111111111'::uuid
		and period = 'weekly';
	insert into isolated_results values ('recorded_run_score_accepted', v_stored = 40, coalesce(v_stored::text, 'none'));

	perform public.submit_leaderboard_score(20001, 'REEF', 'run-long-0001');
	select score into v_stored
	from public.leaderboard_scores
	where player_id = '11111111-1111-4111-8111-111111111111'::uuid
		and period = 'weekly';
	insert into isolated_results values ('long_run_without_mission_row', v_stored = 20001, coalesce(v_stored::text, 'none'));

	perform public.submit_leaderboard_score(57601, 'REEF');
	select score into v_stored
	from public.leaderboard_scores
	where player_id = '11111111-1111-4111-8111-111111111111'::uuid
		and period = 'weekly';
	insert into isolated_results values ('one_day_ceiling_accepted', v_stored = 57601, coalesce(v_stored::text, 'none'));

	begin
		perform public.submit_leaderboard_score(57602, 'REEF');
		insert into isolated_results values ('above_one_day_rejected', false, 'did not raise');
	exception when others then
		insert into isolated_results values ('above_one_day_rejected', sqlerrm = 'score out of range', sqlerrm);
	end;

	select period_key into v_week
	from public.leaderboard_scores
	where player_id = '11111111-1111-4111-8111-111111111111'::uuid
		and period = 'weekly';
	insert into isolated_results values (
		'weekly_monthly_stay_utc',
		v_week = to_char(date_trunc('week', timezone('utc', now())), 'YYYY-MM-DD')
			and exists (
				select 1 from public.leaderboard_scores
				where player_id = '11111111-1111-4111-8111-111111111111'::uuid
					and period = 'monthly'
					and period_key = to_char(timezone('utc', now()), 'YYYY-MM')
					and challenge_id is null
					and score = 57601
			),
		coalesce(v_week, 'none')
	);
end
$score$;

do $daily$
declare
	v_id text;
	v_attempt uuid;
	v_started boolean;
	v_reason text;
	v_score integer;
	v_duplicate boolean;
	v_claimed boolean;
	v_compatible boolean;
	v_old_started timestamptz;
	v_hist uuid;
	v_count integer;
	v_key uuid;
begin
	perform set_config('reefrun.uid', '22222222-2222-4222-8222-222222222222', true);
	select challenge_id into v_id from public.reefrun_publish_today() limit 1;

	select claimed, compatible into v_claimed, v_compatible
	from public.claim_daily_attempt('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa9'::uuid, 5);
	insert into isolated_results values (
		'layout5_claim_does_not_enter_unversioned_board',
		not v_claimed and not v_compatible and v_id not like '%:lv5'
			and not exists (
				select 1 from public.daily_attempts
				where idempotency_key = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa9'
			),
		coalesce(v_id, 'none')
	);

	select attempt_id, claimed into v_attempt, v_claimed
	from public.claim_daily_attempt('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1'::uuid);
	insert into isolated_results values (
		'legacy_claim_enters_unversioned_board',
		v_claimed and v_attempt is not null and v_id not like '%:lv5',
		coalesce(v_attempt::text, 'none')
	);

	select started, reason into v_started, v_reason
	from public.start_daily_attempt(v_attempt);
	insert into isolated_results values ('start_current_attempt', v_started and v_reason = 'started', coalesce(v_reason, 'none'));

	update public.daily_attempts
	set started_at = now() - interval '1.2 seconds'
	where id = v_attempt;

	begin
		perform public.finalize_daily_attempt(v_attempt, 100, 'REEF');
		insert into isolated_results values ('daily_score_above_elapsed_rejected', false, 'did not raise');
	exception when others then
		insert into isolated_results values ('daily_score_above_elapsed_rejected', sqlerrm = 'score exceeds cap', sqlerrm);
	end;

	select score, duplicate into v_score, v_duplicate
	from public.finalize_daily_attempt(v_attempt, 1, 'REEF');
	insert into isolated_results values ('daily_score_within_elapsed_accepted', v_score = 1 and not v_duplicate, coalesce(v_score::text, 'none'));

	select score, duplicate into v_score, v_duplicate
	from public.finalize_daily_attempt(v_attempt, 50, 'REEF');
	insert into isolated_results values ('daily_finalize_is_idempotent', v_score = 1 and v_duplicate, coalesce(v_score::text, 'none') || ' ' || v_duplicate::text);

	insert into public.daily_challenges (challenge_id, challenge_date, course_seed, course_version, physics_version)
	values ('daily:2000-01-01:cv1:pv1', '2000-01-01', 1, 1, 1);
	insert into public.profiles (id, display_name)
	values ('22222222-2222-4222-8222-222222222222', 'YOU')
	on conflict (id) do nothing;
	insert into public.daily_attempts (player_id, challenge_id, idempotency_key)
	values ('22222222-2222-4222-8222-222222222222', 'daily:2000-01-01:cv1:pv1', 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb1')
	returning id into v_hist;
	select reason into v_reason from public.start_daily_attempt(v_hist);
	insert into isolated_results values (
		'historical_unstarted_is_not_started',
		v_reason = 'obsolete_unstarted'
			and (select started_at is null from public.daily_attempts where id = v_hist),
		coalesce(v_reason, 'none')
	);

	insert into public.daily_attempts (player_id, challenge_id, idempotency_key, started_at)
	values (
		'22222222-2222-4222-8222-222222222222',
		'daily:2000-01-01:cv1:pv1',
		'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb2',
		'2000-01-01 12:00:00+00'
	)
	returning id, started_at into v_hist, v_old_started;
	select reason into v_reason from public.start_daily_attempt(v_hist);
	insert into isolated_results values (
		'historical_started_can_be_recovered',
		v_reason = 'recover'
			and (select started_at = v_old_started from public.daily_attempts where id = v_hist),
		coalesce(v_reason, 'none')
	);

	select score into v_score from public.finalize_daily_attempt(v_hist, 1, 'REEF');
	insert into isolated_results values ('historical_finalize_accepted', v_score = 1, coalesce(v_score::text, 'none'));

	-- Finalize already stored the unversioned 2000-01-01 row. A second
	-- challenge id for that same Eastern period must be allowed beside it.
	begin
		insert into public.leaderboard_scores (player_id, display_name, score, period, period_key, challenge_id)
		values ('22222222-2222-4222-8222-222222222222', 'REEF', 2, 'daily', '2000-01-01', 'daily:2000-01-01:cv1:pv1:lv5');
		insert into isolated_results
		select 'two_daily_challenge_ids_coexist', count(*) = 2, count(*)::text
		from public.leaderboard_scores
		where player_id = '22222222-2222-4222-8222-222222222222'::uuid
			and period = 'daily'
			and period_key = '2000-01-01';
	exception when others then
		insert into isolated_results values ('two_daily_challenge_ids_coexist', false, sqlerrm);
	end;
end
$daily$;

do $lives$
declare
	v_attempt uuid;
	v_claimed boolean;
	v_count integer;
	v_key uuid;
begin
	-- Layout 5 claims are refused on the unversioned board. The life cap is
	-- checked on the layout 5 board after this disposable cutover.
	update public.reefrun_release_config
	set layout_cutover_date = public.reefrun_eastern_date() - 1,
		approved_at = pg_catalog.now()
	where id = 1;
	perform set_config('reefrun.uid', '11111111-1111-4111-8111-111111111111', true);
	for v_key in
		select key from (values
			('cccccccc-cccc-4ccc-8ccc-ccccccccccc1'::uuid),
			('cccccccc-cccc-4ccc-8ccc-ccccccccccc2'::uuid),
			('cccccccc-cccc-4ccc-8ccc-ccccccccccc3'::uuid)
		) as keys(key)
	loop
		select attempt_id into v_attempt from public.claim_daily_attempt(v_key, 5);
		perform public.start_daily_attempt(v_attempt);
	end loop;
	select attempt_id, claimed into v_attempt, v_claimed
	from public.claim_daily_attempt('cccccccc-cccc-4ccc-8ccc-ccccccccccc4'::uuid, 5);
	select count(*) into v_count
	from public.daily_attempts as a
	join public.daily_challenges as c on c.challenge_id = a.challenge_id
	where a.player_id = '11111111-1111-4111-8111-111111111111'::uuid
		and c.challenge_date = public.reefrun_eastern_date()
		and a.started_at is not null;
	insert into isolated_results values (
		'three_lives_then_claim_refused',
		v_count = 3 and not v_claimed and v_attempt is null,
		'started=' || v_count::text || ' claimed=' || coalesce(v_claimed::text, 'null')
	);
end
$lives$;

do $ghost$
declare
	v_id text;
	v_seed bigint;
	v_day text;
	v_first jsonb;
	v_second jsonb;
	v_conflict jsonb;
	v_seen integer;
	v_layout integer;
begin
	perform set_config('reefrun.uid', '11111111-1111-4111-8111-111111111111', true);
	select challenge_id, course_seed, to_char(challenge_date, 'YYYY-MM-DD')
	into v_id, v_seed, v_day
	from public.reefrun_publish_today()
	limit 1;
	v_layout := case when v_id like '%:lv5' then 5 else 0 end;
	v_first := public.submit_ghost_run(
		'ghost-run-0001', v_id, v_seed, 1, 1, v_layout, 'REEF', 0, -1, array[1, 2], 3, 2
	);
	v_second := public.submit_ghost_run(
		'ghost-run-0001', v_id, v_seed, 1, 1, v_layout, 'REEF', 0, -1, array[1, 2], 3, 2
	);
	v_conflict := public.submit_ghost_run(
		'ghost-run-0001', v_id, v_seed, 1, 1, v_layout, 'REEF', 0, -1, array[1, 2], 3, 9
	);
	insert into isolated_results values (
		'ghost_upload_and_duplicate',
		(v_first->>'ok')::boolean and not (v_first->>'duplicate')::boolean
			and (v_second->>'ok')::boolean and (v_second->>'duplicate')::boolean,
		v_first::text || ' ' || v_second::text
	);
	insert into isolated_results values (
		'ghost_payload_conflict',
		not (v_conflict->>'ok')::boolean and v_conflict->>'reason' = 'payload_conflict',
		v_conflict::text
	);
	perform set_config('reefrun.uid', '22222222-2222-4222-8222-222222222222', true);
	select count(*) into v_seen
	from public.get_ghost_runs(v_id, v_seed, 1, 1, v_layout);
	insert into isolated_results values ('ghost_visible_to_other_player', v_seen = 1, v_seen::text);
	perform set_config('reefrun.uid', '11111111-1111-4111-8111-111111111111', true);
	select count(*) into v_seen
	from public.get_ghost_runs(v_id, v_seed, 1, 1, v_layout);
	insert into isolated_results values ('ghost_hidden_from_its_owner', v_seen = 0, v_seen::text);
end
$ghost$;

do $receipt$
declare
	v_hash text := repeat('ab', 32);
begin
	insert into public.account_deletion_receipts (receipt_hash, user_id)
	values (v_hash, '11111111-1111-4111-8111-111111111111');
	begin
		insert into public.account_deletion_receipts (receipt_hash, user_id)
		values (v_hash, '22222222-2222-4222-8222-222222222222');
		insert into isolated_results values ('receipt_hash_is_unique', false, 'second insert succeeded');
	exception when unique_violation then
		insert into isolated_results values ('receipt_hash_is_unique', true, '23505');
	end;
	begin
		insert into public.account_deletion_receipts (receipt_hash, user_id)
		values ('abcd', '11111111-1111-4111-8111-111111111111');
		insert into isolated_results values ('receipt_hash_must_be_64_hex', false, 'short hash inserted');
	exception when check_violation then
		insert into isolated_results values ('receipt_hash_must_be_64_hex', true, 'check');
	end;
	update public.account_deletion_receipts
	set confirmed_at = pg_catalog.now(), user_id = null
	where receipt_hash = v_hash;
	insert into isolated_results values (
		'confirmed_receipt_clears_user_id',
		exists (
			select 1 from public.account_deletion_receipts
			where receipt_hash = v_hash and user_id is null and confirmed_at is not null
		),
		v_hash
	);
end
$receipt$;

do $receipt_roles$
declare
	v_anon_denied boolean := false;
	v_auth_denied boolean := false;
	v_service_ok boolean := false;
	v_detail text := '';
begin
	begin
		execute 'set local role anon';
		perform 1 from public.account_deletion_receipts limit 1;
		v_detail := 'anon select succeeded';
	exception when insufficient_privilege then
		v_anon_denied := true;
		v_detail := sqlerrm;
	end;
	execute 'reset role';
	insert into isolated_results values ('anon_cannot_read_receipts', v_anon_denied, v_detail);

	begin
		execute 'set local role authenticated';
		perform 1 from public.account_deletion_receipts limit 1;
		v_detail := 'authenticated select succeeded';
	exception when insufficient_privilege then
		v_auth_denied := true;
		v_detail := sqlerrm;
	end;
	execute 'reset role';
	insert into isolated_results values ('authenticated_cannot_read_receipts', v_auth_denied, v_detail);

	begin
		execute 'set local role service_role';
		insert into public.account_deletion_receipts (receipt_hash, user_id)
		values (repeat('ef', 32), '11111111-1111-4111-8111-111111111111');
		v_service_ok := true;
		v_detail := 'inserted';
	exception when others then
		v_service_ok := false;
		v_detail := sqlerrm;
	end;
	execute 'reset role';
	insert into isolated_results values (
		'service_role_can_write_receipts',
		v_service_ok and exists (
			select 1 from public.account_deletion_receipts where receipt_hash = repeat('ef', 32)
		),
		v_detail
	);
end
$receipt_roles$;

do $token$
begin
	perform set_config('reefrun.uid', '99999999-9999-4999-8999-999999999999', true);
	begin
		insert into public.profiles (id, display_name)
		values ('99999999-9999-4999-8999-999999999999', 'NO');
		insert into isolated_results values ('stale_token_cannot_insert', false, 'insert succeeded');
	exception when others then
		insert into isolated_results values ('stale_token_cannot_insert', sqlerrm = 'account deleted', sqlerrm);
	end;

	begin
		perform public.record_unlimited_mission_run('run-stale01', 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0);
		insert into isolated_results values ('stale_token_blocks_security_definer_write', false, 'mission insert succeeded');
	exception when others then
		insert into isolated_results values ('stale_token_blocks_security_definer_write', sqlerrm = 'account deleted', sqlerrm);
	end;

	perform set_config('reefrun.uid', '11111111-1111-4111-8111-111111111111', true);
	update public.profiles set display_name = 'REEF' where id = '11111111-1111-4111-8111-111111111111';
	insert into isolated_results values (
		'live_user_can_update_profile',
		(select display_name = 'REEF' from public.profiles where id = '11111111-1111-4111-8111-111111111111'),
		'updated'
	);

	perform set_config('reefrun.uid', '', true);
	insert into public.profiles (id, display_name)
	values ('44444444-4444-4444-8444-444444444444', 'KEEP');
	insert into public.reefrun_write_log (player_id, action)
	values ('44444444-4444-4444-8444-444444444444', 'submit_leaderboard_score');
	delete from auth.users where id = '44444444-4444-4444-8444-444444444444';
	insert into isolated_results values (
		'service_role_cascade_deletes_profile',
		not exists (select 1 from public.profiles where id = '44444444-4444-4444-8444-444444444444'),
		'profile removed with auth.users'
	);
	insert into isolated_results values (
		'write_log_removed_with_account',
		not exists (
			select 1 from public.reefrun_write_log
			where player_id = '44444444-4444-4444-8444-444444444444'
		),
		'rate-limit rows removed with auth.users'
	);
end
$token$;

do $cutover$
declare
	v_id text;
	v_before integer;
	v_after integer;
	v_claimed boolean;
	v_compatible boolean;
begin
	update public.reefrun_release_config
	set layout_cutover_date = public.reefrun_eastern_date() - 1,
		approved_at = now()
	where id = 1;
	perform set_config('reefrun.uid', '11111111-1111-4111-8111-111111111111', true);
	select challenge_id into v_id from public.reefrun_publish_today() limit 1;
	select count(*) into v_before
	from public.daily_attempts
	where player_id = '11111111-1111-4111-8111-111111111111'::uuid
		and challenge_id = v_id;
	select claimed, compatible into v_claimed, v_compatible
	from public.claim_daily_attempt('dddddddd-dddd-4ddd-8ddd-ddddddddddd1'::uuid);
	select count(*) into v_after
	from public.daily_attempts
	where player_id = '11111111-1111-4111-8111-111111111111'::uuid
		and challenge_id = v_id;
	insert into isolated_results values (
		'old_claim_does_not_enter_layout5_board',
		v_id like '%:lv5' and not v_claimed and not v_compatible and v_before = v_after,
		coalesce(v_id, 'none') || ' before=' || v_before::text || ' after=' || v_after::text
	);
end
$cutover$;

select name, ok, detail
from isolated_results
order by name;

do $fail$
declare
	v_bad text;
begin
	select string_agg(name || '=' || detail, '; ' order by name)
	into v_bad
	from isolated_results
	where not ok;
	if v_bad is not null then
		raise exception 'isolated checks failed: %', v_bad;
	end if;
end
$fail$;
