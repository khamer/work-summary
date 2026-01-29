# Work Summary Script

Generates a weekly work summary report showing:
- Git commits and file changes by day across all repositories in `~/Code`
- Google Calendar events for each day

## Features

- **Dynamic date range**: Automatically shows Monday through today (or Monday-Friday if run on weekend)
- **Git activity**: Shows commits and files edited per project per day
- **Calendar integration**: Displays calendar events alongside your work activity

## Setup

### 1. Install Python Dependencies

Create a virtual environment and install dependencies:

```bash
python3 -m venv venv
source venv/bin/activate
pip install -r requirements.txt
```

Note: The virtual environment is required on systems with externally managed Python environments.

### 2. Set Up Google Calendar API

1. Go to [Google Cloud Console](https://console.cloud.google.com/)
2. Create a new project (or select existing)
3. Enable the Google Calendar API:
   - Go to "APIs & Services" > "Library"
   - Search for "Google Calendar API"
   - Click "Enable"
4. Create OAuth 2.0 credentials:
   - Go to "APIs & Services" > "Credentials"
   - Click "Create Credentials" > "OAuth client ID"
   - Choose "Desktop app" as application type
   - Download the credentials JSON file
5. Save the downloaded file as `credentials.json` in this directory

### 3. First Run Authorization

The first time you run the script, it will:
1. Open your browser for Google OAuth authorization
2. Ask you to sign in and grant calendar read access
3. Save the authorization token as `token.json` for future use

## Usage

```bash
./work-summary.sh
```

The script will:
- Calculate the current work week (Monday through today)
- Scan all git repositories in `~/Code` for commits
- Fetch calendar events for the date range
- Generate a formatted report

## Files

- `work-summary.sh` - Main shell script
- `get-calendar-events.py` - Python helper to fetch Google Calendar events
- `credentials.json` - Google OAuth credentials (you must create this)
- `token.json` - Saved OAuth token (auto-generated on first run)
- `requirements.txt` - Python dependencies

## Optional: Skip Calendar Integration

The script will work without calendar integration. If you don't set up Google Calendar API:
- The script will show a note about unavailable calendar events
- All git activity will still be reported normally

## Notes

- `token.json` and `credentials.json` should be kept private and added to `.gitignore`
- The script requires `jq` for JSON parsing (typically pre-installed on most Linux distributions)
