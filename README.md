## Hello :)

The testing SQL instance can be found here: [GCLOUD SQL](https://console.cloud.google.com/storage/browser/csi-backups-poc;tab=objects?forceOnBucketsSortingFiltering=true&project=wpe-fluid-dev-us-central1-1&prefix=&forceOnObjectsSortingFiltering=false)

* This instance is using a standard backup plan with nightly automatic backups
* The instance currently has two installs living on it; `wordpress_db` and `diegoiscool`

## How to use
1. Clone the repository locally and run `make setup` which ensures you have gcloud installed and sets the project to wpe-fluid-dev-us-central1-1 ( where the SQL instance lives )

2. If step one works, you can start by running `make list-backups` to see all the backups in our SQL instance. 

3. Use `make describe-backup` which again shows you the list of backups but this time allows you to select one to get more information on a specific instance.

4. Run `make create-backup` which will prompt you for a description for the backup. After this completes, run `make list-backups` again to see your on-demand backup in the list.

5. Export your latest backup with `make export-backup`, this will spin up a temp SQL instance to restore to and then ask you which DB specifically you want to export. You can also select all. This will export a .sql file to GCloud Storage here: [GCloud Storage bucket](https://console.cloud.google.com/storage/browser/csi-backups-poc;tab=objects?forceOnBucketsSortingFiltering=true&project=wpe-fluid-dev-us-central1-1&prefix=&forceOnObjectsSortingFiltering=false)

6. Restore a backup to the main instance by running `make restore-backup` which will ask you which backup you want to restore, what specific install to restore ( or all ), and which DB to write to. After completing, the tmp SQL instance is deleted.

