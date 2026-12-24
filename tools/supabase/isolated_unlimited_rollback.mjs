// Isolated check of the Unlimited leaderboard rollback. Does not touch production.
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const pgliteRoot = process.env.REEFRUN_PGLITE || path.join(process.env.TEMP || "", "reefrun-pglite");
const { PGlite } = await import(pathToFileURL(path.join(pgliteRoot, "node_modules/@electric-sql/pglite/dist/index.js")).href);
const { pgcrypto } = await import(pathToFileURL(path.join(pgliteRoot, "node_modules/@electric-sql/pglite/dist/contrib/pgcrypto.js")).href);

const sqlDir = path.dirname(fileURLToPath(import.meta.url));
const failures = [];

function check(name, ok, detail = "") {
	if (!ok) failures.push(detail ? `${name}: ${detail}` : name);
	console.log(`${ok ? "PASS" : "FAIL"} ${name}${detail ? " " + detail : ""}`);
}

async function apply(db, file) {
	await db.exec(fs.readFileSync(path.join(sqlDir, file), "utf8"));
}

async function openDb() {
	const db = new PGlite({ extensions: { pgcrypto } });
	await apply(db, "isolated_baseline.sql");
	await apply(db, "production_release_migration.sql");
	await apply(db, "layout6_cutover.sql");
	await apply(db, "event_ghost_runs.sql");
	await apply(db, "unlimited_course_leaderboard.sql");
	return db;
}

const db = await openDb();
await db.exec(`
	insert into auth.users (id) values ('11111111-1111-4111-8111-111111111111');
	insert into public.profiles (id, display_name) values ('11111111-1111-4111-8111-111111111111', 'ONE');
	select set_config('reefrun.uid', '11111111-1111-4111-8111-111111111111', false);
	update public.reefrun_release_config set layout_cutover_date = public.reefrun_eastern_date() where id = 1;
`);
await db.query("select public.submit_leaderboard_score(12, 'LEGACY', null)");
const before = await db.query("select count(*)::int as n, coalesce(sum(score), 0)::int as score_sum from public.leaderboard_scores where challenge_id is null");
check("legacy_score_stored", before.rows[0]?.n === 2 && before.rows[0]?.score_sum === 24, JSON.stringify(before.rows[0] || {}));

try {
	await apply(db, "unlimited_course_leaderboard_rollback.sql");
	await apply(db, "unlimited_course_leaderboard_rollback.sql");
	check("rollback_rerun", true);
} catch (err) {
	console.error("ROLLBACK", err.message);
	process.exit(1);
}

const after = await db.query("select count(*)::int as n, coalesce(sum(score), 0)::int as score_sum from public.leaderboard_scores where challenge_id is null");
check("scores_preserved", after.rows[0]?.n === before.rows[0]?.n && after.rows[0]?.score_sum === before.rows[0]?.score_sum, JSON.stringify(after.rows[0] || {}));
const columns = await db.query(`
	select count(*)::int as n
	from information_schema.columns
	where table_schema = 'public'
		and (
			(table_name = 'leaderboard_scores' and column_name in ('layout_version', 'course_version', 'unlimited_layout', 'unlimited_course'))
			or (table_name = 'reefrun_release_config' and column_name = 'unlimited_course_cutover_at')
		)
`);
check("course_columns_removed", columns.rows[0]?.n === 0, String(columns.rows[0]?.n));
const indexes = await db.query("select count(*)::int as n from pg_indexes where schemaname = 'public' and indexname = 'leaderboard_scores_unlimited_period'");
check("legacy_index_restored", indexes.rows[0]?.n === 1, String(indexes.rows[0]?.n));
try {
	await db.query("select public.submit_leaderboard_score(14, 'LEGACY', null)");
	check("legacy_submit_restored", true);
} catch (err) {
	check("legacy_submit_restored", false, err.message);
}
try {
	await db.query("select public.submit_leaderboard_score(14, 'WIDE', null, 7, 26)");
	check("wide_submit_removed", false, "five-argument submit still exists");
} catch (err) {
	check("wide_submit_removed", true, err.message);
}
const board = await db.query("select score from public.get_leaderboard('weekly')");
check("legacy_board_visible", board.rows.some((row) => Number(row.score) === 14), JSON.stringify(board.rows));

const blocked = await openDb();
await blocked.exec(`
	insert into auth.users (id) values ('22222222-2222-4222-8222-222222222222');
	insert into public.profiles (id, display_name) values ('22222222-2222-4222-8222-222222222222', 'TWO');
	select set_config('reefrun.uid', '22222222-2222-4222-8222-222222222222', false);
	insert into public.leaderboard_scores (player_id, display_name, score, period, period_key, layout_version, course_version)
	values ('22222222-2222-4222-8222-222222222222', 'WIDE', 20, 'weekly', '2026-12-21', 7, 26);
`);
try {
	await apply(blocked, "unlimited_course_leaderboard_rollback.sql");
	check("rollback_refuses_wide_score", false, "rollback ran with a layout 7 score");
} catch (err) {
	check("rollback_refuses_wide_score", String(err.message).includes("layout 7 Unlimited score"), err.message);
	await blocked.exec("rollback");
}
const kept = await blocked.query("select count(*)::int as n from public.leaderboard_scores where layout_version = 7");
check("refused_rollback_keeps_wide_score", kept.rows[0]?.n === 1, String(kept.rows[0]?.n));

if (failures.length) {
	console.log("ISOLATED UNLIMITED ROLLBACK FAILED");
	for (const failure of failures) console.log(failure);
	process.exit(1);
}
console.log("ISOLATED UNLIMITED ROLLBACK PASSED");
