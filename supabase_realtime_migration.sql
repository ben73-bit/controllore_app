-- =============================================================================
-- MIGRAZIONE: Abilitazione Supabase Realtime su contracts e lessons
-- Permette l'allineamento in tempo reale tra app mobile e versione Web.
-- =============================================================================

-- REPLICA IDENTITY FULL garantisce che anche gli eventi UPDATE/DELETE
-- contengano i dati del record precedente (incluso user_id).
ALTER TABLE public.contracts REPLICA IDENTITY FULL;
ALTER TABLE public.lessons REPLICA IDENTITY FULL;

-- Assicura i permessi di lettura per il ruolo authenticated (richiesto da Realtime con RLS)
GRANT SELECT ON public.contracts TO authenticated;
GRANT SELECT ON public.lessons TO authenticated;

-- Aggiunge le tabelle alla pubblicazione supabase_realtime in modo idempotente
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'contracts'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.contracts;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'lessons'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.lessons;
  END IF;
END $$;
