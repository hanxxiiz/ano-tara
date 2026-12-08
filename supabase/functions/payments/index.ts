import { createClient } from 'npm:@supabase/supabase-js@2';
import { createPaymentsHandler } from './handler.mjs';
Deno.serve(createPaymentsHandler({ createClient, env: Deno.env }));
