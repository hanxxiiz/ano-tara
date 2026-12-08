-- Remove the obsolete recurring-weekday preference and its legacy RPC.
-- Date-specific group availability remains in public.member_availability.
DROP FUNCTION IF EXISTS public.get_group_usual_free_days(uuid);
ALTER TABLE public.member_preferences DROP COLUMN IF EXISTS usual_free_days;

-- Both branches previously used version 20261208170000. Reapply the group
-- policy so databases that recorded either version receive both changes.
DROP POLICY IF EXISTS preferences_select_group_members
ON public.member_preferences;

CREATE POLICY preferences_select_group_members
ON public.member_preferences FOR SELECT TO authenticated
USING (
  EXISTS (
    SELECT 1 FROM public.group_members AS member
    WHERE member.user_id = member_preferences.user_id
      AND member.status = 'active'
      AND public.is_group_member(member.group_id)
  )
);
