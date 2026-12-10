CREATE TABLE IF NOT EXISTS public.pilot_user_preferences (
  user_id uuid PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
  account_order jsonb NOT NULL DEFAULT '[]'::jsonb,
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT pilot_user_preferences_account_order_array_ck
    CHECK (jsonb_typeof(account_order) = 'array')
);

ALTER TABLE public.pilot_user_preferences ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pilot_user_preferences FORCE ROW LEVEL SECURITY;
REVOKE ALL ON public.pilot_user_preferences FROM anon, authenticated;
GRANT ALL ON public.pilot_user_preferences TO service_role;
