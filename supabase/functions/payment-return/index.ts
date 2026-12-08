import { createClient } from 'npm:@supabase/supabase-js@2';
import { createReturnHandler } from './handler.mjs';
Deno.serve(createReturnHandler({createClient,env:Deno.env}));
