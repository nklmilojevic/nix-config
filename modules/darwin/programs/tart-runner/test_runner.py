import io
import re
import time
import unittest
import urllib.error
from unittest import mock

import runner

LABELS = ("self-hosted", "macOS", "ARM64", "mac")
REPO = runner.RepoConfig(
    name="owner/repo",
    labels=LABELS,
    allow_events=frozenset({"push", "schedule", "pull_request"}),
)
CONFIG = runner.Config(
    tart_home="",
    golden="",
    tart_bin="",
    ssh_user="",
    ssh_key="",
    keychain_service="",
    keychain_account="",
    poll_seconds=1,
    max_concurrent=1,
    vm_cpus=1,
    vm_memory_mb=1,
    job_timeout_seconds=3600,
    repos=(REPO,),
)


def make_run(run_id, event="push", status="queued", head="owner/repo", actor="owner"):
    return {
        "id": run_id,
        "event": event,
        "status": status,
        "head_repository": {"full_name": head} if head else None,
        "actor": {"login": actor} if actor else None,
    }


def make_job(job_id, labels=LABELS, status="queued", runner_name=None):
    return {"id": job_id, "labels": list(labels), "status": status, "runner_name": runner_name}


class FakeGitHub:
    """Serves the two list endpoints from {run: [jobs]}, paginated like the real API."""

    def __init__(self, runs):
        self.runs = runs
        self.fail = None

    def __call__(self, method, path, token, body=None):
        if self.fail and self.fail in path:
            raise runner.GitHubError(f"{method} {path}: HTTP 500")
        page = int(re.search(r"[?&]page=(\d+)", path).group(1))
        window = slice((page - 1) * runner.PAGE_SIZE, page * runner.PAGE_SIZE)
        jobs_of = re.search(r"/actions/runs/(\d+)/jobs", path)
        if jobs_of:
            jobs = next(j for r, j in self.runs if r["id"] == int(jobs_of.group(1)))
            return {"jobs": jobs[window]}
        status = re.search(r"status=(\w+)", path).group(1)
        return {"workflow_runs": [r for r, _ in self.runs if r["status"] == status][window]}


class GitHubCase(unittest.TestCase):
    def github(self, runs):
        fake = FakeGitHub(runs)
        for name, value in (("github_request", fake), ("log", lambda _msg: None)):
            patcher = mock.patch.object(runner, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)
        return fake

    def picked(self, skip_ids=frozenset()):
        match = runner.find_matching_job(CONFIG, "token", set(skip_ids))
        return match and match[1]["id"]


class JobMatches(unittest.TestCase):
    def test_follows_github_label_subset_rule(self):
        self.assertTrue(runner.job_matches(["self-hosted", "macos", "arm64", "MAC"], LABELS))
        self.assertTrue(runner.job_matches(["mac"], LABELS))
        self.assertTrue(runner.job_matches(["macOS"], LABELS))
        self.assertFalse(runner.job_matches(["self-hosted", "linux"], LABELS))
        self.assertFalse(runner.job_matches(["macos-26"], LABELS))
        self.assertFalse(runner.job_matches([], LABELS))


class RunIsAllowed(unittest.TestCase):
    def test_event_must_be_listed(self):
        self.assertTrue(runner.run_is_allowed(make_run(1, event="push"), REPO))
        self.assertFalse(runner.run_is_allowed(make_run(1, event="pull_request_target"), REPO))

    def test_fork_head_is_refused(self):
        self.assertFalse(runner.run_is_allowed(make_run(1, event="pull_request", head="fork/repo"), REPO))
        self.assertTrue(runner.run_is_allowed(make_run(1, event="pull_request", head="Owner/Repo"), REPO))

    def test_missing_head_only_passes_for_schedule(self):
        self.assertFalse(runner.run_is_allowed(make_run(1, event="push", head=None), REPO))
        self.assertTrue(runner.run_is_allowed(make_run(1, event="schedule", head=None), REPO))

    def test_skip_actors(self):
        repo = runner.RepoConfig(REPO.name, LABELS, REPO.allow_events, frozenset({"renovate[bot]"}))
        self.assertFalse(runner.run_is_allowed(make_run(1, actor="Renovate[bot]"), repo))
        self.assertFalse(runner.run_is_allowed(make_run(1, actor=None), repo))
        self.assertTrue(runner.run_is_allowed(make_run(1, actor="owner"), repo))


class FindMatchingJob(GitHubCase):
    def test_picks_a_queued_job_of_an_allowed_run(self):
        self.github([(make_run(1, status="in_progress"), [make_job(10, status="completed"), make_job(11)])])
        self.assertEqual(self.picked(), 11)

    def test_skips_jobs_already_running_or_cooling_down(self):
        self.github([(make_run(1), [make_job(10), make_job(11)])])
        self.assertEqual(self.picked(skip_ids={10}), 11)
        self.assertIsNone(self.picked(skip_ids={10, 11}))

    def test_pull_request_checks_wait_behind_other_runs(self):
        pull = make_run(1, event="pull_request")
        self.github([(pull, [make_job(10)]), (make_run(2, event="schedule"), [make_job(20)])])
        self.assertEqual(self.picked(), 20)
        self.assertEqual(self.picked(skip_ids={20}), 10)

    def test_another_repository_release_goes_before_a_pull_request(self):
        other = runner.RepoConfig("owner/other", LABELS, REPO.allow_events)
        fake = self.github([(make_run(1, event="pull_request"), [make_job(10)])])
        serve = fake.__call__

        def by_repo(method, path, token, body=None):
            if "/owner/other/" in path:
                return FakeGitHub([(make_run(5, head="owner/other"), [make_job(50)])])(method, path, token, body)
            return serve(method, path, token, body)

        with mock.patch.object(runner, "github_request", by_repo):
            cfg = runner.Config(**{**CONFIG.__dict__, "repos": (REPO, other)})
            repo, job = runner.find_matching_job(cfg, "token", set())
        self.assertEqual((repo.name, job["id"]), ("owner/other", 50))

    def test_ignores_jobs_for_other_runners(self):
        self.github([(make_run(1), [make_job(10, labels=["macos-26"])])])
        self.assertIsNone(self.picked())

    def test_refuses_while_a_fork_run_has_a_matching_job(self):
        fork = make_run(2, event="pull_request", head="fork/repo")
        self.github([(make_run(1), [make_job(10)]), (fork, [make_job(20)])])
        self.assertIsNone(self.picked())

    def test_refuses_for_a_matching_job_that_omits_self_hosted(self):
        fork = make_run(2, event="pull_request", head="fork/repo")
        self.github([(make_run(1), [make_job(10)]), (fork, [make_job(20, labels=["mac"])])])
        self.assertIsNone(self.picked())

    def test_refuses_for_disallowed_runs_in_every_active_status(self):
        for status in ("in_progress", "waiting", "pending", "requested"):
            with self.subTest(status=status):
                fork = make_run(2, event="pull_request", head="fork/repo", status=status)
                self.github([(make_run(1), [make_job(10)]), (fork, [make_job(20)])])
                self.assertIsNone(self.picked())

    def test_disallowed_run_without_a_matching_queued_job_does_not_block(self):
        fork = make_run(2, event="pull_request", head="fork/repo")
        jobs = [make_job(20, labels=["macos-26"]), make_job(21, status="in_progress")]
        self.github([(make_run(1), [make_job(10)]), (fork, jobs)])
        self.assertEqual(self.picked(), 10)

    def test_sees_a_disallowed_run_beyond_the_first_page(self):
        allowed = [(make_run(i), [make_job(1000 + i, labels=["macos-26"])]) for i in range(1, 150)]
        fork = make_run(900, event="pull_request", head="fork/repo")
        self.github([(make_run(500), [make_job(10)]), *allowed, (fork, [make_job(20)])])
        self.assertIsNone(self.picked())

    def test_sees_a_disallowed_job_beyond_the_first_page(self):
        fork = make_run(2, event="pull_request", head="fork/repo")
        jobs = [make_job(2000 + i, labels=["macos-26"]) for i in range(120)] + [make_job(20)]
        self.github([(make_run(1), [make_job(10)]), (fork, jobs)])
        self.assertIsNone(self.picked())

    def test_api_failure_starts_nothing(self):
        for failing in ("status=waiting", "runs/2/jobs"):
            with self.subTest(failing=failing):
                fork = make_run(2, event="pull_request", head="fork/repo")
                fake = self.github([(make_run(1), [make_job(10)]), (fork, [make_job(20, labels=["x"])])])
                fake.fail = failing
                self.assertIsNone(self.picked())

    def test_more_pages_than_the_cap_is_an_error(self):
        many = [(make_run(i), []) for i in range(1, runner.PAGE_SIZE * runner.MAX_PAGES + 1)]
        self.github(many)
        with self.assertRaises(runner.GitHubError):
            runner.list_active_runs(REPO, "token")


class FakeProcess:
    def __init__(self, polls_until_exit):
        self.polls = polls_until_exit
        self.returncode = 0

    def poll(self):
        self.polls -= 1
        return None if self.polls > 0 else 0


class FakeStop:
    def is_set(self):
        return False

    def wait(self, _seconds):
        return False


class SlotsCase(unittest.TestCase):
    def test_a_vm_holds_a_slot_and_its_job_until_it_is_gone(self):
        slots = runner.Slots(2)
        first, second = slots.start(1), slots.start(2)
        self.assertFalse(slots.has_free())
        self.assertEqual(slots.skip_ids(0), {1, 2})
        first.done(True)
        self.assertTrue(slots.has_free())
        self.assertEqual(slots.skip_ids(0), {2})
        second.done(True)
        self.assertEqual((slots.running, slots.skip_ids(0)), (0, set()))

    def test_a_failed_job_cools_down(self):
        slots = runner.Slots(1)
        slots.start(1).done(False)
        self.assertTrue(slots.has_free())
        now = time.monotonic()
        self.assertEqual(slots.skip_ids(now), {1})
        self.assertEqual(slots.skip_ids(now + runner.RETRY_COOLDOWN_SECONDS + 1), set())

    def test_a_vm_that_gave_up_its_job_leaves_a_later_claim_alone(self):
        slots = runner.Slots(2)
        first = slots.start(1)
        first.took_another_job()
        self.assertEqual(slots.skip_ids(0), set())
        # A second VM starts for job 1, then the first VM ends, badly.
        second = slots.start(1)
        first.done(False)
        self.assertEqual((slots.running, slots.skip_ids(time.monotonic())), (1, {1}))
        second.done(True)
        self.assertEqual((slots.running, slots.skip_ids(time.monotonic())), (0, set()))


class SuperviseRunner(GitHubCase):
    def supervise(self, polls=5, assign_timeout=600, slot=None):
        with (
            mock.patch.object(runner, "ASSIGN_CHECK_SECONDS", 0),
            mock.patch.object(runner, "ASSIGN_TIMEOUT_SECONDS", assign_timeout),
        ):
            return runner.supervise_runner(
                CONFIG, REPO, "token", "ephemeral-x", FakeProcess(polls), FakeStop(), slot
            )

    def test_runs_to_the_end_on_an_allowed_job(self):
        job = make_job(10, status="in_progress", runner_name="ephemeral-x")
        self.github([(make_run(1, status="in_progress"), [job])])
        self.assertIsNone(self.supervise())

    def test_a_runner_that_took_another_job_frees_the_one_it_was_started_for(self):
        slots = runner.Slots(2)
        slot = slots.start(10)
        other = make_job(11, status="in_progress", runner_name="ephemeral-x")
        waiting = make_job(10, status="queued")
        self.github([(make_run(1, status="in_progress"), [other, waiting])])
        self.assertIsNone(self.supervise(slot=slot))
        # The VM still runs, and job 10 can get the other slot.
        self.assertEqual(slots.running, 1)
        self.assertEqual(slots.skip_ids(0), set())

    def test_a_runner_that_took_its_own_job_keeps_it_claimed(self):
        slots = runner.Slots(2)
        slot = slots.start(10)
        job = make_job(10, status="in_progress", runner_name="ephemeral-x")
        self.github([(make_run(1, status="in_progress"), [job])])
        self.assertIsNone(self.supervise(slot=slot))
        self.assertEqual(slots.skip_ids(0), {10})

    def test_stops_a_runner_that_took_a_disallowed_job(self):
        fork = make_run(2, event="pull_request", head="fork/repo", status="in_progress")
        job = make_job(20, status="in_progress", runner_name="ephemeral-x")
        self.github([(make_run(1), [make_job(10)]), (fork, [job])])
        self.assertIn("disallowed run 2", self.supervise())

    def test_stops_a_runner_no_job_can_be_confirmed_for(self):
        other = make_job(10, status="in_progress", runner_name="someone-else")
        self.github([(make_run(1, status="in_progress"), [other])])
        self.assertIn("no job confirmed", self.supervise(assign_timeout=0))

    def test_a_finished_job_of_an_earlier_runner_with_the_same_name_does_not_count(self):
        done = make_job(10, status="completed", runner_name="ephemeral-x")
        fork = make_run(2, event="pull_request", head="fork/repo", status="in_progress")
        taken = make_job(20, status="in_progress", runner_name="ephemeral-x")
        self.github([(make_run(1, status="in_progress"), [done]), (fork, [taken])])
        self.assertIn("disallowed run 2", self.supervise())

    def test_stops_when_the_check_keeps_failing(self):
        fake = self.github([(make_run(1), [make_job(10)])])
        fake.fail = "status=queued"
        self.assertIn("no job confirmed", self.supervise(assign_timeout=0))


class FakeResponse(io.BytesIO):
    headers = {"ETag": 'W/"v1"'}


class GitHubRequest(unittest.TestCase):
    def setUp(self):
        runner._etag_cache.clear()

    def test_reuses_the_body_of_an_unchanged_list(self):
        sent = []

        def urlopen(req, timeout):
            sent.append(req.get_header("If-none-match"))
            if len(sent) == 1:
                return FakeResponse(b'{"jobs": [1]}')
            raise urllib.error.HTTPError(req.full_url, 304, "Not Modified", {}, None)

        with mock.patch.object(runner.urllib.request, "urlopen", urlopen):
            first = runner.github_request("GET", "/x", "token")
            second = runner.github_request("GET", "/x", "token")
        self.assertEqual(sent, [None, 'W/"v1"'])
        self.assertEqual(first, second)

    def test_every_transport_failure_is_a_github_error(self):
        failures = (
            urllib.error.HTTPError("u", 500, "boom", {}, None),
            urllib.error.URLError("dns"),
            TimeoutError(),
            ConnectionResetError(),
            runner.http.client.IncompleteRead(b""),
        )
        for failure in failures:
            with self.subTest(failure=type(failure).__name__):
                with mock.patch.object(runner.urllib.request, "urlopen", side_effect=failure):
                    with self.assertRaises(runner.GitHubError):
                        runner.github_request("GET", "/y", "token")

    def test_empty_body_is_an_empty_object(self):
        with mock.patch.object(runner.urllib.request, "urlopen", return_value=FakeResponse(b"")):
            self.assertEqual(runner.github_request("DELETE", "/z", "token"), {})


if __name__ == "__main__":
    unittest.main()
