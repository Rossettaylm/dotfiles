import importlib.util
import json
import os
from pathlib import Path
import re
import sys
import tempfile
import types
import unittest
from unittest import mock


SCRIPT = Path(__file__).with_name("switch_model.py")


class ModelSwitcherTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory(prefix="switch-model-test.")
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        config = self.root / "local.json"
        config.write_text("{}", encoding="utf-8")
        self.logs = []
        self.shell = types.SimpleNamespace(
            log_err=self.logs.append,
            log_plain=self.logs.append,
            log_success=self.logs.append,
            build_fzf_cmd=mock.Mock(return_value="test-selector"),
            run_shell_cmd=mock.Mock(return_value=([], None)),
        )
        helpers = types.ModuleType("pyutils")
        helpers.shell = self.shell
        balance = types.ModuleType("llm_balance")
        balance.short_balance = mock.Mock(return_value=None)
        windows = types.ModuleType("model_windows")
        windows.load_catalog_windows = mock.Mock(return_value={})
        windows.pick_window = mock.Mock(return_value=None)
        windows.windows_from_tags = mock.Mock(return_value=None)
        saved_path = list(sys.path)
        self.addCleanup(lambda: sys.path.__setitem__(slice(None), saved_path))
        with mock.patch.dict(os.environ, {"MODEL_SWITCHER_CONFIG": str(config)}, clear=True), mock.patch.dict(
            sys.modules,
            {"pyutils": helpers, "llm_balance": balance, "model_windows": windows},
        ):
            spec = importlib.util.spec_from_file_location("model_switcher_under_test", SCRIPT)
            self.module = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(self.module)
        self.module.CLAUDE_CONFIG = str(self.root / "claude.json")
        self.module.CLAUDE_SETTINGS = str(self.root / "settings.json")
        self.module.SNAPSHOT_PATH = str(self.root / "state" / "models.json")
        self.module.LEGACY_SNAPSHOT_PATH = str(self.root / "legacy.json")

    def configure(self, source="http"):
        self.provider = "TEST_PRIVATE_PROVIDER"
        self.model = "TEST_PRIVATE_MODEL"
        self.endpoint = "https://test-private.invalid"
        self.token = "TEST_PRIVATE_TOKEN"
        self.module.PROVIDERS = {
            self.provider: {
                "source": source,
                "base_url": self.endpoint,
                "token_env": "TEST_TOKEN_ENV",
                "headers": {},
            }
        }
        return self.module.PROVIDERS[self.provider]

    def assert_private_logs_absent(self):
        output = "\n".join(self.logs)
        for marker in (self.provider, self.model, self.endpoint, self.token):
            self.assertNotIn(marker, output)

    def test_empty_local_defaults(self):
        self.assertEqual(self.module.PROVIDERS, {})
        self.assertEqual(self.module.PINNED_MODELS, {})
        self.assertIsNone(self.module.EXCLUDED_PREFIX.search("test-model"))
        self.assertIsNone(self.module.VARIANT_SUFFIX.search("test-model"))

    def test_provider_fields_resolve_environment_values(self):
        config = {
            "providers": {
                "test-provider": {
                    "source": "http",
                    "base_url_env": "TEST_URL_ENV",
                    "token_env": "TEST_TOKEN_ENV",
                    "headers_env": {"User-Agent": "TEST_HEADER_ENV"},
                }
            }
        }
        with mock.patch.dict(os.environ, {"TEST_URL_ENV": "https://test.invalid", "TEST_HEADER_ENV": "test-agent"}, clear=True):
            providers, required = self.module.build_providers(config)
        self.assertEqual(providers["test-provider"]["base_url"], "https://test.invalid")
        self.assertEqual(providers["test-provider"]["headers"], {"User-Agent": "test-agent"})
        self.assertEqual(required, ("TEST_URL_ENV", "TEST_HEADER_ENV"))
        self.assertNotIn("token", providers["test-provider"])

    def test_invalid_private_configuration_has_generic_error(self):
        path = self.root / "invalid.json"
        path.write_text(json.dumps({"pinned_models": {"TEST_PRIVATE_PROVIDER": "TEST_PRIVATE_MODEL"}}))
        with self.assertRaisesRegex(ValueError, "本地固定候选格式无效"):
            self.module.load_local_config(str(path))
        with self.assertRaises(ValueError) as caught:
            self.module.compile_filter({"filters": {"excluded_prefix": "TEST_PRIVATE_MARKER["}}, "excluded_prefix", "(?!)")
        self.assertNotIn("TEST_PRIVATE_MARKER", str(caught.exception))

    def test_exact_pins_restore_filtered_model_without_duplicates(self):
        provider = "test-provider"
        special = {"id": "test-model-routed", "name": "test-model-routed", "window": 1_000_000}
        ordinary = {"id": "test-model", "name": "test-model"}
        self.module.PINNED_MODELS = {provider: [special["id"], ordinary["id"], "test-absent"]}
        self.module.VARIANT_SUFFIX = re.compile(r"-routed$")
        groups = self.module.derive_groups(provider, [ordinary, special])
        self.assertEqual(set(groups), {"test-model", "test-model-routed[1m]"})
        self.assertEqual(groups["test-model-routed[1m]"]["opus"], "test-model-routed[1m]")
        self.assertEqual(self.module.pinned_models(provider, [{"id": "test-model-routed-extra"}]), [])

    def test_family_groups_still_include_sonnet(self):
        groups = self.module.derive_groups("test-provider", [
            {"id": "claude-opus-4-8"},
            {"id": "claude-sonnet-4-6"},
            {"id": "claude-haiku-4-5"},
        ])
        self.assertIn("sonnet4.6", groups)
        self.assertEqual(groups["sonnet4.6"], {slot: "claude-sonnet-4-6" for slot in ("opus", "sonnet", "haiku")})
        self.assertEqual(groups["opus4.8"]["sonnet"], "claude-sonnet-4-6")

    def test_http_requests_use_configured_fields_without_network(self):
        self.configure()
        response = mock.MagicMock()
        response.__enter__.return_value = response
        response.read.return_value = b'{"data": []}'
        with mock.patch.object(self.module.urllib.request, "urlopen", return_value=response) as opened:
            self.assertEqual(self.module.provider_get(self.provider, "/v1/models", self.token), {"data": []})
        request = opened.call_args.args[0]
        self.assertEqual(request.full_url, self.endpoint + "/v1/models")
        self.assertEqual(request.get_header("Authorization"), "Bearer " + self.token)
        self.assertEqual(self.logs, [])

    def test_pricing_failure_logs_no_private_exception(self):
        self.configure()
        error = OSError(" ".join((self.provider, self.model, self.endpoint, self.token)))
        with mock.patch.object(self.module, "provider_get", return_value={"data": [{"id": self.model}]}), mock.patch.object(
            self.module, "fetch_pricing", side_effect=error
        ):
            self.assertEqual(self.module.fetch_http_models(self.provider, self.token)[0]["id"], self.model)
        self.assert_private_logs_absent()

    def test_embedded_source_and_cache_fallback(self):
        definition = self.configure("embedded")
        native = self.root / "native"
        native.write_bytes(b'prefix [{"credits":"x2","id":"test-wire","name":"test-label"}] suffix')
        definition["binary_path"] = str(native)
        definition["cache_path"] = str(self.root / "cache.json")
        models, source = self.module.load_models(self.provider, self.token)
        self.assertEqual(models[0]["id"], "test-wire")
        self.assertEqual(source, "原生二进制")
        (self.root / "cache.json").write_text('{"models":[{"id":"test-label"}]}')
        native.unlink()
        models, source = self.module.load_models(self.provider, self.token)
        self.assertEqual(models[0]["id"], "test-wire")
        self.assertEqual(source, "本地缓存")
        self.assert_private_logs_absent()

    def test_snapshot_migration_preserves_context_ownership(self):
        self.configure()
        legacy = {self.provider: {"models": [{"id": self.model, "name": self.model}]}, self.module.CONTEXT_STASH_KEY: "500000"}
        old_path = Path(self.module.LEGACY_SNAPSHOT_PATH)
        old_path.write_text(json.dumps(legacy))
        original = old_path.read_bytes()
        env = {self.module.CONTEXT_KEY: "500000"}
        self.assertTrue(self.module.apply_context_window(env, 200_000))
        self.assertEqual(env[self.module.CONTEXT_KEY], "200000")
        migrated = json.loads(Path(self.module.SNAPSHOT_PATH).read_text())
        self.assertEqual(migrated[self.provider], legacy[self.provider])
        self.assertEqual(old_path.read_bytes(), original)
        self.assertEqual(list((self.root / "state").glob("*.tmp")), [])
        self.assertEqual((self.root / "state").stat().st_mode & 0o777, 0o700)
        self.assertEqual(Path(self.module.SNAPSHOT_PATH).stat().st_mode & 0o777, 0o600)
        env[self.module.CONTEXT_KEY] = "700000"
        self.assertFalse(self.module.apply_context_window(env, 100_000))
        self.assertEqual(env[self.module.CONTEXT_KEY], "700000")

    def test_atomic_write_failure_removes_intermediate(self):
        destination = self.root / "new-state" / "models.json"
        with mock.patch.object(self.module.os, "replace", side_effect=OSError("test failure")):
            with self.assertRaises(OSError):
                self.module.atomic_write(str(destination), "TEST_PRIVATE_MODEL")
        self.assertFalse(destination.exists())
        self.assertEqual(list(destination.parent.iterdir()), [])

    def test_model_fetch_failure_logs_no_private_exception(self):
        self.configure()
        error = OSError(" ".join((self.provider, self.model, self.endpoint, self.token)))
        with mock.patch.object(self.module, "fetch_http_models", side_effect=error):
            self.assertEqual(self.module.load_models(self.provider, self.token), ([], ""))
        self.assert_private_logs_absent()

    def test_switch_keeps_private_selection_out_of_logs(self):
        self.configure()
        models = {slot: self.model for slot in ("opus", "sonnet", "haiku")}
        groups = {self.provider: {self.model: models}}
        self.shell.run_shell_cmd.return_value = ([f"{self.provider}:{self.model}"], None)
        with mock.patch.object(self.module, "resolve_token", return_value=self.token), mock.patch.object(
            self.module, "load_all_groups", return_value=(groups, {self.provider: {}}, {})
        ):
            self.module.switch_model()
        self.assert_private_logs_absent()
        written = json.loads(Path(self.module.CLAUDE_CONFIG).read_text())
        self.assertEqual(written["env"]["ANTHROPIC_AUTH_TOKEN"], self.token)
        settings = json.loads(Path(self.module.CLAUDE_SETTINGS).read_text())
        self.assertEqual(settings["model"], self.model)

    def test_selector_error_does_not_log_raw_output(self):
        self.configure()
        models = {slot: self.model for slot in ("opus", "sonnet", "haiku")}
        self.shell.run_shell_cmd.return_value = ([], self.endpoint + " " + self.token)
        with mock.patch.object(self.module, "resolve_token", return_value=self.token), mock.patch.object(
            self.module, "load_all_groups", return_value=({self.provider: {self.model: models}}, {self.provider: {}}, {})
        ):
            self.module.switch_model()
        self.assert_private_logs_absent()
        self.assertFalse(Path(self.module.CLAUDE_CONFIG).exists())


if __name__ == "__main__":
    unittest.main()
