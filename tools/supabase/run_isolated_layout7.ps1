# Disposable PostgreSQL check of the layout 7 backend drafts.
# Refuses the production project. Does not approve a production cutover.

$ErrorActionPreference = "Stop"
$root = Split-Path $PSScriptRoot -Parent
if (-not (Test-Path (Join-Path $PSScriptRoot "unlimited_course_leaderboard.sql"))) {
	throw "sql directory missing"
}
$sqlDir = $PSScriptRoot
$productionRef = "colawgtkeudrkwffvzyn"
$pgBin = Join-Path $env:TEMP "reefrun-pg17\postgresql-17.11.0-x86_64-pc-windows-msvc\bin"
$psql = Join-Path $pgBin "psql.exe"
$initdb = Join-Path $pgBin "initdb.exe"
$pgctl = Join-Path $pgBin "pg_ctl.exe"
$createdb = Join-Path $pgBin "createdb.exe"
if (-not (Test-Path $psql)) { throw "isolated PostgreSQL 17 binaries were not found" }

$url = $env:REEFRUN_TEST_DATABASE_URL
if ($url -and $url -match $productionRef) {
	Write-Output "REFUSED: REEFRUN_TEST_DATABASE_URL points at the production project."
	exit 2
}

$owned = $false
$dataDir = $null
$port = 55433
$env:PGPASSWORD = "reefrun-isolated"

function Invoke-Psql([string[]]$ArgumentList) {
	& $psql @ArgumentList
	if ($LASTEXITCODE -ne 0) { throw "psql exited $LASTEXITCODE" }
}

try {
	if (-not $url) {
		$dataDir = Join-Path $env:TEMP ("reefrun-layout7-" + [guid]::NewGuid().ToString("N"))
		New-Item -ItemType Directory -Path $dataDir | Out-Null
		$owned = $true
		& $initdb -D $dataDir -U reefrun --auth=trust --encoding=UTF8 --locale=C | Out-Null
		if ($LASTEXITCODE -ne 0) { throw "initdb failed" }
		& $pgctl -D $dataDir -o "-p $port -h 127.0.0.1" -l (Join-Path $dataDir "server.log") start | Out-Null
		if ($LASTEXITCODE -ne 0) { throw "pg_ctl start failed" }
		Start-Sleep -Seconds 2
		& $createdb -h 127.0.0.1 -p $port -U reefrun reefrun_layout7_test
		if ($LASTEXITCODE -ne 0) { throw "createdb failed" }
		$url = "postgresql://reefrun@127.0.0.1:$port/reefrun_layout7_test"
	}
	if ($url -match $productionRef) { throw "refused production database" }
	Write-Output "DATABASE isolated"
	$common = @("-v", "ON_ERROR_STOP=1", "-d", $url)
	Invoke-Psql ($common + @("-f", (Join-Path $sqlDir "isolated_baseline.sql")))
	Invoke-Psql ($common + @("-f", (Join-Path $sqlDir "production_release_migration.sql")))
	$seed = @"
insert into auth.users (id) values
	('11111111-1111-4111-8111-111111111111'),
	('22222222-2222-4222-8222-222222222222');
insert into public.profiles (id, display_name) values
	('11111111-1111-4111-8111-111111111111', 'ONE'),
	('22222222-2222-4222-8222-222222222222', 'TWO');
select set_config('reefrun.uid', '11111111-1111-4111-8111-111111111111', false);
update public.reefrun_release_config set layout_cutover_date = public.reefrun_eastern_date() where id = 1;
select challenge_id from public.reefrun_publish_today();
"@
	$seedFile = Join-Path $env:TEMP "reefrun-layout7-seed.sql"
	Set-Content -Path $seedFile -Value $seed -Encoding ascii
	Invoke-Psql ($common + @("-f", $seedFile))
	Invoke-Psql ($common + @("-f", (Join-Path $sqlDir "layout6_cutover.sql")))
	Invoke-Psql ($common + @("-f", (Join-Path $sqlDir "event_ghost_runs.sql")))
	Invoke-Psql ($common + @("-f", (Join-Path $sqlDir "unlimited_course_leaderboard.sql")))
	Invoke-Psql ($common + @("-f", (Join-Path $sqlDir "unlimited_course_leaderboard.sql")))
	Invoke-Psql ($common + @("-f", (Join-Path $sqlDir "isolated_layout7_assertions.sql")))

	# A day with no published row moves from layout 5 to layout 7 only after approval.
	& $createdb -h 127.0.0.1 -p $port -U reefrun reefrun_layout7_fresh
	if ($LASTEXITCODE -ne 0) { throw "fresh createdb failed" }
	$fresh = @("-v", "ON_ERROR_STOP=1", "-d", "postgresql://reefrun@127.0.0.1:$port/reefrun_layout7_fresh")
	Invoke-Psql ($fresh + @("-f", (Join-Path $sqlDir "isolated_baseline.sql")))
	Invoke-Psql ($fresh + @("-f", (Join-Path $sqlDir "production_release_migration.sql")))
	Invoke-Psql ($fresh + @("-f", (Join-Path $sqlDir "layout6_cutover.sql")))
	$freshSql = @"
update public.reefrun_release_config
set events_cutover_date = public.reefrun_eastern_date(), layout_version = 7
where id = 1;
insert into auth.users (id) values ('33333333-3333-4333-8333-333333333333');
select set_config('reefrun.uid', '33333333-3333-4333-8333-333333333333', false);
select reason, attempt_id is null as rejected
from public.claim_daily_attempt('cccccccc-cccc-4ccc-8ccc-ccccccccccc1'::uuid, 5, false);
select challenge_id, reason
from public.claim_daily_attempt('cccccccc-cccc-4ccc-8ccc-ccccccccccc2'::uuid, 7, false);
select count(*) as attempts from public.daily_attempts;
select count(*) as layout6 from public.daily_challenges where challenge_id like '%:lv6';
"@
	$freshFile = Join-Path $env:TEMP "reefrun-layout7-fresh.sql"
	Set-Content -Path $freshFile -Value $freshSql -Encoding ascii
	$freshOut = & $psql @fresh -tA -f $freshFile
	if ($LASTEXITCODE -ne 0) { throw "fresh layout 7 claim failed" }
	$freshText = ($freshOut | Out-String)
	Write-Output $freshText
	if ($freshText -notmatch "client_incompatible\|t") { throw "layout 5 client was not rejected on layout 7" }
	if ($freshText -notmatch ":lv7\|ok") { throw "layout 7 claim did not publish layout 7" }
	if ($freshText -notmatch "(?m)^1$") { throw "layout 7 claim attempt count" }
	if ($freshText -notmatch "(?m)^0$") { throw "layout 6 was published" }
	Write-Output "ISOLATED LAYOUT7 PASSED"
	exit 0
}
catch {
	Write-Output "ISOLATED LAYOUT7 FAILED"
	Write-Output $_.Exception.Message
	if ($dataDir) {
		$log = Join-Path $dataDir "server.log"
		if (Test-Path $log) { Get-Content $log -Tail 30 }
	}
	exit 1
}
finally {
	if ($owned -and $dataDir -and (Test-Path $dataDir)) {
		& $pgctl -D $dataDir stop | Out-Null
		Start-Sleep -Seconds 1
		Remove-Item -Recurse -Force $dataDir -ErrorAction SilentlyContinue
	}
}
