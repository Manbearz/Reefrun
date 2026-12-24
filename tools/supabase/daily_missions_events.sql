-- Event daily missions. DO NOT RUN against production until this file is approved.
-- Layout 6 is not the live Daily layout. Shark Attack, Coral Caverns, and the
-- all-four-event missions can only be finished after that course is live.
-- Apply this together with that cutover. Do not run it from the game.
--
-- What this changes
--   Adds missions 91-131. Missions 1-90 stay as they are.
--   Rewards stay 5 / 10 / 20 and the 25 bonus. The daily claim cap stays 60.
--   The Eastern mission day stays America/New_York.
--   record_unlimited_mission_run gains event arguments. The four-argument and
--   twelve-argument calls still work and record zero event progress.
--   A completed event counts only when the client reports that the player
--   survived the whole event. Dodges, rocks, cavern time, and event coins
--   still count when the run ends in a death.
--   The same (player_id, run_id) cannot add progress twice. A repeated claim
--   stays idempotent on (player_id, mission_date, slot).
--   Deep Dive credit follows the client four-event cycle: the first dive can
--   open after 15 pipes, then one more dive for every further 15 pipes.
--   The live 12-argument recorder still uses the older pipe-30 cadence. This
--   file is what replaces that rule. Do not apply it until it is approved.
--
-- What this does not change
--   Existing progress, claims, coin balances, Daily Challenge, leaderboards,
--   and ghosts. A day that already has a mission set keeps that set.
--   New missions join the rotation on the next Eastern date with no set.

-- One transaction: if any statement fails, nothing changes.
begin;

alter table public.mission_definitions drop constraint if exists mission_definitions_id_check;
alter table public.mission_definitions drop constraint if exists mission_definitions_rule_check;

alter table public.mission_definitions
	add constraint mission_definitions_id_check check (id between 1 and 131);

alter table public.mission_definitions
	add constraint mission_definitions_rule_check check (rule in (
		'pipes_total', 'pipes_best', 'runs', 'survive_best',
		'coins_total', 'coin_runs', 'runs_at_least', 'window_sum',
		'dives_entered', 'dives_completed', 'dives_best', 'dive_seconds',
		'lanes_total', 'lanes_left', 'lanes_right',
		'obstacles_total', 'obstacles_best', 'mines_total',
		'sharks_dodged', 'harpoons_dodged', 'rocks_passed', 'coral_seconds',
		'shark_coins', 'coral_coins', 'dive_coins', 'harpoon_coins',
		'sharks_completed', 'corals_completed', 'harpoons_completed',
		'events_completed', 'events_variety', 'events_run_kinds'
	));

alter table public.daily_mission_progress
	add column if not exists sharks_dodged integer not null default 0,
	add column if not exists harpoons_dodged integer not null default 0,
	add column if not exists coral_seconds integer not null default 0,
	add column if not exists shark_coins integer not null default 0,
	add column if not exists coral_coins integer not null default 0,
	add column if not exists dive_coins integer not null default 0,
	add column if not exists harpoon_coins integer not null default 0,
	add column if not exists sharks_completed integer not null default 0,
	add column if not exists corals_completed integer not null default 0,
	add column if not exists harpoons_completed integer not null default 0,
	add column if not exists events_completed integer not null default 0,
	add column if not exists events_mask integer not null default 0,
	add column if not exists best_event_kinds integer not null default 0;

alter table public.daily_mission_run_log
	add column if not exists sharks_started integer not null default 0,
	add column if not exists sharks_completed integer not null default 0,
	add column if not exists sharks_dodged integer not null default 0,
	add column if not exists shark_coins integer not null default 0,
	add column if not exists harpoons_started integer not null default 0,
	add column if not exists harpoons_completed integer not null default 0,
	add column if not exists harpoons_dodged integer not null default 0,
	add column if not exists harpoon_coins integer not null default 0,
	add column if not exists corals_started integer not null default 0,
	add column if not exists corals_completed integer not null default 0,
	add column if not exists coral_seconds integer not null default 0,
	add column if not exists coral_coins integer not null default 0,
	add column if not exists dive_coins integer not null default 0,
	add column if not exists events_completed integer not null default 0,
	add column if not exists events_mask integer not null default 0,
	add column if not exists events_run_kinds integer not null default 0;

insert into public.mission_definitions (id, tier, family, description, reward, rule, goal, goal_b, enabled)
values
	(91, 'easy', 'shark_dodge', 'Dodge 4 sharks.', 5, 'sharks_dodged', 4, 0, true),
	(92, 'easy', 'harpoon_dodge', 'Dodge 6 harpoons.', 5, 'harpoons_dodged', 6, 0, true),
	(93, 'easy', 'dive_rocks', 'Pass 6 Deep Dive rocks.', 5, 'rocks_passed', 6, 0, true),
	(94, 'easy', 'coral_time', 'Survive 8 seconds in Coral Caverns.', 5, 'coral_seconds', 8, 0, true),
	(95, 'easy', 'shark_coins', 'Collect 2 coins in Shark Attack.', 5, 'shark_coins', 2, 0, true),
	(96, 'easy', 'coral_coins', 'Collect 3 coins in Coral Caverns.', 5, 'coral_coins', 3, 0, true),
	(97, 'easy', 'dive_coins', 'Collect 2 coins in a Deep Dive.', 5, 'dive_coins', 2, 0, true),
	(98, 'easy', 'harpoon_coins', 'Collect 2 coins during Harpoon.', 5, 'harpoon_coins', 2, 0, true),
	(99, 'easy', 'shark_complete', 'Survive a Shark Attack.', 5, 'sharks_completed', 1, 0, true),
	(100, 'easy', 'coral_complete', 'Survive Coral Caverns.', 5, 'corals_completed', 1, 0, true),
	(101, 'easy', 'harpoon_complete', 'Survive a Harpoon volley.', 5, 'harpoons_completed', 1, 0, true),
	(102, 'easy', 'event_count', 'Complete 3 events.', 5, 'events_completed', 3, 0, true),
	(103, 'easy', 'event_variety', 'Complete 2 different events.', 5, 'events_variety', 2, 0, true),
	(104, 'medium', 'shark_dodge', 'Dodge 12 sharks.', 10, 'sharks_dodged', 12, 0, true),
	(105, 'medium', 'harpoon_dodge', 'Dodge 18 harpoons.', 10, 'harpoons_dodged', 18, 0, true),
	(106, 'medium', 'dive_rocks', 'Pass 16 Deep Dive rocks.', 10, 'rocks_passed', 16, 0, true),
	(107, 'medium', 'coral_time', 'Survive 20 seconds in Coral Caverns.', 10, 'coral_seconds', 20, 0, true),
	(108, 'medium', 'shark_coins', 'Collect 6 coins in Shark Attack.', 10, 'shark_coins', 6, 0, true),
	(109, 'medium', 'coral_coins', 'Collect 8 coins in Coral Caverns.', 10, 'coral_coins', 8, 0, true),
	(110, 'medium', 'dive_coins', 'Collect 6 coins in Deep Dives.', 10, 'dive_coins', 6, 0, true),
	(111, 'medium', 'harpoon_coins', 'Collect 6 coins during Harpoon.', 10, 'harpoon_coins', 6, 0, true),
	(112, 'medium', 'shark_complete', 'Survive 2 Shark Attacks.', 10, 'sharks_completed', 2, 0, true),
	(113, 'medium', 'coral_complete', 'Survive Coral Caverns twice.', 10, 'corals_completed', 2, 0, true),
	(114, 'medium', 'harpoon_complete', 'Survive 3 Harpoon volleys.', 10, 'harpoons_completed', 3, 0, true),
	(115, 'medium', 'event_count', 'Complete 8 events.', 10, 'events_completed', 8, 0, true),
	(116, 'medium', 'event_variety', 'Complete 3 different events.', 10, 'events_variety', 3, 0, true),
	(117, 'medium', 'event_one_run', 'Complete 2 different events in one run.', 10, 'events_run_kinds', 2, 0, true),
	(118, 'hard', 'shark_dodge', 'Dodge 24 sharks.', 20, 'sharks_dodged', 24, 0, true),
	(119, 'hard', 'harpoon_dodge', 'Dodge 36 harpoons.', 20, 'harpoons_dodged', 36, 0, true),
	(120, 'hard', 'dive_rocks', 'Pass 36 Deep Dive rocks.', 20, 'rocks_passed', 36, 0, true),
	(121, 'hard', 'coral_time', 'Survive 40 seconds in Coral Caverns.', 20, 'coral_seconds', 40, 0, true),
	(122, 'hard', 'shark_coins', 'Collect 12 coins in Shark Attack.', 20, 'shark_coins', 12, 0, true),
	(123, 'hard', 'coral_coins', 'Collect 16 coins in Coral Caverns.', 20, 'coral_coins', 16, 0, true),
	(124, 'hard', 'dive_coins', 'Collect 12 coins in Deep Dives.', 20, 'dive_coins', 12, 0, true),
	(125, 'hard', 'harpoon_coins', 'Collect 12 coins during Harpoon.', 20, 'harpoon_coins', 12, 0, true),
	(126, 'hard', 'shark_complete', 'Survive 4 Shark Attacks.', 20, 'sharks_completed', 4, 0, true),
	(127, 'hard', 'coral_complete', 'Survive Coral Caverns 4 times.', 20, 'corals_completed', 4, 0, true),
	(128, 'hard', 'harpoon_complete', 'Survive 6 Harpoon volleys.', 20, 'harpoons_completed', 6, 0, true),
	(129, 'hard', 'event_count', 'Complete 16 events.', 20, 'events_completed', 16, 0, true),
	(130, 'hard', 'event_variety', 'Complete all four different events.', 20, 'events_variety', 4, 0, true),
	(131, 'hard', 'event_one_run', 'Complete all four events in one run.', 20, 'events_run_kinds', 4, 0, true)
on conflict (id) do update set
	tier = excluded.tier,
	family = excluded.family,
	description = excluded.description,
	reward = excluded.reward,
	rule = excluded.rule,
	goal = excluded.goal,
	goal_b = excluded.goal_b,
	enabled = excluded.enabled;

create or replace function public.reefrun_event_kind_count(p_mask integer)
returns integer
language sql
immutable
as $fn$
	select
		(case when coalesce(p_mask, 0) & 1 <> 0 then 1 else 0 end)
		+ (case when coalesce(p_mask, 0) & 2 <> 0 then 1 else 0 end)
		+ (case when coalesce(p_mask, 0) & 4 <> 0 then 1 else 0 end)
		+ (case when coalesce(p_mask, 0) & 8 <> 0 then 1 else 0 end);
$fn$;

create or replace function public.reefrun_mission_snapshot(
	p_rule text,
	p_goal integer,
	p_goal_b integer,
	p_pipes_total integer,
	p_runs integer,
	p_best_pipes integer,
	p_best_seconds integer,
	p_coins integer,
	p_coin_runs integer,
	p_dives_entered integer,
	p_dives_completed integer,
	p_best_dives integer,
	p_dive_seconds integer,
	p_lane_changes integer,
	p_lanes_left integer,
	p_lanes_right integer,
	p_obstacles integer,
	p_best_obstacles integer,
	p_mines integer,
	p_run_pipes integer[],
	p_sharks_dodged integer,
	p_harpoons_dodged integer,
	p_coral_seconds integer,
	p_shark_coins integer,
	p_coral_coins integer,
	p_dive_coins integer,
	p_harpoon_coins integer,
	p_sharks_completed integer,
	p_corals_completed integer,
	p_harpoons_completed integer,
	p_events_completed integer,
	p_events_mask integer,
	p_best_event_kinds integer
) returns jsonb
language plpgsql
immutable
set search_path = public
as $fn$
declare
	progress integer := 0;
	target integer := p_goal;
begin
	case p_rule
		when 'pipes_total' then progress := coalesce(p_pipes_total, 0);
		when 'pipes_best' then progress := coalesce(p_best_pipes, 0);
		when 'runs' then progress := coalesce(p_runs, 0);
		when 'survive_best' then progress := coalesce(p_best_seconds, 0);
		when 'coins_total' then progress := coalesce(p_coins, 0);
		when 'coin_runs' then progress := coalesce(p_coin_runs, 0);
		when 'runs_at_least' then
			progress := public.reefrun_count_at_least(p_run_pipes, p_goal);
			target := p_goal_b;
		when 'window_sum' then
			progress := public.reefrun_window_sum(p_run_pipes, p_goal_b);
			target := p_goal;
		when 'dives_entered' then progress := coalesce(p_dives_entered, 0);
		when 'dives_completed' then progress := coalesce(p_dives_completed, 0);
		when 'dives_best' then progress := coalesce(p_best_dives, 0);
		when 'dive_seconds' then progress := coalesce(p_dive_seconds, 0);
		when 'lanes_total' then progress := coalesce(p_lane_changes, 0);
		when 'lanes_left' then progress := coalesce(p_lanes_left, 0);
		when 'lanes_right' then progress := coalesce(p_lanes_right, 0);
		when 'obstacles_total' then progress := coalesce(p_obstacles, 0);
		when 'obstacles_best' then progress := coalesce(p_best_obstacles, 0);
		when 'mines_total' then progress := coalesce(p_mines, 0);
		when 'sharks_dodged' then progress := coalesce(p_sharks_dodged, 0);
		when 'harpoons_dodged' then progress := coalesce(p_harpoons_dodged, 0);
		when 'rocks_passed' then progress := coalesce(p_obstacles, 0);
		when 'coral_seconds' then progress := coalesce(p_coral_seconds, 0);
		when 'shark_coins' then progress := coalesce(p_shark_coins, 0);
		when 'coral_coins' then progress := coalesce(p_coral_coins, 0);
		when 'dive_coins' then progress := coalesce(p_dive_coins, 0);
		when 'harpoon_coins' then progress := coalesce(p_harpoon_coins, 0);
		when 'sharks_completed' then progress := coalesce(p_sharks_completed, 0);
		when 'corals_completed' then progress := coalesce(p_corals_completed, 0);
		when 'harpoons_completed' then progress := coalesce(p_harpoons_completed, 0);
		when 'events_completed' then progress := coalesce(p_events_completed, 0);
		when 'events_variety' then progress := public.reefrun_event_kind_count(p_events_mask);
		when 'events_run_kinds' then progress := coalesce(p_best_event_kinds, 0);
		else progress := 0;
	end case;
	return pg_catalog.jsonb_build_object(
		'progress', progress,
		'goal', target,
		'complete', target > 0 and progress >= target
	);
end;
$fn$;

create or replace function public.reefrun_daily_mission_board(p_uid uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
	today date := (pg_catalog.timezone('America/New_York', pg_catalog.now()))::date;
	set_row public.daily_mission_sets;
	pipes_total integer := 0;
	runs_completed integer := 0;
	best_pipes integer := 0;
	best_seconds integer := 0;
	gameplay_coins integer := 0;
	coin_runs integer := 0;
	run_pipes integer[] := '{}';
	dives_entered integer := 0;
	dives_completed integer := 0;
	best_dives integer := 0;
	dive_seconds integer := 0;
	lane_changes integer := 0;
	lanes_left integer := 0;
	lanes_right integer := 0;
	obstacles_dodged integer := 0;
	best_obstacles integer := 0;
	mines_passed integer := 0;
	sharks_dodged integer := 0;
	harpoons_dodged integer := 0;
	coral_seconds integer := 0;
	shark_coins integer := 0;
	coral_coins integer := 0;
	dive_coins integer := 0;
	harpoon_coins integer := 0;
	sharks_completed integer := 0;
	corals_completed integer := 0;
	harpoons_completed integer := 0;
	events_completed integer := 0;
	events_mask integer := 0;
	best_event_kinds integer := 0;
	slots jsonb := '[]'::jsonb;
	slot_name text;
	mid integer;
	def public.mission_definitions;
	snap jsonb;
	was_claimed boolean;
	claimed_slots integer := 0;
	bonus_claimed boolean := false;
	reward_total integer := 0;
begin
	if p_uid is null or p_uid is distinct from auth.uid() then
		return pg_catalog.jsonb_build_object('ok', false, 'reason', 'not_authenticated');
	end if;
	insert into public.profiles (id, display_name)
	values (p_uid, 'YOU')
	on conflict (id) do nothing;
	set_row := public.reefrun_ensure_daily_mission_set(today);
	select p.pipes_total, p.runs_completed, p.best_pipes, p.best_seconds,
		p.gameplay_coins, p.coin_runs, p.run_pipes,
		p.dives_entered, p.dives_completed, p.best_dives, p.dive_seconds,
		p.lane_changes, p.lanes_left, p.lanes_right,
		p.obstacles_dodged, p.best_obstacles, p.mines_passed,
		p.sharks_dodged, p.harpoons_dodged, p.coral_seconds,
		p.shark_coins, p.coral_coins, p.dive_coins, p.harpoon_coins,
		p.sharks_completed, p.corals_completed, p.harpoons_completed,
		p.events_completed, p.events_mask, p.best_event_kinds
	into pipes_total, runs_completed, best_pipes, best_seconds,
		gameplay_coins, coin_runs, run_pipes,
		dives_entered, dives_completed, best_dives, dive_seconds,
		lane_changes, lanes_left, lanes_right,
		obstacles_dodged, best_obstacles, mines_passed,
		sharks_dodged, harpoons_dodged, coral_seconds,
		shark_coins, coral_coins, dive_coins, harpoon_coins,
		sharks_completed, corals_completed, harpoons_completed,
		events_completed, events_mask, best_event_kinds
	from public.daily_mission_progress as p
	where p.player_id = p_uid and p.mission_date = today;
	if not found then
		pipes_total := 0;
		runs_completed := 0;
		best_pipes := 0;
		best_seconds := 0;
		gameplay_coins := 0;
		coin_runs := 0;
		run_pipes := '{}';
		dives_entered := 0;
		dives_completed := 0;
		best_dives := 0;
		dive_seconds := 0;
		lane_changes := 0;
		lanes_left := 0;
		lanes_right := 0;
		obstacles_dodged := 0;
		best_obstacles := 0;
		mines_passed := 0;
		sharks_dodged := 0;
		harpoons_dodged := 0;
		coral_seconds := 0;
		shark_coins := 0;
		coral_coins := 0;
		dive_coins := 0;
		harpoon_coins := 0;
		sharks_completed := 0;
		corals_completed := 0;
		harpoons_completed := 0;
		events_completed := 0;
		events_mask := 0;
		best_event_kinds := 0;
	end if;

	foreach slot_name in array array['easy', 'medium', 'hard'] loop
		mid := case slot_name
			when 'easy' then set_row.easy_id
			when 'medium' then set_row.medium_id
			else set_row.hard_id
		end;
		select * into def from public.mission_definitions where id = mid;
		snap := public.reefrun_mission_snapshot(
			def.rule, def.goal, def.goal_b,
			pipes_total, runs_completed, best_pipes, best_seconds,
			gameplay_coins, coin_runs,
			dives_entered, dives_completed, best_dives, dive_seconds,
			lane_changes, lanes_left, lanes_right,
			obstacles_dodged, best_obstacles, mines_passed,
			run_pipes,
			sharks_dodged, harpoons_dodged, coral_seconds,
			shark_coins, coral_coins, dive_coins, harpoon_coins,
			sharks_completed, corals_completed, harpoons_completed,
			events_completed, events_mask, best_event_kinds
		);
		select exists (
			select 1
			from public.daily_mission_claims as c
			where c.player_id = p_uid
				and c.mission_date = today
				and c.slot = slot_name
		) into was_claimed;
		if was_claimed then
			claimed_slots := claimed_slots + 1;
		end if;
		slots := slots || pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
			'slot', slot_name,
			'mission_id', mid,
			'description', def.description,
			'reward', case slot_name when 'easy' then 5 when 'medium' then 10 else 20 end,
			'progress', snap -> 'progress',
			'goal', snap -> 'goal',
			'complete', snap -> 'complete',
			'claimed', was_claimed
		));
	end loop;

	select exists (
		select 1
		from public.daily_mission_claims as c
		where c.player_id = p_uid
			and c.mission_date = today
			and c.slot = 'bonus'
	) into bonus_claimed;
	select p.mission_reward_coins into reward_total
	from public.profiles as p
	where p.id = p_uid;

	return pg_catalog.jsonb_build_object(
		'ok', true,
		'mission_date', today,
		'server_now', extract(epoch from pg_catalog.now())::bigint,
		'resets_at', extract(epoch from ((today + 1)::timestamp at time zone 'America/New_York'))::bigint,
		'mission_reward_coins', coalesce(reward_total, 0),
		'granted_now', 0,
		'slots', slots,
		'bonus', pg_catalog.jsonb_build_object(
			'reward', 25,
			'progress', claimed_slots,
			'goal', 3,
			'unlocked', claimed_slots = 3,
			'complete', claimed_slots = 3 and not bonus_claimed,
			'claimed', bonus_claimed,
			'description', 'COMPLETE ALL 3'
		)
	);
end;
$fn$;

create or replace function public.claim_daily_mission(p_slot text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
	uid uuid := auth.uid();
	today date := (pg_catalog.timezone('America/New_York', pg_catalog.now()))::date;
	set_row public.daily_mission_sets;
	reward integer := 0;
	mid integer := null;
	complete boolean := false;
	existing_sum integer := 0;
	pipes_total integer := 0;
	runs_completed integer := 0;
	best_pipes integer := 0;
	best_seconds integer := 0;
	gameplay_coins integer := 0;
	coin_runs integer := 0;
	run_pipes integer[] := '{}';
	dives_entered integer := 0;
	dives_completed integer := 0;
	best_dives integer := 0;
	dive_seconds integer := 0;
	lane_changes integer := 0;
	lanes_left integer := 0;
	lanes_right integer := 0;
	obstacles_dodged integer := 0;
	best_obstacles integer := 0;
	mines_passed integer := 0;
	sharks_dodged integer := 0;
	harpoons_dodged integer := 0;
	coral_seconds integer := 0;
	shark_coins integer := 0;
	coral_coins integer := 0;
	dive_coins integer := 0;
	harpoon_coins integer := 0;
	sharks_completed integer := 0;
	corals_completed integer := 0;
	harpoons_completed integer := 0;
	events_completed integer := 0;
	events_mask integer := 0;
	best_event_kinds integer := 0;
	def public.mission_definitions;
	snap jsonb;
	board jsonb;
	wrote integer := 0;
begin
	if uid is null then
		return pg_catalog.jsonb_build_object('ok', false, 'reason', 'not_authenticated');
	end if;
	if p_slot is null or p_slot not in ('easy', 'medium', 'hard', 'bonus') then
		return pg_catalog.jsonb_build_object('ok', false, 'reason', 'bad_slot');
	end if;

	perform pg_advisory_xact_lock(872342, hashtext(uid::text || today::text));
	insert into public.profiles (id, display_name) values (uid, 'YOU') on conflict (id) do nothing;
	perform 1 from public.profiles where id = uid for update;
	set_row := public.reefrun_ensure_daily_mission_set(today);

	select p.pipes_total, p.runs_completed, p.best_pipes, p.best_seconds,
		p.gameplay_coins, p.coin_runs, p.run_pipes,
		p.dives_entered, p.dives_completed, p.best_dives, p.dive_seconds,
		p.lane_changes, p.lanes_left, p.lanes_right,
		p.obstacles_dodged, p.best_obstacles, p.mines_passed,
		p.sharks_dodged, p.harpoons_dodged, p.coral_seconds,
		p.shark_coins, p.coral_coins, p.dive_coins, p.harpoon_coins,
		p.sharks_completed, p.corals_completed, p.harpoons_completed,
		p.events_completed, p.events_mask, p.best_event_kinds
	into pipes_total, runs_completed, best_pipes, best_seconds,
		gameplay_coins, coin_runs, run_pipes,
		dives_entered, dives_completed, best_dives, dive_seconds,
		lane_changes, lanes_left, lanes_right,
		obstacles_dodged, best_obstacles, mines_passed,
		sharks_dodged, harpoons_dodged, coral_seconds,
		shark_coins, coral_coins, dive_coins, harpoon_coins,
		sharks_completed, corals_completed, harpoons_completed,
		events_completed, events_mask, best_event_kinds
	from public.daily_mission_progress as p
	where p.player_id = uid and p.mission_date = today;

	if p_slot = 'bonus' then
		reward := 25;
		select count(*) = 3 into complete
		from public.daily_mission_claims as c
		where c.player_id = uid
			and c.mission_date = today
			and c.slot in ('easy', 'medium', 'hard');
	else
		reward := case p_slot when 'easy' then 5 when 'medium' then 10 else 20 end;
		mid := case p_slot
			when 'easy' then set_row.easy_id
			when 'medium' then set_row.medium_id
			else set_row.hard_id
		end;
		select * into def from public.mission_definitions where id = mid;
		snap := public.reefrun_mission_snapshot(
			def.rule, def.goal, def.goal_b,
			pipes_total, runs_completed, best_pipes, best_seconds,
			gameplay_coins, coin_runs,
			dives_entered, dives_completed, best_dives, dive_seconds,
			lane_changes, lanes_left, lanes_right,
			obstacles_dodged, best_obstacles, mines_passed,
			run_pipes,
			sharks_dodged, harpoons_dodged, coral_seconds,
			shark_coins, coral_coins, dive_coins, harpoon_coins,
			sharks_completed, corals_completed, harpoons_completed,
			events_completed, events_mask, best_event_kinds
		);
		complete := coalesce((snap ->> 'complete')::boolean, false);
	end if;

	if not complete then
		board := public.reefrun_daily_mission_board(uid);
		return board || pg_catalog.jsonb_build_object(
			'ok', false, 'reason', 'incomplete', 'granted_now', 0
		);
	end if;

	select coalesce(sum(coins), 0) into existing_sum
	from public.daily_mission_claims
	where player_id = uid and mission_date = today;
	if existing_sum + reward > 60 then
		board := public.reefrun_daily_mission_board(uid);
		return board || pg_catalog.jsonb_build_object(
			'ok', false, 'reason', 'cap', 'granted_now', 0
		);
	end if;

	insert into public.daily_mission_claims (player_id, mission_date, slot, coins, mission_id)
	values (uid, today, p_slot, reward, mid)
	on conflict (player_id, mission_date, slot) do nothing;
	get diagnostics wrote = row_count;
	if wrote = 0 then
		board := public.reefrun_daily_mission_board(uid);
		return board || pg_catalog.jsonb_build_object('granted_now', 0, 'reason', 'already');
	end if;

	update public.profiles
	set mission_reward_coins = mission_reward_coins + reward
	where id = uid;
	get diagnostics wrote = row_count;
	if wrote <> 1 then
		raise exception 'daily mission reward was not credited';
	end if;

	board := public.reefrun_daily_mission_board(uid);
	return board || pg_catalog.jsonb_build_object('granted_now', reward, 'reason', 'claimed');
end;
$fn$;

drop function if exists public.record_unlimited_mission_run(
	text, integer, integer, integer,
	integer, integer, integer,
	integer, integer, integer,
	integer, integer
);

create or replace function public.record_unlimited_mission_run(
	p_run_id text,
	p_pipes integer,
	p_seconds integer,
	p_gameplay_coins integer,
	p_dives_entered integer,
	p_dives_completed integer,
	p_dive_seconds integer,
	p_lane_changes integer,
	p_lanes_left integer,
	p_lanes_right integer,
	p_obstacles integer,
	p_mines integer,
	-- No defaults here. A default would let the 4 and 12 argument calls that
	-- shipped builds still make match this function too, and Postgres would
	-- refuse them as "not unique".
	p_sharks_started integer,
	p_sharks_completed integer,
	p_sharks_dodged integer,
	p_shark_coins integer,
	p_harpoons_started integer,
	p_harpoons_completed integer,
	p_harpoons_dodged integer,
	p_harpoon_coins integer,
	p_corals_started integer,
	p_corals_completed integer,
	p_coral_seconds integer,
	p_coral_coins integer,
	p_dive_coins integer,
	p_events_completed integer,
	p_events_mask integer,
	p_events_run_kinds integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
	uid uuid := auth.uid();
	today date := (pg_catalog.timezone('America/New_York', pg_catalog.now()))::date;
	board jsonb;
	wrote integer := 0;
	scheduled_dives integer := 0;
	short_limit integer := 0;
	long_limit integer := 0;
	event_coin_total integer := 0;
	timed_events integer := 0;
	expect_mask integer := 0;
begin
	if uid is null then
		return pg_catalog.jsonb_build_object('ok', false, 'reason', 'not_authenticated');
	end if;
	if p_pipes is not null and p_pipes >= 15 then
		scheduled_dives := 1 + (p_pipes - 15) / 15;
	end if;
	event_coin_total := coalesce(p_shark_coins, 0) + coalesce(p_coral_coins, 0) + coalesce(p_dive_coins, 0) + coalesce(p_harpoon_coins, 0);
	timed_events := coalesce(p_sharks_started, 0) + coalesce(p_corals_started, 0) + coalesce(p_harpoons_started, 0);
	if p_pipes is not null and p_pipes < 80 then
		short_limit := floor(
			1.8::numeric + p_pipes * 1.5 + 12 + 12 * (p_pipes / 20)
		)::integer + 28 * coalesce(p_dives_entered, 0) + 40 * timed_events;
	end if;
	if p_pipes is not null and p_pipes > 80 then
		long_limit := floor(
			1.8::numeric + p_pipes * 1.5 + 12 + 12 * (p_pipes / 20)
		)::integer + 28 * coalesce(p_dives_entered, 0) + 40 * timed_events;
	end if;
	if coalesce(p_harpoons_completed, 0) > 0 then
		expect_mask := expect_mask | 1;
	end if;
	if coalesce(p_dives_completed, 0) > 0 then
		expect_mask := expect_mask | 2;
	end if;
	if coalesce(p_sharks_completed, 0) > 0 then
		expect_mask := expect_mask | 4;
	end if;
	if coalesce(p_corals_completed, 0) > 0 then
		expect_mask := expect_mask | 8;
	end if;
	if p_run_id is null or p_run_id !~ '^[A-Za-z0-9_-]{8,80}$'
		or p_pipes is null or p_pipes < 0 or p_pipes > 20000
		or p_seconds is null or p_seconds < 0 or p_seconds > 86400
		or p_gameplay_coins is null or p_gameplay_coins < 0
		or event_coin_total > p_gameplay_coins
		or p_gameplay_coins > (p_pipes / 5) + event_coin_total
		or (p_pipes > 0 and p_seconds < (p_pipes - 1))
		or p_dives_entered is null or p_dives_completed is null
		or p_dive_seconds is null or p_lane_changes is null
		or p_lanes_left is null or p_lanes_right is null
		or p_obstacles is null or p_mines is null
		or p_dives_entered < 0 or p_dives_completed < 0
		or p_dive_seconds < 0 or p_lane_changes < 0
		or p_lanes_left < 0 or p_lanes_right < 0
		or p_obstacles < 0 or p_mines < 0
		or p_dives_completed > p_dives_entered
		or p_dive_seconds > p_dives_entered * 20
		or p_lanes_left + p_lanes_right <> p_lane_changes
		or p_mines > p_obstacles
		or p_dives_entered > scheduled_dives
		or p_obstacles > greatest(80, p_dives_entered * 30)
		or p_lane_changes > greatest(400, p_dives_entered * 160)
		or (p_dives_entered = 0 and (
			p_dives_completed > 0 or p_dive_seconds > 0
			or p_lane_changes > 0 or p_obstacles > 0
		))
		or p_sharks_started is null or p_sharks_completed is null or p_sharks_dodged is null or p_shark_coins is null
		or p_harpoons_started is null or p_harpoons_completed is null or p_harpoons_dodged is null or p_harpoon_coins is null
		or p_corals_started is null or p_corals_completed is null or p_coral_seconds is null or p_coral_coins is null
		or p_dive_coins is null or p_events_completed is null or p_events_mask is null or p_events_run_kinds is null
		or p_sharks_started < 0 or p_sharks_completed < 0 or p_sharks_dodged < 0 or p_shark_coins < 0
		or p_harpoons_started < 0 or p_harpoons_completed < 0 or p_harpoons_dodged < 0 or p_harpoon_coins < 0
		or p_corals_started < 0 or p_corals_completed < 0 or p_coral_seconds < 0 or p_coral_coins < 0
		or p_dive_coins < 0 or p_events_completed < 0 or p_events_mask < 0 or p_events_run_kinds < 0
		or p_sharks_completed > p_sharks_started
		or p_harpoons_completed > p_harpoons_started
		or p_corals_completed > p_corals_started
		or p_sharks_dodged > p_sharks_started * 80
		or p_shark_coins > p_sharks_started * 36
		or p_harpoons_dodged > p_harpoons_started * 120
		or p_harpoon_coins > p_harpoons_started * 20
		or p_coral_seconds > p_corals_started * 20
		or p_coral_coins > p_corals_started * 28
		or p_dive_coins > p_dives_entered * 20
		or (p_sharks_started = 0 and (p_sharks_completed > 0 or p_sharks_dodged > 0 or p_shark_coins > 0))
		or (p_harpoons_started = 0 and (p_harpoons_completed > 0 or p_harpoons_dodged > 0 or p_harpoon_coins > 0))
		or (p_corals_started = 0 and (p_corals_completed > 0 or p_coral_seconds > 0 or p_coral_coins > 0))
		or (p_dives_entered = 0 and p_dive_coins > 0)
		or p_events_mask <> expect_mask
		or p_events_completed <> (p_sharks_completed + p_harpoons_completed + p_corals_completed + p_dives_completed)
		or p_events_run_kinds <> public.reefrun_event_kind_count(p_events_mask)
		or (p_sharks_started + p_harpoons_started + p_corals_started + p_dives_entered) > greatest(8, p_pipes + 4)
		or (p_pipes < 80 and p_seconds > short_limit)
		or (p_pipes <= 80 and p_seconds > 1800)
		or (p_pipes > 80 and p_seconds > long_limit)
	then
		return pg_catalog.jsonb_build_object('ok', false, 'reason', 'rejected', 'accepted', false);
	end if;

	perform pg_advisory_xact_lock(872342, hashtext(uid::text || today::text));
	insert into public.profiles (id, display_name) values (uid, 'YOU') on conflict (id) do nothing;
	perform 1 from public.profiles where id = uid for update;

	insert into public.daily_mission_run_log (
		player_id, run_id, mission_date, pipes, seconds, gameplay_coins,
		dives_entered, dives_completed, dive_seconds,
		lane_changes, lanes_left, lanes_right, obstacles, mines,
		sharks_started, sharks_completed, sharks_dodged, shark_coins,
		harpoons_started, harpoons_completed, harpoons_dodged, harpoon_coins,
		corals_started, corals_completed, coral_seconds, coral_coins,
		dive_coins, events_completed, events_mask, events_run_kinds
	) values (
		uid, p_run_id, today, p_pipes, p_seconds, p_gameplay_coins,
		p_dives_entered, p_dives_completed, p_dive_seconds,
		p_lane_changes, p_lanes_left, p_lanes_right, p_obstacles, p_mines,
		p_sharks_started, p_sharks_completed, p_sharks_dodged, p_shark_coins,
		p_harpoons_started, p_harpoons_completed, p_harpoons_dodged, p_harpoon_coins,
		p_corals_started, p_corals_completed, p_coral_seconds, p_coral_coins,
		p_dive_coins, p_events_completed, p_events_mask, p_events_run_kinds
	)
	on conflict (player_id, run_id) do nothing;
	get diagnostics wrote = row_count;
	if wrote = 0 then
		board := public.reefrun_daily_mission_board(uid);
		return board || pg_catalog.jsonb_build_object('reason', 'duplicate', 'accepted', false);
	end if;

	insert into public.daily_mission_progress (
		player_id, mission_date, pipes_total, runs_completed, best_pipes,
		best_seconds, gameplay_coins, coin_runs, run_pipes,
		dives_entered, dives_completed, best_dives, dive_seconds,
		lane_changes, lanes_left, lanes_right,
		obstacles_dodged, best_obstacles, mines_passed,
		sharks_dodged, harpoons_dodged, coral_seconds,
		shark_coins, coral_coins, dive_coins, harpoon_coins,
		sharks_completed, corals_completed, harpoons_completed,
		events_completed, events_mask, best_event_kinds
	) values (
		uid, today, p_pipes, 1, p_pipes, p_seconds, p_gameplay_coins,
		case when p_gameplay_coins > 0 then 1 else 0 end,
		array[p_pipes],
		p_dives_entered, p_dives_completed, p_dives_completed, p_dive_seconds,
		p_lane_changes, p_lanes_left, p_lanes_right,
		p_obstacles, p_obstacles, p_mines,
		p_sharks_dodged, p_harpoons_dodged, p_coral_seconds,
		p_shark_coins, p_coral_coins, p_dive_coins, p_harpoon_coins,
		p_sharks_completed, p_corals_completed, p_harpoons_completed,
		p_events_completed, p_events_mask, p_events_run_kinds
	)
	on conflict (player_id, mission_date) do update set
		pipes_total = public.daily_mission_progress.pipes_total + excluded.pipes_total,
		runs_completed = public.daily_mission_progress.runs_completed + 1,
		best_pipes = greatest(public.daily_mission_progress.best_pipes, excluded.best_pipes),
		best_seconds = greatest(public.daily_mission_progress.best_seconds, excluded.best_seconds),
		gameplay_coins = public.daily_mission_progress.gameplay_coins + excluded.gameplay_coins,
		coin_runs = public.daily_mission_progress.coin_runs + excluded.coin_runs,
		run_pipes = case
			when coalesce(array_length(public.daily_mission_progress.run_pipes, 1), 0) >= 60
				then public.daily_mission_progress.run_pipes
			else public.daily_mission_progress.run_pipes || excluded.run_pipes
		end,
		dives_entered = public.daily_mission_progress.dives_entered + excluded.dives_entered,
		dives_completed = public.daily_mission_progress.dives_completed + excluded.dives_completed,
		best_dives = greatest(public.daily_mission_progress.best_dives, excluded.best_dives),
		dive_seconds = public.daily_mission_progress.dive_seconds + excluded.dive_seconds,
		lane_changes = public.daily_mission_progress.lane_changes + excluded.lane_changes,
		lanes_left = public.daily_mission_progress.lanes_left + excluded.lanes_left,
		lanes_right = public.daily_mission_progress.lanes_right + excluded.lanes_right,
		obstacles_dodged = public.daily_mission_progress.obstacles_dodged + excluded.obstacles_dodged,
		best_obstacles = greatest(public.daily_mission_progress.best_obstacles, excluded.best_obstacles),
		mines_passed = public.daily_mission_progress.mines_passed + excluded.mines_passed,
		sharks_dodged = public.daily_mission_progress.sharks_dodged + excluded.sharks_dodged,
		harpoons_dodged = public.daily_mission_progress.harpoons_dodged + excluded.harpoons_dodged,
		coral_seconds = public.daily_mission_progress.coral_seconds + excluded.coral_seconds,
		shark_coins = public.daily_mission_progress.shark_coins + excluded.shark_coins,
		coral_coins = public.daily_mission_progress.coral_coins + excluded.coral_coins,
		dive_coins = public.daily_mission_progress.dive_coins + excluded.dive_coins,
		harpoon_coins = public.daily_mission_progress.harpoon_coins + excluded.harpoon_coins,
		sharks_completed = public.daily_mission_progress.sharks_completed + excluded.sharks_completed,
		corals_completed = public.daily_mission_progress.corals_completed + excluded.corals_completed,
		harpoons_completed = public.daily_mission_progress.harpoons_completed + excluded.harpoons_completed,
		events_completed = public.daily_mission_progress.events_completed + excluded.events_completed,
		events_mask = public.daily_mission_progress.events_mask | excluded.events_mask,
		best_event_kinds = greatest(public.daily_mission_progress.best_event_kinds, excluded.best_event_kinds);

	board := public.reefrun_daily_mission_board(uid);
	return board || pg_catalog.jsonb_build_object('reason', 'recorded', 'accepted', true);
end;
$fn$;

create or replace function public.record_unlimited_mission_run(
	p_run_id text,
	p_pipes integer,
	p_seconds integer,
	p_gameplay_coins integer,
	p_dives_entered integer,
	p_dives_completed integer,
	p_dive_seconds integer,
	p_lane_changes integer,
	p_lanes_left integer,
	p_lanes_right integer,
	p_obstacles integer,
	p_mines integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
begin
	return public.record_unlimited_mission_run(
		p_run_id, p_pipes, p_seconds, p_gameplay_coins,
		p_dives_entered, p_dives_completed, p_dive_seconds,
		p_lane_changes, p_lanes_left, p_lanes_right,
		p_obstacles, p_mines,
		0, 0, 0, 0,
		0, 0, 0, 0,
		0, 0, 0, 0,
		0,
		p_dives_completed,
		case when p_dives_completed > 0 then 2 else 0 end,
		case when p_dives_completed > 0 then 1 else 0 end
	);
end;
$fn$;

revoke all on function public.reefrun_event_kind_count(integer) from public, anon, authenticated;
revoke all on function public.reefrun_mission_snapshot(
	text,
	integer, integer, integer, integer, integer, integer,
	integer, integer, integer, integer, integer, integer,
	integer, integer, integer, integer, integer, integer,
	integer[],
	integer, integer, integer, integer, integer, integer, integer,
	integer, integer, integer, integer, integer, integer
) from public, anon, authenticated;
revoke all on function public.reefrun_daily_mission_board(uuid) from public, anon, authenticated;
revoke all on function public.claim_daily_mission(text) from public, anon, authenticated;
revoke all on function public.record_unlimited_mission_run(text, integer, integer, integer) from public, anon, authenticated;
revoke all on function public.record_unlimited_mission_run(
	text, integer, integer, integer,
	integer, integer, integer,
	integer, integer, integer,
	integer, integer
) from public, anon, authenticated;
revoke all on function public.record_unlimited_mission_run(
	text, integer, integer, integer,
	integer, integer, integer,
	integer, integer, integer,
	integer, integer,
	integer, integer, integer, integer,
	integer, integer, integer, integer,
	integer, integer, integer, integer,
	integer, integer, integer, integer
) from public, anon, authenticated;

grant execute on function public.claim_daily_mission(text) to authenticated;
grant execute on function public.record_unlimited_mission_run(text, integer, integer, integer) to authenticated;
grant execute on function public.record_unlimited_mission_run(
	text, integer, integer, integer,
	integer, integer, integer,
	integer, integer, integer,
	integer, integer
) to authenticated;
grant execute on function public.record_unlimited_mission_run(
	text, integer, integer, integer,
	integer, integer, integer,
	integer, integer, integer,
	integer, integer,
	integer, integer, integer, integer,
	integer, integer, integer, integer,
	integer, integer, integer, integer,
	integer, integer, integer, integer
) to authenticated;

notify pgrst, 'reload schema';

commit;

select
	count(*) filter (where id between 91 and 131) as event_missions,
	count(*) as definitions
from public.mission_definitions;
