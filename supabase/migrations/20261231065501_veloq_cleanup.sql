-- Apply immediately after the social schema, BEFORE any real-user sharing.
-- Supported by Supabase Postgres >=15.1.1.61. Failure must block launch.
begin;
create extension if not exists pg_cron with schema pg_catalog;
select cron.schedule('veloq-expire-private-data','30 seconds','select veloq_private.purge()');
-- Keep only bounded job-run metadata for our cleanup job (no user data).
select cron.schedule('veloq-cleanup-job-metadata','15 3 * * *',
  $$delete from cron.job_run_details d where d.jobid in
    (select j.jobid from cron.job j where j.jobname in ('veloq-expire-private-data','veloq-cleanup-job-metadata'))
    and d.end_time < now()-interval '7 days'$$);
commit;
