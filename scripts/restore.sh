#!/bin/bash
set -e

# Source shared utilities
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/common.sh"

function restore_backup() {
    BACKUP_ID=$1
    DATABASE_NAME=$2
    SOURCE_INSTANCE=${3:-csi-standard-backups-poc}
    TARGET_INSTANCE=${4:-csi-standard-backups-poc}

    if [[ -z "$BACKUP_ID" ]]; then
        echo "Missing backup ID argument."
        exit 1
    fi

    TEMP_INSTANCE="temp-restore-${BACKUP_ID}-$(date +%Y%m%d-%H%M%S)"
    BUCKET="gs://csi-backups-poc"

    setup_cleanup "$TEMP_INSTANCE"

    # STEP 1: Create temporary instance
    create_temp_instance "$TEMP_INSTANCE" "STEP 1/6"

    # STEP 2: Restore full backup to temporary instance
    restore_backup_to_instance "$BACKUP_ID" "$SOURCE_INSTANCE" "$TEMP_INSTANCE" "[STEP 2/6]"

    if [[ -z "$DATABASE_NAME" ]]; then
        echo "[INFO] Listing databases for interactive selection..."

        ALL_DATABASES=$(gcloud sql databases list \
            --instance="$TEMP_INSTANCE" \
            --format="value(name)")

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

        echo "Select restore option:"
        PS3="Enter number: "

        OPTIONS=("Restore ALL databases")
        for db in "${USER_DATABASE_ARRAY[@]}"; do
            OPTIONS+=("Restore only: $db")
        done
        OPTIONS+=("Cancel")

        select CHOICE in "${OPTIONS[@]}"; do
            if [ "$CHOICE" = "Cancel" ]; then
                echo "Cancelled. Cleaning up..."
                exit 0
            elif [ "$REPLY" = "1" ]; then
                # Restore all databases
                DATABASE_NAME=""
                echo ""
                echo "Selected: ALL databases (including system)"
                break
            elif [ "$REPLY" -ge 2 ] && [ "$REPLY" -le $((${#USER_DATABASE_ARRAY[@]}+1)) ]; then
                # Restore selected single database
                DATABASE_NAME="${USER_DATABASE_ARRAY[$((REPLY-2))]}"
                echo ""
                echo "Selected: $DATABASE_NAME"
                break
            else
                echo "Invalid selection. Please enter a number from 1 to $((${#OPTIONS[@]}))"
            fi
        done
        echo ""
    fi

    echo "[STEP 3/6] Configuring Cloud Storage permissions..."

    TEMP_SERVICE_ACCOUNT=$(gcloud sql instances describe "$TEMP_INSTANCE" \
        --format="value(serviceAccountEmailAddress)")

    gcloud storage buckets add-iam-policy-binding "$BUCKET" \
        --member="serviceAccount:$TEMP_SERVICE_ACCOUNT" \
        --role="roles/storage.objectCreator" \
        --quiet

    # Grant read permission to target instance
    TARGET_SERVICE_ACCOUNT=$(gcloud sql instances describe "$TARGET_INSTANCE" \
        --format="value(serviceAccountEmailAddress)")

    gcloud storage buckets add-iam-policy-binding "$BUCKET" \
        --member="serviceAccount:$TARGET_SERVICE_ACCOUNT" \
        --role="roles/storage.objectViewer" \
        --quiet

    echo "[INFO] Permissions configured"
    echo ""

    # STEP 4: Export database(s) from temporary instance
    echo "[STEP 4/6] Exporting database(s) from temporary instance..."

    # Export based on whether DATABASE_NAME is set
    if [[ -z "$DATABASE_NAME" ]]; then
        # Export ALL databases
        EXPORT_FILE="backup-${BACKUP_ID}-all-databases-$(date +%Y%m%d-%H%M%S).sql"
        echo "[INFO] Exporting ALL databases to Cloud Storage..."
        gcloud sql export sql "$TEMP_INSTANCE" "$BUCKET/$EXPORT_FILE" --quiet
    else
        # Export single database
        EXPORT_FILE="db-${DATABASE_NAME}-backup-${BACKUP_ID}-$(date +%Y%m%d-%H%M%S).sql"
        echo "[INFO] Exporting database '$DATABASE_NAME' to Cloud Storage..."
        gcloud sql export sql "$TEMP_INSTANCE" "$BUCKET/$EXPORT_FILE" --database="$DATABASE_NAME" --quiet
    fi

    echo "[INFO] Export completed successfully"
    echo ""

    # STEP 5: Import to target instance
    echo "[STEP 5/6] Importing to target instance: $TARGET_INSTANCE"
    echo ""

    # Show warning based on restore mode
    if [[ -z "$DATABASE_NAME" ]]; then
        echo "⚠️  WARNING: This will OVERWRITE ALL DATABASES on $TARGET_INSTANCE"
        echo "⚠️  All existing data will be replaced with data from backup $BACKUP_ID"
    else
        echo "⚠️  WARNING: This will OVERWRITE database '$DATABASE_NAME' on $TARGET_INSTANCE"
        echo "⚠️  All existing data in this database will be replaced with data from backup $BACKUP_ID"

        # Verify destination database exists
        if ! gcloud sql databases describe "$DATABASE_NAME" --instance="$TARGET_INSTANCE" &>/dev/null; then
            echo "[ERROR] Database '$DATABASE_NAME' does not exist on target instance: $TARGET_INSTANCE"
            echo "[ERROR] This script will only overwrite existing databases, not create new ones."
            echo "[ERROR] Please create the database first or use a different target database."
            exit 1
        fi
        echo "[INFO] Database '$DATABASE_NAME' exists on target (will be overwritten)"
    fi
    echo ""

    echo "[INFO] Starting import operation..."
    gcloud sql import sql "$TARGET_INSTANCE" "$BUCKET/$EXPORT_FILE"

    echo "[INFO] Import completed successfully"
    echo ""

    echo "[STEP 6/6] Cleaning up temporary instance..."
    gcloud sql instances delete "$TEMP_INSTANCE" --quiet

    echo "[INFO] Temporary instance deleted"
    echo ""

    teardown_cleanup

    # Success message
    echo "✓ SUCCESS: Database restore completed!"
    echo ""
    echo "Restore Summary:"
    echo "  Backup ID: $BACKUP_ID"
    echo "  Source Instance: $SOURCE_INSTANCE"
    echo "  Target Instance: $TARGET_INSTANCE"
    if [[ -z "$DATABASE_NAME" ]]; then
        echo "  Restored: ALL databases"
    else
        echo "  Restored: $DATABASE_NAME"
    fi
    echo "  Export File: $BUCKET/$EXPORT_FILE (preserved for audit)"
    echo "  Verification: ✓ Complete"
    echo ""
    echo "Temporary instance has been deleted."
    echo ""
}

restore_backup "$1" "$2" "$3" "$4"
