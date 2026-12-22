from __future__ import annotations

import re
from datetime import date as calendar_date
from datetime import datetime
from typing import Any, Literal, NotRequired, TypedDict

from mcp.server.fastmcp import FastMCP

from .client import PersonaleClient, PersonaleUnavailableError
from .config import load_settings

mcp = FastMCP("personale")

_DATE_RE = re.compile(r"^\d{4}-\d{2}-\d{2}$")
_client: PersonaleClient | None = None


def validate_date(date_str: str) -> None:
    if not _DATE_RE.match(date_str):
        raise ValueError(f"Expected date in YYYY-MM-DD format, got {date_str!r}.")

    try:
        datetime.strptime(date_str, "%Y-%m-%d")
    except ValueError as exc:
        raise ValueError(
            f"Invalid date {date_str!r}; expected a real calendar date in YYYY-MM-DD format."
        ) from exc


def _get_client() -> PersonaleClient:
    global _client
    if _client is None:
        _client = PersonaleClient(load_settings())
    return _client


def _offline_message(client: PersonaleClient) -> str:
    return (
        f"Personale backend is offline (expected at {client.settings.base_url}). "
        "Ask the user to run ./personale up"
    )


def _unwrap_response(value: Any, key: str) -> Any:
    if isinstance(value, dict):
        return value.get(key, value)
    return value


@mcp.tool()
async def current_activity() -> dict[str, Any] | str:
    """Get what the user is doing right now: category, app, state (focused/scattered/idle/away/break), focusMinutes, contextSwitchesLastHour, dailyTargetPct."""
    client = _get_client()
    try:
        return await client.get(
            "/api/activity/current",
            dayStartHour=client.settings.day_start_hour,
            targetHours=client.settings.target_hours,
        )
    except PersonaleUnavailableError:
        return _offline_message(client)


@mcp.tool()
async def day_summary(date: str | None = None) -> dict[str, Any] | str:
    """Get a full summary for a day: app usage, total tracked seconds, idle count, category breakdown, and session list. Pass date as YYYY-MM-DD or omit for today."""
    if date is not None:
        validate_date(date)

    client = _get_client()
    stats_path = "/api/stats/today" if date is None else "/api/stats/day"
    stats_params = {} if date is None else {"date": date}
    related_date = date or calendar_date.today().isoformat()

    try:
        stats = await client.get(stats_path, **stats_params)
        categories = await client.get("/api/stats/categories", date=related_date)
        sessions = await client.get("/api/stats/sessions", date=related_date)
    except PersonaleUnavailableError:
        return _offline_message(client)

    return {
        "apps": stats.get("apps", []),
        "totalTrackedSeconds": stats.get("totalTrackedSeconds", 0),
        "idleSessionCount": stats.get("idleSessionCount", 0),
        "categories": _unwrap_response(categories, "categories"),
        "sessions": _unwrap_response(sessions, "sessions"),
    }


@mcp.tool()
async def range_summary(from_date: str, to_date: str) -> dict[str, Any] | str:
    """Get aggregated stats over a date range. Both from_date and to_date must be YYYY-MM-DD."""
    validate_date(from_date)
    validate_date(to_date)

    client = _get_client()
    try:
        return await client.get(
            "/api/stats/range/summary",
            **{"from": from_date, "to": to_date},
        )
    except PersonaleUnavailableError:
        return _offline_message(client)


@mcp.tool()
async def insights(from_date: str, to_date: str) -> dict[str, Any] | str:
    """Get rich productivity analytics: heatmap, day-of-week patterns, top distractions, longest focus sessions, streaks, category mix vs prior period. Both dates must be YYYY-MM-DD."""
    validate_date(from_date)
    validate_date(to_date)

    client = _get_client()
    try:
        return await client.get(
            "/api/insights/overview",
            **{"from": from_date, "to": to_date},
        )
    except PersonaleUnavailableError:
        return _offline_message(client)


@mcp.tool()
async def interruptors(
    date: str | None = None,
    from_date: str | None = None,
    to_date: str | None = None,
) -> dict[str, Any] | str:
    """Get interruption events. Provide either date (YYYY-MM-DD) for a single day, or from_date+to_date for a range. Not both."""
    has_date = date is not None
    has_range_part = from_date is not None or to_date is not None

    if has_date and has_range_part:
        raise ValueError("Provide either date or from_date+to_date, not both.")
    if not has_date and not has_range_part:
        raise ValueError("Provide either date or from_date+to_date.")
    if has_range_part and (from_date is None or to_date is None):
        raise ValueError("Provide both from_date and to_date for a range.")

    client = _get_client()
    try:
        if date is not None:
            validate_date(date)
            return await client.get("/api/stats/interruptors", date=date)

        assert from_date is not None
        assert to_date is not None
        validate_date(from_date)
        validate_date(to_date)
        return await client.get(
            "/api/stats/interruptors/range",
            **{"from": from_date, "to": to_date},
        )
    except PersonaleUnavailableError:
        return _offline_message(client)


@mcp.tool()
async def domains(date: str) -> dict[str, Any] | str:
    """Get browser domain time breakdown for a given day (YYYY-MM-DD)."""
    validate_date(date)

    client = _get_client()
    try:
        return await client.get("/api/stats/domains", date=date)
    except PersonaleUnavailableError:
        return _offline_message(client)


class ClientRule(TypedDict):
    client: str
    keyword: str
    project: NotRequired[str | None]
    app: NotRequired[str | None]


@mcp.tool()
async def list_client_rules() -> list[dict[str, Any]] | str:
    """List the rules that assign tracked time to clients. Each rule has id, client, project, keyword and app."""
    client = _get_client()
    try:
        return await client.request("GET", "/api/clients/rules")
    except PersonaleUnavailableError:
        return _offline_message(client)


@mcp.tool()
async def save_client_rules(rules: list[ClientRule]) -> list[dict[str, Any]] | str:
    """Add or change client rules, up to 500 at once. Time counts for `client` when the window title, page title or address contains `keyword` as a whole word. Optional: `project`, and `app` (app name, app id or website domain) to limit the rule. An existing keyword is moved to the new client. Rules also apply to past time. Returns all rules."""
    client = _get_client()
    try:
        return await client.request("POST", "/api/clients/rules", json=rules)
    except PersonaleUnavailableError:
        return _offline_message(client)


@mcp.tool()
async def delete_client_rule(rule_id: int) -> str:
    """Delete one client rule by its id from list_client_rules."""
    client = _get_client()
    try:
        await client.request("DELETE", f"/api/clients/rules/{rule_id}")
    except PersonaleUnavailableError:
        return _offline_message(client)
    return f"Deleted rule {rule_id}."


@mcp.tool()
async def client_report(
    from_date: str, to_date: str, unmatched_limit: int = 20
) -> dict[str, Any] | str:
    """Get active time per client for a date range (YYYY-MM-DD, at most 366 days), plus the largest activities that match no client rule."""
    validate_date(from_date)
    validate_date(to_date)
    client = _get_client()
    try:
        return await client.get(
            "/api/clients/report",
            **{"from": from_date, "to": to_date, "unmatchedLimit": unmatched_limit},
        )
    except PersonaleUnavailableError:
        return _offline_message(client)


@mcp.tool()
async def set_title_recording(
    kind: Literal["app", "website"], name: str, enabled: bool
) -> str:
    """Turn the recording of window or page titles on or off for one app (its app id) or website (its domain). Time is still counted. Affects new activity only."""
    source, default_category = ("macos", "Other") if kind == "app" else ("browser", "Browsing")
    client = _get_client()
    try:
        rules = await client.request("GET", "/api/tracking-rules")
        existing = [r for r in rules if r["source"] == source and r["appName"].lower() == name.lower()]
        for rule in existing:
            await client.request("PUT", f"/api/tracking-rules/{rule['id']}", json={"trackTitles": enabled})
        if not existing and not enabled:
            settings = await client.request("GET", "/api/settings/categories")
            category = settings["mappings"].get(name, default_category)
            await client.request(
                "POST",
                "/api/tracking-rules",
                json={"source": source, "appName": name, "category": category, "trackTitles": False},
            )
    except PersonaleUnavailableError:
        return _offline_message(client)
    return f"Titles for {name} are {'recorded' if enabled else 'not recorded'} from now on."
