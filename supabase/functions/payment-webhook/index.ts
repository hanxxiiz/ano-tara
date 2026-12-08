import { createClient } from 'npm:@supabase/supabase-js@2';
import { createPaymentWebhookHandler } from './handler.mjs';

Deno.serve(createPaymentWebhookHandler({ createClient, env: Deno.env }));
