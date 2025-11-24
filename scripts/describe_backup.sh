#!/bin/bash
set -e

# describe a specific backup instance
# see docs at cloud.google.com/sdk/gcloud/reference/sql/backups/describe
function format_date() {
    local iso_date="$1"
    date -j -f "%Y-%m-%dT%H:%M:%S" "$(echo "$iso_date" | cut -d'.' -f1)" "+%b %d, %Y %H:%M" 2>/dev/null || echo "$iso_date"
}

function describe_backup_interactive() {
    INSTANCE_NAME=${1:-csi-standard-backups-poc}

    BACKUP_DATA=()
    while IFS= read -r line; do
        BACKUP_DATA+=("$line")
    done < <(gcloud sql backups list \
        --instance="$INSTANCE_NAME" \
        --format="value(id,windowStartTime,status,type)" \
        --sort-by="~windowStartTime")

    if [ ${#BACKUP_DATA[@]} -eq 0 ]; then
        echo "No backups found for instance: $INSTANCE_NAME"
        exit 1
    fi

    OPTIONS=()
    IDS=()
    for line in "${BACKUP_DATA[@]}"; do
        IFS=$'\t' read -r id time status type <<< "$line"
        IDS+=("$id")
        FORMATTED_TIME=$(format_date "$time")
        OPTIONS+=("[$type] $FORMATTED_TIME - $status")
    done

    echo "Select a backup to describe:"
    PS3="Enter number: "

    select CHOICE in "${OPTIONS[@]}" "Cancel"; do
        if [ "$CHOICE" = "Cancel" ]; then
            echo "Cancelled."
            exit 0
        elif [ -n "$CHOICE" ]; then
            SELECTED_ID="${IDS[$((REPLY-1))]}"
            echo ""
            gcloud sql backups describe "$SELECTED_ID" --instance="$INSTANCE_NAME"
            break
        else
            echo "Invalid selection. Please enter a number from 1 to $((${#OPTIONS[@]}+1))"
        fi
    done
}

describe_backup_interactive "$1"