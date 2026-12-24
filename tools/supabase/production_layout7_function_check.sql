-- Read-only comparison of live compatibility functions. No player rows.

select jsonb_build_object(
	'event_ghost_submit_accepts_lv7', position(':lv7' in pg_get_functiondef('public.submit_event_ghost_run(text, text, bigint, integer, integer, integer, text, integer, integer, integer[], integer[], integer, integer)'::regprocedure)) > 0,
	'event_ghost_submit_accepts_26', position('p_course_version is not distinct from 26' in pg_get_functiondef('public.submit_event_ghost_run(text, text, bigint, integer, integer, integer, text, integer, integer, integer[], integer[], integer, integer)'::regprocedure)) > 0,
	'event_ghost_get_accepts_lv7', position(':lv7' in pg_get_functiondef('public.get_event_ghost_runs(text, bigint, integer, integer)'::regprocedure)) > 0,
	'event_ghost_get_accepts_26', position('p_course_version = 26' in pg_get_functiondef('public.get_event_ghost_runs(text, bigint, integer, integer)'::regprocedure)) > 0,
	'event_recorder_writes_corals', position('corals_started' in pg_get_functiondef('public.record_unlimited_mission_run(text, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer)'::regprocedure)) > 0,
	'claim_layout_args', pg_get_function_identity_arguments('public.claim_daily_attempt(uuid, integer, boolean)'::regprocedure),
	'claim_mentions_lv7', position('lv7' in pg_get_functiondef('public.claim_daily_attempt(uuid, integer, boolean)'::regprocedure)) > 0,
	'legacy_claim_rejects_versioned', position('client_incompatible' in pg_get_functiondef('public.claim_daily_attempt(uuid)'::regprocedure)) > 0,
	'submit_has_course_args', (
		select count(*) > 0
		from pg_proc as p
		join pg_namespace as n on n.oid = p.pronamespace
		where n.nspname = 'public'
			and p.proname = 'submit_leaderboard_score'
			and pg_get_function_identity_arguments(p.oid) like '%p_layout_version%'
	),
	'missions_91_131', (
		select coalesce(jsonb_agg(jsonb_build_object(
			'id', id, 'reward', reward, 'enabled', enabled, 'rule', rule, 'goal', goal
		) order by id), '[]'::jsonb)
		from public.mission_definitions
		where id between 91 and 131
	),
	'disabled_ids', (
		select coalesce(jsonb_agg(id order by id), '[]'::jsonb)
		from public.mission_definitions
		where not enabled
	)
) as check;
