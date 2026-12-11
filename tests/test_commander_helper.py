"""Provider pinning for comparisons. No network calls or real credentials."""
import importlib.util
import io
import json
import os
import tempfile
import threading
import urllib.error
from pathlib import Path
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location(
    "commander_helper", Path(__file__).resolve().parents[1] / "tools/commander_helper/helper.py")
helper = importlib.util.module_from_spec(spec)
spec.loader.exec_module(helper)


class AnthropicCost(unittest.TestCase):
    def test_cached_prompt_tokens_are_billed(self):
        from types import SimpleNamespace
        price = helper.Anthropic.PRICE
        usage = SimpleNamespace(input_tokens=100, output_tokens=10, cache_creation_input_tokens=1000, cache_read_input_tokens=2000)
        expected = ((100 + 1250 + 200) * price["input"] + 10 * price["output"]) / 1e6
        self.assertAlmostEqual(helper.Anthropic.cost(usage), expected)
        bare = SimpleNamespace(input_tokens=100, output_tokens=10, cache_creation_input_tokens=None, cache_read_input_tokens=None)
        self.assertAlmostEqual(helper.Anthropic.cost(bare), (100 * price["input"] + 10 * price["output"]) / 1e6)


class ProviderSelection(unittest.TestCase):
    def test_preflight_validates_both_keys_without_serializing_secrets(self):
        spec = importlib.util.spec_from_file_location("backup_preflight", Path(helper.__file__).with_name("preflight.py"))
        preflight = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(preflight)
        calls = []
        def get(path, key=None):
            calls.append((path, key))
            if path == "key":
                return {"data": {"limit_remaining": 0 if key == "primary-secret" else 100}}
            return {"data": [{"id": "test/model", "supported_parameters": ["structured_outputs"],
                              "pricing": {}, "context_length": 10000}]}
        with patch.dict(os.environ, {"OPENROUTER_API_KEY": "primary-secret",
                                     "OPENROUTER_API_KEY_BACKUP": "backup-secret"}, clear=True), \
             patch.object(preflight, "get", side_effect=get), \
             patch.object(preflight, "MODELS", {"m": "test/model"}):
            result = preflight.preflight()
        self.assertEqual(calls, [("key", "primary-secret"), ("key", "backup-secret"), ("models", None)])
        self.assertTrue(result["backup_key_valid"])
        self.assertEqual(result["backup_key_limit_remaining"], 100)
        self.assertNotIn("secret", json.dumps(result))

    def test_backup_key_recovers_credit_failure_without_changing_model_host_or_budget(self):
        limits = {"max_cost": 1, "max_calls": 5, "max_tokens": 4096, "provider": "Fireworks",
                  "prices": {"prompt": "0.000001", "completion": "0.000005", "input_bound": "0.000001"}}
        good = {"choices": [{"message": {"content": "{}"}, "finish_reason": "stop"}],
                "usage": {"prompt_tokens": 1, "completion_tokens": 1, "cost": 0.001}}
        for code, metadata in ((402, {}), (403, {"limit_source": "openrouter_key_limit"})):
            with self.subTest(code=code), patch.dict(os.environ, {
                "COMMANDER_HELPER_BACKEND": "openrouter", "OPENROUTER_API_KEY": "primary-secret",
                "OPENROUTER_API_KEY_BACKUP": "backup-secret", "ANTHROPIC_API_KEY": "unused"}, clear=True):
                commander = helper.Commander(limits)
                before = commander.budget
                error = urllib.error.HTTPError("u", code, "exhausted", {}, io.BytesIO(json.dumps(
                    {"error": {"message": "x" * 350, "metadata": metadata}}).encode()))
                with patch.object(helper.urllib.request, "urlopen", side_effect=[error, io.BytesIO(json.dumps(good).encode())]) as send, \
                     patch("sys.stdout", new_callable=io.StringIO) as log:
                    commander._ask("rules", "observation")
                requests = [call.args[0] for call in send.call_args_list]
                self.assertEqual([r.get_header("Authorization") for r in requests],
                                 ["Bearer primary-secret", "Bearer backup-secret"])
                self.assertEqual(requests[0].data, requests[1].data)
                self.assertIs(commander.budget, before)
                self.assertEqual(commander.budget.describe()["attempts"], 2)
                self.assertGreater(commander.budget.describe()["charged"], 0.001)
                self.assertNotIn("secret", log.getvalue())
                self.assertEqual([b.name for b in commander.backends], ["openrouter"])

    def test_backup_key_cannot_reset_budget_and_duplicate_key_is_not_retried(self):
        for backup in ("primary", "backup"):
            with self.subTest(backup=backup), patch.dict(os.environ, {
                "COMMANDER_HELPER_BACKEND": "openrouter", "OPENROUTER_API_KEY": "primary",
                "OPENROUTER_API_KEY_BACKUP": backup}, clear=True):
                commander = helper.Commander({"max_cost": 1, "max_calls": 1})
                with patch.object(helper.OpenRouter, "quote", return_value=0.1), \
                     patch.object(helper.OpenRouter, "ask", side_effect=helper.CreditsExhausted("empty")) as send:
                    with self.assertRaises(helper.ProviderError):
                        commander._ask("s", "u")
                    self.assertEqual(send.call_count, 1)

    def test_other_http_errors_do_not_switch_keys(self):
        for code in (401, 403, 429):
            with self.subTest(code=code), patch.dict(os.environ, {
                "COMMANDER_HELPER_BACKEND": "openrouter", "OPENROUTER_API_KEY": "primary",
                "OPENROUTER_API_KEY_BACKUP": "backup"}, clear=True):
                commander = helper.Commander({"max_cost": 1, "max_calls": 5})
                error = urllib.error.HTTPError("u", code, "denied", {}, io.BytesIO(b'{}'))
                with patch.object(helper.OpenRouter, "quote", return_value=0.1), \
                     patch.object(helper.urllib.request, "urlopen", side_effect=error) as send, \
                     patch.object(helper.time, "sleep"):
                    with self.assertRaises(helper.ProviderError):
                        commander._ask("s", "u")
                    self.assertEqual(send.call_count, 1)
                    self.assertEqual(commander.backend().key, "primary")

    def test_fallback_is_restricted_to_verified_hosts(self):
        backend = helper.OpenRouter("fake")
        backend.limits = {"provider": ["Parasail", "DeepInfra"]}
        routing = json.loads(backend.payload("s", "u"))["provider"]
        self.assertEqual(routing["order"], ["Parasail", "DeepInfra"])
        self.assertEqual(routing["only"], ["Parasail", "DeepInfra"])
        self.assertTrue(routing["allow_fallbacks"])
        backend.limits = {"provider": "Darkbloom"}
        self.assertFalse(json.loads(backend.payload("s", "u"))["provider"]["allow_fallbacks"])

    def test_pinned_openrouter_does_not_fall_back_to_anthropic(self):
        with patch.dict(os.environ, {"COMMANDER_HELPER_BACKEND": "openrouter",
                                   "OPENROUTER_API_KEY": "fake", "ANTHROPIC_API_KEY": "fake"}, clear=True):
            commander = helper.Commander()
            self.assertEqual([b.name for b in commander.backends], ["openrouter"])
            with patch.object(commander.backends[0], "ask", side_effect=helper.CreditsExhausted("empty")):
                with self.assertRaises(helper.ProviderError):
                    commander._ask("system", "user")

    def test_pinned_anthropic_ignores_openrouter_key(self):
        with patch.dict(os.environ, {"COMMANDER_HELPER_BACKEND": "anthropic",
                                   "OPENROUTER_API_KEY": "fake", "ANTHROPIC_API_KEY": "fake"}, clear=True):
            self.assertEqual(helper.Commander().backends, ["anthropic"])

    def test_missing_selected_key_does_not_use_other_provider(self):
        with patch.dict(os.environ, {"COMMANDER_HELPER_BACKEND": "openrouter", "ANTHROPIC_API_KEY": "fake"}, clear=True):
            with self.assertRaises(helper.ProviderError):
                helper.Commander().backend()

    def test_mock_ignores_real_provider_keys(self):
        with patch.dict(os.environ, {"COMMANDER_HELPER_BACKEND": "mock",
                                   "OPENROUTER_API_KEY": "fake", "ANTHROPIC_API_KEY": "fake"}, clear=True):
            self.assertEqual(helper.Commander().backend().name, "mock")


class BudgetTests(unittest.TestCase):
    def test_reservation_prevents_overshoot_before_send(self):
        budget = helper.RequestBudget("0.10", 10)
        budget.reserve("0.06")
        with self.assertRaises(helper.BudgetLimit):
            budget.reserve("0.06")
        self.assertEqual(budget.describe()["attempts"], 1)
        self.assertAlmostEqual(budget.describe()["charged"], 0.06)

    def test_actual_cost_releases_unused_reservation_and_caps_attempts(self):
        budget = helper.RequestBudget("0.10", 2)
        held = budget.reserve("0.06")
        budget.settle(held, "0.01")
        budget.reserve("0.06")
        with self.assertRaises(helper.BudgetLimit):
            budget.reserve(0)
        self.assertAlmostEqual(budget.describe()["charged"], 0.07)

    def test_missing_cost_and_restart_keep_reservation(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "budget.json"
            budget = helper.RequestBudget("0.10", 5, path)
            held = budget.reserve("0.06")
            self.assertEqual(budget.settle(held, None), (0.06, True))
            restored = helper.RequestBudget("0.10", 5, path)
            with self.assertRaises(helper.BudgetLimit):
                restored.reserve("0.06")
            with self.assertRaises(ValueError):
                helper.RequestBudget("0.20", 5, path)

    def test_concurrent_requests_cannot_spend_same_allowance(self):
        budget = helper.RequestBudget("0.10", 5)
        accepted = []
        def reserve():
            try:
                budget.reserve("0.06")
                accepted.append(True)
            except helper.BudgetLimit:
                pass
        threads = [threading.Thread(target=reserve) for _ in range(2)]
        for thread in threads: thread.start()
        for thread in threads: thread.join()
        self.assertEqual(len(accepted), 1)

    def test_unexpected_price_stops_further_requests(self):
        budget = helper.RequestBudget("1", 5)
        held = budget.reserve("0.06")
        budget.settle(held, "0.07")
        with self.assertRaises(helper.BudgetLimit):
            budget.reserve(0)

    def test_capped_http_failure_is_not_retried_or_refunded(self):
        limits = {"max_cost": 1, "max_calls": 5, "max_tokens": 4096,
                  "prices": {"prompt": "0.000001", "completion": "0.000005", "input_bound": "0.000001"}}
        with patch.dict(os.environ, {"COMMANDER_HELPER_BACKEND": "openrouter", "OPENROUTER_API_KEY": "fake"}, clear=True):
            commander = helper.Commander(limits)
            with patch.object(helper.urllib.request, "urlopen", side_effect=urllib.error.URLError("test offline")) as send:
                with self.assertRaises(helper.ProviderError):
                    commander._ask("rules", "observation")
                self.assertEqual(send.call_count, 1)
            self.assertGreater(commander.budget.describe()["charged"], 0)
            self.assertEqual(commander.budget.describe()["attempts"], 1)

    def test_prompt_limit_rejects_before_network(self):
        limits = {"max_cost": 1, "max_calls": 5, "max_prompt_bytes": 1,
                  "prices": {"prompt": "0.000001", "completion": "0.000005", "input_bound": "0.000001"}}
        with patch.dict(os.environ, {"COMMANDER_HELPER_BACKEND": "openrouter", "OPENROUTER_API_KEY": "fake"}, clear=True):
            commander = helper.Commander(limits)
            with patch.object(helper.urllib.request, "urlopen") as send:
                with self.assertRaises(helper.ProviderError):
                    commander._ask("rules", "observation")
                send.assert_not_called()


class RateLimits(unittest.TestCase):
    def test_capped_429_waits_and_is_asked_again(self):
        limits = {"max_cost": 1, "max_calls": 5, "max_tokens": 4096,
                  "prices": {"prompt": "0.000001", "completion": "0.000005", "input_bound": "0.000001"}}
        limited = urllib.error.HTTPError("u", 429, "rate limited", {}, io.BytesIO(b'{"error":"rate-limited upstream"}'))
        body = json.dumps({"choices": [{"message": {"content": json.dumps({"orders": [], "annotation": "fine", "notes": ""})},
                                        "finish_reason": "stop"}], "provider": "DeepInfra", "usage": {"prompt_tokens": 1, "completion_tokens": 1, "cost": 0.0}})
        class Reply:
            def __enter__(self): return self
            def __exit__(self, *a): return False
            def read(self): return body.encode("utf-8")
        with patch.dict(os.environ, {"COMMANDER_HELPER_BACKEND": "openrouter", "OPENROUTER_API_KEY": "fake"}, clear=True):
            commander = helper.Commander(limits)
            with patch.object(helper, "RATE_LIMIT_BACKOFF", (0,) * 5), patch.object(helper, "TRANSIENT_BACKOFF", (0, 0)), \
                 patch.object(helper.urllib.request, "urlopen", side_effect=[limited, Reply()]) as send:
                request = DroppedConnections._request(None)
                reply = commander.decide(request)
                self.assertEqual(reply["annotation"], "fine")
                self.assertEqual(reply["usage"]["provider"], "DeepInfra")
                self.assertEqual(send.call_count, 2)


class ProviderUsage(unittest.TestCase):
    def test_missing_usage_retries_and_keeps_uncertain_request_charge(self):
        good = {"choices": [{"message": {"content": json.dumps(
            {"orders": [], "annotation": "recovered", "notes": ""})}, "finish_reason": "stop"}],
            "provider": "DeepInfra", "usage": {"prompt_tokens": 10, "completion_tokens": 5, "cost": 0.001}}
        limits = {"max_cost": 1, "max_calls": 5, "max_tokens": 4096,
                  "prices": {"prompt": "0.000001", "completion": "0.000005", "input_bound": "0.000001"}}
        for method in ("decide", "probe"):
            for bad_usage in ("missing", None, {}, [1]):
                with self.subTest(method=method, usage=bad_usage):
                    bad = dict(good)
                    if bad_usage == "missing":
                        del bad["usage"]
                    else:
                        bad["usage"] = bad_usage
                    replies = [io.BytesIO(json.dumps(body).encode()) for body in (bad, good)]
                    with patch.dict(os.environ, {"COMMANDER_HELPER_BACKEND": "openrouter",
                                                "OPENROUTER_API_KEY": "fake"}, clear=True), \
                         patch.object(helper, "TRANSIENT_BACKOFF", (0, 0)), \
                         patch.object(helper.urllib.request, "urlopen", side_effect=replies) as send:
                        commander = helper.Commander(limits)
                        if method == "decide":
                            reply = commander.decide(DroppedConnections._request(None))
                            self.assertEqual(reply["annotation"], "recovered")
                            self.assertEqual(reply["usage"]["input_tokens"], 10)
                        else:
                            self.assertTrue(commander.probe()["ok"])
                        self.assertEqual(send.call_count, 2)
                        self.assertEqual(commander.budget.describe()["attempts"], 2)
                        self.assertGreater(commander.budget.describe()["charged"], 0.001)

    def test_missing_usage_exhausts_bounded_retries(self):
        body = {"choices": [{"message": {"content": "{}"}}], "provider": "DeepInfra"}
        replies = [io.BytesIO(json.dumps(body).encode()) for _ in range(3)]
        with patch.dict(os.environ, {"COMMANDER_HELPER_BACKEND": "openrouter",
                                    "OPENROUTER_API_KEY": "fake"}, clear=True), \
             patch.object(helper, "TRANSIENT_BACKOFF", (0, 0)), \
             patch.object(helper.urllib.request, "urlopen", side_effect=replies) as send:
            commander = helper.Commander()
            with self.assertRaisesRegex(helper.TransientError, "usage"):
                commander.decide(DroppedConnections._request(None))
            self.assertEqual(send.call_count, 3)


class DroppedConnections(unittest.TestCase):
    """A transient network/DNS/timeout error is retried with backoff, then reported as an error, never left unanswered."""

    def _commander(self, replies):
        class Flaky:
            name, model = "flaky", "flaky"
            def __init__(self):
                self.calls = 0
            def ask(self, system, user):
                self.calls += 1
                reply = replies[min(self.calls, len(replies)) - 1]
                if isinstance(reply, Exception):
                    raise reply
                return reply, {"input_tokens": 0, "output_tokens": 0, "cost": 0.0, "finish": "stop"}
        commander = helper.Commander()
        commander.backends = [Flaky()]
        return commander

    def _request(self):
        return {"match_id": "m", "observation": {"time": 0.0, "home": [0, 0], "contacts": [], "reports": [], "objectives": [],
                                                  "own": {"units": [], "economy": {}}},
                "actions": {"orders": [], "unavailable": []}, "context": {}}

    def test_reset_then_success_is_retried(self):
        ok = json.dumps({"orders": [], "annotation": "fine", "notes": ""})
        commander = self._commander([helper.TransientError("OpenRouter connection dropped: ConnectionResetError"), ok])
        with patch.object(helper, "TRANSIENT_BACKOFF", (0, 0)):
            self.assertEqual(commander.decide(self._request())["annotation"], "fine")
        self.assertEqual(commander.backends[0].calls, 2)

    def test_two_transient_errors_then_success_backs_off_and_recovers(self):
        ok = json.dumps({"orders": [], "annotation": "recovered", "notes": ""})
        commander = self._commander([
            helper.TransientError("OpenRouter unreachable: [Errno 11001] getaddrinfo failed"),
            helper.TransientError("OpenRouter unreachable: [Errno 11001] getaddrinfo failed"),
            ok,
        ])
        with patch.object(helper.time, "sleep") as sleeper:
            self.assertEqual(commander.decide(self._request())["annotation"], "recovered")
        self.assertEqual(commander.backends[0].calls, 3)
        self.assertEqual([call.args[0] for call in sleeper.call_args_list], list(helper.TRANSIENT_BACKOFF))

    def test_exhausted_transient_errors_raise_a_provider_error(self):
        commander = self._commander([helper.TransientError("dropped")] * (len(helper.TRANSIENT_BACKOFF) + 1))
        with patch.object(helper, "TRANSIENT_BACKOFF", (0, 0)):
            with self.assertRaises(helper.ProviderError):
                commander.decide(self._request())
        self.assertEqual(commander.backends[0].calls, len(helper.TRANSIENT_BACKOFF) + 1)

    def test_no_retry_past_the_decision_time_limit(self):
        commander = self._commander([helper.TransientError("dropped")] * 3)
        with patch.object(helper, "REQUEST_TIMEOUT", 0), patch.object(helper, "TRANSIENT_BACKOFF", (60, 60)), \
             patch.object(helper.time, "sleep") as sleeper:
            with self.assertRaises(helper.TransientError):
                commander.decide(self._request())
        self.assertEqual(commander.backends[0].calls, 1)
        sleeper.assert_not_called()

    def test_openrouter_sends_once_per_ask_within_the_remaining_time(self):
        backend = helper.OpenRouter("fake")
        backend.timeout = 7.0
        error = urllib.error.HTTPError("u", 503, "busy", {}, io.BytesIO(b'{}'))
        with patch.object(helper.urllib.request, "urlopen", side_effect=error) as send:
            with self.assertRaises(helper.TransientError):
                backend.ask("s", "u")
        self.assertEqual(send.call_count, 1)
        self.assertEqual(send.call_args.kwargs["timeout"], 7.0)

    def test_rate_limit_backoff_five_429s_recover_six_give_up(self):
        ok = json.dumps({"orders": [], "annotation": "fine", "notes": ""})
        limited = helper.RateLimited("OpenRouter HTTP 429: upstream")
        with patch.object(helper, "RATE_LIMIT_BACKOFF", (0,) * 5), patch.object(helper, "TRANSIENT_BACKOFF", (0, 0)):
            commander = self._commander([limited] * 5 + [ok])
            self.assertEqual(commander.decide(self._request())["annotation"], "fine")
            self.assertEqual(commander.backends[0].calls, 6)
            commander = self._commander([limited] * 6)
            backend = commander.backends[0]
            backend.name, backend.quote = "openrouter", lambda system, user: "0.05"  # Each try reserves $0.05.
            commander.budget = helper.RequestBudget("1.00", 100)
            with self.assertRaises(helper.RateLimited):
                commander.decide(self._request())
            self.assertEqual(backend.calls, 6)
            self.assertEqual(commander.budget.describe()["charged"], 0.0)  # 429s are not billed: reservations released.


class StandardPrompt(unittest.TestCase):
    def test_offer_compaction_does_not_change_launch_validation(self):
        import copy
        targets = ["contact:a", "contact:b", "contact:c"]
        actions = {"orders": [
            {"type": "launch_uav", "units": ["operator"], "roles": [role],
             "sizes": ["small"], "targets": targets[:]} for role in ("isr", "fpv")], "unavailable": []}
        original = copy.deepcopy(actions)
        order = {"type": "launch_uav", "units": ["operator"], "role": "fpv", "size": "small", "target": "contact:a"}
        self.assertEqual(helper.filter_orders([order], actions), ([order], []))
        compacted = helper.legal_summary(actions)
        self.assertIn("target_groups", compacted)
        self.assertEqual(actions, original)
        self.assertEqual(helper.filter_orders([order], actions), ([order], []))

    def test_exact_position_reaches_prompt_cleaning_and_normal_decision(self):
        request = DroppedConnections._request(self)
        spec = {"types": ["scout_area", "attack_objective", "defend_position"],
                "format": "point:x,y", "bounds": [0, -540, 960, 1620]}
        request["actions"]["position_targets"] = spec
        request["actions"]["orders"].append({"type":"defend_position","units":["E-1"],"targets":["enemy_base"]})
        order = helper._order("defend_position", units=["E-1"], target="point:320.5,-180.25")
        expected = {"type": "defend_position", "units": ["E-1"], "target": "point:320.5,-180.25"}
        self.assertEqual(helper.clean_order(order), (expected, 0))
        self.assertEqual(helper.legal_summary(request["actions"])["position_targets"], spec)
        commander = helper.Commander()
        reply = json.dumps({"orders": [order], "annotation": "Move to cover.", "notes": ""})
        with patch.object(commander, "_ask", return_value=(reply, {"cost": 0}, helper.Mock())) as ask:
            result = commander.decide(request)
        self.assertEqual(result["orders"], [expected])
        self.assertEqual(result["order_filter"]["blocked_orders"], [])
        system, user = ask.call_args.args[:2]
        self.assertIn('point:x,y', system)
        self.assertIn('"bounds":[0,-540,960,1620]', user)
        self.assertIn('"position_targets"', user)

    def test_remaining_error_constraints_survive_legal_compaction(self):
        actions = {"orders": [
            {"type": "build_unit", "products": [
                {"product": "infantry", "building": "barracks", "cost": {"gold": 50}},
                {"product": "engineer", "building": "barracks", "cost": {"gold": 100}}],
             "queue_slots": {"barracks": 2}},
            {"type": "board", "units": ["rifle"], "carriers": ["empty"],
             "constraints": "trucks carrying goods cannot board infantry"},
            {"type": "launch_uav", "units": ["operator"], "roles": ["isr"], "targets": ["contact:old", "contact:live"]},
            {"type": "launch_uav", "units": ["operator"], "roles": ["fpv"], "targets": ["contact:live"]}], "unavailable": []}
        summary = helper.legal_summary(actions)
        self.assertEqual(summary["build_unit"]["producer_by_product"], {"infantry": "barracks", "engineer": "barracks"})
        self.assertEqual(summary["build_unit"]["queue_slots"], {"barracks": 2})
        self.assertIn("carrying goods", summary["board"]["constraints"])
        self.assertEqual(summary["launch_uav"][1]["targets"], ["contact:live"])
        self.assertIn("2 Infantry + 1 Engineer", helper.PRIMER)
        self.assertIn("current FPV entry", helper.PRIMER)

    def test_factual_state_and_eligible_ids_survive_prompt_compaction(self):
        request = DroppedConnections._request(self)
        observation = request["observation"]
        observation.update(holds=[{"id": "hold:north", "position": [10, 20]}],
                           waypoints={"pickup": [0, 2], "flank_landing": [80, 30]},
                           breaches=[{"id": "breach:north", "position": [9, 19]}],
                           outposts=[{"id": "outpost:north", "owner": "blue", "own_capture_seconds": 12.5}])
        observation["objectives"] = [{"id": "outpost:north", "position": [10, 20], "works": [[9, 19]]}]
        observation["own"]["units"] = [{"id": "breacher-1", "product": "breacher", "kind": "technical", "role": "combat",
                                         "position": [0, 0], "hp": 100, "max_hp": 100, "breaching": True,
                                         "order": {"type": "breach", "target": "breach:north", "status": "accepted"}}]
        observation["own"]["economy"] = {
            "gold": 100, "baseline_per_second": 0.25, "stockpiles": {}, "deposits": [],
            "buildings": [{"id": "barracks", "kind": "barracks", "hp": 100, "max_hp": 100,
                           "queue": [{"product": "infantry", "remaining": 7.5}]}],
            "catalogue": [{"product": "infantry", "cost": 50, "seconds": 16, "error": ""}],
            "production_limits": [{"kind": "barracks", "slots": 4, "materials": {}, "operational": True}],
            "structures": [{"kind": "iron_mine", "cost": 250, "seconds": 45, "position": [30, 40], "error": "Gold"}]}
        request["actions"] = {"orders": [{"type": "breach", "units": ["breacher-1"], "targets": ["breach:north"],
                                           "constraints": "One Breaching Vehicle"},
                                          {"type": "hold", "units": ["breacher-1"], "targets": []}], "unavailable": []}
        memory = helper.Memory()
        memory.notes = "Retained uncertainty"
        user = helper.build_user(memory, observation, request["actions"], {}, [])
        compacted = json.loads(user.split("OBSERVATION:\n")[1].split("\nLEGAL ORDERS:")[0])
        legal = json.loads(user.split("LEGAL ORDERS:\n")[1].split("\nDecide")[0])
        for key in ("holds", "waypoints", "breaches", "outposts"):
            self.assertEqual(compacted[key], observation[key])
        self.assertEqual(compacted["objectives"][0]["works"], [[9, 19]])
        self.assertTrue(compacted["units"][0]["breaching"])
        self.assertEqual(compacted["units"][0]["order"]["target"], "breach:north")
        self.assertEqual(compacted["economy"]["buildings"][0]["queue"][0]["remaining_s"], 7.5)
        self.assertEqual(compacted["economy"]["production_limits"][0]["slots"], 4)
        self.assertNotIn("build_times_s", compacted["economy"])
        self.assertNotIn("construction_details", compacted["economy"])
        ref = helper.scenario_reference(observation)
        self.assertEqual(ref["build_times_s"], {"infantry": 16})
        self.assertEqual(ref["structures"]["iron_mine"]["seconds"], 45)
        self.assertEqual(legal["hold"]["units"], ["breacher-1"])
        self.assertEqual(legal["breach"]["units"], ["breacher-1"])
        self.assertIn("Retained uncertainty", user)
        order = helper._order("breach", units=["breacher-1"], target="breach:north")
        self.assertEqual(helper.clean_order(order), ({"type": "breach", "units": ["breacher-1"], "target": "breach:north"}, 0))

    def test_fire_mission_fields_reach_schema_legal_prompt_and_clean_orders(self):
        order = {"type": "fire_mission", "units": ["gun"], "target": "contact:old", "ammo": "HE", "quantity": 2}
        self.assertEqual(helper.clean_order(order)[0], order)
        self.assertEqual(helper.clean_order({"type": "fire_mission", "units": ["gun"], "target": "contact:old", "item": "HE", "quantity": 2})[0], order)
        self.assertIn("item", helper.SCHEMA["properties"]["orders"]["items"]["required"])
        legal = {"orders": [{**order, "constraints": "frozen aim"}], "unavailable": []}
        self.assertEqual(helper.legal_summary(legal)["fire_mission"][0]["constraints"], "frozen aim")

    def test_separate_battery_choices_ranges_and_completion_feedback_reach_prompt(self):
        actions = {"orders":[{"type":"fire_mission","units":["near-gun"],"ammunition":["HE"],"targets":["contact:near"]},
                            {"type":"fire_mission","units":["far-gun"],"ammunition":["smoke"],"targets":["enemy_base"]}],"unavailable":[]}
        self.assertEqual(len(helper.legal_summary(actions)["fire_mission"]),2)
        request = DroppedConnections._request(self)
        request["observation"]["own"]["units"] = [{"id":"near-gun","product":"artillery_105","kind":"artillery","role":"artillery",
            "position":[0,0],"hp":100,"max_hp":100,"fire_range":150,"blast_radius":10}]
        request["observation"]["capture_points"] = [{"id":"flag","owner":"blue"}]
        request["context"]["events"] = [{"kind":"unit_built","id":"new-unit"}]
        user = helper.build_user(helper.Memory(),request["observation"],actions,request["context"],[])
        for text in ['"far-gun"','"near-gun"','"fire_range_map_units":150.0','"blast_radius_map_units":10.0','unit_built','capture_points']:
            self.assertIn(text,user)

    def test_normal_decision_uses_standard_prompt_and_live_information(self):
        request = DroppedConnections._request(self)
        request.update(mission="Observe the crossing.", rules="Decisions every 10 seconds; paused for replies.")
        request["observation"]["reports"] = [{"id": "C-1", "kind": "infantry", "type": "unit",
                                             "position": [10, 20], "age": 35, "hp_fraction": 0.8}]
        request["actions"]["orders"] = [{"type": "scout_area", "units": [], "targets": ["contact:C-1"]}]
        commander = helper.Commander()
        reply = json.dumps({"orders": [], "annotation": "Wait for an available scout.", "notes": "Reassess C-1."})
        usage = {"input_tokens": 0, "output_tokens": 0, "cost": 0}
        with patch.object(commander, "_ask", return_value=(reply, usage, helper.Mock())) as ask:
            result = commander.decide(request)
            self.assertEqual(result["orders"], [])
            self.assertEqual(result["usage"]["prompt"]["schema"], helper.SCHEMA)
        system, user = ask.call_args.args[:2]
        self.assertEqual(system, helper.build_system(request))
        self.assertIn(request["mission"], system)
        self.assertIn(request["rules"], system)
        self.assertIn('"seen_ago":35', user)
        self.assertIn('"targets":["contact:C-1"]', user)
        self.assertIn("An empty `orders` list (`[]`) is valid", system)
        self.assertEqual(helper.compact({**request["observation"], "spatial": {"version": "test"}}, {})["spatial"], {"version": "test"})

    def test_prompt_documents_every_order_and_does_not_invent_fire_missions(self):
        for kind in helper.ORDER_TYPES:
            self.assertIn("| `" + kind + "` |", helper.PRIMER)
        self.assertIn("relative to the selected force's approach axis", helper.PRIMER)
        self.assertIn("frozen at request-time location", helper.PRIMER)
        self.assertIn("`item`: `HE` or `smoke`", helper.PRIMER)
        self.assertIn("`radar:<id>`", helper.PRIMER)
        self.assertNotIn("20-minute", helper.build_system({}))


class NewerOrders(unittest.TestCase):
    def test_uas_product_and_allocation_limits_reach_the_model_and_executor(self):
        order = helper._order("trade", action="import", supplier="uas", quantity=10,
                              product="uas_small_isr")
        self.assertEqual(helper.clean_order(order)[0], {
            "type": "trade", "action": "import", "supplier": "uas", "quantity": 10,
            "product": "uas_small_isr"})
        choices = [{"action": "import", "supplier": "uas", "product": "uas_small_isr",
                    "cost": {"gold_per_unit": 20}, "minimum_order": 10, "order_multiple": 10}]
        summary = helper.legal_summary({"orders": [
            {"type": "trade", "actions": choices},
            {"type": "allocate_uav", "roles": ["isr", "attack"], "sizes": ["small"],
             "sizes_by_role": {"isr": [], "attack": ["small"]},
             "capacity_per_minute": {"small": 10}, "current": {},
             "constraints": "Small ISR needs the UAS Supplier agreement"},
            {"type": "build_unit", "products": [{"product": "infantry", "cost": {"gold": 50}}],
             "constraints": "One unit per order; up to 5 per building queue"}], "unavailable": []})
        self.assertEqual(summary["trade"], choices)
        self.assertEqual(summary["allocate_uav"]["sizes_by_role"], {"isr": [], "attack": ["small"]})
        self.assertIn("Supplier", summary["allocate_uav"]["constraints"])
        self.assertIn("5 per building queue", summary["build_unit"]["constraints"])
        self.assertIn("subtract each purchase", helper.PRIMER)

    """Aircraft, transport and construction orders reach the model's schema, prompt and reply handling."""

    def test_gun_orders_and_deployment_reach_prompt(self):
        actions = {"orders": [{"type": kind, "units": ["E-7"], "targets": []}
                               for kind in ("lay_guns", "recover_guns")], "unavailable": []}
        summary = helper.legal_summary(actions)
        for kind in ("lay_guns", "recover_guns"):
            self.assertEqual(summary[kind], {"units": ["E-7"]})
            self.assertEqual(helper.clean_order({"type": kind, "units": ["E-7"], "target": None})[0],
                             {"type": kind, "units": ["E-7"]})
        unit = {"id": "E-7", "product": "artillery_105", "kind": "105mm", "role": "artillery",
                "position": [1, 2], "hp": 100, "max_hp": 100, "gun_deployment": 0.5, "gun_action": "lay"}
        observation = {"time": 0, "home": [0, 0], "contacts": [], "reports": [], "objectives": [],
                       "own": {"units": [unit], "economy": {}}}
        out = helper.compact(observation, {})
        self.assertEqual(out["units"][0]["gun_deployment"], 0.5)
        self.assertEqual(out["units"][0]["gun_action"], "lay")

    def test_schema_offers_all_order_types_with_every_field_required(self):
        item = helper.SCHEMA["properties"]["orders"]["items"]
        for kind in ("return_to_base", "land", "board", "unload", "build_structure", "build_pipeline", "allocate_uav", "upgrade_uav_factory", "upgrade_vehicle_factory", "lay_guns", "recover_guns"):
            self.assertIn(kind, item["properties"]["type"]["enum"])
        self.assertEqual(len(helper.ORDER_TYPES), 31)
        allocation = item["properties"]["allocation"]["anyOf"][0]
        self.assertEqual(sorted(allocation["required"]), ["large", "medium", "small"])
        self.assertEqual(sorted(item["required"]), sorted(k for k in item["properties"]))  # strict schemas need every field
        nullable = sum(1 for spec in item["properties"].values() if "anyOf" in spec)
        self.assertLessEqual(nullable, 15)  # Anthropic structured-outputs grammar limit is 16
        for key in ("units", "target", "item", "option", "quantity", "price", "allocation", "route", "priority", "stance", "withdraw_at"):
            self.assertIn(key, item["properties"])
        self.assertEqual(item["properties"]["route"]["anyOf"][0]["enum"], ["north", "centre", "south", "woods"])

    def test_flank_reaches_schema_legal_summary_prompt_and_clean_orders(self):
        order = {"type": "flank", "units": ["B-1", "B-2"], "target": "contact:E-1", "side": "left"}
        self.assertEqual(helper.clean_order(order), (order, 0))
        self.assertEqual(helper.clean_order({"type": "flank", "units": ["B-1", "B-2"], "target": "contact:E-1", "item": "left"}), (order, 0))
        self.assertIn("side=left", helper._describe(order))
        self.assertIn("item", helper.SCHEMA["properties"]["orders"]["items"]["required"])
        self.assertEqual(helper.VERSION, "0.8")
        actions = {"orders": [{"type": "flank", "units": order["units"], "targets": [order["target"]],
                               "sides": ["left", "right"], "constraints": "Visible ground unit"}], "unavailable": []}
        self.assertEqual(helper.legal_summary(actions)["flank"],
                         {"units": order["units"], "targets": [order["target"]],
                          "sides": ["left", "right"], "constraints": "Visible ground unit"})
        self.assertIn("| `flank` |", helper.PRIMER)

    def test_research_suppression_and_radar_reach_the_model(self):
        for order in ({"type": "select_research", "project": "yoyo"},
                      {"type": "equip_unit", "units": ["E-1"], "item": "grenades"},
                      {"type": "suppress", "units": ["E-1"], "target": "radar:10,20"},
                      {"type": "drone_drop", "units": ["E-5"], "item": "jammer"}):
            self.assertEqual(helper.clean_order(helper._order(**{"kind": order["type"]}, **{k: v for k, v in order.items() if k != "type"}))[0], order)
            self.assertIn("| `%s` |" % order["type"], helper.PRIMER)
        summary = helper.legal_summary({"orders": [
            {"type": "select_research", "projects": [{"id": "yoyo", "name": "Yo-Yo Ops", "cost": 60, "progress": 0, "effect": "Relief"}]},
            {"type": "equip_unit", "offers": [{"unit": "E-1", "items": [{"item": "grenades", "price": 3}]}]},
            {"type": "attach_sniper", "units": ["E-2"]}, {"type": "resupply", "units": ["E-1"], "cost": {}},
            {"type": "suppress", "units": ["E-1"], "targets": ["contact:B-1"], "cost": {}},
            {"type": "drone_drop", "units": ["E-5"], "items": ["jammer"]}], "unavailable": []})
        self.assertEqual(summary["select_research"]["yoyo"]["effect"], "Relief")
        self.assertEqual(summary["equip_unit"], {"E-1": {"grenades": 3}})
        self.assertEqual(summary["suppress"], [{"units": ["E-1"], "targets": ["contact:B-1"]}])
        unit = {"id": "E-1", "product": "infantry", "kind": "rifle", "role": "combat", "position": [1, 2], "hp": 1, "max_hp": 1,
                "personal_vision_degrees": 60.0, "personal_vision_direction": "(-0.7, 0.7)", "equipment": ["grenades"]}
        out = helper.compact({"time": 0, "home": [0, 0], "contacts": [], "reports": [], "objectives": [],
                              "radar_fire": [{"id": "radar:10,20", "position": [10, 20], "expires_in": 12.4}],
                              "own": {"units": [unit], "economy": {}}}, {})
        self.assertEqual((out["units"][0]["vision_degrees"], out["units"][0]["facing"]), (60, [-0.7, 0.7]))
        self.assertEqual(out["radar_fire"][0]["expires_in"], 12)

    def test_vehicle_upgrade_keeps_factory_and_material_costs(self):
        order = {"type": "upgrade_vehicle_factory", "factory": "VEH-1"}
        self.assertEqual(helper.clean_order(order), (order, 0))
        offer = dict(order, cost={"gold": 150}, seconds=20, materials={"steel": 2}, constraints="Level 1 -> 2")
        summary = helper.legal_summary({"orders": [offer], "unavailable": []})["upgrade_vehicle_factory"]
        self.assertEqual((summary["factory"], summary["cost"], summary["materials"]), ("VEH-1", 150, {"steel": 2}))

    def test_primer_offers_no_removed_order(self):
        self.assertNotIn("set_economy", helper.PRIMER)

    def test_economy_policy_and_expansions_reach_the_prompt(self):
        actions = {"orders": [
            {"type": "allocate_uav", "factory": "UAV-1", "roles": ["isr", "attack"], "sizes": ["small"],
             "capacity_per_minute": {"small": 10, "medium": 3, "large": 1}, "current": {"isr": {"small": 10}}, "constraints": ""},
            {"type": "upgrade_uav_factory", "factory": "UAV-1", "cost": {"gold": 500.0}, "seconds": 60.0, "constraints": "Level 1 -> 2"},
        ], "unavailable": []}
        summary = helper.legal_summary(actions)
        self.assertEqual(summary["allocate_uav"]["sizes"], ["small"])
        self.assertEqual(summary["upgrade_uav_factory"]["cost"], 500.0)
        observation = {"time": 310.0, "home": [212, 321], "contacts": [], "reports": [], "objectives": [],
                       "own": {"units": [], "economy": {}},
                       "expansions": [{"id": "gold-west", "resource": "gold", "position": [300.0, 220.0], "yield_per_second": {"gold": 0.75},
                                       "open": True, "opens_at": 300.0, "owner": "none", "owner_seen_ago": 10.0}]}
        out = helper.compact(observation, {})
        self.assertEqual(out["expansions"][0]["owner"], "none")
        self.assertEqual(out["expansions"][0]["owner_seen_ago"], 10)
        moves = helper.legal_summary({"orders": [{"type": "attack_objective", "units": ["B-1"], "targets": ["enemy_base"]}], "unavailable": []})
        self.assertIn("withdraw_at", moves["combat_parameters"])
        self.assertIn("route=north", helper._describe({"type": "attack_objective", "route": "north", "withdraw_at": 40}))
        filled = helper._order("build_unit", product="infantry", route="north", withdraw_at=50, share=25)
        self.assertEqual(helper.clean_order(filled), ({"type": "build_unit", "product": "infantry"}, 3))
        move = helper._order("scout_area", units=["B-1"], target="enemy_base", route="north", stance="cautious")
        self.assertEqual(helper.clean_order(move)[0], {"type": "scout_area", "units": ["B-1"], "target": "enemy_base", "route": "north"})
        self.assertEqual(set(helper.FIELDS_BY_TYPE), set(helper.ORDER_TYPES))

    def test_legal_summary_lists_carriers_bulldozers_and_structures(self):
        actions = {"orders": [
            {"type": "board", "units": ["E-1"], "carriers": ["E-9"]},
            {"type": "unload", "units": ["E-9"]},
            {"type": "return_to_base", "units": ["E-9"], "targets": []},
            {"type": "build_structure", "units": ["E-4"], "targets": [], "structures": [{"kind": "steel_mill", "cost": {"gold": 250.0}, "seconds": 45.0}]},
        ], "unavailable": [{"type": "build_structure", "kind": "helo_factory", "reason": "Needs Steel Mill"}]}
        out = helper.legal_summary(actions)
        self.assertEqual(out["board"], {"units": ["E-1"], "carriers": ["E-9"]})
        self.assertEqual(out["unload"], {"units": ["E-9"]})
        self.assertEqual(out["return_to_base"], {"units": ["E-9"]})
        self.assertEqual(out["build_structure"], {"bulldozers": ["E-4"], "structures": {"steel_mill": 250.0}})
        self.assertIn("build_structure: Needs Steel Mill", out["unavailable"])

    def test_observation_shows_aircraft_cargo_and_construction(self):
        unit = {"id": "E-9", "product": "chinook", "kind": "large_drone", "role": "combat", "position": [1.0, 2.0], "hp": 50.0,
                "max_hp": 100.0, "aircraft": True, "helicopter": True, "landed": True, "capacity": 24, "cargo_load": 12, "ammo": {}}
        economy = {"gold": 300.0, "baseline_per_second": 0.25, "stockpiles": {}, "catalogue": [], "deposits": [], "trade": {},
                   "buildings": [{"id": "R-1", "kind": "steel_mill", "hp": 400.0, "max_hp": 400.0, "queue": [], "build_remaining": 20.0}],
                   "structures": [{"kind": "refinery", "cost": 250.0, "seconds": 45.0, "error": ""},
                                  {"kind": "helo_factory", "cost": 600.0, "seconds": 60.0, "error": "Needs Steel Mill"}]}
        observation = {"time": 1.0, "side": "red", "home": [0.0, 0.0], "own": {"units": [unit], "economy": economy, "sites": []},
                       "contacts": [], "reports": [], "objectives": [{"id": "enemy_base", "position": [9.0, 9.0]}]}
        out = helper.compact(observation, {"decision": 1})
        self.assertEqual((out["units"][0]["aircraft"], out["units"][0]["landed"], out["units"][0]["carrying"]), ("helicopter", True, "12/24"))
        self.assertEqual(out["economy"]["buildings"][0]["under_construction_s"], 20)
        self.assertEqual(out["economy"]["can_construct"], {"refinery": 250})
        self.assertEqual(out["economy"]["cannot_construct"], {"helo_factory": "Needs Steel Mill"})

    def test_observation_passes_economy_facts(self):
        economy = {"gold": 600.0, "baseline_per_second": 0.25, "base_income_per_second": 0.4167, "stockpiles": {}, "deposits": [], "trade": {},
                   "mining": {"miner_load_per_second": 1.25, "miner_trip_capacity": 50.0}, "buildings": [],
                   "outpost_income": {"held": 2, "gold_per_second_each": 0.1667},
                   "catalogue": [{"product": "abrams", "cost": 350.0, "seconds": 40.0, "error": "Needs 1 Steel", "materials": {"steel": 1}},
                                 {"product": "infantry", "cost": 50.0, "seconds": 20.0, "error": ""}],
                   "structures": [{"kind": "iron_mine", "cost": 250.0, "seconds": 45.0, "error": "", "makes": ["miner"], "unlocks": ["steel_mill"],
                                   "unlocks_products": [], "effect": "Claims an iron deposit"}]}
        observation = {"time": 0.0, "side": "blue", "home": [0.0, 0.0], "own": {"units": [], "economy": economy, "sites": []},
                       "contacts": [], "reports": [], "objectives": []}
        out = helper.compact(observation, {"decision": 1})["economy"]
        self.assertEqual(out["base_gold_per_second"], 0.42)
        self.assertEqual(out["mining"]["miner_trip_capacity"], 50.0)
        self.assertEqual(out["outpost_income"]["held"], 2)
        ref = helper.scenario_reference(observation)
        self.assertEqual(ref["materials_per_unit"], {"abrams": {"steel": 1}})
        self.assertEqual(ref["structures"]["iron_mine"],
                         {"seconds": 45.0, "makes": ["miner"], "unlocks": ["steel_mill"], "effect": "Claims an iron deposit"})

    def test_v9_diet_deduplicates_legal_groups_and_trims_inactive_state(self):
        units = ["u1", "u2", "u3", "u4"]
        targets = ["outpost:red_north", "outpost:red_south", "contact:E-1"]
        actions = {
            "orders": [
                {"type": "attack_objective", "units": units, "targets": targets},
                {"type": "defend_position", "units": units, "targets": targets},
                {"type": "hold", "units": units, "targets": []},
                {"type": "breach", "units": ["b1"], "targets": ["breach:1"]},
            ],
            "unavailable": [],
        }
        summary = helper.legal_summary(actions)
        self.assertEqual(summary["unit_groups"], {"G1": units})
        self.assertEqual(summary["target_groups"], {"T1": targets})
        self.assertEqual(summary["attack_objective"]["units"], "@G1")
        self.assertEqual(summary["attack_objective"]["targets"], "@T1")
        self.assertEqual(summary["breach"]["units"], ["b1"])

        obs = {"time": 10.0, "side": "blue", "home": [1.4, 2.6], "contacts": [], "reports": [], "objectives": [],
               "breaches": [{"id": "breach:1", "objective": "outpost:red_north", "position": [1515.1, 294.6]}],
               "own": {"units": [], "economy": {
                   "gold": 100.0, "baseline_per_second": 0.5, "stockpiles": {"steel": 0, "fuel": 50}, "deposits": [],
                   "trade": {"embassy": False, "suppliers": [{"supplier": "steel"}]},
                   "buildings": [], "catalogue": [],
                   "production_limits": [{"kind": "barracks", "slots": 5, "local": False, "operational": True,
                                          "materials": {"steel": 0, "fuel": 50}}],
                   "structures": [{"kind": "barracks", "cost": 100.0, "seconds": 30.0, "error": "Already built"}],
               }, "sites": []}}
        no_breach = helper.compact(obs, {}, {"orders": [], "unavailable": []})
        self.assertNotIn("breaches", no_breach)
        self.assertEqual(no_breach["breaches_summary"], {"outpost:red_north": 1})
        self.assertEqual(no_breach["economy"]["trade"], {"embassy": False})
        self.assertEqual(no_breach["economy"]["stockpiles"], {"fuel": 50})
        self.assertEqual(no_breach["economy"]["production_limits"][0]["materials"], {"fuel": 50})
        self.assertNotIn("cannot_construct", no_breach["economy"])
        with_breach = helper.compact(obs, {}, actions)
        self.assertEqual(with_breach["breaches"][0]["position"], [1515, 295])

    def test_v10_state_summary_and_nonempty_history_horizon(self):
        obs = {
            "time": 120.0, "side": "blue", "home": [100.0, 700.0],
            "outposts": [
                {"id": "outpost:blue_north", "owner": "blue", "position": [500.0, 300.0]},
                {"id": "outpost:red_north", "owner": "red", "position": [1500.0, 300.0], "own_capture_seconds": 12.4},
            ],
            "contacts": [{"id": "E-1"}],
            "reports": [{"id": "E-1", "kind": "infantry", "type": "unit", "position": [1400, 300], "age": 20, "hp_fraction": 1.0},
                        {"id": "E-2", "kind": "infantry", "type": "unit", "position": [1400, 300], "age": 95, "hp_fraction": 1.0}],
            "objectives": [],
            "own": {
                "units": [
                    {"id": "B-1", "product": "bulldozer", "kind": "bulldozer", "role": "support", "position": [100, 700], "hp": 100, "max_hp": 100},
                    {"id": "M-1", "product": "miner", "kind": "miner", "role": "support", "position": [110, 700], "hp": 100, "max_hp": 100},
                    {"id": "R-1", "product": "infantry", "kind": "infantry", "role": "combat", "position": [510, 310], "hp": 100, "max_hp": 100},
                    {"id": "R-2", "product": "infantry", "kind": "infantry", "role": "combat", "position": [900, 500], "hp": 100, "max_hp": 100, "moving": True,
                     "order": {"type": "attack_objective", "target": "outpost:red_north", "status": "accepted"}},
                ],
                "economy": {
                    "gold": 420.0, "baseline_per_second": 0.5, "base_income_per_second": 0.1667,
                    "outpost_income": {"held": 1, "gold_per_second_each": 0.1667},
                    "mining": {"miner_load_per_second": 1.25}, "stockpiles": {}, "trade": {},
                    "buildings": [{"id": "b1", "kind": "barracks", "hp": 100, "max_hp": 100, "queue": [{"product": "infantry", "remaining": 8.0}]}],
                    "catalogue": [],
                    "deposits": [{"id": "neutral_center_north_gold", "position": [1200, 540], "owner": "none"},
                                 {"id": "blue_hub:IRON", "position": [120, 720], "owner": "blue"}],
                },
                "sites": [],
            },
        }
        summary = helper.state_summary(obs)
        self.assertEqual(summary["outposts"], {"own": ["outpost:blue_north"], "enemy": ["outpost:red_north"]})
        self.assertEqual(summary["capturing_s"], {"outpost:red_north": 12.4})
        self.assertEqual(summary["economy"]["gold"], 420)
        self.assertAlmostEqual(summary["economy"]["passive_gold_per_s"], 0.83, places=2)
        self.assertEqual(summary["economy"]["miners"], 1)
        self.assertEqual(summary["economy"]["idle_bulldozers"], ["B-1"])
        self.assertEqual(summary["economy"]["queued_units"], {"infantry": 1})
        self.assertEqual(summary["economy"]["free_deposits"], {"gold": 1})
        self.assertEqual(summary["forces"], {"combat_by_area": {"outpost:blue_north": 1}, "in_transit": 1, "idle_combat": 1})
        self.assertEqual(summary["intel"], {"seen_now": 1, "reports_under_60s": 1})

        mem = helper.Memory()
        for i in range(12):
            mem.history.append({"time": i * 10, "orders": [{"type": "build_unit", "product": "infantry"}], "annotation": f"turn {i}"})
        for i in range(3):
            mem.history.append({"time": 120 + i * 10, "orders": [], "annotation": "waiting"})
        user = helper.build_user(mem, obs, {"orders": [], "unavailable": []}, {}, [])
        self.assertIn("STATE SUMMARY:", user)
        self.assertIn("YOUR RECENT NON-EMPTY DECISIONS", user)
        self.assertNotIn("t=0s:", user)
        self.assertNotIn("t=10s:", user)
        self.assertIn("t=20s:", user)
        self.assertIn("t=110s:", user)
        self.assertIn("(3 wait turns since last order)", user)

    def test_reply_drops_unused_null_fields(self):
        order = helper._order("board", units=["E-1"], carrier="E-9")
        self.assertEqual({k: v for k, v in order.items() if v is not None}, {"type": "board", "units": ["E-1"], "target": "E-9"})
        self.assertEqual(helper.clean_order(order), ({"type": "board", "units": ["E-1"], "carrier": "E-9"}, 0))


class ProviderPinning(unittest.TestCase):
    def test_pinned_host_has_no_fallback(self):
        backend = helper.OpenRouter("fake")
        backend.limits = {"provider": "DeepInfra", "prices": {"prompt": "0.00000003", "completion": "0.00000003"}}
        body = __import__("json").loads(backend.payload("system", "user"))
        self.assertEqual(body["provider"]["order"], ["DeepInfra"])
        self.assertFalse(body["provider"]["allow_fallbacks"])
        self.assertTrue(body["provider"]["require_parameters"])
        self.assertIn("max_price", body["provider"])

    def test_unpinned_payload_unchanged(self):
        backend = helper.OpenRouter("fake")
        self.assertNotIn("provider", __import__("json").loads(backend.payload("system", "user")))

class LocalCallersOnly(unittest.TestCase):
    def test_browser_and_foreign_host_requests_are_refused(self):
        server = helper.ThreadingHTTPServer(("127.0.0.1", 0), helper.Handler)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)

        def status(method, path, headers):
            connection = helper.http.client.HTTPConnection("127.0.0.1", server.server_port, timeout=10)
            self.addCleanup(connection.close)
            connection.request(method, path, "{}" if method == "POST" else None, headers)
            return connection.getresponse().status

        for headers in ({"Origin": "https://example.com"}, {"Sec-Fetch-Site": "cross-site"}, {"Host": "attacker.example"}):
            for method, path in (("GET", "/info"), ("GET", "/probe"), ("POST", "/decide"), ("POST", "/quit")):
                self.assertEqual(status(method, path, headers), 403, (method, path, headers))
        self.assertEqual(status("GET", "/info", {}), 200)


class PlaybookRAGTests(unittest.TestCase):
    def _base_obs(self, **overrides):
        obs = {
            "time": 120.0,
            "side": "blue",
            "home": [100, 100],
            "contacts": [],
            "reports": [],
            "objectives": [],
            "outposts": [
                {"id": "blue_north", "owner": "blue", "position": [200, 100]},
                {"id": "blue_south", "owner": "blue", "position": [200, 300]},
                {"id": "red_north", "owner": "red", "position": [800, 100]},
                {"id": "red_south", "owner": "red", "position": [800, 300]},
            ],
            "own": {
                "units": [
                    {"id": "B-1", "product": "bulldozer", "kind": "bulldozer", "role": "support", "position": [100, 100], "hp": 100, "max_hp": 100},
                ],
                "economy": {
                    "gold": 800,
                    "baseline_per_second": 0.5,
                    "base_income_per_second": 0.17,
                    "buildings": [
                        {"id": "B-bar", "kind": "barracks", "hp": 100, "max_hp": 100, "queue": [{"product": "infantry", "remaining": 10}, {"product": "infantry", "remaining": 26}]},
                        {"id": "B-veh", "kind": "vehicle_factory", "hp": 100, "max_hp": 100, "queue": []},
                    ],
                    "catalogue": [{"product": "infantry", "cost": 50, "error": ""}, {"product": "technical", "cost": 100, "error": ""}],
                    "structures": [
                        {"kind": "gold_mine", "cost": 250, "error": ""},
                    ],
                    "deposits": [{"id": "gold_mid", "position": [400, 200], "owner": "none"}],
                },
                "sites": [],
            },
        }
        obs.update(overrides)
        return obs

    def test_playbook_off_by_default_preserves_v10_prompt(self):
        mem = helper.Memory()
        obs = self._base_obs()
        user_off = helper.build_user(mem, obs, {"orders": [], "unavailable": []}, {}, [])
        self.assertNotIn("TACTICAL HINTS", user_off)
        user_on = helper.build_user(mem, obs, {"orders": [], "unavailable": []}, {}, [], playbook=True)
        self.assertIn("TACTICAL HINTS (retrieved for current state):", user_on)
        self.assertIn("[econ_gold_mine]", user_on)
        self.assertIn("[econ_use_vehicle_factory]", user_on)

    def test_rejection_hints_prioritized_and_bounded(self):
        obs = self._base_obs()
        obs["outposts"][0]["owner"] = "red"  # lost blue_north
        results = [
            ({"type": "build_unit", "product": "infantry"}, {"status": "rejected", "reason": "No building can queue infantry now"}),
            ({"type": "build_structure", "units": ["B-1"], "rejoin": "B-1"}, {"status": "rejected", "reason": "Unknown unfinished building for rejoin"}),
        ]
        hints = helper.retrieve_playbook_hints(obs, {"orders": [], "unavailable": []}, results, [])
        ids = [cid for cid, _ in hints]
        self.assertLessEqual(len(hints), 4)
        self.assertIn("reject_queue_full", ids)
        self.assertIn("reject_rejoin_id", ids)
        self.assertIn("defense_recapture_home", ids)
        self.assertEqual(ids[0], "reject_queue_full")

    def test_playbook_fire_mission_rejection_repairs(self):
        cases = [
            ("HE needs a known contact report", ("contact:<id>", "radar:<id>", "smoke", "outpost:", "capture:", "waypoint:", "scout")),
            ("Out of range", ("fire_range", "Advance closer", "stop", "lay_guns", "in-range target")),
            ("Reloading", ("between salvos", "Do not re-issue", "every turn", "active mission")),
            ("Packed", ("gun_deployment < 1", "Stop", "lay_guns", "wait until laid")),
            ("Laying", ("gun_deployment < 1", "Stop", "lay_guns", "wait until laid")),
            ("Recovering", ("gun_deployment < 1", "Stop", "lay_guns", "wait until laid")),
            ("Friendly troops inside blast radius", ("Friendly ground units", "HE blast radius", "Retarget", "clear", 'ammo: "smoke"')),
        ]
        fallback = ("LEGAL ORDERS", "units", "item", "HE/smoke", "quantity", "1-10", "laid/in-range", "contact:<id>")
        cases.extend((reason, fallback) for reason in (
            "Select artillery units", "Choose each battery only once", "Select only your artillery",
            "Ammunition is HE or smoke", "Choose 1 to 10 salvos per battery", "Unknown fire mission target",
            "Select living artillery", "Outside the theatre",
        ))
        for reason, expected in cases:
            with self.subTest(reason=reason):
                results = [
                    ({"type": "defend_position"}, {"status": "rejected", "reason": "No units assigned"}),
                    ({"type": "build_unit"}, {"status": "rejected", "reason": "Queue full"}),
                    ({"type": "fire_mission"}, {"status": "rejected", "reason": reason}),
                ]
                hints = helper.retrieve_playbook_hints(self._base_obs(), {}, results)
                # Priority 10 sorts before the other priority-10 card and priority-11 repair.
                self.assertEqual(hints[0][0], "reject_fire_mission")
                self.assertLessEqual(len(hints), 4)
                for fragment in expected:
                    self.assertIn(fragment, hints[0][1])
                repeated = helper.retrieve_playbook_hints(self._base_obs(), {}, results + [
                    ({"type": "fire_mission"}, {"status": "rejected", "reason": "Unknown fire mission target"}),
                    results[-1],
                ])
                self.assertEqual(repeated, hints)

    def test_hard_policy_garrison_cap_and_recon_hints(self):
        obs = self._base_obs()
        for i in range(5):
            obs["own"]["units"].append(
                {"id": f"I-{i}", "product": "infantry", "kind": "infantry", "role": "combat", "position": [205, 105], "hp": 100, "max_hp": 100}
            )
        obs["own"]["economy"]["gold"] = 50
        obs["own"]["economy"]["deposits"] = []
        actions = {"orders": [{"type": "scout_area", "units": ["I-0"], "targets": ["outpost:red_north"]}], "unavailable": []}
        hints = helper.retrieve_playbook_hints(obs, actions, [], [])
        ids = [cid for cid, _ in hints]
        self.assertIn("defense_cap_garrison", ids)
        self.assertIn("combat_mass_push", ids)
        self.assertIn("recon_blind_map", ids)

    def test_dead_unit_id_and_empty_units_rejection_hints(self):
        obs = self._base_obs()
        results = [
            ({"type": "attack_objective", "units": ["blue_hub_R-161", "B-1"], "target": "outpost:red_north"},
             {"status": "rejected", "reason": "Unit blue_hub_R-161 is not available"}),
            ({"type": "defend_position", "units": [], "target": "outpost:blue_north"},
             {"status": "rejected", "reason": "No units assigned"}),
        ]
        hints = dict(helper.retrieve_playbook_hints(obs, {"orders": [], "unavailable": []}, results, []))
        self.assertIn("reject_dead_unit_id", hints)
        self.assertIn("blue_hub_R-161", hints["reject_dead_unit_id"])
        self.assertNotIn("B-1", hints["reject_dead_unit_id"])
        self.assertIn("YOUR NOTES", hints["reject_dead_unit_id"])
        self.assertIn("reject_no_units", hints)

    def test_commander_playbook_flag_without_budget(self):
        with patch.dict(os.environ, {"COMMANDER_HELPER_BACKEND": "mock"}, clear=True):
            cmd = helper.Commander({"playbook": True})
            self.assertIsNone(cmd.budget)
            self.assertTrue(cmd.info()["playbook"])

    def test_hard_commander_schema_oil_and_playbook_hints(self):
        self.assertIn("build_pipeline", helper.ORDER_TYPES)
        self.assertIn("woods", helper.SCHEMA["properties"]["orders"]["items"]["properties"]["route"]["anyOf"][0]["enum"])
        cleaned, dropped = helper.clean_order({"type": "build_pipeline", "units": ["B-1"], "site": "pipe:R1:W2:1:30", "route": "woods"})
        self.assertEqual(cleaned, {"type": "build_pipeline", "units": ["B-1"], "site": "pipe:R1:W2:1:30"})
        self.assertEqual(dropped, 1)

        obs = self._base_obs()
        obs["own"]["economy"]["deposits"] = []
        obs["own"]["economy"]["hard_oil"] = {
            "capacity": 2,
            "well_count": 2,
            "fuel_per_minute": 1.5,
            "wells": [],
            "pipes": [{"id": "pipe:R1:W2:1:30", "well": "W2", "refinery": "R1", "cost": 30.0, "position": [150.2, 120.7]}],
        }
        obs["own"]["units"].append(
            {"id": "A-1", "product": "artillery", "kind": "artillery", "role": "artillery", "position": [180, 110],
             "hp": 100, "max_hp": 100, "fire_range": 200.0}
        )
        obs["own"]["units"].append(
            {"id": "E-1", "product": "engineer", "kind": "engineer", "role": "engineer", "position": [200, 100], "hp": 100, "max_hp": 100}
        )
        actions = {
            "orders": [
                {"type": "attack_objective", "units": ["A-1"], "targets": ["outpost:red_north"]},
                {"type": "build_pipeline", "units": ["B-1"], "sites": obs["own"]["economy"]["hard_oil"]["pipes"]},
                {"type": "build_work", "units": ["E-1"], "sites": [{"site": "bn_trench", "works": ["trench"], "cost": [{"work": "trench", "gold": 40.0, "seconds": 20.0}]}]},
            ],
            "unavailable": [],
        }
        compacted = helper.compact(obs, {"decision": 1}, actions)
        self.assertEqual(compacted["economy"]["oil"], {"well_count": 2, "refinery_well_capacity": 2, "fuel_per_min": 1.5, "unconnected_wells": 1})
        summary = helper.state_summary(obs)
        self.assertEqual(summary["economy"]["unconnected_oil_wells"], 1)
        legal = helper.legal_summary(actions)
        self.assertIn("woods", legal["combat_parameters"]["route"])
        self.assertEqual(legal["build_pipeline"]["bulldozers"], ["B-1"])
        self.assertEqual(legal["build_pipeline"]["sites"][0]["cost"], 30)

        hints = dict(helper.retrieve_playbook_hints(obs, actions, [], [], max_cards=8))
        self.assertIn("econ_connect_pipeline", hints)
        self.assertIn("pipe:R1:W2:1:30", hints["econ_connect_pipeline"])
        self.assertIn("combat_artillery_standoff", hints)
        self.assertIn("defense_fortify_outpost", hints)
        self.assertIn("trench", hints["defense_fortify_outpost"])

    def test_hard_improvements_2_to_6_primer_and_playbook_hints(self):
        # v10 factual primer includes 2-producer cap and working_age note
        self.assertIn("Up to 2 `barracks` and 2 `vehicle_factory`", helper.PRIMER)
        self.assertIn("population.working_age", helper.PRIMER)

        # Cross-lane shifting + home recall + second producer + air assets + woods route
        obs = self._base_obs()
        obs["outposts"][1]["position"] = [200, 450]  # keep blue_south quiet (> THREAT_RADIUS from contact)
        obs["contacts"] = [{"id": "c-1", "position": [210, 105]}]  # threatens blue_north & near home [100,100]
        obs["own"]["economy"]["deposits"] = []
        obs["own"]["economy"]["gold"] = 750
        obs["own"]["economy"]["population"] = {"total": 120, "working_age": 48, "staffed": 30, "available": 18}
        obs["own"]["economy"]["buildings"][0]["queue"] = [
            {"product": "infantry", "remaining": 10},
            {"product": "infantry", "remaining": 20},
            {"product": "infantry", "remaining": 30},
        ]
        obs["own"]["economy"]["structures"] = [{"kind": "barracks", "cost": 200, "error": ""}]
        for i in range(3):
            obs["own"]["units"].append(
                {"id": f"S-{i}", "product": "infantry", "kind": "infantry", "role": "combat", "position": [205, 455], "hp": 100, "max_hp": 100}
            )
        obs["own"]["units"].append(
            {"id": "FAR-1", "product": "infantry", "kind": "infantry", "role": "combat", "position": [700, 100], "hp": 100, "max_hp": 100}
        )
        obs["own"]["units"].append(
            {"id": "AIR-1", "product": "apache", "kind": "apache", "role": "air", "position": [110, 110], "hp": 100, "max_hp": 100}
        )
        obs["own"]["units"].append(
            {"id": "DR-1", "product": "drone_infantry", "kind": "drone_infantry", "role": "combat", "position": [150, 150], "hp": 100, "max_hp": 100}
        )
        hints = dict(helper.retrieve_playbook_hints(obs, {"orders": [], "unavailable": []}, [], [], max_cards=10))
        self.assertIn("defense_recall_home", hints)
        self.assertIn("defense_shift_cross_lane", hints)
        self.assertIn("blue_south", hints["defense_shift_cross_lane"])
        self.assertIn("econ_second_producer", hints)
        self.assertIn("barracks", hints["econ_second_producer"])
        self.assertIn("combat_use_air_assets", hints)
        self.assertIn("AIR-1", hints["combat_use_air_assets"])
        self.assertIn("combat_woods_route", hints)

        # Non-outpost (Original / Two-site) home recall + worker headroom guard
        obs2 = self._base_obs()
        obs2["outposts"] = []
        obs2["contacts"] = [{"id": "c-home", "position": [150, 120]}]
        obs2["own"]["economy"]["deposits"] = []
        obs2["own"]["economy"]["gold"] = 300
        obs2["own"]["economy"]["population"] = {"total": 60, "working_age": 12, "staffed": 30, "available": 0}
        obs2["own"]["economy"]["structures"] = [{"kind": "iron_mine", "cost": 150, "error": "Needs 20 workers"}]
        hints2 = dict(helper.retrieve_playbook_hints(obs2, {"orders": [], "unavailable": []}, [], [], max_cards=8))
        self.assertIn("defense_recall_home", hints2)
        self.assertIn("econ_worker_headroom", hints2)


class UniformOrderFilter(unittest.TestCase):
    def offers(self):
        return {"orders": [
            {"type": "launch_uav", "units": ["pilot"], "roles": ["fpv"], "sizes": ["small"], "targets": ["contact:near"]},
            {"type": "launch_uav", "units": ["pilot"], "roles": ["isr"], "sizes": ["small"], "targets": ["outpost:north"]},
            {"type": "launch_uav", "units": ["other"], "roles": ["fpv"], "sizes": ["small"], "targets": ["contact:far"]},
            {"type": "fire_mission", "units": ["gun"], "targets": ["contact:near"], "ammunition": ["HE"], "salvos_min": 1, "salvos_max": 10},
            {"type": "fire_mission", "units": ["gun2"], "targets": ["contact:near"], "ammunition": ["HE"], "salvos_min": 1, "salvos_max": 10},
            {"type": "fire_mission", "units": ["gun"], "targets": ["outpost:north"], "ammunition": ["smoke"], "salvos_min": 1, "salvos_max": 10}], "unavailable": []}

    def test_per_unit_offer_combinations_and_salvo_boundaries(self):
        launch = {"type": "launch_uav", "units": ["pilot"], "role": "fpv", "target": "contact:near"}
        fire = {"type": "fire_mission", "units": ["gun", "gun2"], "ammo": "HE", "target": "contact:near", "quantity": 4.0}
        for order in [launch, fire, dict(fire, quantity=1), dict(fire, quantity=10), dict(fire, units=["gun"], ammo="smoke", target="outpost:north")]:
            with self.subTest(valid=order):
                self.assertEqual(helper.filter_orders([order], self.offers()), ([order], []))
        invalid = [dict(launch, target="contact:far"), dict(launch, target="contact:stale"),
                   dict(launch, role="attack"), dict(launch, size="large"), dict(launch, units=["pilot", "other"]),
                   dict(fire, units=["gun", "reloading"]), dict(fire, units=["gun", "gun"]),
                   dict(fire, target="outpost:north"), dict(fire, quantity=0), dict(fire, quantity=11),
                   dict(fire, quantity=True), dict(fire, quantity=1.5), dict(fire, quantity=float("nan"))]
        for order in invalid:
            with self.subTest(invalid=order):
                kept, blocked = helper.filter_orders([order], self.offers())
                self.assertEqual(kept, [])
                self.assertEqual(len(blocked), 1)
                self.assertIs(blocked[0]["proposed_order"], order)
        other = {"type": "attack_objective", "units": ["infantry"], "target": "outpost:north"}
        self.assertEqual(helper.filter_orders([other], self.offers()), ([other], []))

    def test_launch_consumption_and_legal_fire_replacement(self):
        launch = {"type": "launch_uav", "units": ["pilot"], "role": "fpv", "target": "contact:near"}
        fire = {"type": "fire_mission", "units": ["gun"], "ammo": "HE", "target": "contact:near"}
        batch = [dict(launch, target="contact:far"), launch, dict(launch),
                 dict(launch, role="isr", target="outpost:north"), fire, dict(fire, quantity=2)]
        before = json.dumps((batch, self.offers()), sort_keys=True)
        kept, blocked = helper.filter_orders(batch, self.offers())
        self.assertEqual(kept, batch[1:2] + batch[3:])
        self.assertEqual([b["index"] for b in blocked], [0, 2])
        self.assertEqual(json.dumps((batch, self.offers()), sort_keys=True), before)

    def test_same_help_for_every_backend_and_rag_with_raw_proposals_and_feedback(self):
        proposals = [
            {"type": "launch_uav", "units": ["pilot"], "role": "fpv", "target": "contact:stale", "ammo": None},
            {"type": "fire_mission", "units": ["reloading"], "ammo": "HE", "target": "contact:near"},
            {"type": "fire_mission", "units": ["gun"], "ammo": "HE", "target": "contact:near"}]
        expected = None
        models = ["openai/gpt-oss-20b", "z-ai/glm-5.3-flash", "qwen/qwen3.8-flash", "minimax/minimax-m3.1-flash", "deepseek/deepseek-v4.1-flash-1017", "meta-llama/llama-4-scout"]
        for model in models:
            for rag in [False, True]:
                with self.subTest(model=model, rag=rag):
                    commander = DroppedConnections._commander(self, [json.dumps({"orders": proposals, "annotation": "x", "notes": ""})])
                    commander.limits['playbook'] = rag
                    commander.backends[0].model = model
                    request = DroppedConnections._request(self)
                    request['actions'] = self.offers()
                    result = commander.decide(request)
                    self.assertEqual(result['orders'], proposals[2:])
                    self.assertEqual(result['order_filter']['proposed_orders'], proposals)
                    self.assertEqual([b['index'] for b in result['order_filter']['blocked_orders']], [0, 1])
                    self.assertEqual(result['order_filter']['version'], helper.ORDER_FILTER_VERSION)
                    self.assertEqual(commander.info()['order_filter_version'], helper.ORDER_FILTER_VERSION)
                    if expected is None: expected = result['order_filter']
                    self.assertEqual(result['order_filter'], expected)
                    memory = commander.matches['m']
                    self.assertEqual(memory.history[-1]['orders'], result['orders'])
                    prompt = helper.build_user(memory, request['observation'], request['actions'], request['context'], [], playbook=rag)
                    self.assertIn('HELPER BLOCKED PREVIOUS PROPOSALS (not sent', prompt)
                    self.assertIn('contact:stale', prompt)


class V16HelperImprovements(unittest.TestCase):
    def test_describe_includes_v15_fields_and_openrouter_anthropic_cache_control(self):
        self.assertIn("project=yoyo", helper._describe({"type": "select_research", "project": "yoyo"}))
        self.assertIn("item=grenades", helper._describe({"type": "equip_unit", "units": ["E-1"], "item": "grenades"}))
        self.assertIn("factory=VEH-1", helper._describe({"type": "upgrade_vehicle_factory", "factory": "VEH-1"}))
        anthropic_or = helper.OpenRouter("fake")
        anthropic_or.model = "anthropic/claude-haiku-5.5"
        sys_msg = json.loads(anthropic_or.payload("sys", "usr"))["messages"][0]["content"]
        self.assertIsInstance(sys_msg, list)
        self.assertEqual(sys_msg[0]["cache_control"], {"type": "ephemeral"})
        openai_or = helper.OpenRouter("fake")
        openai_or.model = "openai/gpt-5.4-mini"
        self.assertEqual(json.loads(openai_or.payload("sys", "usr"))["messages"][0]["content"], "sys")

    def test_static_spatial_moves_to_reference_and_list_offers_deduplicate(self):
        obs = DroppedConnections._request(self)["observation"]
        obs["spatial"] = {"bounds": [0, 0, 100, 100], "terrain_types": [[0, 4]], "hills": [[0, 4]],
                          "infantry_visible": [[1, 4]], "vehicle_visible": [[1, 4]]}
        ref = helper.scenario_reference(obs)
        self.assertIn("static_spatial", ref)
        self.assertIn("terrain_types", ref["static_spatial"])
        mem = helper.Memory()
        mem.reference = ref
        user = helper.build_user(mem, obs, {"orders": [], "unavailable": []}, {}, [])
        self.assertNotIn('"terrain_types"', user)
        self.assertNotIn('"hills"', user)
        self.assertIn('"infantry_visible"', user)
        targets = ["contact:1", "contact:2", "contact:3"]
        summary = helper.legal_summary({"orders": [
            {"type": "suppress", "units": ["U-1", "U-2", "U-3"], "targets": targets},
            {"type": "fire_mission", "units": ["G-1"], "targets": targets, "ammunition": ["HE"]},
            {"type": "attack_objective", "units": ["U-1", "U-2", "U-3"], "targets": targets},
        ], "unavailable": []})
        self.assertIn("T1", summary.get("target_groups", {}))
        self.assertIn("G1", summary.get("unit_groups", {}))
        self.assertEqual(summary["suppress"][0]["targets"], "@T1")
        self.assertEqual(summary["fire_mission"][0]["targets"], "@T1")
        self.assertEqual(summary["suppress"][0]["units"], "@G1")

    def test_state_summary_and_playbook_cover_v15_features(self):
        obs = PlaybookRAGTests()._base_obs()
        obs["own"]["economy"]["research"] = {"operational": True, "active": "", "completed": ["grenades"], "combat_score": 42}
        obs["radar_fire"] = [{"id": "radar:10,20", "position": [10, 20], "expires_in": 20}]
        obs["own"]["units"].append({"id": "I-1", "product": "infantry", "kind": "rifle", "role": "combat",
                                    "position": [110, 110], "hp": 80, "max_hp": 100, "suppression": 35, "resupply": True})
        summary = helper.state_summary(obs)
        self.assertTrue(summary["economy"]["research"]["idle_facility"])
        self.assertEqual(summary["intel"]["radar_fire"], 1)
        self.assertEqual(summary["forces"]["suppressed"], 1)
        self.assertEqual(summary["forces"]["needs_resupply"], 1)
        actions = {"orders": [
            {"type": "select_research", "projects": [{"id": "yoyo", "name": "Yo-Yo", "cost": 60, "progress": 0, "effect": "Relief"}]},
            {"type": "fire_mission", "units": ["G-1"], "targets": ["radar:10,20"], "ammunition": ["HE"]},
            {"type": "resupply", "units": ["I-1"]},
        ], "unavailable": []}
        results = [
            ({"type": "suppress", "units": ["I-1"], "target": "radar:10,20"}, {"status": "rejected", "reason": "No line of fire to that point"}),
            ({"type": "flank", "units": ["I-1"], "target": "contact:E-1"}, {"status": "rejected", "reason": "Flank needs a currently visible enemy ground-unit contact"}),
        ]
        hints = dict(helper.retrieve_playbook_hints(obs, actions, results, [], max_cards=8))
        for card in ("reject_suppress", "reject_flank", "combat_radar_counterbattery", "research_pick_project", "combat_resupply_squads"):
            self.assertIn(card, hints)


class DecisionSupport(unittest.TestCase):
    def fixture(self):
        obs = DroppedConnections._request(self)['observation']
        obs['own']['economy'] = {'gold':100,'baseline_per_second':0,'catalogue':[],'buildings':[],'deposits':[],
                                 'population':{'available':12,'total':30,'working_age':20,'staffed':8},'stockpiles':{'steel':2}}
        actions = {'orders':[
            {'type':'build_unit','products':[
                {'product':'infantry','building':'barracks','cost':{'gold':40},'personnel':6,'materials':{'steel':1}},
                {'product':'engineer','building':'barracks','cost':{'gold':60},'personnel':6,'materials':{'steel':2}}],
             'queue_slots':{'barracks':2}},
            {'type':'scout_area','units':['u'],'targets':['home']},
            {'type':'defend_position','units':['u'],'targets':['home']},
            {'type':'build_work','units':['builder'],'sites':[{'site':'hold:blue:0','works':['bunker'],
                'cost':[{'work':'bunker','gold':10}]}]}], 'unavailable':[]}
        return obs, actions

    def test_batch_reserves_shared_slots_gold_population_and_materials_without_mutation(self):
        import copy
        obs, actions = self.fixture()
        orders = [{'type':'build_unit','product':p} for p in ['infantry','engineer','infantry','infantry']]
        before = copy.deepcopy((obs,actions,orders))
        report = helper.validate_orders(orders,obs,actions)
        self.assertEqual([c['valid'] for c in report['checks']],[True,False,True,False])
        self.assertEqual(report['remaining'],{'gold':20,'population':0,'queue_slots':{'barracks':0},'stockpiles':{'steel':0}})
        self.assertTrue({'queue_full','insufficient_population','insufficient_materials','insufficient_gold'} <= {i['code'] for i in report['issues']})
        self.assertEqual((obs,actions,orders),before)

    def test_bad_ids_and_conflicting_assignments_return_indexed_legal_values(self):
        obs, actions = self.fixture()
        orders = [{'type':'scout_area','units':['u'],'target':'home'},
                  {'type':'defend_position','units':['u'],'target':'home'},
                  {'type':'build_work','units':['builder'],'site':'site:hold:blue:0','work':'bunker'},
                  {'type':'build_work','units':['builder'],'site':'hold:blue:0','work':'bunker'}]
        report = helper.validate_orders(orders,obs,actions)
        self.assertEqual([c['valid'] for c in report['checks']],[True,False,False,True])
        self.assertIn(dict(index=2,field='site',code='invalid_site',reason='Copy the site ID exactly; do not add a prefix',legal_values=['hold:blue:0']),report['issues'])
        self.assertEqual(report['remaining']['gold'],90)

    def test_materials_are_reserved_per_local_store_and_not_pooled(self):
        obs, actions = self.fixture()
        obs['own']['economy']['production_limits'] = [dict(kind='barracks',slots=1,local=True,materials={'steel':1}) for _ in range(2)]
        report = helper.validate_orders([{'type':'build_unit','product':p} for p in ['engineer','infantry','infantry']],obs,actions)
        self.assertEqual([c['valid'] for c in report['checks']],[False,True,True])
        self.assertEqual(obs['own']['economy']['production_limits'][0]['materials']['steel'],1)

    def test_miner_prices_advance_across_the_batch(self):
        obs, actions = self.fixture()
        obs['own']['economy'].update(gold=150,mining={'miner_prices':[50,100,200],'miners_bought':0})
        actions['orders'][0] = {'type':'build_unit','products':[{'product':'miner','building':'mine','cost':{'gold':50}}],'queue_slots':{'mine':5}}
        report = helper.validate_orders([{'type':'build_unit','product':'miner'}]*3,obs,actions)
        self.assertEqual([c['valid'] for c in report['checks']],[True,True,False])
        self.assertEqual(report['remaining']['gold'],0)

    def test_raw_field_feedback_precedes_cleaning_and_invalid_orders_reserve_nothing(self):
        import copy
        obs, actions = self.fixture()
        actions['orders'].append({'type':'hold','units':['u'],'targets':[]})
        actions['position_targets'] = {'types':['defend_position'],'bounds':[0,0,100,100]}
        orders = [helper._order('hold',units=['u'],target='point:9,8'),
                  helper._order('defend_position',units=['u'],target='point:9,8'),
                  helper._order('build_unit',product='infantry',price=0),
                  helper._order('build_unit',product='infantry')]
        before = copy.deepcopy((obs,actions,orders))
        report = helper.validate_orders(orders,obs,actions)
        self.assertEqual([c['valid'] for c in report['checks']],[False,True,True,True])
        unused = [i for i in report['issues'] if i['code']=='unused_field']
        self.assertEqual([(i['index'],i['field']) for i in unused],[(0,'target')])
        self.assertIn('does not move',unused[0]['reason'])
        self.assertIn('defend_position',unused[0]['reason'])
        self.assertEqual(report['remaining']['gold'],20)
        self.assertEqual(report['remaining']['queue_slots']['barracks'],0)
        self.assertEqual(report['warnings'][0]['fields'],['price'])
        self.assertEqual((obs,actions,orders),before)

    def test_schema_and_canonical_aliases_validate_but_conflicts_do_not(self):
        obs, actions = self.fixture()
        for order in ({'type':'build_unit','item':'infantry'}, {'type':'build_unit','product':'infantry'},
                      {'type':'build_unit','item':'infantry','product':'infantry'}):
            self.assertTrue(helper.validate_orders([order],obs,actions)['valid'])
        report = helper.validate_orders([{'type':'build_unit','item':'infantry','product':'engineer'},
                                         {'type':'build_unit','item':'infantry'}],obs,actions)
        self.assertEqual([c['valid'] for c in report['checks']],[False,True])
        self.assertEqual(report['issues'][0]['code'],'conflicting_alias')
        self.assertEqual(report['remaining']['gold'],60)

    def test_normal_decide_preserves_raw_unused_target_and_reports_it_next_turn(self):
        obs, actions = self.fixture()
        actions['orders'].append({'type':'hold','units':['u'],'targets':[]})
        actions['position_targets'] = {'types':['defend_position'],'bounds':[0,0,100,100]}
        proposals = [helper._order('hold',units=['u'],target='point:9,8'),
                     helper._order('defend_position',units=['u'],target='point:9,8'),
                     helper._order('build_unit',product='infantry',units=['u'],target='home',quantity=1,price=999)]
        commander = DroppedConnections._commander(self,[json.dumps(dict(orders=proposals,annotation='Position',notes=''))])
        result = commander.decide(dict(match_id='unused',observation=obs,actions=actions,context={}))
        self.assertEqual(result['orders'],[{'type':'defend_position','units':['u'],'target':'point:9,8'},
                                            {'type':'build_unit','product':'infantry'}])
        self.assertEqual(result['order_filter']['proposed_orders'],proposals)
        self.assertEqual(result['order_filter']['blocked_orders'][0]['proposed_order'],proposals[0])
        user = helper.build_user(commander.matches['unused'],obs,actions,{},[])
        self.assertIn('unused_field',user)
        self.assertIn('HELPER IGNORED FIELDS',user)
        self.assertEqual(result['batch_validation']['warnings'][0]['fields'],['units','target','quantity','price'])
        self.assertEqual(result['batch_validation']['remaining']['gold'],60)
        self.assertEqual(commander.backends[0].calls,1)

    def test_position_progress_uses_real_own_positions_and_not_retained_claims(self):
        import copy
        obs, actions = self.fixture()
        obs['position_regions'] = [{'id':'A','centre':[0,0],'radius':5}, {'id':'B','centre':[20,0],'radius':5}]
        obs['own']['units'] = [
            dict(id='gun',product='artillery_105',kind='105mm',role='artillery',position=[12,0],hp=100,max_hp=100,
                 moving=False,destination=[20,0],gun_deployment=0.5,
                 order=dict(type='defend_position',target='point:20,0',goal=[20,0],status='accepted')),
            dict(id='foot',product='infantry',kind='rifle',role='combat',position=[3,4],hp=100,max_hp=100,moving=False,destination=None)]
        before = copy.deepcopy(obs)
        compact = helper.compact(obs,{})
        self.assertEqual(compact['units'][0]['position_status'],dict(stopped=False,fully_deployed=False,
            distance_to_destination_map_units=8.0,distance_to_order_goal_map_units=8.0))
        memory = helper.Memory()
        memory.notes = 'Artillery is already deployed in A and Infantry holds B.'
        user = helper.build_user(memory,obs,actions,{},[])
        facts = json.loads(user.split('POSITION REGIONS (current own-unit snapshot): ')[1].split('\n')[0])
        self.assertEqual([u['id'] for u in facts[0]['units'] if u['inside']],['foot'])
        self.assertEqual([u['id'] for u in facts[1]['units'] if u['inside']],[])
        self.assertEqual(facts[0]['units'][1]['distance_map_units'],5.0)
        self.assertFalse(facts[0]['units'][0]['inside'])
        obs['evaluation'] = {'hidden_enemies':[[0,0]],'position_success':True}
        self.assertEqual(helper.build_user(memory,obs,actions,{},[]),user)
        self.assertEqual({k:v for k,v in obs.items() if k!='evaluation'},before)
        obs['own']['units'][0].update(position=[20,0],destination=None,gun_deployment=1.0)
        facts = helper._support.position_regions(obs)
        gun = facts[1]['units'][0]
        self.assertTrue(gun['inside'] and gun['stopped'] and gun['fully_deployed'])
        self.assertNotIn('position_success',json.dumps(facts))

    def test_position_facts_handle_no_goal_and_invalid_regions_without_inventing_progress(self):
        obs, _ = self.fixture()
        obs['position_regions'] = [{'id':'bad','centre':[float('nan'),0],'radius':5},
                                   {'id':'bad2','centre':[0,0],'radius':-1}]
        self.assertEqual(helper._support.position_regions(obs),[])
        self.assertEqual(helper._support.position_status({'position':[0,0],'moving':False}),{'stopped':True})
        status = helper._support.position_status({'position':[0,0],'moving':False,'destination':None,
            'order':{'status':'completed','point':[100,0],'goal':[50,0]}})
        self.assertEqual(status,{'stopped':True,'distance_to_order_goal_map_units':50.0})

    def test_structured_feedback_order_state_and_public_spatial_facts(self):
        import copy
        obs, actions = self.fixture()
        obs['own']['units'] = [dict(id='u',product='infantry',kind='rifle',role='combat',position=[1,2],hp=100,max_hp=100,
            destination=[9,8],fire_range=35,maximum_downhill_range=40,
            order=dict(type='defend_position',target='point:9,8',status='accepted',route='woods',stance='cautious',priority='armor',withdraw_at=50,goals={'u':[9,8]}))]
        obs['spatial'] = dict(columns=2,rows=2,bounds=[0,0,20,20],terrain_types=['Outside','Open','Road','Woods'],terrain=[[3,2],[1,2]])
        before = copy.deepcopy(obs)
        compact = helper.compact(obs,{})
        self.assertEqual(compact['units'][0]['order'],obs['own']['units'][0]['order'])
        self.assertEqual(compact['units'][0]['destination'],[9,8])
        self.assertEqual(compact['units'][0]['fire_range_map_units'],35)
        self.assertEqual(compact['spatial_facts']['landmarks'],[dict(id='woods:1',terrain='Woods',cells=2,at=[5.0,5.0])])
        obs['evaluation'] = {'hidden_enemies':[[999,999]]}
        self.assertEqual(helper.compact(obs,{}),compact)
        self.assertEqual({k:v for k,v in obs.items() if k!='evaluation'},before)
        result = [[{'type':'build_work','site':'wrong'},{'status':'rejected','reason':'Unknown site wrong'}]]
        user = helper.build_user(helper.Memory(),obs,actions,{},result)
        feedback = json.loads(user.split('RESULTS OF YOUR LAST ORDERS: ')[1].split('\n')[0])
        self.assertEqual(feedback[0]['index'],0)
        self.assertEqual(feedback[0]['field'],'site')
        self.assertEqual(feedback[0]['current_offers'][0]['sites'][0]['site'],'hold:blue:0')

    def test_normal_decide_filters_batch_and_feeds_back_issues_without_repair(self):
        obs, actions = self.fixture()
        request = dict(match_id='support',observation=obs,actions=actions,context={})
        proposals = [helper._order('build_unit',product='infantry') for _ in range(3)]
        commander = DroppedConnections._commander(self,[json.dumps(dict(orders=proposals,annotation='Recruit',notes=''))])
        result = commander.decide(request)
        self.assertEqual(result['orders'],[{'type':'build_unit','product':'infantry'}]*2)
        self.assertEqual(result['order_filter']['proposed_orders'],proposals)
        self.assertEqual(result['order_filter']['blocked_orders'][0]['index'],2)
        self.assertFalse(result['batch_validation']['valid'])
        self.assertIn('queue_full',helper.build_user(commander.matches['support'],obs,actions,{},[]))
        self.assertEqual(commander.backends[0].calls,1)

    def test_free_validate_endpoint_and_browser_refusal(self):
        obs, actions = self.fixture()
        server = helper.ThreadingHTTPServer(('127.0.0.1',0),helper.Handler)
        threading.Thread(target=server.serve_forever,daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        with patch.object(helper.COMMANDER,'_ask',side_effect=AssertionError('Validation must not call a model')):
            for headers, status in (({},200),({'Origin':'https://example.com'},403)):
                connection = helper.http.client.HTTPConnection('127.0.0.1',server.server_port,timeout=10)
                self.addCleanup(connection.close)
                connection.request('POST','/validate',json.dumps(dict(observation=obs,actions=actions,orders=[helper._order('build_unit',product='infantry')]*3)),headers)
                response = connection.getresponse()
                body = json.loads(response.read())
                self.assertEqual(response.status,status)
                if status == 200:
                    self.assertFalse(body['valid'])
                    self.assertEqual(body['checks'][2]['index'],2)

    def test_free_validate_endpoint_keeps_raw_field_checks(self):
        obs, actions = self.fixture()
        actions['orders'].append({'type':'hold','units':['u'],'targets':[]})
        orders = [helper._order('hold',units=['u'],target='point:9,8')]
        server = helper.ThreadingHTTPServer(('127.0.0.1',0),helper.Handler)
        threading.Thread(target=server.serve_forever,daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        with patch.object(helper.COMMANDER,'_ask',side_effect=AssertionError('Validation must not call a model')):
            connection = helper.http.client.HTTPConnection('127.0.0.1',server.server_port,timeout=10)
            self.addCleanup(connection.close)
            connection.request('POST','/validate',json.dumps(dict(observation=obs,actions=actions,orders=orders)))
            response = connection.getresponse()
            self.assertEqual(response.status,200)
            body = json.loads(response.read())
            self.assertFalse(body['valid'])
            self.assertEqual(body,helper.validate_orders(orders,obs,actions))


if __name__ == "__main__":
    unittest.main()
