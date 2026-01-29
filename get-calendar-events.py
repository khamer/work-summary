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

        # Parse date
        if "T" in start:
            event_date = start.split("T")[0]
            event_time = start.split("T")[1].split("-")[0].split("+")[0].rstrip("Z")[:5]
            event_time = format_time_12h_no_ampm(event_time)
        else:
            event_date = start
            event_time = "all-day"

        summary = event.get("summary", "(No title)")

        if event_date not in events_by_date:
            events_by_date[event_date] = []

        events_by_date[event_date].append({"time": event_time, "summary": summary})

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
