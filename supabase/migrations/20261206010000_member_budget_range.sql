-- Add range storage while retaining the single-value contract for older apps.
BEGIN;

SET LOCAL lock_timeout = '5s';

SET LOCAL statement_timeout = '120s';

ALTER TABLE public.member_preferences
  ADD COLUMN budget_min numeric(12,2),
  ADD COLUMN budget_max numeric(12,2);

UPDATE public.member_preferences
SET budget_min = budget_preference, budget_max = budget_preference;

ALTER TABLE public.member_preferences
  ADD CONSTRAINT member_preferences_budget_range_check CHECK (
    (budget_min IS NULL AND budget_max IS NULL)
    OR (budget_min IS NOT NULL AND budget_max IS NOT NULL
        AND budget_min >= 0 AND budget_min <= budget_max
        AND budget_min <> 'NaN'::numeric AND budget_max <> 'NaN'::numeric)
  ),
  ADD CONSTRAINT member_preferences_budget_compatibility_check CHECK (
    budget_preference IS NOT DISTINCT FROM budget_max
  );

CREATE FUNCTION public.anotara_sync_member_budget_range()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $fn$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.budget_min IS NULL AND NEW.budget_max IS NULL THEN
      NEW.budget_min := NEW.budget_preference;
      NEW.budget_max := NEW.budget_preference;
    ELSE
      NEW.budget_preference := NEW.budget_max;
    END IF;
  ELSIF NEW.budget_min IS DISTINCT FROM OLD.budget_min
     OR NEW.budget_max IS DISTINCT FROM OLD.budget_max THEN
    -- Explicit range edits (including clearing both bounds) are authoritative.
    NEW.budget_preference := NEW.budget_max;
  ELSIF NEW.budget_preference IS DISTINCT FROM OLD.budget_preference THEN
    -- An older app can still save a single value as an equal-bound range.
    NEW.budget_min := NEW.budget_preference;
    NEW.budget_max := NEW.budget_preference;
  END IF;
  RETURN NEW;
END;
$fn$;

REVOKE ALL ON FUNCTION public.anotara_sync_member_budget_range() FROM PUBLIC;

CREATE TRIGGER anotara_sync_member_budget_range
BEFORE INSERT OR UPDATE ON public.member_preferences
FOR EACH ROW EXECUTE FUNCTION public.anotara_sync_member_budget_range();

COMMENT ON COLUMN public.member_preferences.budget_min IS
  'Preferred minimum whole-trip budget per person in PHP. Both bounds are null when unknown.';

COMMENT ON COLUMN public.member_preferences.budget_max IS
  'Preferred maximum whole-trip budget per person in PHP; must be at least budget_min.';

COMMENT ON COLUMN public.member_preferences.budget_preference IS
  'Legacy compatibility value synchronized to budget_max. New integrations should use budget_min and budget_max.';

COMMIT;
