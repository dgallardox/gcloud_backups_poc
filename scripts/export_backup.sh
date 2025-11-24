#!/bin/bash
set -e

# export a specific backup to Google Cloud Storage as an SQL dump
# see docs at cloud.google.com/sdk/gcloud/reference/sql/export/sql
function format_date() {
    local iso_date="$1"
    date -j -f "%Y-%m-%dT%H:%M:%S" "$(echo "$iso_date" | cut -d'.' -f1)" "+%b %d, %Y %H:%M" 2>/dev/null || echo "$iso_date"
}

function restore_backup() {
    BACKUP_ID=$1
    DATABASE_NAME=$2
    SOURCE_INSTANCE=${3:-csi-standard-backups-poc}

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

        OPTIONS=()
        IDS=()
        for line in "${BACKUP_DATA[@]}"; do
            IFS=$'\t' read -r id time status type <<< "$line"
            IDS+=("$id")
            FORMATTED_TIME=$(format_date "$time")
            OPTIONS+=("[$type] $FORMATTED_TIME - $status")
        done

        echo "Select a backup to export:"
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

    TEMP_INSTANCE=${4:-temp-restore-${BACKUP_ID}-$(date +%Y%m%d-%H%M%S)}

    REGION="us-central1"
    TIER="db-c4a-highmem-2"
    DATABASE_VERSION="MYSQL_8_4"
    NETWORK="projects/wpe-fluid-dev-us-central1-1/global/networks/fluid-vpc-network-us-central1"
    BUCKET="gs://csi-backups-poc"

    if [[ -n "$DATABASE_NAME" ]]; then
        EXPORT_FILE="db-${DATABASE_NAME}-backup-${BACKUP_ID}-$(date +%Y%m%d-%H%M%S).sql"
    else
        EXPORT_FILE="backup-${BACKUP_ID}-$(date +%Y%m%d-%H%M%S).sql"
    fi

    cleanup() {
        if gcloud sql instances describe "$TEMP_INSTANCE" &>/dev/null; then
            echo "[WARNING] Cleaning up temporary instance due to error..."
            gcloud sql instances delete "$TEMP_INSTANCE" --quiet
        fi
    }
    trap cleanup EXIT ERR INT TERM

    echo ""
    echo "Restore & Export Backup Configuration:"
    echo "  Backup ID: $BACKUP_ID"
    if [[ -n "$DATABASE_NAME" ]]; then
        if [[ "$DATABASE_NAME" == *","* ]]; then
            echo "  Database: Multiple ($DATABASE_NAME)"
        else
            echo "  Database: $DATABASE_NAME (specific database export)"
        fi
    else
        echo "  Database: Interactive selection after restore"
    fi
    echo "  Source Instance: $SOURCE_INSTANCE"
    echo "  Temporary Instance: $TEMP_INSTANCE"
    echo "  Export Bucket: $BUCKET/"
    if [[ -n "$EXPORT_FILE" ]]; then
        echo "  Export File: $EXPORT_FILE"
    fi
    echo "  Region: $REGION"
    echo "  Tier: $TIER"
    echo ""

    # Create temporary instance
    echo "[INFO] Creating temporary instance: $TEMP_INSTANCE"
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

    echo "[INFO] Instance created successfully"
    echo ""

    # Restore backup to temporary instance
    echo "[INFO] Restoring backup $BACKUP_ID to $TEMP_INSTANCE"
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
        echo "Select export option:"
        PS3="Enter number: "

        OPTIONS=("Export ALL databases (including system databases)")
        for db in "${USER_DATABASE_ARRAY[@]}"; do
            OPTIONS+=("Export only: $db")
        done
        OPTIONS+=("Export SELECTED databases (multi-select)" "Cancel")

        EXPORT_MODE=""
        select CHOICE in "${OPTIONS[@]}"; do
            if [ "$CHOICE" = "Cancel" ]; then
                echo "Cancelled. Cleaning up..."
                exit 0
            elif [ "$REPLY" = "1" ]; then
                # Export all databases
                EXPORT_MODE="all"
                DATABASE_NAME=""
                EXPORT_FILE="backup-${BACKUP_ID}-all-databases-$(date +%Y%m%d-%H%M%S).sql"
                echo ""
                echo "Selected: ALL databases"
                break
            elif [ "$REPLY" = "$((${#USER_DATABASE_ARRAY[@]}+2))" ]; then
                # Multi-select mode
                EXPORT_MODE="multi"
                SELECTED_DBS=()

                echo ""
                echo "=== Multi-Select Mode ==="
                echo "Select databases to export (select multiple, then choose 'Done')"
                echo ""

                while true; do
                    MULTI_OPTIONS=()
                    for db in "${USER_DATABASE_ARRAY[@]}"; do
                        # Check if already selected
                        if [[ " ${SELECTED_DBS[@]} " =~ " ${db} " ]]; then
                            MULTI_OPTIONS+=("[✓] $db")
                        else
                            MULTI_OPTIONS+=("[ ] $db")
                        fi
                    done
                    MULTI_OPTIONS+=("Done - Export selected databases" "Cancel")

                    PS3="Select databases (currently selected: ${#SELECTED_DBS[@]}): "
                    select MULTI_CHOICE in "${MULTI_OPTIONS[@]}"; do
                        if [ "$MULTI_CHOICE" = "Cancel" ]; then
                            echo "Cancelled. Cleaning up..."
                            exit 0
                        elif [ "$MULTI_CHOICE" = "Done - Export selected databases" ]; then
                            if [ ${#SELECTED_DBS[@]} -eq 0 ]; then
                                echo "Error: No databases selected. Please select at least one database."
                                break
                            fi
                            # Join selected databases with comma
                            DATABASE_NAME=$(IFS=,; echo "${SELECTED_DBS[*]}")
                            EXPORT_FILE="backup-${BACKUP_ID}-selected-databases-$(date +%Y%m%d-%H%M%S).sql"
                            echo ""
                            echo "Selected databases: $DATABASE_NAME"
                            break 2
                        else
                            # Toggle database selection
                            if [ "$REPLY" -ge 1 ] && [ "$REPLY" -le ${#USER_DATABASE_ARRAY[@]} ]; then
                                DB_NAME="${USER_DATABASE_ARRAY[$((REPLY-1))]}"
                                if [[ " ${SELECTED_DBS[@]} " =~ " ${DB_NAME} " ]]; then
                                    # Remove from selection
                                    SELECTED_DBS=(${SELECTED_DBS[@]/$DB_NAME})
                                else
                                    # Add to selection
                                    SELECTED_DBS+=("$DB_NAME")
                                fi
                                break
                            else
                                echo "Invalid selection"
                                break
                            fi
                        fi
                    done
                done
                break
            elif [ "$REPLY" -ge 2 ] && [ "$REPLY" -le $((${#USER_DATABASE_ARRAY[@]}+1)) ]; then
                # Export selected single database
                EXPORT_MODE="single"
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
        # Check if it's a comma-separated list (multi-select)
        if [[ "$DATABASE_NAME" == *","* ]]; then
            echo "[INFO] Exporting multiple databases: $DATABASE_NAME"
        else
            echo "[INFO] Exporting database '$DATABASE_NAME' to Cloud Storage..."
        fi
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

    trap - EXIT ERR INT TERM

    # Success message
    echo "✓ Backup export complete!"
    echo "  Export Location: $BUCKET/$EXPORT_FILE"
    if [[ -n "$FILE_SIZE_MB" ]]; then
        echo "  File Size: ${FILE_SIZE_MB} MB"
    fi
    echo ""
    echo "Temporary instance has been deleted."
    echo ""
}

restore_backup "$1" "$2" "$3" "$4"
