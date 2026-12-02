"""Publish the public UF dining directory and dated menu snapshots."""

import argparse
from concurrent.futures import ThreadPoolExecutor
from datetime import date, datetime, timedelta, timezone
import json
import math
from pathlib import Path
import re
import time
from urllib.error import HTTPError, URLError
from urllib.parse import quote, urlencode
from urllib.request import Request, urlopen
from zoneinfo import ZoneInfo


BASE_URL = "https://apiv4.dineoncampus.com"
DATED_MENU_URL = "https://api.dineoncampus.com"
BROWARD_ID = "62b9907ab63f1e08defdd0bb"
SITE_ID = "62312845a9f13a1011b4dd3a"
SITE_TZ = ZoneInfo("America/New_York")
USER_AGENT = "UF-Dining-Tracker/1.0 (+https://github.com/alejandrorosales07/uf-dining-tracker)"
FOOD_TRUCKS = {
    "6ad785fa9ff1fd40b5e3b3df": "Honey Nitro – Cold Brew Coffee",
    "6ad8b7ccf409aac38ad2e26f": "B’z Gelati",
    "6ada14e1473230b0c4d32296": "Le Petite Beignet",
}
NUTRIENT_FIELDS = {
    "calories": "calories",
    "protein": "protein",
    "total carbohydrates": "carbs",
    "total carbohydrate": "carbs",
    "carbohydrates": "carbs",
    "total fat": "fat",
    "dietary fiber": "fiber",
    "fiber": "fiber",
    "sugar": "sugar",
    "total sugars": "sugar",
    "sodium": "sodium",
    "cholesterol": "cholesterol",
}
AMOUNT_PATTERN = r"(?:(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?|\.\d+)"


def get_json(path, *, base_url=BASE_URL, **params):
    url = base_url + path
    if params:
        url += "?" + urlencode(params)
    request = Request(url, headers={"Accept": "application/json", "User-Agent": USER_AGENT})
    for attempt in range(2):
        try:
            with urlopen(request, timeout=20) as response:
                data = json.load(response)
            if not isinstance(data, dict):
                raise ValueError("Expected a JSON object")
            return data
        except HTTPError as error:
            if attempt or error.code not in (429, 500, 502, 503, 504):
                raise
            retry_after = error.headers.get("Retry-After")
            if retry_after and (not retry_after.isdigit() or int(retry_after) > 30):
                raise
            time.sleep(max(3, int(retry_after or "0")))
        except (URLError, TimeoutError):
            if attempt:
                raise
            time.sleep(3)


def clean_text(value):
    return " ".join(value.split()) if isinstance(value, str) else ""


def get_locations():
    data = get_json(f"/sites/{SITE_ID}/locations-public", for_map="true", locale="en")
    locations = {}
    for building in data.get("buildings", []) + [{"locations": data.get("standaloneLocations", [])}]:
        for location in building.get("locations", []):
            slug = clean_text(location.get("slug"))
            name = clean_text(location.get("name"))
            location_id = clean_text(location.get("id"))
            if not (location_id and slug and name):
                continue
            locations[location_id] = {
                "id": location_id,
                "name": name,
                "building": clean_text(building.get("buildingName")),
                "sourceUrl": "https://dineoncampus.com/uf/locations/" + quote(slug, safe=""),
            }
    if not locations:
        raise ValueError("The venue directory contained no locations")
    # The map can omit trucks that still have a published menu and a separate stop schedule.
    for location_id, name in FOOD_TRUCKS.items():
        locations.setdefault(location_id, {
            "id": location_id,
            "name": name,
            "building": "Campus Food Trucks",
            "sourceUrl": "https://dineoncampus.com/uf/hours-of-operation",
            "kind": "foodTruck",
        })
    return sorted(locations.values(), key=lambda venue: (venue["building"].casefold(), venue["name"].casefold()))


def positive_number(value):
    if isinstance(value, str):
        value = value.strip().removeprefix("`")
        if re.fullmatch(AMOUNT_PATTERN, value):
            value = value.replace(",", "")
    try:
        result = float(value)
    except (TypeError, ValueError):
        return None
    if isinstance(value, bool) or not math.isfinite(result) or result < 0:
        return None
    return int(result) if result.is_integer() else result


def normalize_item(item, station):
    name = clean_text(item.get("name"))
    if not name:
        return None
    nutrients = {field: None for field in NUTRIENT_FIELDS.values()}
    qualifiers = {}
    calorie_label = ""
    for nutrient in item.get("nutrients") or []:
        label = re.sub(r"\s*\([^)]*\)\s*$", "", clean_text(nutrient.get("name"))).lower()
        field = NUTRIENT_FIELDS.get(label)
        if not field:
            continue
        value = nutrient.get("value")
        raw = clean_text(value)
        if field == "calories":
            calorie_label = raw
        interval = re.fullmatch(rf"({AMOUNT_PATTERN})\s*[–-]\s*({AMOUNT_PATTERN})", raw)
        if interval:
            minimum, maximum = map(positive_number, interval.groups())
            if minimum is not None and maximum is not None and minimum <= maximum:
                qualifiers[field] = f"{minimum}–{maximum}"
            continue
        number = positive_number(value)
        bound = re.fullmatch(rf"(?:<\s*|less than\s+)({AMOUNT_PATTERN})(?:\s*[a-z]+)?\+?", raw, re.I)
        lower = re.fullmatch(rf"({AMOUNT_PATTERN})\+", raw)
        if bound or lower:
            number = positive_number((bound or lower).group(1))
            if number is not None:
                qualifiers[field] = f"<{number}" if bound else f"{number}+"
        elif number is None and raw.upper() not in {"-", "–", "—", "N/A"}:
            number = positive_number(nutrient.get("valueNumeric", nutrient.get("value_numeric")))
        if number is not None:
            nutrients[field] = number
    if nutrients["calories"] is None and not calorie_label:
        # A zero summary is also used on items whose calorie label was never filled in.
        calories = positive_number(item.get("calories"))
        if calories:
            nutrients["calories"] = calories

    normalized = {"name": name, "station": station, "portion": clean_text(item.get("portion")), **nutrients}
    if qualifiers:
        normalized["qualifiers"] = qualifiers
    return normalized


def read_period(period):
    categories = period.get("categories")
    if not isinstance(categories, list):
        raise ValueError("Meal period has no categories array")
    items = []
    for category in categories:
        station = clean_text(category.get("name"))
        for item in category.get("items") or []:
            normalized = normalize_item(item, station)
            if normalized is not None:
                items.append(normalized)
    return items


def hours_for_date(rules, day):
    weekday = (day.weekday() + 1) % 7
    regular = []
    special = []
    for rule in rules:
        if rule.get("type") not in {"location", "closed", "special_hours"}:
            continue
        if rule.get("days") and weekday not in rule["days"]:
            continue
        try:
            start = datetime.fromisoformat(rule["start"]).astimezone(SITE_TZ).date()
            end = datetime.fromisoformat(rule["end"]).astimezone(SITE_TZ).date()
        except (KeyError, ValueError, TypeError):
            continue
        if not start <= day <= end:
            continue
        if rule["type"] == "closed":
            return {"closed": True}
        if rule.get("alwaysOpen"):
            span = "Open 24 hours"
        else:
            start_hour, end_hour = rule.get("startHour"), rule.get("endHour")
            if not isinstance(start_hour, int) or not isinstance(end_hour, int):
                continue
            span = f"{start_hour:02d}:{rule.get('startMinutes') or 0:02d}–{end_hour:02d}:{rule.get('endMinutes') or 0:02d}"
        (special if rule["type"] == "special_hours" else regular).append(span)
    return {"hours": list(dict.fromkeys(special or regular))} if special or regular else {}


def require_menu_date(data, requested):
    if data.get("date") != requested:
        raise ValueError(f"Expected menu for {requested}, got {data.get('date')!r}")


def get_dated_menu(location_id, day, period_id=None):
    """Read the public location feed with the original menu and recipe assignments."""
    path = f"/v1/location/{quote(location_id, safe='')}/periods"
    if period_id is not None:
        path += "/" + quote(period_id, safe="")
    for _ in range(2):
        data = get_json(path, base_url=DATED_MENU_URL, platform=0, date=day)
        if data.get("status") != "success":
            raise ValueError("The dated menu feed did not report success")
        menu = data.get("menu")
        if period_id is None and data.get("closed") is True and menu is None:
            return {"date": day, "closed": True}
        if not isinstance(menu, dict):
            raise ValueError("The dated menu feed did not include a dated menu")
        require_menu_date(menu, day)
        period = menu.get("periods")
        if period is not None and not isinstance(period, dict):
            raise ValueError("The dated menu feed returned an invalid meal")
        selected = {"date": day, "period": period}
        if period_id is None:
            return {"date": day, "periods": data.get("periods"), "menu": selected, "closed": data.get("closed")}
        if period and str(period.get("id")) == period_id:
            return selected
    raise ValueError("Response has the wrong meal period")


def broward_repeated_items(items):
    """Catch the short list that the newer feed repeated across many Broward stations."""
    if len(items) < 24:
        return False
    names = {clean_text(item.get("name")).casefold() for item in items}
    stations = {clean_text(item.get("station")).casefold() for item in items if item.get("station")}
    return len(names) <= 5 and len(stations) >= 4


def fetch_menu(location, day, previous, hours, checked_at):
    day_string = day.isoformat()
    if hours.get("closed"):
        return {"status": "closed", "checkedAt": checked_at, "periods": []}, []
    broward = location["id"] == BROWARD_ID
    if broward:
        previous = {**previous, "periods": [
            period for period in previous.get("periods", []) if not broward_repeated_items(period.get("items", []))
        ]}
    try:
        data = get_dated_menu(location["id"], day_string)
        if data.get("closed") is True:
            return {"status": "closed", "checkedAt": checked_at, "periods": []}, []
        period_list = data.get("periods")
        if not isinstance(period_list, list):
            raise ValueError("Response has no meal period list")
    except (OSError, ValueError) as error:
        return {**previous, **hours, "status": "stale" if previous.get("periods") else "unavailable"}, [str(error)]

    old_periods = {period["id"]: period for period in previous.get("periods", [])}
    old_broward_periods = {clean_text(period.get("name")).casefold(): period for period in old_periods.values()} if broward else {}
    default_menu = data.get("menu") or {}
    periods, errors = [], []
    for entry in period_list:
        period_id = str(entry.get("id") or "")
        if not period_id:
            continue
        period_name = clean_text(entry.get("name"))
        try:
            period = default_menu.get("period") or {}
            if default_menu.get("date") != day_string or str(period.get("id")) != period_id:
                period = get_dated_menu(location["id"], day_string, period_id)["period"]
            items = read_period(period)
            if broward and broward_repeated_items(items):
                raise ValueError("Broward's feed repeated the same short menu across stations")
            periods.append({"id": period_id, "name": period_name, "items": items})
        except (OSError, ValueError) as error:
            old = old_periods.get(period_id) or old_broward_periods.get(period_name.casefold())
            if old:
                periods.append({**old, "id": period_id, "stale": True})
            else:
                periods.append({"id": period_id, "name": period_name, "items": [], "unavailable": True})
            errors.append(f"{entry.get('name')}: {error}")

    status = "partial" if errors else ("ready" if any(period["items"] for period in periods) else "unpublished")
    if status == "unpublished" and any(period.get("items") for period in previous.get("periods", [])):
        return {**previous, **hours, "status": "stale"}, ["Menu feed became empty"]
    return {**hours, "status": status, "checkedAt": checked_at, "periods": periods}, errors


def read_snapshot(path, day):
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        if data.get("date") == day.isoformat() and isinstance(data.get("venues"), dict):
            return data["venues"]
    except (OSError, ValueError):
        pass
    return {}


def write_json(path, payload):
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(".tmp")
    temporary.write_text(json.dumps(payload, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
    temporary.replace(path)


def synchronize(output, start_date, num_days, selected_locations):
    locations = get_locations()
    selected = [venue for venue in locations if not selected_locations or venue["id"] in selected_locations]
    if not selected or selected_locations.difference(venue["id"] for venue in selected):
        raise ValueError("Unknown location ID")
    try:
        location_hours = {
            location["id"]: location.get("hours", [])
            for location in get_json(f"/sites/{SITE_ID}/hours")["locations"]
        }
    except (OSError, ValueError, KeyError) as error:
        print(f"Campus hours unavailable: {error}", flush=True)
        location_hours = {}

    checked_at = datetime.now(timezone.utc).isoformat(timespec="seconds")
    results = []
    successes = 0
    with ThreadPoolExecutor(max_workers=4) as pool:
        for offset in range(num_days):
            day = start_date + timedelta(days=offset)
            path = output / "menus" / f"{day.isoformat()}.json"
            previous = read_snapshot(path, day)
            menus = {venue["id"]: previous[venue["id"]] for venue in locations if venue["id"] in previous}
            tasks = {
                venue["id"]: pool.submit(fetch_menu, venue, day, previous.get(venue["id"], {}),
                                        hours_for_date(location_hours.get(venue["id"], []), day), checked_at)
                for venue in selected
            }
            errors = 0
            for venue in selected:
                menu, problems = tasks[venue["id"]].result()
                menus[venue["id"]] = menu
                successes += menu["status"] in {"ready", "closed", "unpublished"} or (
                    menu["status"] == "partial" and any(p["items"] and not p.get("stale") for p in menu["periods"])
                )
                if problems:
                    errors += 1
                    print(f"{day} · {venue['name']}: {'; '.join(problems)}", flush=True)
            ready = sum(menu["status"] in {"ready", "partial"} for menu in menus.values())
            closed = sum(menu["status"] == "closed" for menu in menus.values())
            print(f"{day}: {ready} posted menus, {closed} closed venues, {errors} refresh errors", flush=True)
            results.append((path, {"date": day.isoformat(), "venues": menus}))

    if not successes:
        raise RuntimeError("No menu updates were verified")
    write_json(output / "locations.json", {"locations": locations})
    for path, snapshot in results:
        write_json(path, snapshot)
    if not selected_locations:
        cutoff = (start_date - timedelta(days=7)).isoformat()
        for path in (output / "menus").glob("*.json"):
            if re.fullmatch(r"\d{4}-\d{2}-\d{2}", path.stem) and path.stem < cutoff:
                path.unlink()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=Path("data"))
    parser.add_argument("--start-date", type=date.fromisoformat, default=datetime.now(SITE_TZ).date())
    parser.add_argument("--days", type=int, choices=range(1, 4), default=2)
    parser.add_argument("--venue", action="append", default=[], help="Fetch only this location ID. Repeat to test several venues.")
    args = parser.parse_args()
    synchronize(args.output, args.start_date, args.days, set(args.venue))


if __name__ == "__main__":
    main()
