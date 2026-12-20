"""Offline unit tests for scripts/update-overlays.py."""

from __future__ import annotations

import base64
import contextlib
import importlib.util
import io
from pathlib import Path
import sys
import unittest
from unittest import mock

SCRIPT_PATH = Path(__file__).resolve().parent / "update-overlays.py"


def _load_module():
    spec = importlib.util.spec_from_file_location("update_overlays", SCRIPT_PATH)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


mod = _load_module()


def _make_sri(algo: str, byte_val: int) -> tuple[str, str]:
    size = 32 if algo == "sha256" else 64
    raw = bytes([byte_val]) * size
    return raw.hex(), f"{algo}-{base64.b64encode(raw).decode('ascii')}"


class TestSriConversion(unittest.TestCase):
    def test_valid_sha256_and_sha512(self) -> None:
        hex256, expected256 = _make_sri("sha256", 0xAB)
        hex512, expected512 = _make_sri("sha512", 0xCD)

        self.assertEqual(mod.hex_to_sri("sha256", hex256), expected256)
        self.assertEqual(mod.hex_to_sri("sha256", hex256.upper()), expected256)
        self.assertEqual(mod.hex_to_sri("sha512", hex512), expected512)
        self.assertEqual(mod.digest_to_sri(f"sha256:{hex256}"), expected256)
        self.assertEqual(mod.digest_to_sri(f"SHA512:{hex512}"), expected512)

    def test_invalid_inputs_raise(self) -> None:
        with self.assertRaises(ValueError):
            mod.hex_to_sri("md5", "00" * 16)
        with self.assertRaises(ValueError):
            mod.hex_to_sri("sha256", "ab" * 10)
        with self.assertRaises(ValueError):
            mod.hex_to_sri("sha256", "zz" * 32)
        with self.assertRaises(ValueError):
            mod.hex_to_sri("sha512", "ab" * 32)
        with self.assertRaises(ValueError):
            mod.digest_to_sri("not-a-digest")
        with self.assertRaises(ValueError):
            mod.digest_to_sri("sha1:" + "00" * 20)


class TestSpecParsing(unittest.TestCase):
    def test_parses_github_antigravity_and_null(self) -> None:
        raw = {
            "baguette": {
                "file": "pkgs/baguette.nix",
                "pname": "baguette",
                "version": "0.5.8",
                "update": {
                    "type": "github-release",
                    "repo": "tddworks/baguette",
                    "asset": "baguette_v{version}_{target}.tar.gz",
                    "sources": {
                        "aarch64-darwin": {
                            "target": "macOS_arm64",
                            "hash": "sha256-aaa=",
                        }
                    },
                },
            },
            "antigravity-cli": {
                "file": "pkgs/antigravity-cli.nix",
                "pname": "antigravity-cli",
                "version": "1.6.0",
                "update": {
                    "type": "antigravity-manifest",
                    "manifestBaseUrl": "https://example.invalid/manifests",
                    "sources": {
                        "aarch64-darwin": {
                            "platform": "darwin_arm64",
                            "url": "https://example.invalid/1.6.0/mac.tar.gz",
                            "hash": "sha512-bbb=",
                        }
                    },
                },
            },
            "manual": {
                "file": "pkgs/manual.nix",
                "pname": "manual",
                "version": "1.0.0",
                "update": None,
            },
        }
        parsed = mod.parse_package_specs(raw)
        self.assertIsInstance(parsed["baguette"].update, mod.GitHubReleaseSpec)
        self.assertEqual(parsed["baguette"].update.tag_prefix, "v")
        self.assertFalse(parsed["baguette"].update.pinned)
        self.assertIsInstance(
            parsed["antigravity-cli"].update, mod.AntigravityManifestSpec
        )
        self.assertIsNone(parsed["manual"].update)

    def test_rejects_unknown_update_type(self) -> None:
        raw = {
            "bad": {
                "file": "pkgs/bad.nix",
                "pname": "bad",
                "version": "1.0.0",
                "update": {
                    "type": "svn-tag",
                    "sources": {"x86_64-linux": {"hash": "sha256-aaa="}},
                },
            }
        }
        with self.assertRaises(ValueError):
            mod.parse_package_specs(raw)

    def test_rejects_empty_sources(self) -> None:
        raw = {
            "bad": {
                "file": "pkgs/bad.nix",
                "pname": "bad",
                "version": "1.0.0",
                "update": {
                    "type": "github-release",
                    "repo": "a/b",
                    "asset": "x.tar.gz",
                    "sources": {},
                },
            }
        }
        with self.assertRaises(ValueError):
            mod.parse_package_specs(raw)


class TestRewriteNixPackage(unittest.TestCase):
    GITHUB_SAMPLE = """{ lib, stdenv, fetchurl }:
let
  version = "0.6.0";
  sources = {
    aarch64-darwin = {
      target = "aarch64-apple-darwin";
      hash = "sha256-OLD_DARWIN=";
    };
    "x86_64-linux" = {
      target = "x86_64-unknown-linux-gnu";
      hash = "sha256-OLD_LINUX=";
    };
  };
in
stdenv.mkDerivation { pname = "git-twig"; inherit version; }
"""

    ANTIGRAVITY_SAMPLE = """{ lib, stdenv, fetchurl }:
let
  version = "1.6.0";
  sources = {
    x86_64-linux = {
      platform = "linux_amd64";
      url = "https://example.invalid/1.6.0/linux-x64.tar.gz";
      hash = "sha512-OLD_LINUX=";
    };
    aarch64-darwin = {
      platform = "darwin_arm64";
      url = "https://example.invalid/1.6.0/darwin-arm64.tar.gz";
      hash = "sha512-OLD_DARWIN=";
    };
  };
in
stdenv.mkDerivation { pname = "antigravity-cli"; inherit version; }
"""

    def test_rewrites_github_shape_and_is_idempotent(self) -> None:
        old_sources = {
            "aarch64-darwin": {"hash": "sha256-OLD_DARWIN="},
            "x86_64-linux": {"hash": "sha256-OLD_LINUX="},
        }
        new_sources = {
            "aarch64-darwin": mod.SourceUpdate(hash="sha256-NEW_DARWIN="),
            "x86_64-linux": mod.SourceUpdate(hash="sha256-NEW_LINUX="),
        }
        rewritten = mod.rewrite_nix_package(
            self.GITHUB_SAMPLE, "0.6.0", "0.7.0", old_sources, new_sources
        )
        self.assertIn('version = "0.7.0";', rewritten)
        self.assertIn('hash = "sha256-NEW_DARWIN=";', rewritten)
        self.assertIn('hash = "sha256-NEW_LINUX=";', rewritten)
        self.assertNotIn("OLD_DARWIN", rewritten)
        self.assertNotIn("OLD_LINUX", rewritten)

        # Idempotent when re-applied with already-current values
        again = mod.rewrite_nix_package(
            rewritten, "0.7.0", "0.7.0", new_sources, new_sources
        )
        self.assertEqual(again, rewritten)

    def test_rewrites_antigravity_shape_including_urls(self) -> None:
        old_sources = {
            "x86_64-linux": {
                "url": "https://example.invalid/1.6.0/linux-x64.tar.gz",
                "hash": "sha512-OLD_LINUX=",
            },
            "aarch64-darwin": {
                "url": "https://example.invalid/1.6.0/darwin-arm64.tar.gz",
                "hash": "sha512-OLD_DARWIN=",
            },
        }
        new_sources = {
            "x86_64-linux": mod.SourceUpdate(
                url="https://example.invalid/1.7.0/linux-x64.tar.gz",
                hash="sha512-NEW_LINUX=",
            ),
            "aarch64-darwin": mod.SourceUpdate(
                url="https://example.invalid/1.7.0/darwin-arm64.tar.gz",
                hash="sha512-NEW_DARWIN=",
            ),
        }
        rewritten = mod.rewrite_nix_package(
            self.ANTIGRAVITY_SAMPLE, "1.6.0", "1.7.0", old_sources, new_sources
        )
        self.assertIn('version = "1.7.0";', rewritten)
        self.assertIn('url = "https://example.invalid/1.7.0/linux-x64.tar.gz";', rewritten)
        self.assertIn('url = "https://example.invalid/1.7.0/darwin-arm64.tar.gz";', rewritten)
        self.assertIn('hash = "sha512-NEW_LINUX=";', rewritten)
        self.assertIn('hash = "sha512-NEW_DARWIN=";', rewritten)

    def test_fails_on_missing_or_ambiguous_matches(self) -> None:
        # Missing version
        with self.assertRaises(ValueError):
            mod.rewrite_nix_package(
                self.GITHUB_SAMPLE, "9.9.9", "9.9.10", {}, {}
            )

        # Ambiguous version
        dup_version = self.GITHUB_SAMPLE + '\n  version = "0.6.0";\n'
        with self.assertRaises(ValueError):
            mod.rewrite_nix_package(dup_version, "0.6.0", "0.7.0", {}, {})

        # Missing system block
        with self.assertRaises(ValueError):
            mod.rewrite_nix_package(
                self.GITHUB_SAMPLE,
                "0.6.0",
                "0.6.0",
                {"aarch64-linux": {"hash": "sha256-OLD="}},
                {"aarch64-linux": mod.SourceUpdate(hash="sha256-NEW=")},
            )

        # Ambiguous system block
        dup_block = self.GITHUB_SAMPLE + """
  extra = {
    aarch64-darwin = {
      hash = "sha256-OLD_DARWIN=";
    };
  };
"""
        with self.assertRaises(ValueError):
            mod.rewrite_nix_package(
                dup_block,
                "0.6.0",
                "0.6.0",
                {"aarch64-darwin": {"hash": "sha256-OLD_DARWIN="}},
                {"aarch64-darwin": mod.SourceUpdate(hash="sha256-NEW_DARWIN=")},
            )

        # Missing hash match inside block
        with self.assertRaises(ValueError):
            mod.rewrite_nix_package(
                self.GITHUB_SAMPLE,
                "0.6.0",
                "0.6.0",
                {"aarch64-darwin": {"hash": "sha256-WRONG="}},
                {"aarch64-darwin": mod.SourceUpdate(hash="sha256-NEW=")},
            )

        # Missing url match inside block
        with self.assertRaises(ValueError):
            mod.rewrite_nix_package(
                self.ANTIGRAVITY_SAMPLE,
                "1.6.0",
                "1.6.0",
                {
                    "aarch64-darwin": {
                        "url": "https://example.invalid/wrong.tar.gz",
                        "hash": "sha512-OLD_DARWIN=",
                    }
                },
                {
                    "aarch64-darwin": mod.SourceUpdate(
                        url="https://example.invalid/new.tar.gz",
                        hash="sha512-OLD_DARWIN=",
                    )
                },
            )


class TestCheckGitHubRelease(unittest.TestCase):
    def _make_pkg(self) -> tuple[mod.PackageSpec, mod.GitHubReleaseSpec]:
        spec = mod.GitHubReleaseSpec(
            repo="tddworks/baguette",
            asset="baguette_v{version}_{target}.tar.gz",
            sources={
                "aarch64-darwin": mod.GitHubSource(
                    target="macOS_arm64", hash="sha256-OLD="
                )
            },
        )
        pkg = mod.PackageSpec(
            name="baguette",
            file="pkgs/baguette.nix",
            pname="baguette",
            version="0.5.8",
            update=spec,
        )
        return pkg, spec

    def test_uses_digest_without_downloading(self) -> None:
        pkg, spec = self._make_pkg()
        hex256, sri256 = _make_sri("sha256", 0x11)
        downloaded = []

        outcome = mod.check_github_release(
            pkg,
            spec,
            fetch_release=lambda _repo: {
                "tag_name": "v0.6.0",
                "assets": [
                    {
                        "name": "baguette_v0.6.0_macOS_arm64.tar.gz",
                        "digest": f"sha256:{hex256}",
                        "browser_download_url": "https://example.invalid/a.tar.gz",
                    }
                ],
            },
            download_hash=lambda url: downloaded.append(url) or "sha256-NOPE=",
        )
        self.assertEqual(outcome.status, mod.Status.OUTDATED)
        self.assertEqual(outcome.new_version, "0.6.0")
        assert outcome.new_sources is not None
        self.assertEqual(outcome.new_sources["aarch64-darwin"].hash, sri256)
        self.assertEqual(downloaded, [])

    def test_falls_back_to_download_when_digest_absent(self) -> None:
        pkg, spec = self._make_pkg()
        _, sri256 = _make_sri("sha256", 0x22)
        downloaded = []

        def fake_download(url: str) -> str:
            downloaded.append(url)
            return sri256

        outcome = mod.check_github_release(
            pkg,
            spec,
            fetch_release=lambda _repo: {
                "tag_name": "v0.6.0",
                "assets": [
                    {
                        "name": "baguette_v0.6.0_macOS_arm64.tar.gz",
                        "browser_download_url": "https://example.invalid/a.tar.gz",
                    }
                ],
            },
            download_hash=fake_download,
        )
        self.assertEqual(outcome.status, mod.Status.OUTDATED)
        self.assertEqual(downloaded, ["https://example.invalid/a.tar.gz"])
        assert outcome.new_sources is not None
        self.assertEqual(outcome.new_sources["aarch64-darwin"].hash, sri256)

    def test_missing_asset_reports_available_archives(self) -> None:
        pkg, spec = self._make_pkg()
        outcome = mod.check_github_release(
            pkg,
            spec,
            fetch_release=lambda _repo: {
                "tag_name": "v0.6.0",
                "assets": [
                    {"name": "baguette_v0.6.0_darwin_arm64.tar.gz"},
                    {"name": "baguette_v0.6.0_linux_x64.zip"},
                    {"name": "checksums.txt"},
                ],
            },
        )
        self.assertEqual(outcome.status, mod.Status.ERROR)
        self.assertIsNone(outcome.new_sources)
        self.assertIn("baguette_v0.6.0_macOS_arm64.tar.gz", outcome.message)
        self.assertIn("baguette_v0.6.0_darwin_arm64.tar.gz", outcome.message)
        self.assertIn("baguette_v0.6.0_linux_x64.zip", outcome.message)
        self.assertNotIn("checksums.txt", outcome.message)

    def test_falls_back_to_releases_list_when_latest_tag_prefix_mismatches(self) -> None:
        spec = mod.GitHubReleaseSpec(
            repo="dmno-dev/varlock",
            asset="varlock-{target}.tar.gz",
            tag_prefix="varlock@",
            sources={
                "aarch64-darwin": mod.GitHubSource(
                    target="macos-arm64", hash="sha256-OLD="
                )
            },
        )
        pkg = mod.PackageSpec(
            name="varlock",
            file="pkgs/varlock.nix",
            pname="varlock",
            version="1.17.1",
            update=spec,
        )
        hex256, sri256 = _make_sri("sha256", 0x33)

        outcome = mod.check_github_release(
            pkg,
            spec,
            fetch_release=lambda _repo: {
                "tag_name": "@varlock/plugin@2.2.0",
                "assets": [],
            },
            fetch_releases=lambda _repo: [
                {"tag_name": "varlock@1.27.0-rc.1", "prerelease": True, "assets": []},
                {"tag_name": "varlock@1.26.0", "draft": True, "assets": []},
                {
                    "tag_name": "varlock@1.25.0",
                    "draft": False,
                    "prerelease": False,
                    "assets": [
                        {
                            "name": "varlock-macos-arm64.tar.gz",
                            "digest": f"sha256:{hex256}",
                        }
                    ],
                },
            ],
        )
        self.assertEqual(outcome.status, mod.Status.OUTDATED)
        self.assertEqual(outcome.new_version, "1.25.0")
        assert outcome.new_sources is not None
        self.assertEqual(outcome.new_sources["aarch64-darwin"].hash, sri256)

    def test_errors_when_no_release_matches_tag_prefix(self) -> None:
        spec = mod.GitHubReleaseSpec(
            repo="dmno-dev/varlock",
            asset="varlock-{target}.tar.gz",
            tag_prefix="varlock@",
            sources={
                "aarch64-darwin": mod.GitHubSource(
                    target="macos-arm64", hash="sha256-OLD="
                )
            },
        )
        pkg = mod.PackageSpec(
            name="varlock",
            file="pkgs/varlock.nix",
            pname="varlock",
            version="1.17.1",
            update=spec,
        )
        outcome = mod.check_github_release(
            pkg,
            spec,
            fetch_release=lambda _repo: {"tag_name": "other@1.0.0", "assets": []},
            fetch_releases=lambda _repo: [{"tag_name": "other@0.9.0", "assets": []}],
        )
        self.assertEqual(outcome.status, mod.Status.ERROR)
        self.assertIn("varlock@", outcome.message)


class TestCheckAntigravityManifest(unittest.TestCase):
    def _make_pkg(self) -> tuple[mod.PackageSpec, mod.AntigravityManifestSpec]:
        _, sri_linux = _make_sri("sha512", 0x01)
        _, sri_darwin = _make_sri("sha512", 0x02)
        spec = mod.AntigravityManifestSpec(
            manifest_base_url="https://example.invalid/manifests",
            sources={
                "x86_64-linux": mod.AntigravitySource(
                    platform="linux_amd64",
                    url="https://example.invalid/1.6.0/linux.tar.gz",
                    hash=sri_linux,
                ),
                "aarch64-darwin": mod.AntigravitySource(
                    platform="darwin_arm64",
                    url="https://example.invalid/1.6.0/darwin.tar.gz",
                    hash=sri_darwin,
                ),
            },
        )
        pkg = mod.PackageSpec(
            name="antigravity-cli",
            file="pkgs/antigravity-cli.nix",
            pname="antigravity-cli",
            version="1.6.0",
            update=spec,
        )
        return pkg, spec

    def test_rejects_cross_platform_version_mismatch(self) -> None:
        pkg, spec = self._make_pkg()
        hex1, _ = _make_sri("sha512", 0x10)
        hex2, _ = _make_sri("sha512", 0x20)

        def fake_manifest(_base: str, platform: str) -> dict[str, str]:
            if platform == "linux_amd64":
                return {
                    "version": "1.7.0",
                    "url": "https://example.invalid/1.7.0/linux.tar.gz",
                    "sha512": hex1,
                }
            return {
                "version": "1.6.0",
                "url": "https://example.invalid/1.6.0/darwin.tar.gz",
                "sha512": hex2,
            }

        outcome = mod.check_antigravity_manifest(
            pkg, spec, fetch_manifest=fake_manifest
        )
        self.assertEqual(outcome.status, mod.Status.ERROR)
        self.assertIn("mismatch", outcome.message)
        self.assertIn("1.7.0", outcome.message)
        self.assertIn("1.6.0", outcome.message)

    def test_detects_url_or_hash_change_with_same_version(self) -> None:
        pkg, spec = self._make_pkg()
        hex_linux, sri_linux = _make_sri("sha512", 0x01)
        hex_darwin_new, sri_darwin_new = _make_sri("sha512", 0x99)

        def fake_manifest(_base: str, platform: str) -> dict[str, str]:
            if platform == "linux_amd64":
                return {
                    "version": "1.6.0",
                    "url": "https://example.invalid/1.6.0/linux.tar.gz",
                    "sha512": hex_linux,
                }
            return {
                "version": "1.6.0",
                "url": "https://example.invalid/1.6.0-rebuild/darwin.tar.gz",
                "sha512": hex_darwin_new,
            }

        outcome = mod.check_antigravity_manifest(
            pkg, spec, fetch_manifest=fake_manifest
        )
        self.assertEqual(outcome.status, mod.Status.OUTDATED)
        self.assertEqual(outcome.new_version, "1.6.0")
        assert outcome.new_sources is not None
        self.assertEqual(outcome.new_sources["x86_64-linux"].hash, sri_linux)
        self.assertEqual(outcome.new_sources["aarch64-darwin"].hash, sri_darwin_new)


class TestCheckClaudeCodeManifest(unittest.TestCase):
    def _make_pkg(self) -> tuple[mod.PackageSpec, mod.ClaudeCodeManifestSpec]:
        _, sri_linux = _make_sri("sha256", 0x01)
        _, sri_darwin = _make_sri("sha256", 0x02)
        spec = mod.ClaudeCodeManifestSpec(
            version_url="https://example.invalid/latest",
            manifest_base_url="https://example.invalid/releases",
            sources={
                "x86_64-linux": mod.ClaudeCodeSource(
                    platform="linux-x64", hash=sri_linux
                ),
                "aarch64-darwin": mod.ClaudeCodeSource(
                    platform="darwin-arm64", hash=sri_darwin
                ),
            },
        )
        pkg = mod.PackageSpec(
            name="claude-code",
            file="pkgs/claude-code.nix",
            pname="claude",
            version="2.1.352",
            update=spec,
        )
        return pkg, spec

    def test_detects_update_and_converts_checksums(self) -> None:
        pkg, spec = self._make_pkg()
        hex_linux, sri_linux = _make_sri("sha256", 0xAA)
        hex_darwin, sri_darwin = _make_sri("sha256", 0xBB)

        def fake_fetch(url: str):
            if url == spec.version_url:
                return {"version": "2.1.353"}
            self.assertEqual(
                url, "https://example.invalid/releases/2.1.353/manifest.json"
            )
            return {
                "version": "2.1.353",
                "platforms": {
                    "linux-x64": {"checksum": hex_linux},
                    "darwin-arm64": {"checksum": hex_darwin},
                },
            }

        outcome = mod.check_claude_code_manifest(pkg, spec, fetch_json=fake_fetch)
        self.assertEqual(outcome.status, mod.Status.OUTDATED)
        self.assertEqual(outcome.new_version, "2.1.353")
        assert outcome.new_sources is not None
        self.assertEqual(outcome.new_sources["x86_64-linux"].hash, sri_linux)
        self.assertEqual(outcome.new_sources["aarch64-darwin"].hash, sri_darwin)

    def test_errors_on_missing_platform(self) -> None:
        pkg, spec = self._make_pkg()
        hex_linux, _ = _make_sri("sha256", 0xAA)

        def fake_fetch(url: str):
            if url == spec.version_url:
                return {"version": "2.1.353"}
            return {"platforms": {"linux-x64": {"checksum": hex_linux}}}

        outcome = mod.check_claude_code_manifest(pkg, spec, fetch_json=fake_fetch)
        self.assertEqual(outcome.status, mod.Status.ERROR)
        self.assertIn("darwin-arm64", outcome.message)


class TestSelectionRules(unittest.TestCase):
    def _make_specs(self) -> dict[str, mod.PackageSpec]:
        return {
            "baguette": mod.PackageSpec(
                name="baguette",
                file="pkgs/baguette.nix",
                pname="baguette",
                version="0.5.8",
                update=mod.GitHubReleaseSpec(
                    repo="tddworks/baguette",
                    asset="baguette_v{version}_{target}.tar.gz",
                    sources={
                        "aarch64-darwin": mod.GitHubSource(
                            target="macOS_arm64", hash="sha256-aaa="
                        )
                    },
                ),
            ),
            "veans": mod.PackageSpec(
                name="veans",
                file="pkgs/veans.nix",
                pname="veans",
                version="2.7.1",
                update=mod.GitHubReleaseSpec(
                    repo="go-vikunja/vikunja",
                    asset="veans-v{version}-{target}-full.zip",
                    pinned=True,
                    pin_reason="Keep in step with the Vikunja server",
                    sources={
                        "aarch64-darwin": mod.GitHubSource(
                            target="darwin-10.15-arm64", hash="sha256-bbb="
                        )
                    },
                ),
            ),
            "custom": mod.PackageSpec(
                name="custom",
                file="pkgs/custom.nix",
                pname="custom",
                version="1.0.0",
                update=None,
            ),
        }

    def test_default_selection_pins_and_skips(self) -> None:
        specs = self._make_specs()
        to_check, immediate = mod.select_packages(specs, [], include_pinned=False)
        self.assertEqual([p.name for p in to_check], ["baguette"])
        by_name = {o.package.name: o for o in immediate}
        self.assertEqual(by_name["veans"].status, mod.Status.PINNED)
        self.assertIn("Vikunja", by_name["veans"].message)
        self.assertEqual(by_name["custom"].status, mod.Status.SKIPPED)
        self.assertEqual(by_name["custom"].message, "no passthru.update metadata")

    def test_include_pinned_checks_pinned_packages(self) -> None:
        specs = self._make_specs()
        to_check, immediate = mod.select_packages(specs, [], include_pinned=True)
        self.assertEqual([p.name for p in to_check], ["baguette", "veans"])
        self.assertEqual([o.package.name for o in immediate], ["custom"])

    def test_explicit_pinned_name_updates_it(self) -> None:
        specs = self._make_specs()
        to_check, immediate = mod.select_packages(
            specs, ["veans"], include_pinned=False
        )
        self.assertEqual([p.name for p in to_check], ["veans"])
        self.assertEqual(immediate, [])

    def test_unknown_package_raises(self) -> None:
        specs = self._make_specs()
        with self.assertRaises(ValueError) as ctx:
            mod.select_packages(specs, ["nonexistent"], include_pinned=False)
        self.assertIn("nonexistent", str(ctx.exception))


class TestCliModes(unittest.TestCase):
    def _sample_specs(self) -> dict[str, mod.PackageSpec]:
        return {
            "baguette": mod.PackageSpec(
                name="baguette",
                file="pkgs/baguette.nix",
                pname="baguette",
                version="0.5.8",
                update=mod.GitHubReleaseSpec(
                    repo="tddworks/baguette",
                    asset="baguette_v{version}_{target}.tar.gz",
                    sources={
                        "aarch64-darwin": mod.GitHubSource(
                            target="macOS_arm64", hash="sha256-aaa="
                        )
                    },
                ),
            ),
            "veans": mod.PackageSpec(
                name="veans",
                file="pkgs/veans.nix",
                pname="veans",
                version="2.7.1",
                update=mod.GitHubReleaseSpec(
                    repo="go-vikunja/vikunja",
                    asset="veans-v{version}-{target}-full.zip",
                    pinned=True,
                    pin_reason="Keep in step with the Vikunja server",
                    sources={
                        "aarch64-darwin": mod.GitHubSource(
                            target="darwin-10.15-arm64", hash="sha256-bbb="
                        )
                    },
                ),
            ),
        }

    def test_check_exits_one_when_outdated_and_zero_when_up_to_date(self) -> None:
        specs = self._sample_specs()
        outdated = mod.CheckOutcome(
            specs["baguette"],
            mod.Status.OUTDATED,
            new_version="0.6.0",
            new_sources={"aarch64-darwin": mod.SourceUpdate(hash="sha256-new=")},
        )
        up_to_date = mod.CheckOutcome(
            specs["baguette"], mod.Status.UP_TO_DATE, new_version="0.5.8"
        )

        with (
            mock.patch.object(mod, "load_overlay_specs", return_value=specs),
            mock.patch.object(mod, "_check_package", return_value=outdated),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            self.assertEqual(mod.main(["--check"]), 1)
            self.assertEqual(mod.main(["--dry-run"]), 0)

        with (
            mock.patch.object(mod, "load_overlay_specs", return_value=specs),
            mock.patch.object(mod, "_check_package", return_value=up_to_date),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            self.assertEqual(mod.main(["--check"]), 0)

    def test_dry_run_exits_one_on_error(self) -> None:
        specs = self._sample_specs()
        errored = mod.CheckOutcome(
            specs["baguette"], mod.Status.ERROR, message="network failure"
        )
        with (
            mock.patch.object(mod, "load_overlay_specs", return_value=specs),
            mock.patch.object(mod, "_check_package", return_value=errored),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            self.assertEqual(mod.main(["--dry-run"]), 1)


if __name__ == "__main__":
    unittest.main()
