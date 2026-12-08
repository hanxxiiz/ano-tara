-- Remove the obsolete recurring-weekday preference and its legacy RPC.
-- Date-specific group availability remains in public.member_availability.
DROP FUNCTION IF EXISTS public.get_group_usual_free_days(uuid);
ALTER TABLE public.member_preferences DROP COLUMN IF EXISTS usual_free_days;
