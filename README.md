## GCLOUD Backups POC
---
A POC to validate backups, sql dumps, and restores using Google's built in backup solution as opposed to manually building the backup infrastructure. A more declarative apporach :)

---
# Overview
- The GCP SQL instance being used in this test is here: 
[GCP SQL: csi-standard-backups-poc](https://console.cloud.google.com/storage/browser/csi-backups-poc;tab=objects?forceOnBucketsSortingFiltering=true&project=wpe-fluid-dev-us-central1-1&prefix=&forceOnObjectsSortingFiltering=false)

- The GCP bucket being used is here: 
[GCP Bucket: csi-backups-poc](https://console.cloud.google.com/storage/browser/csi-backups-poc;tab=objects?forceOnBucketsSortingFiltering=true&hl=en&project=wpe-fluid-dev-us-central1-1&prefix=&forceOnObjectsSortingFiltering=false)

- There are two DB's ( installs ) hosted on this instance:
    - wordpress_db
    - diegoiscool

- The SQL instance is setup to take automatic nightly backups using the *standard* plan
---
### Usage

1. Clone the repo and run `make setup` which ensure `gcloud cli` is installed and switches to the wpe-fluid-dev-us-central1-1 project

2. CD into the scripts folder which has all the functions. The `lib` folder contains common extracted functions.

3. Start with `./list.sh` to list all the backups for the SQL instance. Use `./describe.sh [BACKUP_ID]` to get detailed information about a specific backup. You can see that the details tell us if the backup was automated, on-demand, start-end times, status, etc. 

4. Run `.create.sh` to create your first on-demand backup. The CLI will interactively ask you for a description. Once it comples, you can list and describe your latest backup :) 

5. Export a .sql file from a backup by running `./export.sh [BACKUP_ID]`. This will spin up a temp SQL instance, restore the backup to it and then interactively ask you which install you want to export ( or all ). Once it is done, you should see the file in the cloud bucket.

6. Finish up by doing a restore! Run `./restore.sh [BACKUP_ID]` which will do the exact same thing as the export except it will then run `gcloud sql import sql "$TARGET_INSTANCE" "$BUCKET/$EXPORT_FILE"` to overwrite the DB with the exported backup file! Congrats on living the backups life :)

---
**Note:** This solution is elegant in the sense that everything can be handled with a simple `gcloud cli` wrapper
**Note:** The main issue is the temp instance bottleneck. Spinning up this instance takes a bit of time and also costs money for the duration that it is running. 