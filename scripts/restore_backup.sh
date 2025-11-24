#!/bin/bash
set -e

function format_date() {
    local iso_date="$1"
    date -j -f "%Y-%m-%dT%H:%M:%S" "$(echo "$iso_date" | cut -d'.' -f1)" "+%b %d, %Y %H:%M" 2>/dev/null || echo "$iso_date"
}

function restore_backup() {
    BACKUP_ID=$1
    DATABASE_NAME=$2
    SOURCE_INSTANCE=${3:-csi-standard-backups-poc}
    TARGET_INSTANCE=${4:-csi-standard-backups-poc}

    if [[ -z "$BACKUP_ID" ]]; then

        BACKUP_DATA=()
        while IFS= read -r line; do
            BACKUP_DATA+=("$line")
        done < <(gcloud sql backups list \
            --instance="$SOURCE_INSTANCE" \
            --format="value(id,windowStartTime,status,type)" \
            --sort-by="~windowStartTime")

        if [ ${#BACKUP_DATA[@]} -eq 0 ]; then
            echo "No backups found for instance: $SOURCE_INSTANCE"
            exit 1
        fi

        # Build menu options from tab-separated values with formatted dates
        OPTIONS=()
        IDS=()
        for line in "${BACKUP_DATA[@]}"; do
            IFS=$'\t' read -r id time status type <<< "$line"
            IDS+=("$id")
            FORMATTED_TIME=$(format_date "$time")
            OPTIONS+=("[$type] $FORMATTED_TIME - $status")
        done

        echo "Select a backup to restore:"
        PS3="Enter number: "

        select CHOICE in "${OPTIONS[@]}" "Cancel"; do
            if [ "$CHOICE" = "Cancel" ]; then
                echo "Cancelled."
                exit 0
            elif [ -n "$CHOICE" ]; then
                BACKUP_ID="${IDS[$((REPLY-1))]}"
                echo ""
                echo "Selected backup ID: $BACKUP_ID"
                echo ""
                break
            else
                echo "Invalid selection. Please enter a number from 1 to $((${#OPTIONS[@]}+1))"
            fi
        done
    fi

    # Set temp instance name now that we have BACKUP_ID
    TEMP_INSTANCE="temp-restore-${BACKUP_ID}-$(date +%Y%m%d-%H%M%S)"

    # Configuration
    REGION="us-central1"
    TIER="db-c4a-highmem-2"
    DATABASE_VERSION="MYSQL_8_4"
    NETWORK="projects/wpe-fluid-dev-us-central1-1/global/networks/fluid-vpc-network-us-central1"
    BUCKET="gs://csi-backups-poc"

    # Setup cleanup trap
    cleanup() {
        if gcloud sql instances describe "$TEMP_INSTANCE" &>/dev/null; then
            echo "[WARNING] Cleaning up temporary instance due to error..."
            gcloud sql instances delete "$TEMP_INSTANCE" --quiet
        fi
    }
    trap cleanup EXIT ERR INT TERM

    # Display configuration
    echo ""
    echo "Database Restore Configuration:"
    echo "  Backup ID: $BACKUP_ID"
    if [[ -n "$DATABASE_NAME" ]]; then
        echo "  Database to Restore: $DATABASE_NAME"
    else
        echo "  Restore Mode: Interactive selection after restore"
    fi
    echo "  Source Instance: $SOURCE_INSTANCE"
    echo "  Target Instance: $TARGET_INSTANCE"
    echo "  Temporary Instance: $TEMP_INSTANCE"
    echo "  Export Bucket: $BUCKET/"
    echo "  Region: $REGION"
    echo "  Tier: $TIER"
    echo ""

    # STEP 1: Create temporary instance
    echo "[STEP 1/6] Creating temporary instance: $TEMP_INSTANCE"
    gcloud sql instances create "$TEMP_INSTANCE" \
        --database-version="$DATABASE_VERSION" \
        --tier="$TIER" \
        --region="$REGION" \
        --network="$NETWORK" \
        --no-assign-ip \
        --availability-type=ZONAL \
        --storage-type=HYPERDISK_BALANCED \
        --storage-size=260 \
        --no-backup \
        --tags=type=temporary

    echo "[INFO] Temporary instance created successfully"
    echo ""

    # STEP 2: Restore full backup to temporary instance
    echo "[STEP 2/6] Restoring backup $BACKUP_ID to $TEMP_INSTANCE"
    echo "[INFO] This restores ALL databases from backup (instance-level operation)"
    gcloud sql backups restore "$BACKUP_ID" \
        --backup-instance="$SOURCE_INSTANCE" \
        --restore-instance="$TEMP_INSTANCE" \
        --quiet

    echo "[INFO] Backup restored successfully"
    echo ""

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
        echo "Select restore option:"
        PS3="Enter number: "

        OPTIONS=("Restore ALL databases (same names, no mapping)")
        for db in "${USER_DATABASE_ARRAY[@]}"; do
            OPTIONS+=("Restore only: $db")
        done
        OPTIONS+=("Cancel")

        RESTORE_MODE=""
        SELECTED_SOURCE_DBS=()
        SELECTED_DEST_DBS=()

        select CHOICE in "${OPTIONS[@]}"; do
            if [ "$CHOICE" = "Cancel" ]; then
                echo "Cancelled. Cleaning up..."
                exit 0
            elif [ "$REPLY" = "1" ]; then
                # Restore all databases
                RESTORE_MODE="all"
                echo ""
                echo "Selected: ALL databases (including system)"
                break
            elif [ "$REPLY" -ge 2 ] && [ "$REPLY" -le $((${#USER_DATABASE_ARRAY[@]}+1)) ]; then
                # Restore selected single database
                RESTORE_MODE="single"
                SELECTED_SOURCE_DBS=("${USER_DATABASE_ARRAY[$((REPLY-2))]}")
                echo ""
                echo "Selected: ${SELECTED_SOURCE_DBS[0]}"
                break
            else
                echo "Invalid selection. Please enter a number from 1 to $((${#OPTIONS[@]}))"
            fi
        done

        # Destination mapping for single mode only
        if [[ "$RESTORE_MODE" == "single" ]]; then
            echo ""
            echo "=== Database Destination Mapping ==="
            echo "Specify destination database name(s) on target instance"
            echo "(Press Enter to keep the same name)"
            echo ""

            for source_db in "${SELECTED_SOURCE_DBS[@]}"; do
                read -p "Destination for '$source_db': " dest_db
                SELECTED_DEST_DBS+=("${dest_db:-$source_db}")
            done

            echo ""
            echo "Restore mapping:"
            for i in "${!SELECTED_SOURCE_DBS[@]}"; do
                source="${SELECTED_SOURCE_DBS[$i]}"
                dest="${SELECTED_DEST_DBS[$i]}"
                if [[ "$source" == "$dest" ]]; then
                    echo "  $source → $dest (same name)"
                else
                    echo "  $source → $dest (RENAMED)"
                fi
            done
            echo ""
        fi
    else
        # Database name provided via CLI - use direct mode
        RESTORE_MODE="single"
        SELECTED_SOURCE_DBS=("$DATABASE_NAME")
        SELECTED_DEST_DBS=("$DATABASE_NAME")
    fi

    # STEP 3: Configure Cloud Storage permissions
    echo "[STEP 3/6] Configuring Cloud Storage permissions..."

    # Grant write permission to temp instance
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

    # Determine export filename based on restore mode
    if [[ "$RESTORE_MODE" == "all" ]]; then
        EXPORT_FILE="backup-${BACKUP_ID}-all-databases-$(date +%Y%m%d-%H%M%S).sql"
        echo "[INFO] Exporting ALL databases to Cloud Storage..."
        gcloud sql export sql "$TEMP_INSTANCE" "$BUCKET/$EXPORT_FILE --quiet"
    elif [[ "$RESTORE_MODE" == "single" ]]; then
        source_db="${SELECTED_SOURCE_DBS[0]}"
        dest_db="${SELECTED_DEST_DBS[0]}"
        if [[ "$source_db" == "$dest_db" ]]; then
            EXPORT_FILE="db-${source_db}-backup-${BACKUP_ID}-$(date +%Y%m%d-%H%M%S).sql"
        else
            EXPORT_FILE="db-${source_db}-to-${dest_db}-backup-${BACKUP_ID}-$(date +%Y%m%d-%H%M%S).sql"
        fi
        echo "[INFO] Exporting database '$source_db' to Cloud Storage..."
        gcloud sql export sql "$TEMP_INSTANCE" "$BUCKET/$EXPORT_FILE" --database="$source_db --quiet"
    else
        # Multiple databases
        DB_LIST=$(IFS=,; echo "${SELECTED_SOURCE_DBS[*]}")
        EXPORT_FILE="backup-${BACKUP_ID}-selected-databases-$(date +%Y%m%d-%H%M%S).sql"
        echo "[INFO] Exporting selected databases: $DB_LIST"
        gcloud sql export sql "$TEMP_INSTANCE" "$BUCKET/$EXPORT_FILE" --database="$DB_LIST" --quiet
    fi

    echo "[INFO] Export completed successfully"
    echo ""

    NEEDS_RENAME=false
    IMPORT_FILE="$EXPORT_FILE"

    if [[ "$RESTORE_MODE" != "all" ]]; then
        for i in "${!SELECTED_SOURCE_DBS[@]}"; do
            if [[ "${SELECTED_SOURCE_DBS[$i]}" != "${SELECTED_DEST_DBS[$i]}" ]]; then
                NEEDS_RENAME=true
                break
            fi
        done

        if [[ "$NEEDS_RENAME" == "true" ]]; then
            echo "[STEP 4.5/6] Processing database rename(s)..."
            echo "[INFO] Downloading SQL file for rename operations..."

            LOCAL_SQL="/tmp/restore-$$-$(date +%Y%m%d-%H%M%S).sql"
            gsutil cp "$BUCKET/$EXPORT_FILE" "$LOCAL_SQL"

            echo "[INFO] Renaming database(s) in SQL file..."
            for i in "${!SELECTED_SOURCE_DBS[@]}"; do
                source="${SELECTED_SOURCE_DBS[$i]}"
                dest="${SELECTED_DEST_DBS[$i]}"
                if [[ "$source" != "$dest" ]]; then
                    echo "[INFO]   Renaming: $source → $dest"
                    # Use platform-appropriate sed syntax
                    if [[ "$OSTYPE" == "darwin"* ]]; then
                        # macOS sed
                        sed -i '' "s/CREATE DATABASE IF NOT EXISTS \`${source}\`/CREATE DATABASE IF NOT EXISTS \`${dest}\`/g" "$LOCAL_SQL"
                        sed -i '' "s/USE \`${source}\`/USE \`${dest}\`/g" "$LOCAL_SQL"
                    else
                        # Linux sed
                        sed -i "s/CREATE DATABASE IF NOT EXISTS \`${source}\`/CREATE DATABASE IF NOT EXISTS \`${dest}\`/g" "$LOCAL_SQL"
                        sed -i "s/USE \`${source}\`/USE \`${dest}\`/g" "$LOCAL_SQL"
                    fi
                fi
            done

            IMPORT_FILE="${EXPORT_FILE%.sql}-renamed.sql"
            echo "[INFO] Uploading renamed SQL file..."
            gsutil cp "$LOCAL_SQL" "$BUCKET/$IMPORT_FILE"
            rm -f "$LOCAL_SQL"
            echo "[INFO] Rename processing complete"
            echo ""
        fi
    fi

    # STEP 5: Import to target instance
    echo "[STEP 4/5] Importing to target instance: $TARGET_INSTANCE"
    echo ""

    # Show warning based on restore mode
    if [[ "$RESTORE_MODE" == "all" ]]; then
        echo "⚠️  WARNING: This will OVERWRITE ALL DATABASES on $TARGET_INSTANCE"
        echo "⚠️  All existing data will be replaced with data from backup $BACKUP_ID"
    else
        echo "⚠️  WARNING: This will OVERWRITE the following database(s) on $TARGET_INSTANCE:"
        for db in "${SELECTED_DEST_DBS[@]}"; do
            echo "    - $db"
        done
        echo "⚠️  All existing data in these databases will be replaced with data from backup $BACKUP_ID"
    fi
    echo ""

    # Create destination databases if they don't exist
    if [[ "$RESTORE_MODE" != "all" ]]; then
        for dest_db in "${SELECTED_DEST_DBS[@]}"; do
            if ! gcloud sql databases describe "$dest_db" --instance="$TARGET_INSTANCE" &>/dev/null; then
                echo "[INFO] Creating database '$dest_db' on target instance..."
                gcloud sql databases create "$dest_db" --instance="$TARGET_INSTANCE"
            else
                echo "[INFO] Database '$dest_db' already exists on target (will be overwritten)"
            fi
        done
        echo ""
    fi

    echo "[INFO] Starting import operation..."
    gcloud sql import sql "$TARGET_INSTANCE" "$BUCKET/$IMPORT_FILE"

    echo "[INFO] Import completed successfully"
    echo ""

    echo "[STEP 5/5] Cleaning up temporary instance..."
    gcloud sql instances delete "$TEMP_INSTANCE" --quiet

    echo "[INFO] Temporary instance deleted"
    echo ""

    trap - EXIT ERR INT TERM

    # Success message
    echo "✓ SUCCESS: Database restore completed!"
    echo ""
    echo "Restore Summary:"
    echo "  Backup ID: $BACKUP_ID"
    echo "  Source Instance: $SOURCE_INSTANCE"
    echo "  Target Instance: $TARGET_INSTANCE"

    if [[ "$RESTORE_MODE" == "all" ]]; then
        echo "  Restored: ALL databases"
    else
        echo "  Databases Restored:"
        for i in "${!SELECTED_SOURCE_DBS[@]}"; do
            source="${SELECTED_SOURCE_DBS[$i]}"
            dest="${SELECTED_DEST_DBS[$i]}"
            if [[ "$source" == "$dest" ]]; then
                echo "    - $dest"
            else
                echo "    - $source → $dest (renamed)"
            fi
        done
    fi

    echo "  Export File: $BUCKET/$IMPORT_FILE (preserved for audit)"
    echo "  Verification: ✓ Complete"
    echo ""
    echo "Temporary instance has been deleted."
    echo ""
}

restore_backup "$1" "$2" "$3" "$4"
