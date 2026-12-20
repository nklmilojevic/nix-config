#!/usr/bin/env python3
"""Update local Nix overlay packages in pkgs/ from upstream release metadata."""

from __future__ import annotations

import argparse
import base64
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from enum import Enum
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
from typing import Any, Callable, Mapping
import urllib.request

ARCHIVE_EXTENSIONS = (".tar.gz", ".zip", ".tar.xz", ".tgz")
HEX_LENGTHS = {"sha256": 64, "sha512": 128}
HEX_RE = re.compile(r"^[0-9a-fA-F]+$")
HTTP_TIMEOUT_SECONDS = 30
USER_AGENT = "nix-config-update-overlays"


class Status(str, Enum):
    UP_TO_DATE = "UP_TO_DATE"
    UPDATED = "UPDATED"
    OUTDATED = "OUTDATED"
    PINNED = "PINNED"
    SKIPPED = "SKIPPED"
    ERROR = "ERROR"


@dataclass(frozen=True)
class GitHubSource:
    target: str
    hash: str


@dataclass(frozen=True)
class AntigravitySource:
    platform: str
    url: str
    hash: str


@dataclass(frozen=True)
class ClaudeCodeSource:
    platform: str
    hash: str


@dataclass(frozen=True)
class GitHubReleaseSpec:
    repo: str
    asset: str
    sources: dict[str, GitHubSource]
    tag_prefix: str = "v"
    pinned: bool = False
    pin_reason: str | None = None


@dataclass(frozen=True)
class AntigravityManifestSpec:
    manifest_base_url: str
    sources: dict[str, AntigravitySource]
    pinned: bool = False
    pin_reason: str | None = None


@dataclass(frozen=True)
class ClaudeCodeManifestSpec:
    version_url: str
    manifest_base_url: str
    sources: dict[str, ClaudeCodeSource]
    pinned: bool = False
    pin_reason: str | None = None


UpdateSpec = GitHubReleaseSpec | AntigravityManifestSpec | ClaudeCodeManifestSpec


@dataclass(frozen=True)
class PackageSpec:
    name: str
    file: str
    pname: str
    version: str
    update: UpdateSpec | None


@dataclass(frozen=True)
class SourceUpdate:
    hash: str
    url: str | None = None


@dataclass(frozen=True)
class CheckOutcome:
    package: PackageSpec
    status: Status
    new_version: str | None = None
    new_sources: dict[str, SourceUpdate] | None = None
    message: str = ""


def hex_to_sri(algo: str, hex_digest: str) -> str:
    expected_len = HEX_LENGTHS.get(algo)
    if expected_len is None:
        raise ValueError(f"unsupported hash algorithm: {algo!r}")
    if (
        not isinstance(hex_digest, str)
        or len(hex_digest) != expected_len
        or not HEX_RE.match(hex_digest)
    ):
        raise ValueError(
            f"invalid {algo} hex digest: expected {expected_len} hex characters"
        )
    encoded = base64.b64encode(bytes.fromhex(hex_digest)).decode("ascii")
    return f"{algo}-{encoded}"


def digest_to_sri(digest: str) -> str:
    if not isinstance(digest, str) or ":" not in digest:
        raise ValueError(f"invalid digest format: {digest!r}")
    algo, hex_digest = digest.split(":", 1)
    return hex_to_sri(algo.lower(), hex_digest)


def _require_str(mapping: Mapping[str, Any], key: str, context: str) -> str:
    value = mapping.get(key)
    if not isinstance(value, str) or not value:
        raise ValueError(f"{context}: missing or invalid string field {key!r}")
    return value


def _parse_update_spec(raw: Any, pkg_name: str) -> UpdateSpec | None:
    if raw is None:
        return None
    if not isinstance(raw, Mapping):
        raise ValueError(f"{pkg_name}: passthru.update must be an attrset or null")

    update_type = _require_str(raw, "type", f"{pkg_name}.update")
    pinned = raw.get("pinned", False)
    if not isinstance(pinned, bool):
        raise ValueError(f"{pkg_name}.update: 'pinned' must be a boolean")
    pin_reason = raw.get("pinReason")
    if pin_reason is not None and not isinstance(pin_reason, str):
        raise ValueError(f"{pkg_name}.update: 'pinReason' must be a string")

    raw_sources = raw.get("sources")
    if not isinstance(raw_sources, Mapping) or not raw_sources:
        raise ValueError(f"{pkg_name}.update: 'sources' must be a non-empty attrset")

    if update_type == "github-release":
        repo = _require_str(raw, "repo", f"{pkg_name}.update")
        asset = _require_str(raw, "asset", f"{pkg_name}.update")
        tag_prefix = raw.get("tagPrefix", "v")
        if not isinstance(tag_prefix, str):
            raise ValueError(f"{pkg_name}.update: 'tagPrefix' must be a string")
        sources: dict[str, GitHubSource] = {}
        for system, entry in raw_sources.items():
            if not isinstance(entry, Mapping):
                raise ValueError(
                    f"{pkg_name}.update.sources.{system}: must be an attrset"
                )
            sources[system] = GitHubSource(
                target=_require_str(
                    entry, "target", f"{pkg_name}.update.sources.{system}"
                ),
                hash=_require_str(entry, "hash", f"{pkg_name}.update.sources.{system}"),
            )
        return GitHubReleaseSpec(
            repo=repo,
            asset=asset,
            sources=sources,
            tag_prefix=tag_prefix,
            pinned=pinned,
            pin_reason=pin_reason,
        )

    if update_type == "antigravity-manifest":
        manifest_base_url = _require_str(raw, "manifestBaseUrl", f"{pkg_name}.update")
        ag_sources: dict[str, AntigravitySource] = {}
        for system, entry in raw_sources.items():
            if not isinstance(entry, Mapping):
                raise ValueError(
                    f"{pkg_name}.update.sources.{system}: must be an attrset"
                )
            ag_sources[system] = AntigravitySource(
                platform=_require_str(
                    entry, "platform", f"{pkg_name}.update.sources.{system}"
                ),
                url=_require_str(entry, "url", f"{pkg_name}.update.sources.{system}"),
                hash=_require_str(entry, "hash", f"{pkg_name}.update.sources.{system}"),
            )
        return AntigravityManifestSpec(
            manifest_base_url=manifest_base_url,
            sources=ag_sources,
            pinned=pinned,
            pin_reason=pin_reason,
        )

    if update_type == "claude-code-manifest":
        version_url = _require_str(raw, "versionUrl", f"{pkg_name}.update")
        manifest_base_url = _require_str(raw, "manifestBaseUrl", f"{pkg_name}.update")
        cc_sources: dict[str, ClaudeCodeSource] = {}
        for system, entry in raw_sources.items():
            if not isinstance(entry, Mapping):
                raise ValueError(
                    f"{pkg_name}.update.sources.{system}: must be an attrset"
                )
            cc_sources[system] = ClaudeCodeSource(
                platform=_require_str(
                    entry, "platform", f"{pkg_name}.update.sources.{system}"
                ),
                hash=_require_str(entry, "hash", f"{pkg_name}.update.sources.{system}"),
            )
        return ClaudeCodeManifestSpec(
            version_url=version_url,
            manifest_base_url=manifest_base_url,
            sources=cc_sources,
            pinned=pinned,
            pin_reason=pin_reason,
        )

    raise ValueError(f"{pkg_name}.update: unsupported update type {update_type!r}")


def parse_package_specs(raw: Mapping[str, Any]) -> dict[str, PackageSpec]:
    if not isinstance(raw, Mapping):
        raise ValueError("overlayUpdateSpecs must be a JSON object")
    specs: dict[str, PackageSpec] = {}
    for name, entry in raw.items():
        if not isinstance(entry, Mapping):
            raise ValueError(f"{name}: package spec must be an object")
        specs[name] = PackageSpec(
            name=name,
            file=_require_str(entry, "file", name),
            pname=_require_str(entry, "pname", name),
            version=_require_str(entry, "version", name),
            update=_parse_update_spec(entry.get("update"), name),
        )
    return specs


def load_overlay_specs(repo_root: Path) -> dict[str, PackageSpec]:
    target = f"path:{repo_root.resolve()}#lib.overlayUpdateSpecs"
    proc = subprocess.run(
        ["nix", "eval", "--json", target],
        capture_output=True,
        text=True,
        check=False,
    )
    if proc.returncode != 0:
        detail = proc.stderr.strip() or proc.stdout.strip() or "unknown error"
        raise RuntimeError(f"nix eval failed for {target}: {detail}")
    try:
        raw = json.loads(proc.stdout)
    except json.JSONDecodeError as exc:
        raise RuntimeError(f"invalid JSON from nix eval: {exc}") from exc
    return parse_package_specs(raw)


def _http_get_json(url: str, headers: Mapping[str, str] | None = None) -> Any:
    req_headers = {"User-Agent": USER_AGENT}
    if headers:
        req_headers.update(headers)
    req = urllib.request.Request(url, headers=req_headers)
    with urllib.request.urlopen(req, timeout=HTTP_TIMEOUT_SECONDS) as resp:
        return json.loads(resp.read().decode("utf-8"))


def _fetch_github_json(endpoint: str) -> Any:
    if shutil.which("gh"):
        proc = subprocess.run(
            ["gh", "api", endpoint],
            capture_output=True,
            text=True,
            timeout=HTTP_TIMEOUT_SECONDS,
            check=False,
        )
        if proc.returncode == 0:
            try:
                return json.loads(proc.stdout)
            except json.JSONDecodeError:
                pass

    headers = {"Accept": "application/vnd.github+json"}
    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if token:
        headers["Authorization"] = f"Bearer {token}"
    return _http_get_json(f"https://api.github.com/{endpoint}", headers=headers)


def fetch_github_latest_release(repo: str) -> dict[str, Any]:
    data = _fetch_github_json(f"repos/{repo}/releases/latest")
    if not isinstance(data, dict):
        raise ValueError(f"unexpected GitHub API response for {repo}")
    return data


def fetch_github_releases(repo: str) -> list[dict[str, Any]]:
    data = _fetch_github_json(f"repos/{repo}/releases?per_page=30")
    if not isinstance(data, list):
        raise ValueError(f"unexpected GitHub releases response for {repo}")
    return [r for r in data if isinstance(r, dict)]


def hash_url_sha256_sri(url: str) -> str:
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    digest = hashlib.sha256()
    with urllib.request.urlopen(req, timeout=HTTP_TIMEOUT_SECONDS * 2) as resp:
        while chunk := resp.read(65536):
            digest.update(chunk)
    return hex_to_sri("sha256", digest.hexdigest())


def fetch_antigravity_manifest(base_url: str, platform: str) -> dict[str, Any]:
    url = f"{base_url.rstrip('/')}/{platform}.json"
    data = _http_get_json(url)
    if not isinstance(data, dict):
        raise ValueError(f"unexpected manifest payload from {url}")
    return data


def check_github_release(
    pkg: PackageSpec,
    spec: GitHubReleaseSpec,
    *,
    fetch_release: Callable[[str], dict[str, Any]] = fetch_github_latest_release,
    fetch_releases: Callable[[str], list[dict[str, Any]]] = fetch_github_releases,
    download_hash: Callable[[str], str] = hash_url_sha256_sri,
) -> CheckOutcome:
    try:
        release = fetch_release(spec.repo)
    except Exception as exc:
        return CheckOutcome(pkg, Status.ERROR, message=f"GitHub fetch failed: {exc}")

    tag_name = release.get("tag_name")
    if not isinstance(tag_name, str) or not tag_name:
        return CheckOutcome(
            pkg, Status.ERROR, message="release response missing tag_name"
        )
    if spec.tag_prefix and not tag_name.startswith(spec.tag_prefix):
        # Monorepos (e.g. dmno-dev/varlock) publish unrelated plugin releases on
        # the same repo, so /releases/latest may not match tag_prefix.
        try:
            releases = fetch_releases(spec.repo)
        except Exception as exc:
            return CheckOutcome(
                pkg, Status.ERROR, message=f"GitHub releases fetch failed: {exc}"
            )
        matching = next(
            (
                r
                for r in releases
                if not r.get("draft")
                and not r.get("prerelease")
                and isinstance(r.get("tag_name"), str)
                and r["tag_name"].startswith(spec.tag_prefix)
            ),
            None,
        )
        if matching is None:
            return CheckOutcome(
                pkg,
                Status.ERROR,
                message=f"tag {tag_name!r} does not start with prefix {spec.tag_prefix!r}",
            )
        release = matching
        tag_name = matching["tag_name"]
    new_version = tag_name[len(spec.tag_prefix) :]
    if not new_version:
        return CheckOutcome(
            pkg, Status.ERROR, message=f"empty version after stripping prefix from {tag_name!r}"
        )

    raw_assets = release.get("assets")
    if not isinstance(raw_assets, list):
        return CheckOutcome(
            pkg, Status.ERROR, message=f"release {tag_name} missing assets list"
        )

    assets_by_name: dict[str, Mapping[str, Any]] = {
        a["name"]: a
        for a in raw_assets
        if isinstance(a, Mapping) and isinstance(a.get("name"), str)
    }

    missing_assets: list[str] = []
    expected_assets: dict[str, str] = {}
    for system, src in spec.sources.items():
        asset_name = spec.asset.format(version=new_version, target=src.target)
        expected_assets[system] = asset_name
        if asset_name not in assets_by_name:
            missing_assets.append(asset_name)

    if missing_assets:
        available = sorted(
            name
            for name in assets_by_name
            if name.endswith(ARCHIVE_EXTENSIONS)
        )
        available_str = ", ".join(available) if available else "(none)"
        return CheckOutcome(
            pkg,
            Status.ERROR,
            message=(
                f"release {tag_name} missing asset(s): {', '.join(missing_assets)}; "
                f"available archive assets: {available_str}"
            ),
        )

    new_sources: dict[str, SourceUpdate] = {}
    for system, src in spec.sources.items():
        asset = assets_by_name[expected_assets[system]]
        digest = asset.get("digest")
        if isinstance(digest, str) and digest:
            try:
                sri_hash = digest_to_sri(digest)
            except ValueError as exc:
                return CheckOutcome(
                    pkg,
                    Status.ERROR,
                    message=f"invalid digest for {expected_assets[system]}: {exc}",
                )
        elif new_version == pkg.version:
            sri_hash = src.hash
        else:
            download_url = asset.get("browser_download_url")
            if not isinstance(download_url, str) or not download_url:
                return CheckOutcome(
                    pkg,
                    Status.ERROR,
                    message=f"asset {expected_assets[system]} missing browser_download_url",
                )
            try:
                sri_hash = download_hash(download_url)
            except Exception as exc:
                return CheckOutcome(
                    pkg,
                    Status.ERROR,
                    message=f"failed to hash {expected_assets[system]}: {exc}",
                )
        new_sources[system] = SourceUpdate(hash=sri_hash)

    changed = new_version != pkg.version or any(
        new_sources[sys_name].hash != src.hash
        for sys_name, src in spec.sources.items()
    )
    if not changed:
        return CheckOutcome(pkg, Status.UP_TO_DATE, new_version=new_version)

    return CheckOutcome(
        pkg,
        Status.OUTDATED,
        new_version=new_version,
        new_sources=new_sources,
    )


def check_antigravity_manifest(
    pkg: PackageSpec,
    spec: AntigravityManifestSpec,
    *,
    fetch_manifest: Callable[[str, str], dict[str, Any]] = fetch_antigravity_manifest,
) -> CheckOutcome:
    versions_by_system: dict[str, str] = {}
    new_sources: dict[str, SourceUpdate] = {}

    for system, src in spec.sources.items():
        try:
            manifest = fetch_manifest(spec.manifest_base_url, src.platform)
        except Exception as exc:
            return CheckOutcome(
                pkg,
                Status.ERROR,
                message=f"manifest fetch failed for {system} ({src.platform}): {exc}",
            )

        version = manifest.get("version")
        url = manifest.get("url")
        sha512_hex = manifest.get("sha512")

        if not isinstance(version, str) or not version:
            return CheckOutcome(
                pkg,
                Status.ERROR,
                message=f"manifest for {system} ({src.platform}) missing valid version",
            )
        if not isinstance(url, str) or not url.startswith(("https://", "http://")):
            return CheckOutcome(
                pkg,
                Status.ERROR,
                message=f"manifest for {system} ({src.platform}) missing valid url",
            )
        try:
            sri_hash = hex_to_sri("sha512", sha512_hex)  # type: ignore[arg-type]
        except ValueError as exc:
            return CheckOutcome(
                pkg,
                Status.ERROR,
                message=f"manifest for {system} ({src.platform}) has invalid sha512: {exc}",
            )

        versions_by_system[system] = version
        new_sources[system] = SourceUpdate(hash=sri_hash, url=url)

    distinct_versions = sorted(set(versions_by_system.values()))
    if len(distinct_versions) != 1:
        detail = ", ".join(
            f"{sys_name}={ver}" for sys_name, ver in sorted(versions_by_system.items())
        )
        return CheckOutcome(
            pkg,
            Status.ERROR,
            message=f"cross-platform version mismatch across manifests: {detail}",
        )

    new_version = distinct_versions[0]
    changed = new_version != pkg.version or any(
        new_sources[sys_name].hash != src.hash or new_sources[sys_name].url != src.url
        for sys_name, src in spec.sources.items()
    )
    if not changed:
        return CheckOutcome(pkg, Status.UP_TO_DATE, new_version=new_version)

    return CheckOutcome(
        pkg,
        Status.OUTDATED,
        new_version=new_version,
        new_sources=new_sources,
    )


def check_claude_code_manifest(
    pkg: PackageSpec,
    spec: ClaudeCodeManifestSpec,
    *,
    fetch_json: Callable[[str], Any] = _http_get_json,
) -> CheckOutcome:
    try:
        version_payload = fetch_json(spec.version_url)
    except Exception as exc:
        return CheckOutcome(
            pkg, Status.ERROR, message=f"version fetch failed: {exc}"
        )
    if not isinstance(version_payload, dict):
        return CheckOutcome(
            pkg, Status.ERROR, message="version endpoint returned unexpected payload"
        )
    new_version = version_payload.get("version")
    if not isinstance(new_version, str) or not new_version:
        return CheckOutcome(
            pkg, Status.ERROR, message="version payload missing valid version"
        )

    manifest_url = f"{spec.manifest_base_url.rstrip('/')}/{new_version}/manifest.json"
    try:
        manifest = fetch_json(manifest_url)
    except Exception as exc:
        return CheckOutcome(
            pkg, Status.ERROR, message=f"manifest fetch failed ({manifest_url}): {exc}"
        )
    if not isinstance(manifest, dict) or not isinstance(
        manifest.get("platforms"), dict
    ):
        return CheckOutcome(
            pkg, Status.ERROR, message="manifest payload missing platforms map"
        )

    platforms = manifest["platforms"]
    new_sources: dict[str, SourceUpdate] = {}
    for system, src in spec.sources.items():
        entry = platforms.get(src.platform)
        if not isinstance(entry, dict):
            return CheckOutcome(
                pkg,
                Status.ERROR,
                message=f"manifest missing platform {src.platform!r} for {system}",
            )
        checksum = entry.get("checksum")
        try:
            sri_hash = hex_to_sri("sha256", checksum)  # type: ignore[arg-type]
        except ValueError as exc:
            return CheckOutcome(
                pkg,
                Status.ERROR,
                message=f"manifest for {system} ({src.platform}) has invalid checksum: {exc}",
            )
        new_sources[system] = SourceUpdate(hash=sri_hash)

    changed = new_version != pkg.version or any(
        new_sources[sys_name].hash != src.hash
        for sys_name, src in spec.sources.items()
    )
    if not changed:
        return CheckOutcome(pkg, Status.UP_TO_DATE, new_version=new_version)

    return CheckOutcome(
        pkg,
        Status.OUTDATED,
        new_version=new_version,
        new_sources=new_sources,
    )


def _source_field(entry: Any, key: str) -> str | None:
    if isinstance(entry, Mapping):
        val = entry.get(key)
        return val if isinstance(val, str) else None
    val = getattr(entry, key, None)
    return val if isinstance(val, str) else None


def _replace_exact_once(
    text: str, pattern: re.Pattern[str], replacement: str, description: str
) -> str:
    matches = list(pattern.finditer(text))
    if len(matches) != 1:
        raise ValueError(
            f"expected exactly 1 match for {description}, found {len(matches)}"
        )
    match = matches[0]
    return (
        text[: match.start()]
        + match.group(1)
        + replacement
        + match.group(2)
        + text[match.end() :]
    )


def rewrite_nix_package(
    content: str,
    old_version: str,
    new_version: str,
    old_sources: Mapping[str, Any],
    new_sources: Mapping[str, Any],
) -> str:
    updated = content

    if old_version != new_version:
        version_re = re.compile(
            r'(version\s*=\s*")' + re.escape(old_version) + r'(";)'
        )
        updated = _replace_exact_once(
            updated,
            version_re,
            new_version,
            f'version = "{old_version}";',
        )

    for system, new_entry in new_sources.items():
        if system not in old_sources:
            raise ValueError(f"unknown system {system!r} in new_sources")
        old_entry = old_sources[system]

        old_hash = _source_field(old_entry, "hash")
        new_hash = _source_field(new_entry, "hash")
        old_url = _source_field(old_entry, "url")
        new_url = _source_field(new_entry, "url")

        if new_hash is None or old_hash is None:
            raise ValueError(f"missing hash for system {system!r}")

        hash_changed = new_hash != old_hash
        url_changed = new_url is not None and new_url != old_url
        if not hash_changed and not url_changed:
            continue

        block_re = re.compile(
            r'(?<![A-Za-z0-9_.-])(?:"'
            + re.escape(system)
            + r'"|'
            + re.escape(system)
            + r")[ \t]*=[ \t]*\{[^{}]*\};"
        )
        block_matches = list(block_re.finditer(updated))
        if len(block_matches) != 1:
            raise ValueError(
                f"expected exactly 1 source block for {system!r}, found {len(block_matches)}"
            )
        block_match = block_matches[0]
        block = block_match.group(0)

        if hash_changed:
            hash_re = re.compile(r'(hash\s*=\s*")' + re.escape(old_hash) + r'(";)')
            block = _replace_exact_once(
                block,
                hash_re,
                new_hash,
                f"hash in {system!r} block",
            )

        if url_changed:
            if old_url is None:
                raise ValueError(f"missing old url for system {system!r}")
            url_re = re.compile(r'(url\s*=\s*")' + re.escape(old_url) + r'(";)')
            block = _replace_exact_once(
                block,
                url_re,
                new_url,  # type: ignore[arg-type]
                f"url in {system!r} block",
            )

        updated = (
            updated[: block_match.start()] + block + updated[block_match.end() :]
        )

    return updated


def select_packages(
    specs: Mapping[str, PackageSpec],
    requested: list[str],
    *,
    include_pinned: bool,
) -> tuple[list[PackageSpec], list[CheckOutcome]]:
    if requested:
        unknown = sorted(set(requested) - set(specs))
        if unknown:
            available = ", ".join(sorted(specs))
            raise ValueError(
                f"unknown package(s): {', '.join(unknown)} (available: {available})"
            )
        names = sorted(dict.fromkeys(requested))
    else:
        names = sorted(specs)

    explicit = set(requested)
    to_check: list[PackageSpec] = []
    immediate: list[CheckOutcome] = []

    for name in names:
        pkg = specs[name]
        if pkg.update is None:
            immediate.append(
                CheckOutcome(pkg, Status.SKIPPED, message="no passthru.update metadata")
            )
            continue
        if pkg.update.pinned and not include_pinned and name not in explicit:
            reason = pkg.update.pin_reason or "pinned"
            immediate.append(CheckOutcome(pkg, Status.PINNED, message=reason))
            continue
        to_check.append(pkg)

    return to_check, immediate


def _check_package(pkg: PackageSpec) -> CheckOutcome:
    if isinstance(pkg.update, GitHubReleaseSpec):
        return check_github_release(pkg, pkg.update)
    if isinstance(pkg.update, AntigravityManifestSpec):
        return check_antigravity_manifest(pkg, pkg.update)
    if isinstance(pkg.update, ClaudeCodeManifestSpec):
        return check_claude_code_manifest(pkg, pkg.update)
    return CheckOutcome(pkg, Status.SKIPPED, message="no passthru.update metadata")


def _atomic_write(path: Path, content: str) -> None:
    mode = path.stat().st_mode if path.exists() else None
    tmp_path: Path | None = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w",
            encoding="utf-8",
            dir=path.parent,
            prefix=f".{path.name}.",
            suffix=".tmp",
            delete=False,
        ) as tmp:
            tmp_path = Path(tmp.name)
            tmp.write(content)
            tmp.flush()
            os.fsync(tmp.fileno())
        if mode is not None:
            os.chmod(tmp_path, mode)
        os.replace(tmp_path, path)
    except BaseException:
        if tmp_path is not None and tmp_path.exists():
            tmp_path.unlink(missing_ok=True)
        raise


def _verify_updated_specs(
    repo_root: Path, updated_outcomes: list[CheckOutcome]
) -> None:
    reloaded = load_overlay_specs(repo_root)
    for outcome in updated_outcomes:
        name = outcome.package.name
        if name not in reloaded:
            raise RuntimeError(f"verification failed: {name} disappeared after update")
        spec = reloaded[name]
        if spec.version != outcome.new_version:
            raise RuntimeError(
                f"verification failed for {name}: expected version {outcome.new_version!r}, "
                f"got {spec.version!r}"
            )
        if spec.update is None or outcome.new_sources is None:
            raise RuntimeError(f"verification failed for {name}: missing update metadata")
        for system, expected_src in outcome.new_sources.items():
            actual_src = spec.update.sources.get(system)
            if actual_src is None:
                raise RuntimeError(
                    f"verification failed for {name}: missing source {system!r}"
                )
            if actual_src.hash != expected_src.hash:
                raise RuntimeError(
                    f"verification failed for {name}.{system}: hash mismatch"
                )
            if expected_src.url is not None and getattr(actual_src, "url", None) != expected_src.url:
                raise RuntimeError(
                    f"verification failed for {name}.{system}: url mismatch"
                )


def _format_outcome(outcome: CheckOutcome, *, dry_run: bool) -> str:
    label = outcome.status.value
    if dry_run and outcome.status == Status.OUTDATED:
        label = "DRY-RUN"
    name = outcome.package.name
    version = outcome.package.version
    if outcome.status in (Status.OUTDATED, Status.UPDATED):
        if outcome.new_version and outcome.new_version != version:
            detail = f"{version} -> {outcome.new_version}"
        else:
            detail = f"{version} (source metadata changed)"
        return f"[{label:<10}] {name}: {detail}"
    if outcome.status == Status.UP_TO_DATE:
        return f"[{label:<10}] {name}: {version}"
    suffix = f" ({outcome.message})" if outcome.message else ""
    return f"[{label:<10}] {name}: {version}{suffix}"


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Check and update local Nix overlay packages in pkgs/."
    )
    parser.add_argument(
        "packages",
        nargs="*",
        help="Optional package names to update (explicitly naming a pinned package updates it).",
    )
    parser.add_argument(
        "--check",
        action="store_true",
        help="Check for updates without modifying files; exit 1 if any update is available.",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Show planned updates without writing files.",
    )
    parser.add_argument(
        "--include-pinned",
        action="store_true",
        help="Include packages marked pinned = true.",
    )
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=Path(__file__).resolve().parent.parent,
        help="Repository root containing flake.nix (default: script's parent repo).",
    )
    return parser


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    repo_root: Path = args.repo_root.resolve()

    try:
        specs = load_overlay_specs(repo_root)
        to_check, outcomes = select_packages(
            specs, args.packages, include_pinned=args.include_pinned
        )
    except (RuntimeError, ValueError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1

    if to_check:
        max_workers = min(8, len(to_check))
        with ThreadPoolExecutor(max_workers=max_workers) as pool:
            fetched = list(pool.map(_check_package, to_check))
        outcomes.extend(fetched)

    outcomes.sort(key=lambda o: o.package.name)

    write_mode = not args.check and not args.dry_run
    final_outcomes: list[CheckOutcome] = []
    modified_files: list[Path] = []
    updated_outcomes: list[CheckOutcome] = []

    for outcome in outcomes:
        if write_mode and outcome.status == Status.OUTDATED:
            assert outcome.package.update is not None
            assert outcome.new_version is not None
            assert outcome.new_sources is not None
            pkg_path = repo_root / outcome.package.file
            try:
                original = pkg_path.read_text(encoding="utf-8")
                rewritten = rewrite_nix_package(
                    original,
                    outcome.package.version,
                    outcome.new_version,
                    outcome.package.update.sources,
                    outcome.new_sources,
                )
                _atomic_write(pkg_path, rewritten)
            except Exception as exc:
                final_outcomes.append(
                    CheckOutcome(
                        outcome.package,
                        Status.ERROR,
                        message=f"failed to update {outcome.package.file}: {exc}",
                    )
                )
                continue
            updated = CheckOutcome(
                outcome.package,
                Status.UPDATED,
                new_version=outcome.new_version,
                new_sources=outcome.new_sources,
            )
            final_outcomes.append(updated)
            updated_outcomes.append(updated)
            modified_files.append(pkg_path)
        else:
            final_outcomes.append(outcome)

    verification_error: str | None = None
    if modified_files:
        nixfmt = shutil.which("nixfmt")
        if nixfmt:
            fmt_proc = subprocess.run(
                [nixfmt, *[str(p) for p in modified_files]],
                capture_output=True,
                text=True,
                check=False,
            )
            if fmt_proc.returncode != 0:
                verification_error = (
                    f"nixfmt failed: {fmt_proc.stderr.strip() or fmt_proc.stdout.strip()}"
                )
        if verification_error is None:
            try:
                _verify_updated_specs(repo_root, updated_outcomes)
            except Exception as exc:
                verification_error = str(exc)

    for outcome in final_outcomes:
        print(_format_outcome(outcome, dry_run=args.dry_run and not args.check))

    if verification_error is not None:
        print(f"error: {verification_error}", file=sys.stderr)
        return 1

    has_errors = any(o.status == Status.ERROR for o in final_outcomes)
    if has_errors:
        return 1

    if args.check and any(o.status == Status.OUTDATED for o in final_outcomes):
        return 1

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
