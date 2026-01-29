#!/bin/zsh

# Get script directory
SCRIPT_DIR="${0:a:h}"

# Calculate date range: most recent Monday through today (excluding weekends)
today=$(date +%Y-%m-%d)
day_of_week=$(date +%u)  # 1=Monday, 7=Sunday

# Calculate days since last Monday
if [ "$day_of_week" -eq 1 ]; then
    days_since_monday=0
elif [ "$day_of_week" -eq 6 ] || [ "$day_of_week" -eq 7 ]; then
    # If today is Saturday or Sunday, go back to previous Friday
    days_back=$((day_of_week - 5))
    today=$(date -d "$today -$days_back days" +%Y-%m-%d)
    days_since_monday=$((5 - 1))  # Monday to Friday
else
    days_since_monday=$((day_of_week - 1))
fi

monday=$(date -d "$today -$days_since_monday days" +%Y-%m-%d)

if [[ -t 1 ]]; then
    COLOR_RESET=$'\033[0m'
    COLOR_HEADER=$'\033[1;34m'
    COLOR_TITLE=$'\033[1;36m'
    COLOR_LABEL=$'\033[1;33m'
    COLOR_DIM=$'\033[0;90m'
    COLOR_SUCCESS=$'\033[0;32m'
    COLOR_WARN=$'\033[0;33m'
else
    COLOR_RESET=""
    COLOR_HEADER=""
    COLOR_TITLE=""
    COLOR_LABEL=""
    COLOR_DIM=""
    COLOR_SUCCESS=""
    COLOR_WARN=""
fi

echo "${COLOR_HEADER}===================================================================${COLOR_RESET}"
echo "${COLOR_TITLE}Work Summary: $monday through $today${COLOR_RESET}"
echo "${COLOR_HEADER}===================================================================${COLOR_RESET}"
echo

# Fetch calendar events if Python script is available
calendar_data=""
if [ -f "$SCRIPT_DIR/get-calendar-events.py" ] && [ -d "$SCRIPT_DIR/venv" ]; then
    calendar_data=$("$SCRIPT_DIR/venv/bin/python3" "$SCRIPT_DIR/get-calendar-events.py" "$monday" "$today" 2>/dev/null)
    if [ $? -ne 0 ]; then
        echo "${COLOR_WARN}Note: Could not fetch calendar events. Run setup instructions if needed.${COLOR_RESET}"
        echo
    fi
fi

# Get list of all repos with activity
code_dir="${HOME}/Code"
active_repos=()

for dir in "$code_dir"/*/; do
    if [ -d "$dir/.git" ]; then
        project=$(basename "$dir")
        commits=$(git --no-pager -C "$dir" log --since="$monday 00:00:00" --until="$today 23:59:59" --oneline --all 2>/dev/null | wc -l)
        if [ "$commits" -gt 0 ]; then
            active_repos+=("$project")
        fi
    fi
done

# Generate report for each weekday
current_date="$monday"
while [[ "$current_date" < "$today" ]] || [[ "$current_date" == "$today" ]]; do
    dow=$(date -d "$current_date" +%u)
    
    # Skip weekends
    if [ "$dow" -ge 6 ]; then
        current_date=$(date -d "$current_date +1 day" +%Y-%m-%d)
        continue
    fi
    
    formatted_date=$(date -d "$current_date" "+%B %d, %Y")
    day_name=$(date -d "$current_date" "+%A")
    
    echo "${COLOR_HEADER}===================================================================${COLOR_RESET}"
    echo "${COLOR_TITLE}$day_name, $formatted_date${COLOR_RESET}"
    echo "${COLOR_HEADER}===================================================================${COLOR_RESET}"
    
    # Display calendar events for this day
    if [ -n "$calendar_data" ]; then
        day_events=$(echo "$calendar_data" | jq -r --arg date "$current_date" '.[$date] // empty | .[] | "\(.time)\t\(.duration_display)\t\(.summary)"' 2>/dev/null)
        if [ -n "$day_events" ]; then
            echo
            echo "${COLOR_LABEL}Calendar Events:${COLOR_RESET}"
            while IFS=$'\t' read -r event_time event_duration event_summary; do
                if [ "$event_time" = "all-day" ] || [ "$event_duration" = "all-day" ] || [ -z "$event_duration" ]; then
                    echo "  ${COLOR_DIM}${event_time}${COLOR_RESET}: ${event_summary}"
                else
                    echo "  ${COLOR_DIM}${event_time}${COLOR_RESET} (${event_duration}): ${event_summary}"
                fi
            done <<< "$day_events"
        fi
    fi
    
    day_total_commits=0
    day_total_files=0
    has_activity=0
    
    typeset -A commit_durations
    commit_entries=""

    for project in "${active_repos[@]}"; do
        proj_dir="$code_dir/$project"

        entries=$(git --no-pager -C "$proj_dir" log --since="$current_date 00:00:00" --until="$current_date 23:59:59" --pretty=format:"$project%x1f%H%x1f%ct%x1f%s%x1e" --all 2>/dev/null)
        if [ -n "$entries" ]; then
            commit_entries+="$entries"
        fi
    done

    if [ -n "$commit_entries" ]; then
        duration_lines=$(COMMIT_ENTRIES="$commit_entries" CALENDAR_DATA="$calendar_data" python3 - "$current_date" <<'PY'
import json
import os
import sys
from datetime import datetime, time

date_str = sys.argv[1]
day = datetime.strptime(date_str, "%Y-%m-%d").date()
local_tz = datetime.now().astimezone().tzinfo

work_start = datetime.combine(day, time(9, 0), tzinfo=local_tz)
work_end = datetime.combine(day, time(17, 30), tzinfo=local_tz)

def parse_time(value):
    parsed = datetime.strptime(value, "%H:%M").time()
    return datetime.combine(day, parsed, tzinfo=local_tz)

def free_minutes(start, end, blocks):
    if end <= start:
        return 0
    total = (end - start).total_seconds() / 60
    for b_start, b_end in blocks:
        overlap = min(end, b_end) - max(start, b_start)
        if overlap.total_seconds() > 0:
            total -= overlap.total_seconds() / 60
    if total < 0:
        total = 0
    return int(total)

cal_data = os.environ.get("CALENDAR_DATA", "")
try:
    calendar = json.loads(cal_data) if cal_data.strip() else {}
except json.JSONDecodeError:
    calendar = {}

events = calendar.get(date_str, [])
blocked = []
all_day = False
for event in events:
    if event.get("time") == "all-day":
        all_day = True
        break
    start_24 = event.get("start_24")
    end_24 = event.get("end_24")
    if not start_24 or not end_24:
        continue
    try:
        start_dt = parse_time(start_24)
        end_dt = parse_time(end_24)
    except ValueError:
        continue
    if end_dt <= work_start or start_dt >= work_end:
        continue
    start_dt = max(start_dt, work_start)
    end_dt = min(end_dt, work_end)
    if end_dt > start_dt:
        blocked.append((start_dt, end_dt))

if all_day:
    blocked = [(work_start, work_end)]

blocked.sort()
merged = []
for start_dt, end_dt in blocked:
    if not merged or start_dt > merged[-1][1]:
        merged.append([start_dt, end_dt])
    elif end_dt > merged[-1][1]:
        merged[-1][1] = end_dt
blocked = [(item[0], item[1]) for item in merged]

raw = os.environ.get("COMMIT_ENTRIES", "")
records = [r for r in raw.split("\x1e") if r.strip()]
commits = []
for record in records:
    parts = record.split("\x1f", 3)
    if len(parts) < 3:
        continue
    commit_hash = parts[1]
    epoch = parts[2]
    try:
        commit_time = datetime.fromtimestamp(int(epoch), tz=local_tz)
    except ValueError:
        continue
    if commit_time.date() != day:
        continue
    commits.append((commit_time, commit_hash))

commits.sort()
prev = work_start
for commit_time, commit_hash in commits:
    if commit_time < work_start or commit_time > work_end:
        minutes = 0
    else:
        minutes = free_minutes(prev, commit_time, blocked)
    prev = max(prev, commit_time)

    if minutes <= 0:
        label = "~0m"
    else:
        hours, mins = divmod(minutes, 60)
        if hours and mins:
            label = f"~{hours}h {mins}m"
        elif hours:
            label = f"~{hours}h"
        else:
            label = f"~{mins}m"

    print(f"{commit_hash}\t{label}")
PY
)

        while IFS=$'\t' read -r commit_hash commit_duration; do
            if [ -n "$commit_hash" ]; then
                commit_durations[$commit_hash]="$commit_duration"
            fi
        done <<< "$duration_lines"
    fi

    for project in "${active_repos[@]}"; do
        proj_dir="$code_dir/$project"
        
        commits=$(git --no-pager -C "$proj_dir" log --since="$current_date 00:00:00" --until="$current_date 23:59:59" --oneline --all 2>/dev/null | wc -l)
        files=$(git --no-pager -C "$proj_dir" log --since="$current_date 00:00:00" --until="$current_date 23:59:59" --name-only --pretty=format: --all 2>/dev/null | sort -u | grep -v '^$' | wc -l)
        
        if [ "$commits" -gt 0 ]; then
            has_activity=1
            echo
            echo "${COLOR_LABEL}$project${COLOR_RESET}"
            echo "  ${COLOR_DIM}Commits: $commits | Files edited: $files${COLOR_RESET}"
            
            # Show commit messages
            git --no-pager -C "$proj_dir" log --since="$current_date 00:00:00" --until="$current_date 23:59:59" --pretty=format:"%H|%ad|%s" --date=format:'%I:%M %p' --reverse --all 2>/dev/null | while IFS='|' read -r commit_hash timestamp message; do
                commit_duration="${commit_durations[$commit_hash]:-~0m}"
                echo "  ${COLOR_DIM}$timestamp${COLOR_RESET} ${COLOR_DIM}${commit_duration}${COLOR_RESET}: $message"
            done
            
            day_total_commits=$((day_total_commits + commits))
            day_total_files=$((day_total_files + files))
        fi
    done
    
    if [ "$has_activity" -eq 0 ]; then
        echo
        echo "${COLOR_DIM}No activity${COLOR_RESET}"
    fi
    
    echo
    
    current_date=$(date -d "$current_date +1 day" +%Y-%m-%d)
done

# Summary
echo "${COLOR_HEADER}===================================================================${COLOR_RESET}"
echo "${COLOR_TITLE}Summary${COLOR_RESET}"
echo "${COLOR_HEADER}===================================================================${COLOR_RESET}"
echo

total_commits=0
total_files=0
project_stats=()

for project in "${active_repos[@]}"; do
    proj_dir="$code_dir/$project"
    
    commits=$(git --no-pager -C "$proj_dir" log --since="$monday 00:00:00" --until="$today 23:59:59" --oneline --all 2>/dev/null | wc -l)
    files=$(git --no-pager -C "$proj_dir" log --since="$monday 00:00:00" --until="$today 23:59:59" --name-only --pretty=format: --all 2>/dev/null | sort -u | grep -v '^$' | wc -l)
    
    if [ "$commits" -gt 0 ]; then
        echo "${COLOR_LABEL}$project${COLOR_RESET}: $commits commits, $files files"
        total_commits=$((total_commits + commits))
        total_files=$((total_files + files))
    fi
done

echo
echo "${COLOR_SUCCESS}Total: $total_commits commits across ${#active_repos[@]} repositories${COLOR_RESET}"
echo "${COLOR_SUCCESS}Total unique files edited: $total_files${COLOR_RESET}"
