/**
 * Supabase Client Service
 * 
 * Provides two clients:
 *   - supabase: Uses anon key (respects RLS, for user-context operations)
 *   - supabaseAdmin: Uses service_role key (bypasses RLS, for admin operations)
 */

const { createClient } = require('@supabase/supabase-js');
const config = require('../config/env');

if (!config.SUPABASE_URL || !config.SUPABASE_ANON_KEY) {
  console.error('[Supabase] ❌ SUPABASE_URL and SUPABASE_ANON_KEY are required in .env');
  process.exit(1);
}

// Public client — respects Row Level Security
const supabase = createClient(config.SUPABASE_URL, config.SUPABASE_ANON_KEY);

// Admin client — bypasses RLS (use only for server-side admin operations)
const supabaseAdmin = config.SUPABASE_SERVICE_ROLE_KEY
  ? createClient(config.SUPABASE_URL, config.SUPABASE_SERVICE_ROLE_KEY, {
      auth: { autoRefreshToken: false, persistSession: false },
    })
  : null;

module.exports = { supabase, supabaseAdmin };
