# Disposable PostgreSQL run of production_release_migration.sql.
# Refuses to use a URL that points at the ReefRun production project.
# Exit 0: migration and assertions ran and passed.
# Exit 1: they ran and failed.
# Exit 2: no disposable server was available, so nothing was executed.

$ErrorActionPreference = "Stop"
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
if (-not (Test-Path (Join-Path $root "tools\supabase\production_release_migration.sql"))) {
	$root = Split-Path $PSScriptRoot -Parent
}
$sqlDir = Join-Path $root "tools\supabase"
$productionRef = "colawgtkeudrkwffvzyn"

function Find-PgBin([string]$name) {
	if ($env:REEFRUN_PG_BIN) {
		$direct = Join-Path $env:REEFRUN_PG_BIN "$name.exe"
		if (Test-Path $direct) { return $direct }
	}
	$cmd = Get-Command $name -ErrorAction SilentlyContinue
	if ($cmd) { return $cmd.Source }
	$roots = @(
		"$env:ProgramFiles\PostgreSQL",
		${env:ProgramFiles(x86)} + "\PostgreSQL"
	)
	foreach ($parent in $roots) {
		if (-not (Test-Path $parent)) { continue }
		$hit = Get-ChildItem $parent -Recurse -Filter "$name.exe" -ErrorAction SilentlyContinue |
			Select-Object -First 1
		if ($hit) { return $hit.FullName }
	}
	return $null
}

function Invoke-Psql([string]$psql, [string[]]$ArgumentList) {
	& $psql @ArgumentList
	if ($LASTEXITCODE -ne 0) {
		throw "psql exited $LASTEXITCODE"
	}
}

$url = $env:REEFRUN_TEST_DATABASE_URL
if ($url -and $url -match $productionRef) {
	Write-Output "REFUSED: REEFRUN_TEST_DATABASE_URL points at the production project."
	exit 2
}

$psql = Find-PgBin "psql"
$initdb = Find-PgBin "initdb"
$pgctl = Find-PgBin "pg_ctl"
$createdb = Find-PgBin "createdb"

$ownedCluster = $false
$dataDir = $null
$port = 55432
$env:PGPASSWORD = "reefrun-isolated"

try {
	if (-not $url) {
		if (-not $psql -or -not $initdb -or -not $pgctl -or -not $createdb) {
			Write-Output "NOT RUN: psql, initdb, and pg_ctl were not found."
			Write-Output "No migration was executed. Production was not used."
			Write-Output ""
			Write-Output "Disposable local cluster. Either install PostgreSQL and reopen the terminal:"
			Write-Output "  winget install -e --id PostgreSQL.PostgreSQL.17"
			Write-Output "or unpack portable binaries and set REEFRUN_PG_BIN to their bin directory."
			Write-Output "Then run:"
			Write-Output "  powershell -File tools\supabase\run_isolated_migration.ps1"
			Write-Output ""
			Write-Output "Or point REEFRUN_TEST_DATABASE_URL at an empty disposable database"
			Write-Output "that is not $productionRef. Do not use the production project."
			exit 2
		}
		$dataDir = Join-Path $env:TEMP ("reefrun-pg-" + [guid]::NewGuid().ToString("N"))
		New-Item -ItemType Directory -Path $dataDir | Out-Null
		$ownedCluster = $true
		& $initdb -D $dataDir -U reefrun --auth=trust --encoding=UTF8 --locale=C
		if ($LASTEXITCODE -ne 0) { throw "initdb failed" }
		& $pgctl -D $dataDir -o "-p $port -h 127.0.0.1" -l (Join-Path $dataDir "server.log") start
		if ($LASTEXITCODE -ne 0) { throw "pg_ctl start failed" }
		Start-Sleep -Seconds 2
		& $createdb -h 127.0.0.1 -p $port -U reefrun reefrun_migration_test
		if ($LASTEXITCODE -ne 0) { throw "createdb failed" }
		$url = "postgresql://reefrun@127.0.0.1:$port/reefrun_migration_test"
	} elseif (-not $psql) {
		Write-Output "NOT RUN: a database URL was set but psql was not found."
		exit 2
	}

	Write-Output "DATABASE $url"
	$common = @("-v", "ON_ERROR_STOP=1", "-d", $url)
	Invoke-Psql $psql ($common + @("-f", (Join-Path $sqlDir "isolated_baseline.sql")))
	Invoke-Psql $psql ($common + @("-f", (Join-Path $sqlDir "production_release_migration.sql")))
	Invoke-Psql $psql ($common + @("-f", (Join-Path $sqlDir "isolated_assertions.sql")))
	Invoke-Psql $psql ($common + @("-f", (Join-Path $sqlDir "isolated_race_setup.sql")))

	$holdOut = Join-Path $env:TEMP "reefrun-race-hold.txt"
	$waitOut = Join-Path $env:TEMP "reefrun-race-wait.txt"
	$hold = Start-Process -FilePath $psql -ArgumentList ($common + @("-f", (Join-Path $sqlDir "isolated_race_hold.sql"))) -RedirectStandardOutput $holdOut -RedirectStandardError (Join-Path $env:TEMP "reefrun-race-hold.err") -PassThru -NoNewWindow
	$locked = $false
	for ($i = 0; $i -lt 20; $i++) {
		Start-Sleep -Milliseconds 250
		$locks = & $psql @common -tA -c "select count(*) from pg_locks where locktype = 'advisory'"
		if ($locks -match "^[1-9]") { $locked = $true; break }
	}
	if (-not $locked) {
		Write-Output "RACE: the holding session did not take an advisory lock"
		Get-Content $holdOut -ErrorAction SilentlyContinue
		exit 1
	}
	$waitSql = @"
select reason from public.start_daily_attempt(id)
from public.daily_attempts
where idempotency_key = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee4';
"@
	# The wait session must present the same player. set_config is per session.
	$waitFile = Join-Path $env:TEMP "reefrun-race-wait.sql"
	@(
		"select set_config('reefrun.uid', '55555555-5555-4555-8555-555555555555', false);",
		"select (public.start_daily_attempt(a.id)).reason from public.daily_attempts as a where a.idempotency_key = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee4';"
	) | Set-Content -Path $waitFile -Encoding ascii
	Invoke-Psql $psql ($common + @("-f", $waitFile))
	$hold.WaitForExit()
	$hold.Refresh()
	if ($null -ne $hold.ExitCode -and $hold.ExitCode -ne 0) {
		Write-Output "RACE HOLD EXIT $($hold.ExitCode)"
		Get-Content $holdOut -ErrorAction SilentlyContinue
		Get-Content (Join-Path $env:TEMP "reefrun-race-hold.err") -ErrorAction SilentlyContinue
		exit 1
	}
	$started = & $psql @common -tA -c "select count(*) from public.daily_attempts a join public.daily_challenges c on c.challenge_id = a.challenge_id where a.player_id = '55555555-5555-4555-8555-555555555555' and c.challenge_date = public.reefrun_eastern_date() and a.started_at is not null"
	Write-Output "RACE started_count=$started"
	if ($started.Trim() -ne "3") {
		Write-Output "RACE FAILED: expected 3 started attempts after the concurrent fourth start"
		exit 1
	}

	Invoke-Psql $psql ($common + @("-f", (Join-Path $sqlDir "isolated_rate_setup.sql")))
	$rateHoldOut = Join-Path $env:TEMP "reefrun-rate-hold.txt"
	$rateHoldErr = Join-Path $env:TEMP "reefrun-rate-hold.err"
	$rateHold = Start-Process -FilePath $psql -ArgumentList ($common + @("-f", (Join-Path $sqlDir "isolated_rate_hold.sql"))) -RedirectStandardOutput $rateHoldOut -RedirectStandardError $rateHoldErr -PassThru -NoNewWindow
	$rateLocked = $false
	for ($i = 0; $i -lt 20; $i++) {
		Start-Sleep -Milliseconds 250
		$rateLocks = & $psql @common -tA -c "select count(*) from pg_locks where locktype = 'advisory'"
		if ($rateLocks -match "^[1-9]") { $rateLocked = $true; break }
	}
	if (-not $rateLocked) {
		Write-Output "RATE: the holding session did not take an advisory lock"
		Get-Content $rateHoldOut -ErrorAction SilentlyContinue
		Get-Content $rateHoldErr -ErrorAction SilentlyContinue
		exit 1
	}
	$rateWaitFile = Join-Path $env:TEMP "reefrun-rate-wait.sql"
	@(
		"select set_config('reefrun.uid', '66666666-6666-4666-8666-666666666666', false);",
		"select public.reefrun_rate_allow('66666666-6666-4666-8666-666666666666'::uuid, 'rate_probe', 3, interval '10 minutes');"
	) | Set-Content -Path $rateWaitFile -Encoding ascii
	$rateWait = & $psql @common -tA -f $rateWaitFile
	$rateWaitText = (@($rateWait) | Select-Object -Last 1).ToString().Trim()
	$rateHold.WaitForExit()
	$rateHold.Refresh()
	if ($null -ne $rateHold.ExitCode -and $rateHold.ExitCode -ne 0) {
		Write-Output "RATE HOLD EXIT $($rateHold.ExitCode)"
		Get-Content $rateHoldOut -ErrorAction SilentlyContinue
		Get-Content $rateHoldErr -ErrorAction SilentlyContinue
		exit 1
	}
	$rateRows = & $psql @common -tA -c "select count(*) from public.reefrun_write_log where player_id = '66666666-6666-4666-8666-666666666666' and action = 'rate_probe'"
	Write-Output "RATE wait=$rateWaitText rows=$($rateRows.Trim())"
	if ($rateWaitText -ne "f" -or $rateRows.Trim() -ne "3") {
		Write-Output "RATE FAILED: the last slot was taken by both sessions"
		exit 1
	}

	if ($ownedCluster) {
		& $createdb -h 127.0.0.1 -p $port -U reefrun reefrun_fresh_baseline
		if ($LASTEXITCODE -ne 0) { throw "fresh baseline createdb failed" }
		$fresh = @("-v", "ON_ERROR_STOP=1", "-d", "postgresql://reefrun@127.0.0.1:$port/reefrun_fresh_baseline")
		$prelude = Join-Path $env:TEMP "reefrun-fresh-prelude.sql"
		@(
			"create schema if not exists extensions;",
			"create schema if not exists auth;",
			"create table if not exists auth.users (id uuid primary key);",
			"create extension if not exists pgcrypto with schema extensions;",
			"create or replace function auth.uid() returns uuid language sql stable as `$`$ select nullif(current_setting('reefrun.uid', true), '')::uuid; `$`$;",
			"do `$roles`$ begin if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if; if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if; if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if; end `$roles`$;"
		) | Set-Content -Path $prelude -Encoding ascii
		Invoke-Psql $psql ($fresh + @("-f", $prelude))
		Invoke-Psql $psql ($fresh + @("-f", (Join-Path $sqlDir "temporary_project_baseline.sql")))
		Invoke-Psql $psql ($fresh + @("-f", (Join-Path $sqlDir "production_release_migration.sql")))
		$freshResult = & $psql @fresh -tA -c "select case when (select count(*) from public.profiles) <> 0 then 'profiles not empty' when (select layout_cutover_date is null from public.reefrun_release_config where id = 1) is not true then 'cutover approved' when not has_table_privilege('service_role', 'public.account_deletion_receipts', 'select') then 'service_role select missing' when not has_table_privilege('service_role', 'public.account_deletion_receipts', 'insert') then 'service_role insert missing' when not has_table_privilege('service_role', 'public.account_deletion_receipts', 'update') then 'service_role update missing' when not has_table_privilege('service_role', 'public.account_deletion_receipts', 'delete') then 'service_role delete missing' when has_table_privilege('anon', 'public.account_deletion_receipts', 'select') then 'anon can select receipts' when has_table_privilege('authenticated', 'public.account_deletion_receipts', 'insert') then 'authenticated can insert receipts' else 'FRESH_BASELINE_OK' end;"
		Write-Output "FRESH $($freshResult.Trim())"
		if ($freshResult.Trim() -ne "FRESH_BASELINE_OK") {
			throw "fresh project baseline did not accept the release migration"
		}
	}

	Write-Output "ISOLATED MIGRATION PASSED"
	exit 0
}
catch {
	Write-Output "ISOLATED MIGRATION FAILED"
	Write-Output $_.Exception.Message
	if ($dataDir) {
		$log = Join-Path $dataDir "server.log"
		if (Test-Path $log) { Get-Content $log -Tail 40 }
	}
	exit 1
}
finally {
	if ($ownedCluster -and $pgctl -and $dataDir -and (Test-Path $dataDir)) {
		& $pgctl -D $dataDir stop | Out-Null
		Start-Sleep -Seconds 1
		Remove-Item -Recurse -Force $dataDir -ErrorAction SilentlyContinue
	}
}
