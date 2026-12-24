// Isolated upgrade from the live layout 5 database shape. Does not touch production.
import fs from "node:fs";
import path from "node:path";
import { execFileSync } from "node:child_process";
import { fileURLToPath, pathToFileURL } from "node:url";

const pgliteRoot = process.env.REEFRUN_PGLITE || path.join(process.env.TEMP || "", "reefrun-pglite");
const { PGlite } = await import(pathToFileURL(path.join(pgliteRoot, "node_modules/@electric-sql/pglite/dist/index.js")).href);
const { pgcrypto } = await import(pathToFileURL(path.join(pgliteRoot, "node_modules/@electric-sql/pglite/dist/contrib/pgcrypto.js")).href);

const sqlDir = path.dirname(fileURLToPath(import.meta.url));
const repo = path.resolve(sqlDir, "../..");
const failures = [];

function check(name, ok, detail = "") {
	if (!ok) failures.push(detail ? `${name}: ${detail}` : name);
	console.log(`${ok ? "PASS" : "FAIL"} ${name}${detail ? " " + detail : ""}`);
}

async function applyText(db, sql) {
	await db.exec(sql);
}

async function apply(db, file) {
	await applyText(db, fs.readFileSync(path.join(sqlDir, file), "utf8"));
}

const db = new PGlite({ extensions: { pgcrypto } });
await apply(db, "isolated_baseline.sql");
// The disposable baseline stubs the run log. Production already has the full
// mission tables. The layout 5 publisher is restored after those mission files,
// matching the live order where the layout release followed the Eastern reset.
await db.exec("drop table if exists public.daily_mission_run_log");
try {
	await apply(db, "daily_missions.sql");
	await apply(db, "daily_missions_deep_dive.sql");
	await db.exec(`
		drop function if exists public.record_unlimited_mission_run(
			text, integer, integer, integer,
			integer, integer, integer,
			integer, integer, integer,
			integer, integer
		);
	`);
	await apply(db, "eastern_daily_reset.sql");
	await apply(db, "daily_missions_events.sql");
	await apply(db, "production_release_migration.sql");
} catch (err) {
	console.error("SETUP", err.message);
	process.exit(1);
}
const liveGhosts = execFileSync("git", ["show", "HEAD:tools/supabase/event_ghost_runs.sql"], { cwd: repo, encoding: "utf8" });
await applyText(db, liveGhosts);
await db.exec(`
	insert into auth.users (id) values ('11111111-1111-4111-8111-111111111111');
	insert into public.profiles (id, display_name) values ('11111111-1111-4111-8111-111111111111', 'ONE');
	select set_config('reefrun.uid', '11111111-1111-4111-8111-111111111111', false);
	update public.reefrun_release_config set layout_cutover_date = public.reefrun_eastern_date() where id = 1;
`);
const before = await db.query("select challenge_id, course_seed from public.reefrun_publish_today()");
check("upgrade_starts_on_lv5", String(before.rows[0]?.challenge_id || "").endsWith(":lv5"), String(before.rows[0]?.challenge_id || ""));

for (const file of ["daily_missions_events.sql", "event_ghost_runs.sql", "layout6_cutover.sql", "unlimited_course_leaderboard.sql"]) {
	await apply(db, file);
	await apply(db, file);
}
check("upgrade_rerun", true);

const after = await db.query("select challenge_id, course_seed from public.daily_challenges where challenge_date = public.reefrun_eastern_date()");
check(
	"published_lv5_kept",
	after.rows.length === 1 && after.rows[0].challenge_id === before.rows[0].challenge_id && String(after.rows[0].course_seed) === String(before.rows[0].course_seed),
	JSON.stringify(after.rows),
);
const config = await db.query("select layout_version, events_cutover_date, unlimited_course_cutover_at from public.reefrun_release_config where id = 1");
check(
	"cutovers_unset",
	config.rows[0]?.events_cutover_date == null && config.rows[0]?.unlimited_course_cutover_at == null && Number(config.rows[0]?.layout_version) === 5,
	JSON.stringify(config.rows[0] || {}),
);
const layouts = await db.query("select count(*)::int as n from public.daily_challenges where challenge_id like '%:lv6' or challenge_id like '%:lv7'");
check("no_lv6_or_lv7", layouts.rows[0]?.n === 0, String(layouts.rows[0]?.n));
const claim = await db.query("select reason, attempt_id, challenge_id from public.claim_daily_attempt('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1'::uuid, 5, false)");
check("build33_layout5_claim", claim.rows[0]?.reason === "ok" && claim.rows[0]?.attempt_id != null && String(claim.rows[0]?.challenge_id || "").endsWith(":lv5"), JSON.stringify(claim.rows[0] || {}));
const missions = await db.query("select count(*)::int as enabled, count(*)::int as definitions from public.mission_definitions where true");
const enabled = await db.query("select count(*)::int as enabled from public.mission_definitions where enabled");
check("enabled_missions_125", enabled.rows[0]?.enabled === 125 && missions.rows[0]?.definitions === 131, JSON.stringify({ definitions: missions.rows[0]?.definitions, enabled: enabled.rows[0]?.enabled }));
const rewards = await db.query("select count(*) filter (where reward = 5)::int as r5, count(*) filter (where reward = 10)::int as r10, count(*) filter (where reward = 20)::int as r20 from public.mission_definitions");
check("mission_rewards_unchanged", rewards.rows[0]?.r5 === 43 && rewards.rows[0]?.r10 === 44 && rewards.rows[0]?.r20 === 44, JSON.stringify(rewards.rows[0] || {}));

try {
	await db.query("select public.submit_leaderboard_score(12, 'LEGACY', null)");
	check("build33_legacy_submit_before_cutover", true);
} catch (err) {
	check("build33_legacy_submit_before_cutover", false, err.message);
}
try {
	await db.query("select public.submit_leaderboard_score(12, 'WIDE', null, 7, 26)");
	check("build34_wide_submit_held", false, "wide score was accepted before cutover");
} catch (err) {
	check("build34_wide_submit_held", String(err.message).includes("course pending"), err.message);
}

const ghost = await db.query(`
	select public.submit_event_ghost_run(
		'upgrade-lv7-run',
		'daily:' || to_char(public.reefrun_eastern_date(), 'YYYY-MM-DD') || ':cv1:pv1:lv7',
		public.reefrun_daily_seed(to_char(public.reefrun_eastern_date(), 'YYYY-MM-DD'), 1),
		26, 1, 7, 'WIDE', 0, -1, array[1, 4], array[2, 6], 20, 3
	) as result
`);
check("lv7_ghost_version_26", ghost.rows[0]?.result?.ok === true, JSON.stringify(ghost.rows[0]?.result || {}));
const coralSql = await db.query("select position('8 * coalesce(l.corals_started, 0)' in pg_get_functiondef('public.submit_leaderboard_score(integer, text, text, integer, integer)'::regprocedure)) > 0 as coral");
check("coral_leaderboard_allowance", coralSql.rows[0]?.coral === true, JSON.stringify(coralSql.rows[0] || {}));
const recorder = await db.query("select position('corals_started' in pg_get_functiondef('public.record_unlimited_mission_run(text, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer, integer)'::regprocedure)) > 0 as writes");
check("coral_mission_recording", recorder.rows[0]?.writes === true, JSON.stringify(recorder.rows[0] || {}));
await db.exec(`
	insert into public.daily_mission_run_log (
		player_id, run_id, mission_date, pipes, seconds, gameplay_coins, corals_started
	) values (
		'11111111-1111-4111-8111-111111111111', 'coral-run-01', public.reefrun_eastern_date(), 10, 30, 0, 1
	);
`);
try {
	await db.query("select public.submit_leaderboard_score(18, 'CORAL', 'coral-run-01')");
	check("coral_score_within_allowance", true);
} catch (err) {
	check("coral_score_within_allowance", false, err.message);
}
try {
	await db.query("select public.submit_leaderboard_score(19, 'CORAL', 'coral-run-01')");
	check("coral_score_above_allowance_rejected", false, "score above pipes plus coral allowance was accepted");
} catch (err) {
	check("coral_score_above_allowance_rejected", String(err.message).includes("score exceeds recorded run"), err.message);
}

await apply(db, "layout6_cutover_rollback.sql");
const rolled = await db.query("select public.reefrun_challenge_id_for(public.reefrun_eastern_date() + 1) as id");
check("rollback_keeps_lv5_publisher", String(rolled.rows[0]?.id || "").endsWith(":lv5"), String(rolled.rows[0]?.id || ""));

if (failures.length) {
	console.log("ISOLATED LAYOUT7 UPGRADE FAILED");
	for (const failure of failures) console.log(failure);
	process.exit(1);
}
console.log("ISOLATED LAYOUT7 UPGRADE PASSED");
