#!/usr/bin/env python3
"""Import WoW: Forever recipe minimum skill levels from the ForeverDB API into
Addon/Src/Professions/ProfessionRecipeSkills.lua.

Usage (from anywhere):
    python scripts/import_foreverdb_recipes.py                 # all recipe professions, skill >= 100
    python scripts/import_foreverdb_recipes.py --min-skill 100 # explicit threshold
    python scripts/import_foreverdb_recipes.py --inspect       # fetch 1 recipe and print its JSON keys

Needs:
- A ForeverDB API key in the FOREVERDB_API_KEY environment variable, or as a
  FOREVERDB_API_KEY=... line in the .env file in the repository root. Never commit or print the key.

Rate limiting:
- ForeverDB Standard plan allows 60 requests/minute (10,000/day). This script waits 1.1 seconds
  between requests and honours HTTP 429 Retry-After headers.
"""

import argparse
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

REPO_ROOT = Path(__file__).resolve().parent.parent
OUTPUT_FILE = REPO_ROOT / "Addon" / "Src" / "Professions" / "ProfessionRecipeSkills.lua"

API_BASE = "https://foreverdb.net/api/v1"
USER_AGENT = "OOOOguildcompanion-recipe-importer/1.0"
PAGE_LIMIT = 100
DEFAULT_MIN_SKILL = 100
# Free tier: 5,000 requests/day. 1.1 s between requests stays safely under limits;
# with limit=100, all 9 professions (~2,100 recipes) take only ~25-30 requests total.
REQUEST_DELAY_SECONDS = 1.1
DEFAULT_MAX_REQUESTS = 60
MAX_RETRIES = 4

# The 9 professions that have recipes (matches ProfessionScan.lua RECIPE_PROFESSIONS)
PROFESSION_SLUGS = [
    "alchemy",
    "blacksmithing",
    "enchanting",
    "engineering",
    "leatherworking",
    "tailoring",
    "mining",
    "cooking",
    "first-aid",
]


def read_api_key() -> str:
    key = os.environ.get("FOREVERDB_API_KEY", "").strip()
    env_file = REPO_ROOT / ".env"
    if not key and env_file.is_file():
        for line in env_file.read_text(encoding="utf-8").splitlines():
            name, _, value = line.partition("=")
            if name.strip() == "FOREVERDB_API_KEY":
                key = value.strip().strip("\"'")
                break
    if not key:
        sys.exit(
            "FOREVERDB_API_KEY is not set. Put FOREVERDB_API_KEY=<your key> in the environment "
            "or in the git-ignored .env file in the repository root."
        )
    return key


def api_get(path: str, params: Dict[str, Any], api_key: str, budget: List[int]) -> Dict[str, Any]:
    if budget[0] <= 0:
        sys.exit("Stopped: reached --max-requests safety limit.")
    budget[0] -= 1
    query = urllib.parse.urlencode(params)
    url = f"{API_BASE}{path}?{query}" if query else f"{API_BASE}{path}"
    req = urllib.request.Request(
        url,
        headers={
            "X-API-Key": api_key,
            "Accept": "application/json",
            "User-Agent": USER_AGENT,
        },
    )
    for attempt in range(1, MAX_RETRIES + 1):
        try:
            with urllib.request.urlopen(req, timeout=30) as resp:
                return json.loads(resp.read().decode("utf-8"))
        except urllib.error.HTTPError as exc:
            if exc.code == 429 and attempt < MAX_RETRIES:
                retry_after = exc.headers.get("Retry-After")
                wait = float(retry_after) if retry_after and retry_after.replace(".", "", 1).isdigit() else 5.0 * attempt
                print(f"Rate limited (429) on {path}; waiting {wait:.1f} s...", file=sys.stderr)
                time.sleep(wait)
                continue
            body = exc.read().decode("utf-8", errors="replace")[:300]
            sys.exit(f"ForeverDB API error {exc.code} for {path}: {body}")
        except urllib.error.URLError as exc:
            if attempt < MAX_RETRIES:
                wait = 2.0 * attempt
                print(f"Network error ({exc.reason}) on {path}; retrying in {wait:.1f} s...", file=sys.stderr)
                time.sleep(wait)
                continue
            sys.exit(f"Network error for {path}: {exc.reason}")
    sys.exit(f"Failed to fetch {path} after {MAX_RETRIES} attempts.")


def extract_recipes_and_total(payload: Dict[str, Any]) -> Tuple[List[Dict[str, Any]], Optional[int]]:
    data = payload.get("data")
    meta = payload.get("meta") if isinstance(payload.get("meta"), dict) else {}
    recipes: List[Dict[str, Any]] = []
    if isinstance(data, dict):
        for field in ("recipes", "items"):
            if isinstance(data.get(field), list):
                recipes = data[field]
                break
        total = data.get("recipeCount") or data.get("totalRecipes") or data.get("total")
    elif isinstance(data, list):
        recipes = data
        total = None
    else:
        total = None
    if total is None:
        total = meta.get("total")
    return recipes, int(total) if isinstance(total, int) else None


def extract_recipe_id(recipe: Dict[str, Any]) -> Optional[int]:
    for field in ("spellId", "spellID", "recipeId", "recipeID", "id"):
        value = recipe.get(field)
        if isinstance(value, int) and value > 0:
            return value
    return None


def extract_required_skill(recipe: Dict[str, Any]) -> Optional[int]:
    learned_from = recipe.get("learnedFrom")
    if isinstance(learned_from, dict):
        sources = learned_from.get("sources")
        if isinstance(sources, dict):
            learn_at = sources.get("learnAtSkill")
            if isinstance(learn_at, int) and learn_at > 0:
                return learn_at
    skill = recipe.get("skill")
    if isinstance(skill, dict):
        # ForeverDB documents skill.orange (and yellow/green/grey); orange is the learn/minimum skill
        for field in ("orange", "required", "min", "learn", "yellow"):
            value = skill.get(field)
            if isinstance(value, int) and value > 0:
                return value
    elif isinstance(skill, int) and skill > 0:
        return skill
    for field in ("requiredSkill", "minSkill", "learnedAt", "skillRequired", "orange"):
        value = recipe.get(field)
        if isinstance(value, int) and value > 0:
            return value
    return None


def fetch_profession_skills(
    slug: str, api_key: str, min_skill: int, delay: float, budget: List[int]
) -> Tuple[Dict[int, int], int, Optional[str]]:
    skills: Dict[int, int] = {}
    offset = 0
    seen = 0
    build: Optional[str] = None
    while True:
        payload = api_get(f"/professions/{slug}", {"limit": PAGE_LIMIT, "offset": offset}, api_key, budget)
        meta = payload.get("meta")
        if isinstance(meta, dict) and isinstance(meta.get("build"), str):
            build = meta["build"]
        recipes, total = extract_recipes_and_total(payload)
        if not recipes:
            break
        for recipe in recipes:
            if not isinstance(recipe, dict):
                continue
            seen += 1
            recipe_id = extract_recipe_id(recipe)
            req = extract_required_skill(recipe)
            if recipe_id is not None and req is not None and req >= min_skill:
                # Keep the lowest required skill if a recipe appears more than once
                if recipe_id not in skills or req < skills[recipe_id]:
                    skills[recipe_id] = req
        offset += len(recipes)
        if len(recipes) < PAGE_LIMIT:
            break
        if total is not None and offset >= total:
            break
        time.sleep(delay)
    return skills, seen, build


def write_lua(skills: Dict[int, int], min_skill: int, build: Optional[str]) -> None:
    lines: List[str] = [
        "local addonName, ns = ...",
        "",
        f"-- Minimum skill level required to learn or use a WoW: Forever recipe (skill >= {min_skill}).",
        "-- Generated by scripts/import_foreverdb_recipes.py from the ForeverDB API; do not edit by hand.",
    ]
    if build:
        lines.append(f"-- Source build: {build}")
    lines.extend([
        "",
        "---@type table<integer, integer> Recipe spell id -> minimum required skill level",
        "ns.professionRecipeSkills = {",
    ])
    row: List[str] = []
    row_len = 2
    for recipe_id in sorted(skills):
        entry = f"[{recipe_id}] = {skills[recipe_id]},"
        if row and row_len + 1 + len(entry) > 118:
            lines.append("  " + " ".join(row))
            row = [entry]
            row_len = 2 + len(entry)
        else:
            row.append(entry)
            row_len += (1 if len(row) > 1 else 0) + len(entry)
    if row:
        lines.append("  " + " ".join(row))
    lines.append("}")
    lines.append("")
    OUTPUT_FILE.write_text("\n".join(lines), encoding="utf-8", newline="\n")


def main() -> None:
    parser = argparse.ArgumentParser(description="Import WoW: Forever recipe skill requirements from ForeverDB.")
    parser.add_argument("--min-skill", type=int, default=DEFAULT_MIN_SKILL, help="Minimum skill level to store (default: 100)")
    parser.add_argument("--delay", type=float, default=REQUEST_DELAY_SECONDS, help="Seconds between API requests (default: 2.0)")
    parser.add_argument("--max-requests", type=int, default=DEFAULT_MAX_REQUESTS, help="Hard cap on total API requests (default: 60)")
    parser.add_argument("--inspect", action="store_true", help="Fetch 1 alchemy recipe and print its JSON structure")
    args = parser.parse_args()

    api_key = read_api_key()
    budget = [args.max_requests]
    if args.inspect:
        payload = api_get("/professions/alchemy", {"limit": 1, "offset": 0}, api_key, budget)
        recipes, total = extract_recipes_and_total(payload)
        print("meta:", json.dumps(payload.get("meta"), indent=2))
        print("total:", total)
        if recipes:
            print("sample recipe:", json.dumps(recipes[0], indent=2))
        else:
            print("data keys:", list(payload.get("data", {}).keys()) if isinstance(payload.get("data"), dict) else type(payload.get("data")))
        return

    all_skills: Dict[int, int] = {}
    total_seen = 0
    build: Optional[str] = None
    for index, slug in enumerate(PROFESSION_SLUGS):
        if index > 0:
            time.sleep(args.delay)
        prof_skills, seen, prof_build = fetch_profession_skills(slug, api_key, args.min_skill, args.delay, budget)
        build = build or prof_build
        total_seen += seen
        for recipe_id, req in prof_skills.items():
            if recipe_id not in all_skills or req < all_skills[recipe_id]:
                all_skills[recipe_id] = req
        print(f"{slug}: {seen} recipes scanned, {len(prof_skills)} with skill >= {args.min_skill}")

    used_requests = args.max_requests - budget[0]
    write_lua(all_skills, args.min_skill, build)
    print(f"Wrote {len(all_skills)} recipes (out of {total_seen} scanned) to {OUTPUT_FILE} using {used_requests} API requests")


if __name__ == "__main__":
    main()
