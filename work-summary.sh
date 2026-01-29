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

echo "==================================================================="
echo "Work Summary: $monday through $today"
echo "==================================================================="
echo

# Fetch calendar events if Python script is available
calendar_data=""
if [ -f "$SCRIPT_DIR/get-calendar-events.py" ] && [ -d "$SCRIPT_DIR/venv" ]; then
    calendar_data=$("$SCRIPT_DIR/venv/bin/python3" "$SCRIPT_DIR/get-calendar-events.py" "$monday" "$today" 2>/dev/null)
    if [ $? -ne 0 ]; then
        echo "Note: Could not fetch calendar events. Run setup instructions if needed."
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
    
    echo "==================================================================="
    echo "$day_name, $formatted_date"
    echo "==================================================================="
    
    # Display calendar events for this day
    if [ -n "$calendar_data" ]; then
        day_events=$(echo "$calendar_data" | jq -r --arg date "$current_date" '.[$date] // empty | .[] | "  \(.time): \(.summary)"' 2>/dev/null)
        if [ -n "$day_events" ]; then
            echo
            echo "Calendar Events:"
            echo "$day_events"
        fi
    fi
    
    day_total_commits=0
    day_total_files=0
    has_activity=0
    
    for project in "${active_repos[@]}"; do
        proj_dir="$code_dir/$project"
        
        commits=$(git --no-pager -C "$proj_dir" log --since="$current_date 00:00:00" --until="$current_date 23:59:59" --oneline --all 2>/dev/null | wc -l)
        files=$(git --no-pager -C "$proj_dir" log --since="$current_date 00:00:00" --until="$current_date 23:59:59" --name-only --pretty=format: --all 2>/dev/null | sort -u | grep -v '^$' | wc -l)
        
        if [ "$commits" -gt 0 ]; then
            has_activity=1
            echo
            echo "$project"
            echo "  Commits: $commits | Files edited: $files"
            
            # Show commit messages
            git --no-pager -C "$proj_dir" log --since="$current_date 00:00:00" --until="$current_date 23:59:59" --pretty=format:"  %ai | %s" --all 2>/dev/null | while read line; do
                timestamp=$(echo "$line" | awk -F'|' '{print $1}' | awk '{print $2, $3}')
                message=$(echo "$line" | awk -F'|' '{$1=""; print $0}' | sed 's/^[[:space:]]*//')
                echo "  $timestamp: $message"
            done
            
            day_total_commits=$((day_total_commits + commits))
            day_total_files=$((day_total_files + files))
        fi
    done
    
    if [ "$has_activity" -eq 0 ]; then
        echo
        echo "No activity"
    fi
    
    echo
    
    current_date=$(date -d "$current_date +1 day" +%Y-%m-%d)
done

# Summary
echo "==================================================================="
echo "Summary"
echo "==================================================================="
echo

total_commits=0
total_files=0
project_stats=()

for project in "${active_repos[@]}"; do
    proj_dir="$code_dir/$project"
    
    commits=$(git --no-pager -C "$proj_dir" log --since="$monday 00:00:00" --until="$today 23:59:59" --oneline --all 2>/dev/null | wc -l)
    files=$(git --no-pager -C "$proj_dir" log --since="$monday 00:00:00" --until="$today 23:59:59" --name-only --pretty=format: --all 2>/dev/null | sort -u | grep -v '^$' | wc -l)
    
    if [ "$commits" -gt 0 ]; then
        echo "$project: $commits commits, $files files"
        total_commits=$((total_commits + commits))
        total_files=$((total_files + files))
    fi
done

echo
echo "Total: $total_commits commits across ${#active_repos[@]} repositories"
echo "Total unique files edited: $total_files"
