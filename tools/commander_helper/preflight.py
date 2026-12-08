"""Read-only OpenRouter configuration check. Never calls a model."""
import json
import os
from pathlib import Path
import urllib.request

MODELS = {"red": "anthropic/claude-haiku-5.5", "blue": "openai/gpt-5.4-mini"}


def get(path, key=None):
    headers = {"Authorization": "Bearer " + key} if key else {}
    with urllib.request.urlopen(urllib.request.Request("https://openrouter.ai/api/v1/" + path, headers=headers), timeout=20) as response:
        return json.load(response)


def preflight(models=None):
    key = os.environ.get("OPENROUTER_API_KEY")
    if not key:
        raise RuntimeError("OPENROUTER_API_KEY is unavailable")
    account = get("key", key)["data"]
    backup = os.environ.get("OPENROUTER_API_KEY_BACKUP")
    backup_account = get("key", backup)["data"] if backup and backup != key else None
    catalogue = {m["id"]: m for m in get("models")["data"]}
    result = {"key_valid": True, "key_limit_remaining": account.get("limit_remaining"), "models": {}}
    if backup_account is not None:
        result["backup_key_valid"] = True
        result["backup_key_limit_remaining"] = backup_account.get("limit_remaining")
    selected = models or MODELS
    for side, model in selected.items():
        item = catalogue[model]
        if "structured_outputs" not in item.get("supported_parameters", []):
            raise RuntimeError(model + " does not advertise structured outputs")
        result["models"][side] = {"id": model, "pricing": item["pricing"],
            "context_length": item["context_length"], "supported_parameters": item["supported_parameters"]}
    return result


if __name__ == "__main__":
    result = preflight()
    output = Path(__file__).resolve().parents[2] / "outputs/model-duel-preflight.json"
    output.parent.mkdir(exist_ok=True)
    output.write_text(json.dumps(result, indent=2), encoding="utf-8")
    print(json.dumps(result, indent=2))
