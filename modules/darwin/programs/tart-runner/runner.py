#!/usr/bin/env python3
from __future__ import annotations

import http.client
import json
import os
import pathlib
import re
import secrets
import signal
import subprocess
import sys
import threading
import time
import tomllib
import urllib.error
import urllib.request
from dataclasses import dataclass
from typing import Any

VM_PREFIX = "knossos-runner-"
API_BASE = "https://api.github.com"
API_VERSION = "2022-11-28"
PAGE_SIZE = 100
MAX_PAGES = 10
# Every status a run can have while one of its jobs is still waiting for a runner.
ACTIVE_RUN_STATUSES = ("queued", "in_progress", "waiting", "pending", "requested")
# Softnet lets the guest reach every port on the host through the vmnet gateway. Jobs only
# need DNS there; SSH from the host to the guest is unaffected.
SOFTNET_ARGS = (
    "--net-softnet",
    "--net-softnet-block=out @host",
    "--net-softnet-allow=out proto udp @host port 53,out proto tcp @host port 53",
)
# A login shell, so jobs get the image's Homebrew PATH. No umask change: jobs inherit it.
# The SSH_* variables of this session go too, or tools in a job (mosh-server, for one) take
# the job for a remote login and bind to the wrong address.
GUEST_RUNNER_CMD = (
    "exec /usr/bin/env -u SSH_CONNECTION -u SSH_CLIENT -u SSH_TTY /bin/zsh -lc "
    "'JIT=\"$(cat)\"; exec \"$HOME/actions-runner/run.sh\" --jitconfig \"$JIT\"'"
)
ASSIGN_CHECK_SECONDS = 15
ASSIGN_TIMEOUT_SECONDS = 600
RETRY_COOLDOWN_SECONDS = 300


class GitHubError(Exception):
    pass


@dataclass(frozen=True)
class RepoConfig:
    name: str
    labels: tuple[str, ...]
    allow_events: frozenset[str]
    skip_actors: frozenset[str] = frozenset()


@dataclass(frozen=True)
class Config:
    tart_home: str
    golden: str
    tart_bin: str
    ssh_user: str
    ssh_key: str
    keychain_service: str
    keychain_account: str
    poll_seconds: int
    max_concurrent: int
    vm_cpus: int
    vm_memory_mb: int
    job_timeout_seconds: int
    repos: tuple[RepoConfig, ...]


class Slot:
    """One VM, and the queued job it was started for."""

    def __init__(self, pool: Slots, job_id: int) -> None:
        self.pool = pool
        self.job_id = job_id
        self.claims_job = True

    def took_another_job(self) -> None:
        self.pool._unclaim(self)

    def done(self, ok: bool) -> None:
        self.pool._done(self, ok)


class Slots:
    """The VMs that run now and the queued jobs they were started for.

    A VM takes one of max_concurrent slots until it is gone. The job it was started for is
    claimed, so that no second VM starts for it, only until its runner takes another job:
    GitHub gives a runner to any queued job its labels satisfy. The first job then still
    needs a VM, and the next free slot can serve it.
    """

    def __init__(self, max_concurrent: int) -> None:
        self.max_concurrent = max_concurrent
        self.lock = threading.Lock()
        self.running = 0
        self.claimed: set[int] = set()
        self.retry_after: dict[int, float] = {}

    def has_free(self) -> bool:
        with self.lock:
            return self.running < self.max_concurrent

    def skip_ids(self, now: float) -> set[int]:
        """The jobs not to start a VM for: claimed, or cooling down after a failure."""
        with self.lock:
            for cooled in [j for j, until in self.retry_after.items() if until <= now]:
                del self.retry_after[cooled]
            return self.claimed | set(self.retry_after)

    def start(self, job_id: int) -> Slot:
        with self.lock:
            self.running += 1
            self.claimed.add(job_id)
        return Slot(self, job_id)

    def _unclaim(self, slot: Slot) -> None:
        with self.lock:
            if slot.claims_job:
                slot.claims_job = False
                self.claimed.discard(slot.job_id)

    def _done(self, slot: Slot, ok: bool) -> None:
        with self.lock:
            self.running -= 1
            # A job this VM gave up may be claimed by a later VM by now: leave that claim.
            if slot.claims_job:
                slot.claims_job = False
                self.claimed.discard(slot.job_id)
                if not ok:
                    self.retry_after[slot.job_id] = time.monotonic() + RETRY_COOLDOWN_SECONDS


def log(msg: str) -> None:
    ts = time.strftime("%Y-%m-%d %H:%M:%S", time.gmtime())
    print(f"{ts}Z {msg}", flush=True)


def load_config(path: pathlib.Path) -> Config:
    data = tomllib.loads(path.read_text(encoding="utf-8"))
    repos = tuple(
        RepoConfig(
            name=r["name"],
            labels=tuple(r["labels"]),
            allow_events=frozenset(r["allow_events"]),
            skip_actors=frozenset(a.lower() for a in r.get("skip_actors", ())),
        )
        for r in data["repos"]
    )
    return Config(
        tart_home=data["tart_home"],
        golden=data["golden"],
        tart_bin=data.get("tart_bin", "/opt/homebrew/bin/tart"),
        ssh_user=data.get("ssh_user", "admin"),
        ssh_key=data["ssh_key"],
        keychain_service=data["keychain_service"],
        keychain_account=data.get("keychain_account", "github-token"),
        poll_seconds=int(data.get("poll_seconds", 20)),
        max_concurrent=int(data.get("max_concurrent", 1)),
        vm_cpus=int(data.get("vm_cpus", 8)),
        vm_memory_mb=int(data.get("vm_memory_mb", 16384)),
        job_timeout_seconds=int(data.get("job_timeout_seconds", 10800)),
        repos=repos,
    )


def read_token(cfg: Config) -> str | None:
    res = subprocess.run(
        [
            "/usr/bin/security",
            "find-generic-password",
            "-s",
            cfg.keychain_service,
            "-a",
            cfg.keychain_account,
            "-w",
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    if res.returncode != 0:
        return None
    token = res.stdout.strip()
    return token or None


_etag_cache: dict[str, tuple[str, Any]] = {}


def github_request(
    method: str,
    path: str,
    token: str,
    body: dict[str, Any] | None = None,
) -> Any:
    url = f"{API_BASE}{path}"
    payload = json.dumps(body).encode("utf-8") if body is not None else None
    headers = {
        "Accept": "application/vnd.github+json",
        "Authorization": f"Bearer {token}",
        "X-GitHub-Api-Version": API_VERSION,
        "User-Agent": "tart-runner/1.0",
    }
    if payload is not None:
        headers["Content-Type"] = "application/json"
    # Unchanged lists answer 304, which does not count against the rate limit.
    cached = _etag_cache.get(url) if method == "GET" else None
    if cached is not None:
        headers["If-None-Match"] = cached[0]
    req = urllib.request.Request(url, data=payload, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            raw = resp.read()
            data = json.loads(raw.decode("utf-8")) if raw else {}
            etag = resp.headers.get("ETag")
    except urllib.error.HTTPError as exc:
        if exc.code == 304 and cached is not None:
            return cached[1]
        raise GitHubError(f"{method} {path}: HTTP {exc.code}") from exc
    except (OSError, http.client.HTTPException, ValueError) as exc:
        raise GitHubError(f"{method} {path}: {exc}") from exc
    if method == "GET" and etag:
        if len(_etag_cache) >= 512:
            _etag_cache.clear()
        _etag_cache[url] = (etag, data)
    return data


def github_list(path: str, key: str, token: str) -> list[dict[str, Any]]:
    items: list[dict[str, Any]] = []
    sep = "&" if "?" in path else "?"
    for page in range(1, MAX_PAGES + 1):
        data = github_request("GET", f"{path}{sep}per_page={PAGE_SIZE}&page={page}", token)
        batch = data.get(key, [])
        items.extend(batch)
        if len(batch) < PAGE_SIZE:
            return items
    raise GitHubError(f"GET {path}: more than {MAX_PAGES * PAGE_SIZE} results")


def list_active_runs(repo: RepoConfig, token: str) -> list[dict[str, Any]]:
    runs: dict[int, dict[str, Any]] = {}
    for status in ACTIVE_RUN_STATUSES:
        for run in github_list(f"/repos/{repo.name}/actions/runs?status={status}", "workflow_runs", token):
            runs.setdefault(int(run["id"]), run)
    return list(runs.values())


def list_run_jobs(repo: RepoConfig, run_id: int, token: str) -> list[dict[str, Any]]:
    return github_list(f"/repos/{repo.name}/actions/runs/{run_id}/jobs", "jobs", token)


def job_matches(job_labels: list[str], runner_labels: tuple[str, ...]) -> bool:
    # The rule GitHub assigns by: every requested label is one the runner has.
    if not job_labels:
        return False
    avail = {lbl.lower() for lbl in runner_labels}
    return {lbl.lower() for lbl in job_labels}.issubset(avail)


def run_is_allowed(run: dict[str, Any], repo: RepoConfig) -> bool:
    event = run.get("event", "")
    if event not in repo.allow_events:
        return False
    actor = ((run.get("actor") or {}).get("login") or "").lower()
    if repo.skip_actors and (not actor or actor in repo.skip_actors):
        return False
    head_repo = (run.get("head_repository") or {}).get("full_name")
    if not head_repo:
        return event == "schedule"
    return head_repo.lower() == repo.name.lower()


def disallowed_queued_job_reason(repo: RepoConfig, token: str, runs: list[dict[str, Any]]) -> str | None:
    # A runner registered for the repo takes any queued job its labels satisfy, whatever the
    # event, so one such job from a run that is not allowed blocks the repo.
    for run in runs:
        if run_is_allowed(run, repo):
            continue
        run_id = int(run["id"])
        for job in list_run_jobs(repo, run_id, token):
            if job.get("status") == "queued" and job_matches(job.get("labels", []), repo.labels):
                return (
                    f"disallowed run {run_id} (event={run.get('event')}, "
                    f"actor={(run.get('actor') or {}).get('login') or 'unknown'}) "
                    f"has queued job {job['id']} matching {list(repo.labels)}"
                )
    return None


def find_candidate(
    repo: RepoConfig, token: str, runs: list[dict[str, Any]], skip_ids: set[int]
) -> dict[str, Any] | None:
    for run in runs:
        if not run_is_allowed(run, repo):
            continue
        for job in list_run_jobs(repo, int(run["id"]), token):
            if job.get("status") != "queued" or int(job["id"]) in skip_ids:
                continue
            if job_matches(job.get("labels", []), repo.labels):
                return job
    return None


def is_pull_request(run: dict[str, Any]) -> bool:
    return run.get("event") == "pull_request"


def find_matching_job(cfg: Config, token: str, skip_ids: set[int]) -> tuple[RepoConfig, dict[str, Any]] | None:
    # A release, a push or a scheduled build never waits behind pull request checks.
    waiting_pull_request: tuple[RepoConfig, dict[str, Any]] | None = None
    for repo in cfg.repos:
        try:
            runs = list_active_runs(repo, token)
            urgent = find_candidate(repo, token, [r for r in runs if not is_pull_request(r)], skip_ids)
            candidate = urgent
            if candidate is None and waiting_pull_request is None:
                candidate = find_candidate(repo, token, [r for r in runs if is_pull_request(r)], skip_ids)
            if candidate is None:
                continue
            reason = disallowed_queued_job_reason(repo, token, runs)
        except GitHubError as exc:
            log(f"warn: {repo.name}: {exc}")
            continue
        if reason is not None:
            log(f"warn: refusing to start {repo.name} job {candidate['id']}: {reason}")
            continue
        if urgent is not None:
            return repo, candidate
        waiting_pull_request = repo, candidate
    return waiting_pull_request


def assigned_job(
    repo: RepoConfig, token: str, runner_name: str
) -> tuple[dict[str, Any], dict[str, Any]] | None:
    for run in list_active_runs(repo, token):
        for job in list_run_jobs(repo, int(run["id"]), token):
            # A finished job keeps its runner's name.
            if job.get("runner_name") == runner_name and job.get("status") == "in_progress":
                return run, job
    return None


def tart_env(cfg: Config) -> dict[str, str]:
    env = dict(os.environ)
    env["TART_HOME"] = cfg.tart_home
    return env


def tart_cmd(cfg: Config, *args: str, timeout: int = 120) -> subprocess.CompletedProcess[str]:
    cmd = [cfg.tart_bin, *args]
    try:
        return subprocess.run(
            cmd,
            env=tart_env(cfg),
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
    except subprocess.TimeoutExpired:
        return subprocess.CompletedProcess(cmd, 124, "", f"timed out after {timeout}s")


def job_slug(repo_name: str, job_id: int) -> str:
    short = re.sub(r"[^a-z0-9-]+", "-", repo_name.split("/")[-1].lower()).strip("-")[:24]
    return f"{short}-{job_id}"


def cleanup_orphaned_vms(cfg: Config) -> None:
    res = tart_cmd(cfg, "list", "--format", "json", timeout=30)
    if res.returncode != 0:
        return
    try:
        vms = json.loads(res.stdout)
    except json.JSONDecodeError:
        return
    for vm in vms:
        name = vm.get("Name", "")
        if not name.startswith(VM_PREFIX):
            continue
        log(f"cleaning orphaned VM {name}")
        if vm.get("State") == "running":
            tart_cmd(cfg, "stop", name, "--timeout", "10", timeout=30)
        tart_cmd(cfg, "delete", name, timeout=60)


def ssh_base(cfg: Config, ip: str) -> list[str]:
    return [
        "/usr/bin/ssh",
        "-i",
        cfg.ssh_key,
        "-o",
        "IdentitiesOnly=yes",
        "-o",
        "BatchMode=yes",
        "-o",
        "StrictHostKeyChecking=no",
        "-o",
        "UserKnownHostsFile=/dev/null",
        "-o",
        "LogLevel=ERROR",
        "-o",
        "ConnectTimeout=5",
        "-o",
        "ServerAliveInterval=30",
        "-o",
        "ServerAliveCountMax=3",
        f"{cfg.ssh_user}@{ip}",
    ]


def wait_for_ssh(
    cfg: Config,
    vm_name: str,
    proc: subprocess.Popen[Any],
    stop_event: threading.Event,
    deadline: float,
) -> str | None:
    while time.monotonic() < deadline and not stop_event.is_set():
        if proc.poll() is not None:
            raise RuntimeError(f"tart run exited with {proc.returncode} before SSH came up")
        res = tart_cmd(cfg, "ip", vm_name, timeout=10)
        ip = res.stdout.strip()
        if res.returncode == 0 and ip:
            probe = subprocess.run(
                [*ssh_base(cfg, ip), "true"],
                capture_output=True,
                text=True,
                timeout=15,
                check=False,
            )
            if probe.returncode == 0:
                return ip
        stop_event.wait(2)
    return None


def stop_and_delete_vm(cfg: Config, vm_name: str, proc: subprocess.Popen[Any] | None) -> None:
    tart_cmd(cfg, "stop", vm_name, "--timeout", "15", timeout=25)
    if proc is not None:
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            stop_process(proc)
    for attempt in range(5):
        del_res = tart_cmd(cfg, "delete", vm_name, timeout=60)
        if del_res.returncode == 0 or "does not exist" in del_res.stderr.lower():
            log(f"deleted VM {vm_name}")
            return
        log(f"warn: delete attempt {attempt + 1} for {vm_name} failed: {del_res.stderr.strip()}")
        time.sleep(2)


def stop_process(proc: subprocess.Popen[Any]) -> None:
    if proc.poll() is None:
        proc.terminate()
        try:
            proc.wait(timeout=15)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait(timeout=5)


def supervise_runner(
    cfg: Config,
    repo: RepoConfig,
    token: str,
    name: str,
    ssh_proc: subprocess.Popen[Any],
    stop_event: threading.Event,
    slot: Slot | None = None,
) -> str | None:
    """Waits for the runner to exit. Returns why it had to be stopped, or None.

    Tells `slot` when the runner took a job other than the one the VM was started for.
    """
    now = time.monotonic()
    deadline = now + cfg.job_timeout_seconds
    assign_deadline = now + ASSIGN_TIMEOUT_SECONDS
    next_check = now + ASSIGN_CHECK_SECONDS
    verified = False
    while ssh_proc.poll() is None:
        now = time.monotonic()
        if stop_event.is_set():
            return "shutdown"
        if now >= deadline:
            return "job timeout"
        if not verified and now >= next_check:
            next_check = now + ASSIGN_CHECK_SECONDS
            # The checks before registration cannot see a job queued after them, so confirm
            # the job the runner actually took.
            try:
                found = assigned_job(repo, token, name)
            except GitHubError as exc:
                log(f"warn: could not check the job taken by {name}: {exc}")
                found = None
            if found is not None:
                run, job = found
                if not run_is_allowed(run, repo):
                    return f"took job {job['id']} of disallowed run {run['id']} (event={run.get('event')})"
                log(f"{name} took job {job['id']} of run {run['id']} (event={run.get('event')})")
                verified = True
                if slot is not None and int(job["id"]) != slot.job_id:
                    log(f"job {slot.job_id} still waits for a runner")
                    slot.took_another_job()
            elif now >= assign_deadline:
                return f"no job confirmed within {ASSIGN_TIMEOUT_SECONDS}s"
        stop_event.wait(2)
    return None


def run_job(
    cfg: Config,
    repo: RepoConfig,
    job: dict[str, Any],
    token: str,
    stop_event: threading.Event,
    slot: Slot,
) -> None:
    job_id = int(job["id"])
    slug = job_slug(repo.name, job_id)
    vm_name = f"{VM_PREFIX}{slug}"
    # The runner name is shown in the job's public log, so it carries no host name. It is
    # unique per attempt: GitHub keeps a runner that was cut off mid-job registered for a
    # while, and answers 409 to a second registration under the same name.
    name = f"ephemeral-{slug}-{secrets.token_hex(3)}"
    proc: subprocess.Popen[bytes] | None = None
    ssh_proc: subprocess.Popen[str] | None = None
    runner_id: int | None = None
    cloned = False
    ok = False
    started = time.monotonic()
    log(f"starting {repo.name} job {job_id} ({job.get('name', '')}) in {vm_name}")
    try:
        clone = tart_cmd(cfg, "clone", cfg.golden, vm_name, timeout=180)
        if clone.returncode != 0:
            raise RuntimeError(f"tart clone failed: {clone.stderr.strip()}")
        cloned = True

        tune = tart_cmd(
            cfg,
            "set",
            vm_name,
            "--cpu",
            str(cfg.vm_cpus),
            "--memory",
            str(cfg.vm_memory_mb),
            timeout=30,
        )
        if tune.returncode != 0:
            raise RuntimeError(f"tart set failed: {tune.stderr.strip()}")

        # Output goes to the runner log: a Softnet that cannot start says why there.
        proc = subprocess.Popen(
            [cfg.tart_bin, "run", "--no-graphics", *SOFTNET_ARGS, vm_name],
            env=tart_env(cfg),
            stdin=subprocess.DEVNULL,
        )

        ip = wait_for_ssh(cfg, vm_name, proc, stop_event, time.monotonic() + 120)
        if not ip:
            raise RuntimeError(f"timed out waiting for SSH on {vm_name}")

        reason = disallowed_queued_job_reason(repo, token, list_active_runs(repo, token))
        if reason is not None:
            raise RuntimeError(f"aborted before generate-jitconfig: {reason}")

        jit_res = github_request(
            "POST",
            f"/repos/{repo.name}/actions/runners/generate-jitconfig",
            token,
            body={
                "name": name,
                "runner_group_id": 1,
                "labels": list(repo.labels),
                "work_folder": "_work",
            },
        )
        runner_id = int(jit_res["runner"]["id"])

        ssh_proc = subprocess.Popen(
            [*ssh_base(cfg, ip), GUEST_RUNNER_CMD],
            stdin=subprocess.PIPE,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            text=True,
        )
        assert ssh_proc.stdin is not None
        ssh_proc.stdin.write(jit_res["encoded_jit_config"])
        ssh_proc.stdin.close()

        stopped = supervise_runner(cfg, repo, token, name, ssh_proc, stop_event, slot)
        elapsed = time.monotonic() - started
        if stopped is None:
            ok = True
            log(f"finished the runner in {vm_name} in {elapsed:.1f}s (exit={ssh_proc.returncode})")
        else:
            log(f"stopped runner in {vm_name} after {elapsed:.1f}s: {stopped}")
    except Exception as exc:
        log(f"error: {repo.name} job {job_id} failed: {exc}")
    finally:
        try:
            if ssh_proc is not None:
                stop_process(ssh_proc)
            if cloned:
                stop_and_delete_vm(cfg, vm_name, proc)
            if runner_id is not None:
                # A runner that never ran a job stays registered. GitHub already removed one
                # that finished its job (404) and refuses while it thinks one is busy (422).
                try:
                    github_request("DELETE", f"/repos/{repo.name}/actions/runners/{runner_id}", token)
                except GitHubError as exc:
                    if "HTTP 404" not in str(exc):
                        log(f"warn: could not remove runner {name}: {exc}")
        except Exception as exc:
            log(f"error: cleanup of {vm_name} failed: {exc}")
        finally:
            slot.done(ok)


def main() -> int:
    if len(sys.argv) != 2:
        print(f"usage: {sys.argv[0]} CONFIG_TOML", file=sys.stderr)
        return 2

    cfg = load_config(pathlib.Path(sys.argv[1]))
    stop_event = threading.Event()
    slots = Slots(cfg.max_concurrent)
    threads: list[threading.Thread] = []
    warned_mount = False
    warned_token = False
    warned_golden = False
    cleaned = False

    def handle_signal(signum: int, _frame: Any) -> None:
        log(f"received signal {signum}; stopping")
        stop_event.set()

    signal.signal(signal.SIGTERM, handle_signal)
    signal.signal(signal.SIGINT, handle_signal)

    while not stop_event.is_set():
        if not pathlib.Path(cfg.tart_home).is_dir():
            if not warned_mount:
                log(f"waiting for TART_HOME {cfg.tart_home} to mount")
                warned_mount = True
            stop_event.wait(cfg.poll_seconds)
            continue
        warned_mount = False

        if not pathlib.Path(cfg.tart_bin).is_file():
            log(f"waiting for tart binary at {cfg.tart_bin}")
            stop_event.wait(cfg.poll_seconds)
            continue

        if not cleaned:
            cleanup_orphaned_vms(cfg)
            cleaned = True

        golden_check = tart_cmd(cfg, "list", "--format", "json", timeout=30)
        has_golden = False
        if golden_check.returncode == 0:
            try:
                has_golden = any(
                    vm.get("Name") == cfg.golden for vm in json.loads(golden_check.stdout)
                )
            except json.JSONDecodeError:
                has_golden = False
        if not has_golden:
            if not warned_golden:
                log(f"waiting for golden VM '{cfg.golden}' in {cfg.tart_home} (run tart-runner-bake)")
                warned_golden = True
            stop_event.wait(cfg.poll_seconds)
            continue
        warned_golden = False

        token = read_token(cfg)
        if not token:
            if not warned_token:
                log(
                    f"waiting for GitHub token in login Keychain "
                    f"(service='{cfg.keychain_service}', account='{cfg.keychain_account}')"
                )
                warned_token = True
            stop_event.wait(cfg.poll_seconds)
            continue
        warned_token = False

        threads = [t for t in threads if t.is_alive()]
        if not slots.has_free():
            stop_event.wait(cfg.poll_seconds)
            continue

        match = find_matching_job(cfg, token, slots.skip_ids(time.monotonic()))
        if match is not None:
            repo, job = match
            t = threading.Thread(
                target=run_job,
                args=(cfg, repo, job, token, stop_event, slots.start(int(job["id"]))),
                daemon=False,
            )
            t.start()
            threads.append(t)
            continue

        stop_event.wait(cfg.poll_seconds)

    for t in threads:
        t.join(timeout=45)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
