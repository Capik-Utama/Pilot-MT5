-- Remove the retired legacy panel from live data.
BEGIN;

UPDATE public.mt5_accounts
SET ea_panel = 'trend-by-capik'
WHERE ea_panel = 'grid-by-capik';

ALTER TABLE public.mt5_accounts
  ALTER COLUMN ea_panel SET DEFAULT 'trend-by-capik';

COMMIT;
