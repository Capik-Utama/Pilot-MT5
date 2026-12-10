ALTER TABLE public.mt5_accounts
  ADD COLUMN IF NOT EXISTS token_ciphertext text;
