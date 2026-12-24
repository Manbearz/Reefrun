// Isolated PGlite check of the layout 7 backend drafts. Does not touch production.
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
	const sql = fs.readFileSync(path.join(sqlDir, file), "utf8");
	await db.exec(sql);
}

async function openDb() {
	const db = new PGlite({ extensions: { pgcrypto } });
	await apply(db, "isolated_baseline.sql");
	await apply(db, "production_release_migration.sql");
	return db;
}

const db = await openDb();
await db.exec(`
	insert into auth.users (id) values
		('11111111-1111-4111-8111-111111111111'),
		('22222222-2222-4222-8222-222222222222');
	insert into public.profiles (id, display_name) values
		('11111111-1111-4111-8111-111111111111', 'ONE'),
		('22222222-2222-4222-8222-222222222222', 'TWO');
	select set_config('reefrun.uid', '11111111-1111-4111-8111-111111111111', false);
	update public.reefrun_release_config
	set layout_cutover_date = public.reefrun_eastern_date()
	where id = 1;
`);
const published = await db.query("select challenge_id from public.reefrun_publish_today()");
check("layout5_published", String(published.rows[0]?.challenge_id || "").endsWith(":lv5"), String(published.rows[0]?.challenge_id || ""));

await apply(db, "layout6_cutover.sql");
await apply(db, "event_ghost_runs.sql");
await apply(db, "unlimited_course_leaderboard.sql");
await apply(db, "unlimited_course_leaderboard.sql");
check("drafts_rerun", true);

try {
	await apply(db, "isolated_layout7_assertions.sql");
	check("assertions", true);
} catch (err) {
	check("assertions", false, err.message);
}

const fresh = await openDb();
await apply(fresh, "layout6_cutover.sql");
await fresh.exec(`
	update public.reefrun_release_config
	set events_cutover_date = public.reefrun_eastern_date(), layout_version = 7
	where id = 1;
	insert into auth.users (id) values ('33333333-3333-4333-8333-333333333333');
	select set_config('reefrun.uid', '33333333-3333-4333-8333-333333333333', false);
`);
const rejected = await fresh.query(
	"select reason, attempt_id from public.claim_daily_attempt('cccccccc-cccc-4ccc-8ccc-ccccccccccc1'::uuid, 5, false)",
);
const attemptsAfterReject = await fresh.query("select count(*)::int as n from public.daily_attempts");
check(
	"layout5_rejected_before_attempt",
	rejected.rows[0]?.reason === "client_incompatible" && rejected.rows[0]?.attempt_id == null && attemptsAfterReject.rows[0]?.n === 0,
	JSON.stringify(rejected.rows[0] || {}),
);
const accepted = await fresh.query(
	"select challenge_id, reason, attempt_id from public.claim_daily_attempt('cccccccc-cccc-4ccc-8ccc-ccccccccccc2'::uuid, 7, false)",
);
const layout6 = await fresh.query("select count(*)::int as n from public.daily_challenges where challenge_id like '%:lv6'");
const layout7 = await fresh.query("select challenge_id from public.daily_challenges");
check(
	"layout7_claim_publishes_lv7",
	String(accepted.rows[0]?.challenge_id || "").endsWith(":lv7") && accepted.rows[0]?.attempt_id != null && layout6.rows[0]?.n === 0,
	JSON.stringify({ claim: accepted.rows[0], published: layout7.rows }),
);

const rollbackDb = await openDb();
await rollbackDb.exec("update public.reefrun_release_config set layout_cutover_date = public.reefrun_eastern_date() where id = 1");
await apply(rollbackDb, "layout6_cutover.sql");
await apply(rollbackDb, "layout6_cutover_rollback.sql");
const rolled = await rollbackDb.query("select public.reefrun_challenge_id_for(public.reefrun_eastern_date() + 1) as id");
check("rollback_restores_layout5_publisher", String(rolled.rows[0]?.id || "").endsWith(":lv5"), String(rolled.rows[0]?.id || ""));

if (failures.length) {
	console.log("ISOLATED LAYOUT7 FAILED");
	for (const failure of failures) console.log(failure);
	process.exit(1);
}
console.log("ISOLATED LAYOUT7 PASSED");
