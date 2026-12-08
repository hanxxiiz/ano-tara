-- Group members can view preferences of other active members of their groups.
-- Existing self-read and write policies remain in place.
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
