import { createClient } from 'npm:@supabase/supabase-js@2';
import { createMeetingRouteHandler } from './handler.mjs';

Deno.serve(createMeetingRouteHandler({ createClient, env: Deno.env }));
