import { createClient } from 'npm:@supabase/supabase-js@2';
import { createGenerationHandler } from './handler.mjs';

Deno.serve(createGenerationHandler({ createClient, env: Deno.env }));
