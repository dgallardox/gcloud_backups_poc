#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/common.sh"

# export a specific backup to Google Cloud Storage as an SQL dump
# see docs at cloud.google.com/sdk/gcloud/reference/sql/export/sql

function export_backup() {
    BACKUP_ID=$1
    DATABASE_NAME=$2
    SOURCE_INSTANCE=${3:-csi-standard-backups-poc}

    if [[ -z "$BACKUP_ID" ]]; then
        echo "Missing backup ID argument."
        exit 1
    fi

    TEMP_INSTANCE="temp-export-${BACKUP_ID}-$(date +%Y%m%d-%H%M%S)"
    BUCKET="gs://csi-backups-poc"

    if [[ -n "$DATABASE_NAME" ]]; then
        EXPORT_FILE="db-${DATABASE_NAME}-backup-${BACKUP_ID}-$(date +%Y%m%d-%H%M%S).sql"
    else
        EXPORT_FILE="backup-${BACKUP_ID}-$(date +%Y%m%d-%H%M%S).sql"
    fi

    setup_cleanup "$TEMP_INSTANCE"

    echo ""
    echo "Restore & Export Backup Configuration:"
    echo "  Backup ID: $BACKUP_ID"
    if [[ -n "$DATABASE_NAME" ]]; then
        echo "  Database: $DATABASE_NAME (specific database export)"
    else
        echo "  Database: Interactive selection after restore"
    fi

    # Create temporary instance
    create_temp_instance "$TEMP_INSTANCE" "INFO"

    # Restore backup to temporary instance
    restore_backup_to_instance "$BACKUP_ID" "$SOURCE_INSTANCE" "$TEMP_INSTANCE"

    # Interactive database selection if no database name provided
    if [[ -z "$DATABASE_NAME" ]]; then
        echo "[INFO] Listing databases for interactive selection..."

        # Get list of all databases (including system)
        ALL_DATABASES=$(gcloud sql databases list \
            --instance="$TEMP_INSTANCE" \
            --format="value(name)")

        # Build array of user databases (exclude system databases)
        USER_DATABASE_ARRAY=()
        while IFS= read -r db; do
            if [[ -n "$db" ]] && [[ "$db" != "information_schema" ]] && \
               [[ "$db" != "mysql" ]] && [[ "$db" != "performance_schema" ]] && \
               [[ "$db" != "sys" ]]; then
                USER_DATABASE_ARRAY+=("$db")
            fi
        done <<< "$ALL_DATABASES"

        echo ""
        echo "Found ${#USER_DATABASE_ARRAY[@]} user database(s) in backup"
        echo ""

        # Present interactive menu
        echo "Select export option:"
        PS3="Enter number: "

        OPTIONS=("Export ALL databases (including system databases)")
        for db in "${USER_DATABASE_ARRAY[@]}"; do
            OPTIONS+=("Export only: $db")
        done
        OPTIONS+=("Cancel")

        select CHOICE in "${OPTIONS[@]}"; do
            if [ "$CHOICE" = "Cancel" ]; then
                echo "Cancelled. Cleaning up..."
                exit 0
            elif [ "$REPLY" = "1" ]; then
                # Export all databases
                DATABASE_NAME=""
                EXPORT_FILE="backup-${BACKUP_ID}-all-databases-$(date +%Y%m%d-%H%M%S).sql"
                echo ""
                echo "Selected: ALL databases"
                break
            elif [ "$REPLY" -ge 2 ] && [ "$REPLY" -le $((${#USER_DATABASE_ARRAY[@]}+1)) ]; then
                # Export selected single database
                DATABASE_NAME="${USER_DATABASE_ARRAY[$((REPLY-2))]}"
                EXPORT_FILE="backup-${BACKUP_ID}-db-${DATABASE_NAME}-$(date +%Y%m%d-%H%M%S).sql"
                echo ""
                echo "Selected: $DATABASE_NAME"
                break
            else
                echo "Invalid selection. Please enter a number from 1 to $((${#OPTIONS[@]}))"
            fi
        done
        echo ""
    fi

    # Get instance service account and grant Cloud Storage permissions
    echo "[INFO] Configuring Cloud Storage permissions..."
    SERVICE_ACCOUNT=$(gcloud sql instances describe "$TEMP_INSTANCE" \
        --format="value(serviceAccountEmailAddress)")

    gcloud storage buckets add-iam-policy-binding "$BUCKET" \
        --member="serviceAccount:$SERVICE_ACCOUNT" \
        --role="roles/storage.objectCreator" \
        --quiet

    echo "[INFO] Permissions configured"
    echo ""

    # Export database to Cloud Storage
    if [[ -n "$DATABASE_NAME" ]]; then
        echo "[INFO] Exporting database '$DATABASE_NAME' to Cloud Storage..."
        gcloud sql export sql "$TEMP_INSTANCE" \
            "$BUCKET/$EXPORT_FILE" \
            --database="$DATABASE_NAME"
    else
        echo "[INFO] Exporting all databases to Cloud Storage..."
        gcloud sql export sql "$TEMP_INSTANCE" \
            "$BUCKET/$EXPORT_FILE"
    fi

    echo "[INFO] Export completed successfully"
    echo ""

    # Verify export file exists
    echo "[INFO] Verifying export file..."
    EXPORT_INFO=$(gcloud storage ls -L "$BUCKET/$EXPORT_FILE" 2>/dev/null | grep "Content-Length" | awk '{print $2}')
    if [[ -n "$EXPORT_INFO" ]]; then
        FILE_SIZE_MB=$((EXPORT_INFO / 1024 / 1024))
        echo "[INFO] Export file verified (Size: ${FILE_SIZE_MB} MB)"
    fi
    echo ""

    # Delete temporary instance
    echo "[INFO] Cleaning up temporary instance..."
    gcloud sql instances delete "$TEMP_INSTANCE" --quiet

    echo "[INFO] Temporary instance deleted"
    echo ""

    teardown_cleanup

    echo "Backup export complete!"
}

export_backup "$1" "$2" "$3" "$4"
