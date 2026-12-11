alter table public.mt5_accounts
  add column if not exists auto_safety_status text not null default 'unknown',
  add column if not exists auto_safety_failure_count integer not null default 0;

alter table public.mt5_accounts
  drop constraint if exists mt5_accounts_auto_safety_status_ck,
  add constraint mt5_accounts_auto_safety_status_ck
    check (auto_safety_status in ('unknown', 'healthy', 'warning', 'blocked')),
  drop constraint if exists mt5_accounts_auto_safety_failure_count_ck,
  add constraint mt5_accounts_auto_safety_failure_count_ck
    check (auto_safety_failure_count >= 0);

alter table public.mt5_accounts
  alter column ea_mode set default 'auto';
