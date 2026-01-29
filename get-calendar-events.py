#!/usr/bin/env python3
"""
Fetch Google Calendar events for a given date range.
Requires: source venv/bin/activate && pip install -r requirements.txt
"""

import os
import sys
import json
from datetime import datetime, timedelta
from pathlib import Path

from google.auth.transport.requests import Request
from google.oauth2.credentials import Credentials
from google_auth_oauthlib.flow import InstalledAppFlow
from googleapiclient.discovery import build

# Scopes for read-only access to calendar
SCOPES = ["https://www.googleapis.com/auth/calendar.readonly"]


def format_time_12h_no_ampm(time_str):
    """Convert HH:MM (24h) to 12-hour without AM/PM."""
    try:
        parsed = datetime.strptime(time_str, "%H:%M")
    except ValueError:
        return time_str

    hour = parsed.hour % 12
    if hour == 0:
        hour = 12
    return f"{hour}:{parsed:%M}"


def parse_iso_datetime(value):
    """Parse ISO datetime with optional Z suffix."""
    if value.endswith("Z"):
        value = value.replace("Z", "+00:00")
    return datetime.fromisoformat(value)


def format_duration_minutes(minutes):
    """Format minutes as Hh Mm string."""
    if minutes is None:
        return "all-day"
    if minutes <= 0:
        return "0m"
    hours, mins = divmod(minutes, 60)
    if hours and mins:
        return f"{hours}h {mins}m"
    if hours:
        return f"{hours}h"
    return f"{mins}m"


def get_credentials():
    """Get or refresh Google Calendar API credentials."""
    script_dir = Path(__file__).parent
    token_path = script_dir / "token.json"
    creds_path = script_dir / "credentials.json"

    creds = None

    # Load existing token
    if token_path.exists():
        creds = Credentials.from_authorized_user_file(str(token_path), SCOPES)

    # Refresh or get new credentials
    if not creds or not creds.valid:
        if creds and creds.expired and creds.refresh_token:
            creds.refresh(Request())
        else:
            if not creds_path.exists():
                print("ERROR: credentials.json not found.", file=sys.stderr)
                print(
                    "Please download OAuth2 credentials from Google Cloud Console.",
                    file=sys.stderr,
                )
                print(f"Save them as: {creds_path}", file=sys.stderr)
                sys.exit(1)

            flow = InstalledAppFlow.from_client_secrets_file(str(creds_path), SCOPES)
            creds = flow.run_local_server(port=0)

        # Save credentials for next run
        token_path.write_text(creds.to_json())

    return creds


def get_events(start_date, end_date):
    """Fetch calendar events between start_date and end_date (YYYY-MM-DD format)."""
    creds = get_credentials()
    service = build("calendar", "v3", credentials=creds)

    # Convert dates to RFC3339 timestamp
    start_datetime = f"{start_date}T00:00:00Z"
    end_datetime = f"{end_date}T23:59:59Z"

    # Fetch events from primary calendar
    events_result = (
        service.events()
        .list(
            calendarId="primary",
            timeMin=start_datetime,
            timeMax=end_datetime,
            singleEvents=True,
            orderBy="startTime",
        )
        .execute()
    )

    events = events_result.get("items", [])

    # Group events by date
    events_by_date = {}

    for event in events:
        start = event["start"].get("dateTime", event["start"].get("date"))
        end = event["end"].get("dateTime", event["end"].get("date"))

        # Parse date
        if "T" in start:
            start_dt = parse_iso_datetime(start).astimezone()
            end_dt = parse_iso_datetime(end).astimezone()
            event_date = start_dt.date().isoformat()
            start_24 = start_dt.strftime("%H:%M")
            end_24 = end_dt.strftime("%H:%M")
            event_time = format_time_12h_no_ampm(start_24)
            duration_minutes = int((end_dt - start_dt).total_seconds() // 60)
        else:
            event_date = start
            event_time = "all-day"
            start_24 = None
            end_24 = None
            duration_minutes = None

        summary = event.get("summary", "(No title)")

        if event_date not in events_by_date:
            events_by_date[event_date] = []

        events_by_date[event_date].append(
            {
                "time": event_time,
                "start_24": start_24,
                "end_24": end_24,
                "duration_minutes": duration_minutes,
                "duration_display": format_duration_minutes(duration_minutes),
                "summary": summary,
            }
        )

    return events_by_date


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print("Usage: get-calendar-events.py START_DATE END_DATE", file=sys.stderr)
        print("Date format: YYYY-MM-DD", file=sys.stderr)
        sys.exit(1)

    start_date = sys.argv[1]
    end_date = sys.argv[2]

    try:
        events_by_date = get_events(start_date, end_date)
        print(json.dumps(events_by_date, indent=2))
    except Exception as e:
        print(f"ERROR: {e}", file=sys.stderr)
        sys.exit(1)
