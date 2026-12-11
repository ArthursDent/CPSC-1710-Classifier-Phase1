"""Commander helper: lets an AI model command red in Modern Drone RTS.

Godot (campaign/commander/external_provider.gd) posts red's observation, the legal
orders and context to this local server at each decision; the helper asks the model
and returns structured orders. Godot validates and executes them exactly as it does
for the scripted commander, and records everything (planning/enemy-commander.md).

Backends, chosen by which key is set (keys come only from the environment):
  OPENROUTER_API_KEY  -> OpenRouter, model anthropic/claude-haiku-5.5 (tried first)
  OPENROUTER_API_KEY_BACKUP -> same OpenRouter model and host after credit exhaustion
  ANTHROPIC_API_KEY   -> Anthropic's Python SDK, model claude-haiku-5-5
If OpenRouter reports that its credits are used up (HTTP 402), the helper moves to
the Anthropic key for the rest of its run, if one is set.
COMMANDER_HELPER_BACKEND=mock answers without any model (for tests; free).

Run:  py tools/commander_helper/helper.py [--port 8765]
"""

import argparse
import hashlib
from decimal import Decimal
import http.client
import importlib.util
import json
import os
import sys
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

HERE = Path(__file__).resolve().parent
_budget_spec = importlib.util.spec_from_file_location("commander_request_budget", HERE / "budget.py")
_budget_module = importlib.util.module_from_spec(_budget_spec)
_budget_spec.loader.exec_module(_budget_module)
RequestBudget = _budget_module.RequestBudget
BudgetLimit = _budget_module.BudgetLimit
_playbook_spec = importlib.util.spec_from_file_location("commander_playbook", HERE / "playbook.py")
_playbook_module = importlib.util.module_from_spec(_playbook_spec)
_playbook_spec.loader.exec_module(_playbook_module)
retrieve_playbook_hints = _playbook_module.retrieve_hints
format_playbook_hints = _playbook_module.format_hints
_support_spec = importlib.util.spec_from_file_location("commander_decision_support", HERE / "decision_support.py")
_support = importlib.util.module_from_spec(_support_spec)
_support_spec.loader.exec_module(_support)
PRIMER = (HERE / "primer.md").read_text(encoding="utf-8")
VERSION = "0.8"
ORDER_FILTER_VERSION = "offers-v3"
TARGET_TYPES = {"launch_uav", "fire_mission"}
OPENROUTER_MODEL = os.environ.get("COMMANDER_OPENROUTER_MODEL", "anthropic/claude-haiku-5.5")
ANTHROPIC_MODEL = os.environ.get("COMMANDER_ANTHROPIC_MODEL", "claude-haiku-5-5")
EFFORT = os.environ.get("COMMANDER_EFFORT", "medium")
MAX_TOKENS = 16000
# Seconds to wait for one OpenRouter reply before the connection counts as dropped.
REQUEST_TIMEOUT = 180.0
# One decide(), retries and waits included, ends within 2 * REQUEST_TIMEOUT + this: 380 s by default, before the game
# gives up at 395 s (and before the experiment runner's 2 * timeout + 35 s).
DECIDE_MARGIN = 20.0
MIN_ATTEMPT = 5.0  # No retry with less than this left.
# Seconds to wait after a host says it is rate-limited (HTTP 429) before retrying.
RATE_LIMIT_BACKOFF = (5.0, 10.0, 20.0, 40.0, 60.0)  # 429 only: ~135 s total, inside the game's decision timeout
# Seconds to back off before each retry of a transient network/DNS/timeout error in decide()/probe().
TRANSIENT_BACKOFF = (3.0, 8.0)
HISTORY = 5  # legacy constant retained for compatibility
HISTORY_NONEMPTY = 10  # recent non-empty decisions shown to extend strategic horizon
STAGING_RADIUS = 140.0  # map units (~580 m) to group forces near a hub or outpost

ORDER_TYPES = ["scout_area", "attack_objective", "defend_position", "withdraw", "hold",
               "build_unit", "build_work", "trade", "launch_uav",
               "return_to_base", "land", "board", "unload", "build_structure",
               "subsidize_birthrate", "allocate_uav", "upgrade_uav_factory", "upgrade_vehicle_factory", "lay_guns", "recover_guns", "fire_mission", "breach", "build_pipeline",
               "paradrop", "flank", "select_research", "equip_unit", "attach_sniper", "suppress", "resupply", "drone_drop"]
NULLABLE_STRING = {"anyOf": [{"type": "string"}, {"type": "null"}]}
# Compact 11-nullable-field order schema (below Anthropic's 16-union grammar limit).
# Slot fields (`target`, `item`, `option`) map to Godot's canonical order keys in clean_order().
SCHEMA = {
    "type": "object",
    "properties": {
        "orders": {
            "type": "array",
            "items": {
                "type": "object",
                "properties": {
                    "type": {"type": "string", "enum": ORDER_TYPES},
                    "units": {"anyOf": [{"type": "array", "items": {"type": "string"}}, {"type": "null"}]},
                    "target": NULLABLE_STRING,
                    "item": NULLABLE_STRING,
                    "option": NULLABLE_STRING,
                    "quantity": {"anyOf": [{"type": "integer"}, {"type": "null"}]},
                    "price": {"anyOf": [{"type": "number"}, {"type": "null"}]},
                    "route": {"anyOf": [{"type": "string", "enum": ["north", "centre", "south", "woods"]}, {"type": "null"}]},
                    "priority": {"anyOf": [{"type": "string", "enum": ["nearest", "weakest", "armor", "infantry", "buildings", "artillery"]},
                                           {"type": "null"}]},
                    "stance": {"anyOf": [{"type": "string", "enum": ["assault", "cautious"]}, {"type": "null"}]},
                    "withdraw_at": {"anyOf": [{"type": "number"}, {"type": "null"}]},
                    "allocation": {"anyOf": [{"type": "object",
                                              "properties": {s: {"type": "integer"} for s in ("small", "medium", "large")},
                                              "required": ["small", "medium", "large"], "additionalProperties": False},
                                             {"type": "null"}]},
                },
                "required": ["type", "units", "target", "item", "option", "quantity", "price",
                             "route", "priority", "stance", "withdraw_at", "allocation"],
                "additionalProperties": False,
            },
        },
        "annotation": {"type": "string"},
        "notes": {"type": "string"},
    },
    "required": ["orders", "annotation", "notes"],
    "additionalProperties": False,
}

# Maps compact schema slots (`target`, `item`, `option`) to canonical Godot order keys per order type.
SCHEMA_SLOT_MAP = {
    "build_unit": {"item": "product"},
    "build_work": {"item": "work", "target": "site"},
    "build_structure": {"item": "kind", "target": "site", "option": "rejoin"},
    "build_pipeline": {"target": "site"},
    "board": {"target": "carrier"},
    "upgrade_vehicle_factory": {"target": "factory"},
    "trade": {"option": "action", "target": "supplier", "item": "product"},
    "launch_uav": {"item": "role", "option": "size"},
    "allocate_uav": {"item": "role"},
    "fire_mission": {"item": "ammo"},
    "flank": {"item": "side"},
    "select_research": {"item": "project"},
}


# Canonical fields each type uses. Validate raw fields before cleaning: the Gemma pilot attached targets to hold,
# then claimed it had moved. Cleaned orders still omit unused slots so recordings contain only meaningful choices.
MOVE_FIELDS = {"units", "target", "route", "priority", "stance", "withdraw_at"}
FIELDS_BY_TYPE = {
    "scout_area": {"units", "target", "route", "withdraw_at"},
    "attack_objective": MOVE_FIELDS, "defend_position": MOVE_FIELDS,
    "withdraw": {"units", "target"}, "hold": {"units", "priority", "withdraw_at"},
    "build_unit": {"product"}, "build_work": {"units", "work", "site"},
    "trade": {"action", "supplier", "quantity", "price", "product"},
    "launch_uav": {"units", "role", "size", "target"},
    "return_to_base": {"units"}, "land": {"units"}, "unload": {"units"}, "board": {"units", "carrier"},
    "build_structure": {"units", "kind", "rejoin", "site"},
    "subsidize_birthrate": set(), "allocate_uav": {"role", "allocation"}, "upgrade_uav_factory": set(), "upgrade_vehicle_factory": {"factory"},
    "lay_guns": {"units"}, "recover_guns": {"units"},
    "fire_mission": {"units", "target", "ammo", "quantity"},
    "breach": {"units", "target"},
    "build_pipeline": {"units", "site"},
    "paradrop": {"units", "target"},
    "flank": {"units", "target", "side"},
    "select_research": {"project"}, "equip_unit": {"units", "item"}, "attach_sniper": {"units"},
    "suppress": {"units", "target"}, "resupply": {"units"}, "drone_drop": {"units", "item"},
}


def clean_order(order):
    """Translate compact schema slots to canonical Godot keys and drop unused fields."""
    otype = order.get("type")
    allowed = FIELDS_BY_TYPE.get(otype, set())
    slots = SCHEMA_SLOT_MAP.get(otype, {})
    kept = {"type": otype}
    dropped = 0
    for key, value in order.items():
        if key == "type" or value is None:
            continue
        canonical = slots.get(key, key)
        if canonical in allowed:
            if canonical not in kept:
                kept[canonical] = value
        else:
            dropped += 1
    return kept, dropped


def filter_orders(orders, available_actions):
    """Use identical current offers for every caller; never choose a replacement order."""
    kept, blocked, launched = [], [], set()
    offers = available_actions['orders']
    for index, order in enumerate(orders):
        kind = order.get('type')
        if kind not in TARGET_TYPES:
            kept.append(order)
            continue
        units = order.get('units')
        reason = ''
        if (not isinstance(units, list) or not units or
                any(not isinstance(u, str) for u in units) or len(set(units)) != len(units)):
            reason = 'Choose distinct unit IDs'
        elif kind == 'launch_uav' and len(units) != 1:
            reason = 'Launch needs exactly one operator'
        else:
            count = order.get('quantity', 1)
            if kind == 'fire_mission' and (isinstance(count, bool) or
                    not isinstance(count, (int, float)) or not 1 <= count <= 10 or count != int(count)):
                reason = 'Salvos must be a finite whole number'
            else:
                for unit in units:
                    matches = [a for a in offers if a['type'] == kind and
                               unit in a.get('units', []) and order.get('target') in a.get('targets', [])]
                    if kind == 'launch_uav':
                        matches = [a for a in matches if order.get('role') in a.get('roles', []) and
                                   order.get('size', 'small') in a.get('sizes', [])]
                    else:
                        matches = [a for a in matches if order.get('ammo') in a.get('ammunition', []) and
                                   a.get('salvos_min', 1) <= count <= a.get('salvos_max', 10)]
                    if not matches:
                        reason = 'No current offer matches this unit and parameters'
                        break
            if not reason and kind == 'launch_uav':
                key = (units[0], order.get('role'))
                if key in launched:
                    reason = 'Operator already launched this role earlier in this response'
                else:
                    launched.add(key)
        if reason:
            blocked.append(dict(index=index, proposed_order=order, reason=reason))
        else:
            kept.append(order)
    return kept, blocked


def validate_orders(orders, observation, actions):
    """Validate raw schema/canonical orders before normalization loses intent."""
    issues, warnings = [], []
    for index, order in enumerate(orders):
        kind = order.get('type')
        allowed, slots = FIELDS_BY_TYPE.get(kind, set()), SCHEMA_SLOT_MAP.get(kind, {})
        seen, unused = {}, []
        for field, value in order.items():
            if field == 'type' or value is None: continue
            canonical = slots.get(field, field)
            if canonical not in allowed:
                if kind == 'hold' and field == 'target':
                    reason = 'hold stops at the current position and does not move to target; use scout_area, attack_objective or defend_position to move'
                    issues.append(dict(index=index, field=field, code='unused_field', reason=reason, legal_values=[None]))
                else:
                    unused.append(field)
            elif canonical in seen and seen[canonical] != value:
                issues.append(dict(index=index, field=field, code='conflicting_alias',
                                   reason='Conflicting values for %s; supply one value using schema slots or canonical keys' % canonical))
            seen[canonical] = value
        if unused:
            warnings.append(dict(index=index, type=kind, code='unused_fields', fields=unused,
                                 reason='These fields are unused and omitted; set them to null or leave them out'))
    cleaned = [clean_order(order)[0] for order in orders]
    invalid = {issue['index'] for issue in issues}
    candidates = [i for i in range(len(orders)) if i not in invalid]
    _, filtered = filter_orders([cleaned[i] for i in candidates], actions)
    for item in filtered:
        issues.append(dict(index=candidates[item['index']],field='target',code='offer_mismatch',reason=item['reason']))
    report = _support.validate_batch(cleaned, observation, actions, issues)
    report['warnings'] = warnings
    return report



class ProviderError(Exception):
    pass


class CreditsExhausted(ProviderError):
    pass


class TransientError(ProviderError):
    """The connection dropped or timed out mid-request (2026-11-19 full run: OpenRouter reset connections while the
    reply was being read, and the uncaught ConnectionResetError killed the request handler, so the game got no reply).
    decide() asks once more; a second failure is reported as an ordinary error reply."""


class RateLimited(TransientError):
    """HTTP 429 from the upstream host: retried on the longer RATE_LIMIT_BACKOFF schedule."""


# ------------------------------------------------------------------ backends

class OpenRouter:
    name = "openrouter"

    def __init__(self, key):
        self.key = key
        self.model = OPENROUTER_MODEL
        self.limits = {}
        self.timeout = None  # Set per request by Commander._ask.

    def payload(self, system, user):
        # Anthropic models on OpenRouter require explicit cache_control on the static system prompt.
        system_content = ([{"type": "text", "text": system, "cache_control": {"type": "ephemeral"}}]
                          if self.model.startswith("anthropic/") else system)
        body = {
            "model": self.model,
            "max_tokens": self.limits.get("max_tokens", MAX_TOKENS),
            "messages": [{"role": "system", "content": system_content}, {"role": "user", "content": user}],
            "response_format": {"type": "json_schema",
                                "json_schema": {"name": "commander_orders", "strict": True, "schema": SCHEMA}},
            "usage": {"include": True},
        }
        # With require_parameters, a host that does not list a parameter refuses the request (the 2026-11-19 pilot:
        # every mistral-nemo call failed with 404 because DeepInfra does not support "reasoning"). Send reasoning
        # only when the pinned endpoint lists it, or when no endpoint list is known.
        supported = self.limits.get("supported_parameters")
        if supported is None or "reasoning" in supported:
            effort = self.limits.get("effort", EFFORT)
            body["reasoning"] = {"enabled": False} if effort == "off" else {"effort": effort}
        if self.limits.get("prices"):
            prices = self.limits["prices"]
            body["provider"] = {"require_parameters": True, "max_price": {
                "prompt": float(Decimal(prices["prompt"]) * 1000000),
                "completion": float(Decimal(prices["completion"]) * 1000000)}}
        if self.limits.get("provider"):
            # Restrict fallback to the explicitly selected hosts; never route to an unverified host.
            body.setdefault("provider", {"require_parameters": True})
            hosts = self.limits["provider"]
            hosts = hosts if isinstance(hosts, list) else [hosts]
            body["provider"].update({"order": hosts, "only": hosts, "allow_fallbacks": len(hosts) > 1})
        return json.dumps(body).encode("utf-8")

    def quote(self, system, user):
        size = len(self.payload(system, user))
        if size > self.limits.get("max_prompt_bytes", 120000):
            raise ProviderError("prompt too large: request exceeds prompt byte limit")
        prices = self.limits.get("prices")
        if not prices:
            raise ProviderError("Capped OpenRouter requests require verified pricing")
        # Bytes overestimate text tokens; include schema/envelope overhead and
        # a 2x completion allowance. Cache writes use the higher quoted rate.
        return ((size + 4096) * Decimal(prices["input_bound"]) +
                2 * self.limits.get("max_tokens", 4096) * Decimal(prices["completion"]) +
                Decimal(prices.get("request", "0"))) * Decimal("1.25")

    def ask(self, system, user):
        request = urllib.request.Request(
            "https://openrouter.ai/api/v1/chat/completions",
            data=self.payload(system, user),
            headers={"Authorization": "Bearer " + self.key, "Content-Type": "application/json",
                     "X-Title": "Commander helper"},
            method="POST")
        # One attempt: decide()/probe() own every retry, so their time limit covers all of them.
        try:
            # shortcut: the timeout is per socket read, so a reply that trickles in can outlast it.
            with urllib.request.urlopen(request, timeout=self.timeout or REQUEST_TIMEOUT) as response:
                data = json.loads(response.read().decode("utf-8"))
        except urllib.error.HTTPError as error:
            error_body = error.read().decode("utf-8", "replace")
            detail = error_body[:300]
            key_limit = False
            if error.code == 403:
                try:
                    metadata = json.loads(error_body).get("error", {}).get("metadata", {})
                    key_limit = metadata.get("limit_source") == "openrouter_key_limit"
                except (ValueError, AttributeError):
                    pass
            if error.code == 402 or key_limit:
                raise CreditsExhausted("OpenRouter credits used up: " + detail)
            if error.code == 429:
                # Upstream rate limits pass in seconds: decide()/probe() back off and ask again.
                raise RateLimited("OpenRouter HTTP 429: %s" % detail)
            kind = TransientError if error.code in (408, 500, 502, 503, 504) else ProviderError
            raise kind("OpenRouter HTTP %d: %s" % (error.code, detail))
        except urllib.error.URLError as error:
            raise TransientError("OpenRouter unreachable: %s" % error.reason)
        except (ConnectionError, TimeoutError, http.client.HTTPException, OSError, json.JSONDecodeError) as error:
            raise TransientError("OpenRouter connection dropped: %s: %s" % (type(error).__name__, error))
        if "error" in data:
            raise ProviderError("OpenRouter: %s" % data["error"])
        choice = data["choices"][0]
        text = choice["message"].get("content") or ""
        usage = data.get("usage") or {}
        if not isinstance(usage, dict) or not usage:
            # Retry through Commander so capped requests retain their uncertain-cost reservation.
            raise TransientError("OpenRouter response missing usage dict")
        return text, {"input_tokens": usage.get("prompt_tokens", 0), "output_tokens": usage.get("completion_tokens", 0),
                      "cost": usage.get("cost"), "finish": choice.get("finish_reason", ""),
                      "provider": data.get("provider", "")}


class Anthropic:
    name = "anthropic"

    def __init__(self):
        try:
            import anthropic
        except ImportError:
            raise ProviderError("The anthropic package is not installed: py -m pip install anthropic")
        self.sdk = anthropic
        self.client = anthropic.Anthropic()  # Reads ANTHROPIC_API_KEY from the environment.
        self.model = ANTHROPIC_MODEL
        self.timeout = None

    # Haiku 5.5 list prices per million tokens; cache reads are cheaper, so this is an upper bound.
    PRICE = {"input": 0.10, "output": 0.50}

    def ask(self, system, user):
        sdk = self.sdk
        try:
            client = self.client.with_options(timeout=self.timeout or REQUEST_TIMEOUT, max_retries=0)
            response = client.messages.create(
                model=self.model,
                max_tokens=MAX_TOKENS,
                cache_control={"type": "ephemeral"},
                system=system,
                messages=[{"role": "user", "content": user}],
                output_config={"effort": EFFORT, "format": {"type": "json_schema", "schema": SCHEMA}},
            )
        except sdk.AuthenticationError:
            raise ProviderError("Anthropic: invalid API key")
        except sdk.RateLimitError as error:
            raise RateLimited("Anthropic: rate limited (%s)" % error.message)
        except sdk.APIStatusError as error:
            kind = TransientError if error.status_code >= 500 else ProviderError
            raise kind("Anthropic HTTP %d: %s" % (error.status_code, error.message))
        except sdk.APIConnectionError:
            raise TransientError("Anthropic unreachable")
        if response.stop_reason == "refusal":
            raise ProviderError("Anthropic declined: %s" % (response.stop_details.category if response.stop_details else ""))
        if response.stop_reason == "max_tokens":
            raise ProviderError("Anthropic: reply cut off at max_tokens")
        text = next((block.text for block in response.content if block.type == "text"), "")
        usage = response.usage
        return text, {"input_tokens": usage.input_tokens, "output_tokens": usage.output_tokens, "cost": self.cost(usage),
                      "finish": response.stop_reason}

    @classmethod
    def cost(cls, usage):
        """input_tokens excludes the cached prompt, billed apart: cache writes at 1.25x input, cache reads at 0.1x."""
        written = getattr(usage, "cache_creation_input_tokens", None) or 0
        read = getattr(usage, "cache_read_input_tokens", None) or 0
        return ((usage.input_tokens + 1.25 * written + 0.1 * read) * cls.PRICE["input"]
                + usage.output_tokens * cls.PRICE["output"]) / 1e6


class Mock:
    delay = 0.0
    """No model: buys one infantry when it can, attacks with everything at home every
    sixth decision. For plumbing tests only."""
    name = "mock"
    model = "mock"

    def ask(self, system, user):
        if self.delay:
            time.sleep(self.delay)
        state = json.loads(user.split("OBSERVATION:\n", 1)[1].split("\n\nLEGAL ORDERS:", 1)[0])
        orders = []
        if "infantry" in state["economy"].get("can_build", {}):
            orders.append(_order("build_unit", product="infantry"))
        if state["decision"] % 6 == 5:
            fighters = [u["id"] for u in state["units"] if u["role"] == "combat"]
            if fighters:
                orders.append(_order("attack_objective", units=fighters, target="enemy_base"))
        seen = "results seen" if "RESULTS OF YOUR LAST ORDERS:" in user else "no results"
        return json.dumps({"orders": orders, "annotation": "mock, " + seen, "notes": "mock"}), \
            {"input_tokens": 0, "output_tokens": 0, "cost": 0.0, "finish": "mock"}


def _order(kind, **fields):
    order = {key: None for key in SCHEMA["properties"]["orders"]["items"]["required"]}
    order["type"] = kind
    reverse = {canonical: slot for slot, canonical in SCHEMA_SLOT_MAP.get(kind, {}).items()}
    for key, value in fields.items():
        order[reverse.get(key, key)] = value
    return order


# ------------------------------------------------------------------ prompt

def _xy(point):
    return [round(point[0]), round(point[1])] if isinstance(point, list) else point


def _round_sites(sites):
    out = []
    for site in sites:
        if isinstance(site, dict) and "position" in site:
            out.append({**site, "position": _xy(site["position"])})
        else:
            out.append(site)
    return out


STATIC_SPATIAL_KEYS = ("terrain_types", "hills")


def scenario_reference(observation):
    """Static economy, construction and terrain facts sent once in the cacheable system prompt."""
    obs = observation or {}
    economy = obs.get("own", {}).get("economy", {})
    ref = {}
    if economy:
        catalogue = economy.get("catalogue", [])
        build_times = {c["product"]: c["seconds"] for c in catalogue if "seconds" in c}
        materials = {c["product"]: c["materials"] for c in catalogue if c.get("materials")}
        if build_times:
            ref["build_times_s"] = build_times
        if materials:
            ref["materials_per_unit"] = materials
        structures = {}
        for s in sorted(economy.get("structures", []), key=lambda item: item.get("kind", "")):
            detail = {k: s[k] for k in ("seconds", "makes", "unlocks", "unlocks_products", "effect")
                      if k in s and s[k] not in ([], "")}
            if detail:
                structures[s["kind"]] = detail
        if structures:
            ref["structures"] = structures
    spatial = obs.get("spatial")
    if isinstance(spatial, dict):
        static = {k: spatial[k] for k in ("bounds", "cell_size", *STATIC_SPATIAL_KEYS) if k in spatial}
        if any(k in static for k in STATIC_SPATIAL_KEYS):
            ref["static_spatial"] = static
    return ref


def _xy_raw(value):
    """A direction vector as two floats; _xy rounds, which would flatten unit vectors."""
    if isinstance(value, str):
        value = value.strip("()").split(",")
    return value or [0.0, 0.0]


def compact(observation, context, actions=None, include_static_spatial=True):
    """Faction observation, trimmed for the model without adding tactical advice."""
    economy = observation["own"].get("economy", {})
    units = []
    for unit in observation["own"]["units"]:
        entry = {"id": unit["id"], "unit": unit["product"] or unit["kind"], "role": unit["role"],
                 "at": _xy(unit["position"]), "hp": round(100 * unit["hp"] / max(unit["max_hp"], 0.001)),
                 "position_status": _support.position_status(unit)}
        if unit.get("moving"):
            entry["moving"] = True
        if "breaching" in unit:
            entry["breaching"] = unit["breaching"]
        if unit.get("has_drone"):
            entry["drone_operator"] = True
            entry["airborne"] = unit.get("drones", {})
            entry["launch_errors"] = unit.get("uav_launch_errors", {})
        if unit.get("drone_role"):
            entry["uav_role"] = unit["drone_role"]
        if unit.get("order"):
            entry["order"] = unit["order"]
        if unit.get("destination") is not None:
            entry["destination"] = _xy(unit["destination"])
        if "fire_range" in unit:
            entry["fire_range_map_units"] = round(float(unit["fire_range"]),2)
        if "maximum_downhill_range" in unit:
            entry["maximum_downhill_range_map_units"] = round(float(unit["maximum_downhill_range"]),2)
        if unit.get("suppression", 0) >= 10:
            entry["suppressed"] = round(unit["suppression"])
        if unit.get("cover") and unit["cover"] != "Open":
            entry["cover"] = unit["cover"]
        if unit.get("personal_vision_degrees", 360) < 359:
            entry["vision_degrees"] = round(unit["personal_vision_degrees"])
            entry["facing"] = [round(float(v), 1) for v in _xy_raw(unit.get("personal_vision_direction"))]
        if unit.get("ground_height_m"):
            entry["height_m"] = round(unit["ground_height_m"])
        if unit.get("equipment"):
            entry["equipment"] = unit["equipment"]
        if unit.get("role") == "artillery":
            entry["gun_deployment"] = round(float(unit.get("gun_deployment", 0.0)), 3)
            entry["gun_action"] = unit.get("gun_action", "")
            entry["reload_s"] = round(float(unit.get("reload_s", 0)), 2)
            entry["fire_mission"] = unit.get("fire_mission", {})
            entry["fire_range_map_units"] = round(float(unit.get("fire_range", 0)), 2)
            entry["blast_radius_map_units"] = round(float(unit.get("blast_radius", 0)), 2)
        if unit.get("aircraft"):
            entry["aircraft"] = "helicopter" if unit.get("helicopter") else "jet"
            entry["landed"] = bool(unit.get("landed"))
            if unit.get("ammo"):
                entry["ammo"] = unit["ammo"]
        if unit.get("capacity"):
            entry["carrying"] = "%d/%d" % (round(unit.get("cargo_load", 0)), unit["capacity"])
        units.append(entry)
    out = {"time": round(observation["time"], 1), "side": observation.get("side", "red"), "decision": context.get("decision", 0), "home": _xy(observation["home"]),
           "units": units,
           "seen_now": observation["contacts"],
           "reports": [{"id": r["id"], "what": r["kind"], "type": r["type"], "at": _xy(r["position"]),
                        "seen_ago": round(r["age"]), "hp": round(100 * r["hp_fraction"])} for r in observation["reports"]],
           "objectives": [dict({"id": o["id"], "at": _xy(o["position"])},
                               **({"works": [_xy(p) for p in o["works"]]} if "works" in o else {}))
                          for o in observation["objectives"]]}
    facts = _support.spatial_facts(observation)
    if facts:
        out["spatial_facts"] = facts
    if observation.get("radar_fire"):
        out["radar_fire"] = [{"id": r["id"], "at": _xy(r["position"]), "expires_in": round(r["expires_in"])}
                             for r in observation["radar_fire"]]
    if observation.get("spatial"):
        spatial = observation["spatial"]
        if not include_static_spatial and isinstance(spatial, dict):
            spatial = {k: v for k, v in spatial.items() if k not in STATIC_SPATIAL_KEYS}
        if spatial:
            out["spatial"] = spatial
    for key in ("capture_points", "capture_income", "waypoints"):
        if key in observation:
            out[key] = observation[key]
    for key in ("outposts", "holds"):
        if key in observation:
            out[key] = [({**item, "position": _xy(item["position"])} if isinstance(item, dict) and "position" in item else item)
                        for item in observation[key]]
    if "breaches" in observation:
        breaches = observation["breaches"]
        can_breach = actions is None or any(o.get("type") == "breach" for o in actions.get("orders", []))
        if can_breach:
            out["breaches"] = [({**b, "position": _xy(b["position"])} if isinstance(b, dict) and "position" in b else b)
                               for b in breaches]
        elif breaches:
            counts = {}
            for b in breaches:
                obj = b.get("objective", "unknown") if isinstance(b, dict) else "unknown"
                counts[obj] = counts.get(obj, 0) + 1
            out["breaches_summary"] = counts
    if observation.get("expansions"):
        out["expansions"] = []
        for x in observation["expansions"]:
            entry = {"id": x["id"], "resource": x["resource"], "at": _xy(x["position"]), "yield_per_s": x["yield_per_second"],
                     "open": x["open"], "owner": x["owner"]}
            if not x["open"]:
                entry["opens_at"] = x["opens_at"]
            elif x["owner"] != "you" and x.get("owner_seen_ago", -1) >= 0:
                entry["owner_seen_ago"] = round(x["owner_seen_ago"])
            if "capture_progress" in x:
                entry["capture_progress_pct"] = round(100 * x["capture_progress"])
            out["expansions"].append(entry)
    if economy:
        raw_trade = economy.get("trade", {})
        trade = raw_trade if raw_trade.get("embassy") else ({"embassy": False} if raw_trade else {})
        out["economy"] = {
            "gold": round(economy["gold"]),
            "gold_per_second_from_mine": round(economy["baseline_per_second"], 2),
            **({"base_gold_per_second": round(economy["base_income_per_second"], 2)} if "base_income_per_second" in economy else {}),
            **({"mining": economy["mining"]} if "mining" in economy else {}),
            **({"outpost_income": economy["outpost_income"]} if "outpost_income" in economy else {}),
            "stockpiles": {k: v for k, v in economy.get("stockpiles", {}).items() if v},
            "buildings": [dict({"id": b["id"], "kind": b["kind"], "hp": round(100 * b["hp"] / max(b["max_hp"], 0.001)),
                                "queue": [{"product": q["product"], "remaining_s": round(q["remaining"], 2)} for q in b["queue"]]},
                               **({"under_construction_s": round(b["build_remaining"])} if b.get("build_remaining", 0) > 0 else {}))
                          for b in economy["buildings"]],
            "can_build": {c["product"]: round(c["cost"]) for c in economy["catalogue"] if c["error"] == ""},
            "cannot_build": {c["product"]: c["error"] for c in economy["catalogue"]
                             if c["error"] not in ("", "Stats pending")},
            "deposits": [{"id": d["id"], "at": _xy(d["position"]), "owner": d["owner"]} for d in economy["deposits"]],
            "trade": trade,
        }
        if "production_limits" in economy:
            limits = []
            for item in economy["production_limits"]:
                row = {"kind": item["kind"], "slots": item["slots"], "operational": item.get("operational", True)}
                nonzero = {k: v for k, v in (item.get("materials") or {}).items() if v}
                if nonzero:
                    row["materials"] = nonzero
                if item.get("local"):
                    row["local"] = True
                limits.append(row)
            out["economy"]["production_limits"] = limits
        research = economy.get("research")
        if research:
            out["economy"]["research"] = {"facility": bool(research.get("operational")), "active": research.get("active", ""),
                                          "completed": research.get("completed", []),
                                          "combat_score": round(research.get("combat_score", 0))}
        population = economy.get("population")
        if population:
            out["economy"]["population"] = {
                "total": population["total"],
                "working_age": population["working_age"],
                "staffed": population["staffed"],
                "available": population["available"],
                "subsidize_remaining_s": round(population.get("subsidize_remaining", 0.0)),
            }
        factories = economy.get("uav_factories", [])
        if factories:
            out["economy"]["uav_factories"] = [dict({"id": f["id"], "level": f["level"], "allocation_per_min": f["allocation"]},
                                                    **({"upgrading_s": round(f["upgrade_remaining"])} if f.get("upgrade_remaining", 0) > 0 else {}),
                                                    **({} if f.get("operational", True) else {"under_construction": True}))
                                               for f in factories]
        structures = economy.get("structures", [])
        if structures:
            out["economy"]["can_construct"] = {s["kind"]: round(s["cost"]) for s in structures if s["error"] == ""}
            cannot_construct = {s["kind"]: s["error"] for s in structures if s["error"] not in ("", "Already built")}
            if cannot_construct:
                out["economy"]["cannot_construct"] = cannot_construct
        hard_oil = economy.get("hard_oil")
        if isinstance(hard_oil, dict) and (hard_oil.get("capacity") or hard_oil.get("wells") or hard_oil.get("pipes")):
            oil_out = {
                "well_count": hard_oil.get("well_count", 0),
                "refinery_well_capacity": hard_oil.get("capacity", 0),
                "fuel_per_min": round(float(hard_oil.get("fuel_per_minute", 0.0)), 2),
            }
            if hard_oil.get("pipes"):
                oil_out["unconnected_wells"] = len(hard_oil["pipes"])
            out["economy"]["oil"] = oil_out
        out["sites"] = [{"id": s["id"], "state": s["state"], "work": s["work"], "occupant": s["occupant"],
                         "allowed": s["works"]} for s in observation["own"].get("sites", [])]
    return out


def legal_summary(actions):
    out = {}
    if "position_targets" in actions:
        out["position_targets"] = actions["position_targets"]
    for entry in actions["orders"]:
        kind = entry["type"]
        if kind not in ORDER_TYPES:  # Game-only orders (research); the model interface stays unchanged.
            continue
        if kind == "build_unit":
            out[kind] = {"products": {p["product"]: p["cost"]["gold"] for p in entry["products"]},
                         "constraints": entry.get("constraints", "One unit per order; shared queues have 5 slots. Count earlier purchases in this response.")}
            out[kind]["producer_by_product"] = {p["product"]: p["building"] for p in entry["products"] if "building" in p}
            out[kind]["personnel_by_product"] = {p["product"]: p["personnel"] for p in entry["products"] if "personnel" in p}
            out[kind]["materials_by_product"] = {p["product"]: p["materials"] for p in entry["products"] if p.get("materials")}
            if "queue_slots" in entry:
                out[kind]["queue_slots"] = entry["queue_slots"]
        elif kind == "build_work":
            out[kind] = {"engineers": entry["units"], "sites": entry["sites"]}
        elif kind == "trade":
            out[kind] = entry["actions"]
        elif kind == "launch_uav":
            out.setdefault(kind, []).append(dict(entry))
        elif kind == "build_structure":
            out[kind] = {"bulldozers": entry["units"], "structures": {s["kind"]: s["cost"]["gold"] for s in entry["structures"]}}
            sites = {s["kind"]: _round_sites(s["sites"]) for s in entry["structures"] if s.get("sites")}
            if sites:
                out[kind]["sites"] = sites
        elif kind == "build_pipeline":
            out[kind] = {
                "bulldozers": entry["units"],
                "sites": [{"id": s["id"], "well": s.get("well", ""), "refinery": s.get("refinery", ""),
                           "cost": round(float(s.get("cost", 0.0))), "position": _xy(s.get("position"))}
                          for s in entry.get("sites", [])],
            }
        elif kind == "board":
            out[kind] = {"units": entry["units"], "carriers": entry["carriers"]}
            if entry.get("constraints"):
                out[kind]["constraints"] = entry["constraints"]
        elif kind == "select_research":
            out[kind] = {p["id"]: {"name": p["name"], "points": p["cost"], "done": round(p["progress"]), "effect": p["effect"]}
                         for p in entry["projects"]}
        elif kind == "equip_unit":
            out[kind] = {o["unit"]: {e["item"]: e["price"] for e in o["items"]} for o in entry["offers"]}
        elif kind in ("suppress", "drone_drop"):
            out.setdefault(kind, []).append({key: value for key, value in entry.items() if key not in ("type", "cost")})
        elif kind in ("return_to_base", "land", "unload", "lay_guns", "recover_guns", "attach_sniper", "resupply"):
            out[kind] = {"units": entry["units"]}
        elif kind == "subsidize_birthrate":
            out[kind] = {"cost": entry["cost"]["gold"], "seconds": entry["seconds"], "effect": entry["constraints"]}
        elif kind == "fire_mission":
            out.setdefault(kind, []).append({key: value for key, value in entry.items() if key != "type"})
        elif kind == "flank":
            out[kind] = {"units": entry["units"], "targets": entry["targets"], "sides": entry["sides"]}
            if entry.get("constraints"):
                out[kind]["constraints"] = entry["constraints"]
        elif kind == "allocate_uav":
            out[kind] = {"roles": entry["roles"], "sizes": entry["sizes"], "capacity_per_min": entry["capacity_per_minute"],
                         "current": entry["current"]}
            if "sizes_by_role" in entry:
                out[kind]["sizes_by_role"] = entry["sizes_by_role"]
            if entry.get("constraints"):
                out[kind]["constraints"] = entry["constraints"]
        elif kind in ("upgrade_uav_factory", "upgrade_vehicle_factory"):
            out[kind] = {"cost": entry["cost"]["gold"], "seconds": entry["seconds"], "effect": entry["constraints"]}
            if kind == "upgrade_vehicle_factory":
                out[kind]["factory"] = entry["factory"]
                out[kind]["materials"] = entry.get("materials",{})
        else:
            out[kind] = {"units": entry["units"], "targets": entry["targets"]}
            if "constraints" in entry:
                out[kind]["constraints"] = entry["constraints"]
    # Deduplicate identical unit or target lists of length >= 3 across dict and list-valued offers.
    offer_dicts = []
    for val in out.values():
        if isinstance(val, dict):
            offer_dicts.append(val)
        elif isinstance(val, list):
            offer_dicts.extend(item for item in val if isinstance(item, dict))
    prefixes = {}
    for field, group_key, prefix in (("units", "unit_groups", "G"), ("targets", "target_groups", "T")):
        counts = {}
        for val in offer_dicts:
            if isinstance(val.get(field), list) and len(val[field]) >= 3:
                sig = tuple(val[field])
                counts[sig] = counts.get(sig, 0) + 1
        repeated = [sig for sig, count in counts.items() if count >= 2]
        if repeated:
            groups = {}
            sig_to_tag = {}
            for index, sig in enumerate(repeated, 1):
                tag = "%s%d" % (prefix, index)
                groups[tag] = list(sig)
                sig_to_tag[sig] = "@" + tag
            for val in offer_dicts:
                if isinstance(val.get(field), list):
                    tag = sig_to_tag.get(tuple(val[field]))
                    if tag:
                        val[field] = tag
            prefixes[group_key] = groups
    if prefixes:
        out = {**prefixes, **out}
    if "attack_objective" in out or "defend_position" in out:
        out["combat_parameters"] = {"route": ["north", "centre", "south", "woods"], "priority": ["nearest", "weakest", "armor", "infantry", "buildings", "artillery"],
                                    "stance": ["assault", "cautious"], "withdraw_at": "0-100 (percent health)"}
    out["unavailable"] = sorted({"%s: %s" % (u["type"], u["reason"]) for u in actions["unavailable"]
                                 if u["type"] != "build_unit"})
    return out


class Memory:
    def __init__(self):
        self.notes = ""
        self.history = []  # [{"time", "orders", "annotation", "results"}]
        self.blocked_orders = []
        self.field_warnings = []
        self.reference = None


def build_system(request, reference=None):
    """One rules/instructions template shared by every commander backend."""
    mission = request.get("mission") or "Achieve the supplied objectives while protecting your own force and base."
    rules = request.get("rules") or "Use the supplied objectives and legal actions; no additional scenario rules were supplied."
    personality = request.get("personality", "")
    ref = scenario_reference(request.get("observation")) if reference is None else reference
    ref_block = ("\n\n## Scenario reference\n\n" + json.dumps(ref, separators=(",", ":"), sort_keys=True)) if ref else ""
    return ("## Your mission\n\n" + mission + "\n\n## Match rules\n\n" + rules + "\n\n"
            + PRIMER + ref_block + ("\n\n## Your style\n\n" + personality if personality else ""))


def state_summary(observation):
    """Compact factual ground-truth rollup computed strictly from the current observation."""
    side = observation.get("side", "red")
    out = {}
    outposts = observation.get("outposts")
    if outposts:
        by_owner = {"own": [], "enemy": [], "neutral": []}
        capturing = {}
        for op in outposts:
            oid = op.get("id", "")
            owner = op.get("owner", "neutral")
            bucket = "own" if owner == side else ("neutral" if owner in ("neutral", "none", "") else "enemy")
            by_owner[bucket].append(oid)
            if op.get("own_capture_seconds", 0) > 0:
                capturing[oid] = round(op["own_capture_seconds"], 1)
        out["outposts"] = {k: v for k, v in by_owner.items() if v}
        if capturing:
            out["capturing_s"] = capturing

    economy = observation.get("own", {}).get("economy", {})
    units = observation.get("own", {}).get("units", [])
    if economy:
        base_g = float(economy.get("base_income_per_second", 0.0))
        mine_g = float(economy.get("baseline_per_second", 0.0))
        op_inc = economy.get("outpost_income") or {}
        op_g = float(op_inc.get("held", 0)) * float(op_inc.get("gold_per_second_each", 0.0))
        ec_sum = {
            "gold": round(economy.get("gold", 0)),
            "passive_gold_per_s": round(base_g + mine_g + op_g, 2),
        }
        miners = sum(1 for u in units if (u.get("product") or u.get("kind")) == "miner")
        if miners or "mining" in economy:
            ec_sum["miners"] = miners
        idle_builders = [u["id"] for u in units if (u.get("product") or u.get("kind")) == "bulldozer" and not u.get("order")]
        if idle_builders:
            ec_sum["idle_bulldozers"] = idle_builders
        queued = {}
        constructing = []
        for b in economy.get("buildings", []):
            if b.get("build_remaining", 0) > 0:
                constructing.append({"kind": b["kind"], "remaining_s": round(b["build_remaining"])})
            for q in b.get("queue", []):
                prod = q.get("product", "?")
                queued[prod] = queued.get(prod, 0) + 1
        if queued:
            ec_sum["queued_units"] = queued
        if constructing:
            ec_sum["under_construction"] = constructing
        free_deposits = {}
        for dep in economy.get("deposits", []):
            if dep.get("owner") in ("none", "neutral", "", None):
                did = dep.get("id", "")
                kind = "gold" if "gold" in did.lower() else ("iron" if "iron" in did.lower() else ("ree" if "ree" in did.lower() else "other"))
                free_deposits[kind] = free_deposits.get(kind, 0) + 1
        if free_deposits:
            ec_sum["free_deposits"] = free_deposits
        hard_oil = economy.get("hard_oil")
        if isinstance(hard_oil, dict) and hard_oil.get("pipes"):
            ec_sum["unconnected_oil_wells"] = len(hard_oil["pipes"])
        research = economy.get("research")
        if isinstance(research, dict) and (research.get("operational") or research.get("completed") or research.get("active")):
            r_sum = {"completed": len(research.get("completed") or []),
                     "combat_score": round(research.get("combat_score", 0))}
            if research.get("active"):
                r_sum["active"] = research["active"]
            elif research.get("operational"):
                r_sum["idle_facility"] = True
            ec_sum["research"] = r_sum
        out["economy"] = ec_sum

    if units:
        anchors = [("home", observation.get("home"))]
        for op in (outposts or []):
            if isinstance(op, dict) and op.get("position"):
                anchors.append((op.get("id", "op"), op["position"]))
        combat_by_loc = {}
        in_transit = 0
        idle_combat = 0
        for u in units:
            if u.get("role") not in ("combat", "artillery", "recon"):
                continue
            if not u.get("order") and not u.get("moving"):
                idle_combat += 1
            pos = u.get("position")
            nearest = None
            best_d2 = STAGING_RADIUS * STAGING_RADIUS
            if isinstance(pos, list) and len(pos) >= 2:
                for name, anchor in anchors:
                    if isinstance(anchor, list) and len(anchor) >= 2:
                        d2 = (pos[0] - anchor[0]) ** 2 + (pos[1] - anchor[1]) ** 2
                        if d2 <= best_d2:
                            best_d2 = d2
                            nearest = name
            if nearest:
                combat_by_loc[nearest] = combat_by_loc.get(nearest, 0) + 1
            elif u.get("moving"):
                in_transit += 1
            else:
                combat_by_loc["field"] = combat_by_loc.get("field", 0) + 1
        suppressed_units = sum(1 for u in units if u.get("suppression", 0) >= 10)
        needs_resupply = sum(1 for u in units if u.get("resupply"))
        out["forces"] = {
            "combat_by_area": combat_by_loc,
            "in_transit": in_transit,
            "idle_combat": idle_combat,
        }
        if suppressed_units:
            out["forces"]["suppressed"] = suppressed_units
        if needs_resupply:
            out["forces"]["needs_resupply"] = needs_resupply

    contacts = observation.get("contacts") or []
    reports = observation.get("reports") or []
    radar_fire = observation.get("radar_fire") or []
    recent_reports = sum(1 for r in reports if r.get("age", 9999) <= 60)
    if contacts or recent_reports or radar_fire:
        intel = {"seen_now": len(contacts), "reports_under_60s": recent_reports}
        if radar_fire:
            intel["radar_fire"] = len(radar_fire)
        out["intel"] = intel
    return out


def build_user(memory, observation, actions, context, results, playbook=False):
    lines = []
    if memory.blocked_orders:
        lines.append("HELPER BLOCKED PREVIOUS PROPOSALS (not sent to the game): " + json.dumps(memory.blocked_orders,separators=(",", ":")))
    if memory.field_warnings:
        lines.append("HELPER IGNORED FIELDS IN PREVIOUS PROPOSALS: " + json.dumps(memory.field_warnings,separators=(",", ":")))
    if memory.history:
        nonempty = [past for past in memory.history if past.get("orders")]
        waits_since = 0
        for past in reversed(memory.history):
            if past.get("orders"):
                break
            waits_since += 1
        if nonempty:
            lines.append("YOUR RECENT NON-EMPTY DECISIONS (oldest first):")
            for past in nonempty[-HISTORY_NONEMPTY:]:
                orders = ", ".join(_describe(o) for o in past["orders"])
                why = (past.get("annotation") or "")[:160]
                lines.append("- t=%ss: %s. Why: %s" % (past["time"], orders, why))
            if waits_since:
                lines.append("- (%d wait turn%s since last order)" % (waits_since, "" if waits_since == 1 else "s"))
            lines.append("")
        elif waits_since:
            lines.append("YOUR RECENT DECISIONS: %d wait turn%s (no orders issued yet)." % (waits_since, "" if waits_since == 1 else "s"))
            lines.append("")
    if results:
        lines.append("RESULTS OF YOUR LAST ORDERS: " + json.dumps(_support.feedback(results,actions),separators=(",", ":")))
    events = context.get("events", [])
    if events:
        lines.append("EVENTS SINCE LAST DECISION: " + json.dumps(events[:20], separators=(",", ":")))
    summary = state_summary(observation)
    if summary:
        lines.append("STATE SUMMARY: " + json.dumps(summary, separators=(",", ":")))
    regions = _support.position_regions(observation)
    if regions:
        lines.append("POSITION REGIONS (current own-unit snapshot): " + json.dumps(regions, separators=(",", ":")))
    if playbook:
        hint_block = format_playbook_hints(retrieve_playbook_hints(observation, actions, results, memory.history))
        if hint_block:
            lines.append(hint_block)
    lines.append("YOUR NOTES: " + (memory.notes or "(none yet)"))
    lines.append("")
    include_static = not bool(memory.reference and "static_spatial" in memory.reference)
    lines.append("OBSERVATION:\n" + json.dumps(compact(observation, context, actions, include_static_spatial=include_static), separators=(",", ":")))
    lines.append("\nLEGAL ORDERS:\n" + json.dumps(legal_summary(actions), separators=(",", ":")))
    lines.append("\nDecide your faction's orders now.")
    return "\n".join(lines)


def _describe(order):
    parts = [order.get("type", "?")]
    for key in ("units", "target", "ammo", "product", "work", "site", "action", "supplier", "quantity", "role", "size",
                "price", "carrier", "factory", "project", "item", "kind", "rejoin", "allocation", "route", "priority", "stance", "withdraw_at", "side"):
        if order.get(key) not in (None, [], ""):
            parts.append("%s=%s" % (key, order[key]))
    return " ".join(str(p) for p in parts)


# ------------------------------------------------------------------ server

class Commander:
    def __init__(self, limits=None):
        self.lock = threading.Lock()
        self.limits = limits or {}
        has_budget = self.limits.get("max_cost") is not None or self.limits.get("max_calls") is not None
        self.budget = RequestBudget(self.limits.get("max_cost"), self.limits.get("max_calls"), self.limits.get("ledger")) if has_budget else None
        self.backends = []
        mode = os.environ.get("COMMANDER_HELPER_BACKEND", "auto")
        if mode == "mock":
            self.backends = [Mock()]
        else:
            if mode in ("auto", "openrouter") and os.environ.get("OPENROUTER_API_KEY"):
                keys = [os.environ["OPENROUTER_API_KEY"], os.environ.get("OPENROUTER_API_KEY_BACKUP")]
                for key in dict.fromkeys(k for k in keys if k):
                    self.backends.append(OpenRouter(key))
                    self.backends[-1].limits = self.limits
            if mode in ("auto", "anthropic") and os.environ.get("ANTHROPIC_API_KEY"):
                self.backends.append("anthropic")  # Created on first use (needs the SDK).
        self.matches = {}
        self.spent = 0.0
        self.calls = 0

    def backend(self):
        if not self.backends:
            raise ProviderError("No key: set OPENROUTER_API_KEY or ANTHROPIC_API_KEY")
        if self.backends[0] == "anthropic":
            self.backends[0] = Anthropic()
        return self.backends[0]

    def info(self):
        try:
            backend = self.backend()
            return {"backend": backend.name, "model": backend.model, "version": VERSION, "effort": self.limits.get("effort", EFFORT),
                    "provider": self.limits.get("provider") or "",
                    "playbook": bool(self.limits.get("playbook")),
                    "order_filter_version": ORDER_FILTER_VERSION,
                    "spent": round(self.spent, 4), "calls": self.calls,
                    "budget": self.budget.describe() if self.budget else {}}
        except ProviderError as error:
            return {"backend": "", "model": "", "version": VERSION, "error": str(error)}

    def _ask(self, system, user, deadline=None):
        while True:
            backend = self.backend()
            backend.timeout = REQUEST_TIMEOUT if deadline is None else max(1.0, min(REQUEST_TIMEOUT, deadline - time.monotonic()))
            held = None
            if self.budget:
                try:
                    held = self.budget.reserve(backend.quote(system, user) if backend.name == "openrouter" else 0)
                except BudgetLimit as error:
                    raise ProviderError(str(error)) from error
            try:
                text, usage = backend.ask(system, user)
                if self.budget:
                    usage["cost"], usage["cost_is_upper_bound"] = self.budget.settle(held, usage.get("cost"))
                else:
                    usage["cost"] = float(usage.get("cost") or 0.0)
                return text, usage, backend
            except RateLimited:
                if self.budget:
                    self.budget.settle(held, 0)  # A 429 is refused before serving and is not billed.
                raise
            except CreditsExhausted as error:
                print("[helper] %s" % error, flush=True)
                self.backends.pop(0)
                if not self.backends:
                    raise ProviderError(str(error) + "; no configured fallback available")
                next_backend = self.backends[0]
                print("[helper] switching to %s (same cumulative budget)" % (
                    next_backend if isinstance(next_backend, str) else next_backend.name), flush=True)

    def probe(self):
        """One real, tiny request through the configured backend and budget: the model must answer in the order schema."""
        try:
            attempt = 0
            while True:  # Same bounded transient backoff as decide().
                try:
                    text, usage, backend = self._ask("Reply with JSON in the required schema: no orders.",
                                                     "Probe: send an empty orders list, annotation 'ok' and notes ''.")
                    break
                except TransientError as error:
                    schedule = RATE_LIMIT_BACKOFF if isinstance(error, RateLimited) else TRANSIENT_BACKOFF
                    if attempt < len(schedule):
                        wait = schedule[attempt]
                        attempt += 1
                        print("[helper] probe: %s; retrying in %.1fs" % (error, wait), flush=True)
                        if wait > 0:
                            time.sleep(wait)
                        continue
                    print("[helper] probe: %s; giving up" % error, flush=True)
                    raise
            with self.lock:
                self.spent += usage["cost"]
                self.calls += 1
            reply = json.loads(text)
            if not isinstance(reply.get("orders"), list):
                return {"ok": False, "error": "reply has no orders list: %s" % text[:200]}
            return {"ok": True, "model": backend.model, "cost": usage["cost"], "finish": usage.get("finish", "")}
        except (ProviderError, json.JSONDecodeError) as error:
            return {"ok": False, "error": str(error)[:300]}

    def decide(self, request):
        match_id = request.get("match_id", "match")
        memory = self.matches.setdefault(match_id, Memory())
        if memory.reference is None:
            memory.reference = scenario_reference(request.get("observation"))
        system = build_system(request, memory.reference)
        user = build_user(memory, request["observation"], request["actions"], request["context"],
                          request.get("results", []), playbook=bool(self.limits.get("playbook")))
        started = time.time()
        reply = None
        combined_usage = {"input_tokens": 0, "output_tokens": 0, "cost": 0.0}
        text = ""
        transient_retries = 0
        rate_retries = 0
        json_retries = 0
        ask_user = user
        deadline = time.monotonic() + 2 * REQUEST_TIMEOUT + DECIDE_MARGIN
        while True:
            try:
                text, usage, backend = self._ask(system, ask_user, deadline)
            except TransientError as error:
                limited = isinstance(error, RateLimited)
                schedule = RATE_LIMIT_BACKOFF if limited else TRANSIENT_BACKOFF
                tries = rate_retries if limited else transient_retries
                if tries < len(schedule) and time.monotonic() + schedule[tries] + MIN_ATTEMPT < deadline:
                    wait = schedule[tries]
                    if limited:
                        rate_retries += 1
                    else:
                        transient_retries += 1
                    print("[helper] %s; retrying in %.1fs (%d/%d)" % (
                        error, wait, tries + 1, len(schedule)), flush=True)
                    if wait > 0:
                        time.sleep(wait)
                    continue
                print("[helper] %s; giving up" % error, flush=True)
                raise
            for field in combined_usage:
                combined_usage[field] += usage.get(field, 0)
            with self.lock:
                self.spent += usage["cost"]
            try:
                reply = json.loads(text)
                break
            except json.JSONDecodeError:
                print("[helper] reply was not JSON (%s, %d chars); %s" % (
                    usage.get("finish", ""), len(text), "asking again" if json_retries < 2 else "giving up"), flush=True)
                if json_retries < 2 and time.monotonic() + MIN_ATTEMPT < deadline:
                    json_retries += 1
                    if usage.get("finish", "") == "length":
                        ask_user = user + "\n[RETRY: Previous reply hit the token limit before closing JSON. Keep reasoning brief and emit at most 4 orders.]"
                    continue
                break
        if reply is None:
            raise ProviderError("Model reply was not JSON: %s" % text[:200])
        cleaned = [clean_order(order) for order in reply.get("orders", [])]
        proposed = [order for order, _ in cleaned]
        validation = validate_orders(reply.get('orders', []), request["observation"], request["actions"])
        blocked = [dict(index=c['index'],proposed_order=reply['orders'][c['index']],
                        reason="; ".join(i['reason'] for i in validation['issues'] if i['index']==c['index']),
                        issues=[i for i in validation['issues'] if i['index']==c['index']])
                   for c in validation['checks'] if not c['valid']]
        invalid = {b['index'] for b in blocked}
        orders = [o for i,o in enumerate(proposed) if i not in invalid]
        memory.blocked_orders = blocked
        memory.field_warnings = validation['warnings']
        dropped_fields = sum(n for _, n in cleaned)
        memory.notes = reply.get("notes", "")[:1500]
        memory.history.append({"time": round(request["observation"]["time"]), "orders": orders,
                               "annotation": reply.get("annotation", "")})
        with self.lock:
            self.calls += 1
        usage.update(combined_usage)
        prompt = {"version": "commander-v2", "system": system, "user": user, "schema": SCHEMA}
        prompt["sha256"] = hashlib.sha256(json.dumps(prompt, sort_keys=True, separators=(",", ":")).encode()).hexdigest()
        usage["prompt"] = prompt
        seconds = time.time() - started
        print("[helper] %s t=%5.0f %d orders  %d in / %d out tokens  $%.4f (total $%.3f, %d calls)  %.1fs" % (
            match_id, request["observation"]["time"], len(orders), usage["input_tokens"], usage["output_tokens"],
            usage["cost"], self.spent, self.calls, seconds), flush=True)
        return {"orders": orders, "annotation": reply.get("annotation", ""), "notes": memory.notes, "dropped_fields": dropped_fields,
                "order_filter": {"version": ORDER_FILTER_VERSION, "proposed_orders": reply.get("orders", []), "blocked_orders": blocked},
                "batch_validation": validation,
                "backend": backend.name, "model": backend.model, "usage": usage, "seconds": round(seconds, 2),
                "budget": self.budget.describe() if self.budget else {}}


COMMANDER = Commander()


MAX_REQUEST_BYTES = 4 * 1024 * 1024


class Handler(BaseHTTPRequestHandler):
    # HTTP/1.1 keeps the connection open after a reply (Content-Length is always sent), so the game reads the whole
    # body before anything closes. Under HTTP/1.0 the helper closed the socket right after replying, and a game that
    # polled after the close saw no response (2026-11-19 pilot: 3 of 6 "helper gave no response" decisions had a reply
    # in the helper log).
    protocol_version = "HTTP/1.1"
    def _send(self, code, payload):
        body = json.dumps(payload).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _refused(self):
        """Only local programs may call. A browser marks its requests with Origin or Sec-Fetch-Site (any web page
        can reach 127.0.0.1 and would spend the key), and a rebound domain name shows up in Host."""
        host = self.headers.get("Host", "").rsplit(":", 1)[0]
        if "Origin" in self.headers or "Sec-Fetch-Site" in self.headers or host not in ("127.0.0.1", "localhost"):
            self.close_connection = True
            self._send(403, {"error": "refused: not a local program"})
            return True
        return False

    def do_GET(self):
        if self._refused():
            return
        if self.path == "/info":
            self._send(200, COMMANDER.info())
        elif self.path == "/probe":
            self._send(200, COMMANDER.probe())
        else:
            self._send(404, {"error": "unknown path"})

    def do_POST(self):
        try:
            length = int(self.headers.get("Content-Length", 0))
        except ValueError:
            length = -1
        if not 0 <= length <= MAX_REQUEST_BYTES:
            self.close_connection = True  # Body is not read, so the connection cannot be reused.
            self._send(400, {"error": "bad Content-Length"})
            return
        body = self.rfile.read(length)  # Read before refusing, so the caller receives the refusal.
        if self._refused():
            return
        try:
            request = json.loads(body.decode("utf-8"))
        except (json.JSONDecodeError, UnicodeDecodeError):
            self._send(400, {"error": "bad JSON"})
            return
        if self.path == "/validate":
            try:
                self._send(200,validate_orders(request['orders'],request['observation'],request['actions']))
            except (KeyError,TypeError,ValueError,AttributeError) as error:
                self._send(400,{'error':'Invalid validation request: '+str(error)})
        elif self.path == "/decide":
            try:
                self._send(200, COMMANDER.decide(request))
            except Exception as error:  # Any failure becomes an error reply: the game must never be left without one.
                message = str(error) if isinstance(error, ProviderError) else "%s: %s" % (type(error).__name__, error)
                print("[helper] error: %s" % message, flush=True)
                self._send(200, {"orders": [], "annotation": "", "error": message,
                                 "budget": COMMANDER.budget.describe() if COMMANDER.budget else {}})
        elif self.path == "/quit":
            self._send(200, {"ok": True})
            threading.Thread(target=self.server.shutdown, daemon=True).start()
        else:
            self._send(404, {"error": "unknown path"})

    def log_message(self, *args):
        pass


def main():
    # Model text can hold characters the Windows console code page cannot print; a print must never kill a reply
    # (2026-11-19 pilot: a UnicodeEncodeError while logging an error dropped the decision).
    for stream in (sys.stdout, sys.stderr):
        try:
            stream.reconfigure(errors="backslashreplace")
        except (AttributeError, ValueError):
            pass
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--backend", choices=["auto", "mock", "openrouter", "anthropic"], default="auto",
                        help="mock is free; explicit real backends disable cross-provider fallback")
    parser.add_argument("--model", help="model ID for an explicit openrouter or anthropic backend")
    parser.add_argument("--mock-delay", type=float, default=0.0,
                        help="mock-only response delay in seconds for live responsiveness checks")
    parser.add_argument("--mock-name", default="mock", help="display identity for a mock helper")
    parser.add_argument("--max-cost", type=float, help="local USD guard for this helper's lifetime")
    parser.add_argument("--max-calls", type=int, help="maximum outbound attempts, including failures/retries")
    parser.add_argument("--max-tokens", type=int, default=4096, help="capped run output token limit")
    parser.add_argument("--max-prompt-bytes", type=int, default=120000)
    parser.add_argument("--pricing-file", help="verified preflight JSON for a capped OpenRouter run")
    parser.add_argument("--ledger", help="persist reservations across helper restarts")
    parser.add_argument("--effort", choices=["off", "low", "medium", "high"], default=EFFORT)
    parser.add_argument("--provider", help="OpenRouter host, or comma-separated ordered allowlist for fallback")
    parser.add_argument("--request-timeout", type=float, default=180.0,
                        help="seconds to wait for one OpenRouter reply before treating the connection as dropped")
    parser.add_argument("--playbook", action="store_true",
                        help="retrieve situational tactical and rejection-repair hint cards into the user prompt")
    args = parser.parse_args()
    port = args.port
    global COMMANDER, OPENROUTER_MODEL, ANTHROPIC_MODEL, REQUEST_TIMEOUT
    if not 5 <= args.request_timeout <= 600:
        parser.error("--request-timeout must be 5-600 seconds")
    REQUEST_TIMEOUT = args.request_timeout
    if args.model and args.backend not in ("openrouter", "anthropic"):
        parser.error("--model requires --backend openrouter or --backend anthropic")
    if args.backend != "auto":
        os.environ["COMMANDER_HELPER_BACKEND"] = args.backend
    if args.model:
        if args.backend == "openrouter":
            OPENROUTER_MODEL = args.model
        else:
            ANTHROPIC_MODEL = args.model
    if args.backend == "mock":
        Mock.delay = max(0.0, args.mock_delay)
        Mock.model = args.mock_name
        os.environ["COMMANDER_HELPER_BACKEND"] = "mock"
    limits = {}
    if args.max_cost is not None or args.max_calls is not None:
        if args.backend not in ("mock", "openrouter"):
            parser.error("Capped runs require an explicit mock or openrouter backend")
        if not 1 <= args.max_tokens <= 16000 or not 1 <= args.max_prompt_bytes <= 120000:
            parser.error("Invalid prompt/output limit")
        limits = {"max_cost": args.max_cost, "max_calls": args.max_calls, "max_tokens": args.max_tokens,
                  "max_prompt_bytes": args.max_prompt_bytes, "ledger": args.ledger, "effort": args.effort,
                  "provider": args.provider.split(",") if args.provider and "," in args.provider else args.provider}
        if args.backend == "openrouter":
            if not args.pricing_file or not args.model:
                parser.error("Capped OpenRouter runs need --model and --pricing-file")
            models = json.loads(Path(args.pricing_file).read_text(encoding="utf-8"))["models"]
            pricing = next(item["pricing"] for item in models.values() if item["id"] == args.model)
            tiers = [pricing] + pricing.get("overrides", [])
            prompt = max(Decimal(t.get("prompt", pricing["prompt"])) for t in tiers)
            completion = max(Decimal(t.get("completion", pricing["completion"])) for t in tiers)
            input_bound = max([prompt] + [Decimal(t.get(k, "0")) for t in tiers for k in ("input_cache_write", "input_cache_write_1h")])
            if not all(p.is_finite() and p > 0 for p in (prompt, completion, input_bound)):
                parser.error("Invalid verified pricing")
            limits["prices"] = {"prompt": str(prompt), "completion": str(completion),
                                "input_bound": str(input_bound), "request": pricing.get("request", "0")}
            entry = next(item for item in models.values() if item["id"] == args.model)
            if entry.get("endpoint_parameters") is not None:
                limits["supported_parameters"] = list(entry["endpoint_parameters"])
    if args.playbook:
        limits["playbook"] = True
    COMMANDER = Commander(limits)
    info = COMMANDER.info()
    print("[helper] listening on 127.0.0.1:%d  backend=%s model=%s %s" % (
        port, info.get("backend"), info.get("model"), info.get("error", "")), flush=True)
    ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()


if __name__ == "__main__":
    sys.exit(main())
