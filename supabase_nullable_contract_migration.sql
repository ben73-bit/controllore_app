-- =============================================================================
-- MIGRAZIONE: Rende opzionale contract_id nella tabella public.lessons
-- Eseguire una sola volta nell'Editor SQL di Supabase
-- =============================================================================

-- 1. Rimuove il vincolo NOT NULL su lessons.contract_id
ALTER TABLE public.lessons
  ALTER COLUMN contract_id DROP NOT NULL;

-- 2. Aggiorna il trigger di ricalcolo billed_hours per ignorare contract_id NULL
CREATE OR REPLACE FUNCTION public.update_contract_billed_hours()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
    v_contract_id UUID;
BEGIN
    IF (TG_OP = 'INSERT' OR TG_OP = 'UPDATE') THEN
        v_contract_id := NEW.contract_id;
    ELSE
        v_contract_id := OLD.contract_id;
    END IF;

    IF v_contract_id IS NOT NULL THEN
        UPDATE public.contracts
        SET billed_hours = (
            SELECT COALESCE(SUM(
                (split_part(duration, ':', 1)::NUMERIC) +
                (split_part(duration, ':', 2)::NUMERIC / 60.0) +
                (COALESCE(nullif(split_part(duration, ':', 3), ''), '0')::NUMERIC / 3600.0)
            ), 0.0)
            FROM public.lessons
            WHERE contract_id = v_contract_id AND is_billed = true
        )
        WHERE id = v_contract_id;
    END IF;

    IF (TG_OP = 'UPDATE' AND OLD.contract_id IS NOT NULL AND OLD.contract_id IS DISTINCT FROM NEW.contract_id) THEN
        UPDATE public.contracts
        SET billed_hours = (
            SELECT COALESCE(SUM(
                (split_part(duration, ':', 1)::NUMERIC) +
                (split_part(duration, ':', 2)::NUMERIC / 60.0) +
                (COALESCE(nullif(split_part(duration, ':', 3), ''), '0')::NUMERIC / 3600.0)
            ), 0.0)
            FROM public.lessons
            WHERE contract_id = OLD.contract_id AND is_billed = true
        )
        WHERE id = OLD.contract_id;
    END IF;

    RETURN NULL;
END;
$$ LANGUAGE plpgsql;
