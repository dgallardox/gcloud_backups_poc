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

1. Clone the repository locally and run `make setup` which ensures you have gcloud installed and sets the project to wpe-fluid-dev-us-central1-1 ( where the SQL instance lives )

2. If step one works, you can start by running `make list-backups` to see all the backups in our SQL instance. 

3. Use `make describe-backup` which again shows you the list of backups but this time allows you to select one to get more information on a specific instance.

4. Run `make create-backup` which will prompt you for a description for the backup. After this completes, run `make list-backups` again to see your on-demand backup in the list.

5. Export your latest backup with `make export-backup`, this will spin up a temp SQL instance to restore to and then ask you which DB specifically you want to export. You can also select all. This will export a .sql file to GCloud Storage here: [GCloud Storage bucket](https://console.cloud.google.com/storage/browser/csi-backups-poc;tab=objects?forceOnBucketsSortingFiltering=true&project=wpe-fluid-dev-us-central1-1&prefix=&forceOnObjectsSortingFiltering=false)

6. Restore a backup to the main instance by running `make restore-backup` which will ask you which backup you want to restore, what specific install to restore ( or all ), and which DB to write to. After completing, the tmp SQL instance is deleted.

