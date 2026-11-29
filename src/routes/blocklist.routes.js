/**
 * Blocklist Routes — Centralized App & Domain Blocklists
 * 
 * Delta sync: pass ?since=<ISO timestamp> to only get entries updated after that time.
 * This minimizes bandwidth — the mobile client caches the full list locally.
 * 
 * - GET  /api/blocklists/apps?since=     — admin-managed app blocklist
 * - GET  /api/blocklists/domains?since=  — admin-managed domain blocklist
 * - POST /api/blocklists/sync            — user pushes their personal blocklist changes
 * - GET  /api/blocklists/user            — user fetches their personal custom blocks
 */

const express = require('express');
const router = express.Router();
const { supabaseAdmin } = require('../services/supabase.service');
const { authMiddleware, optionalAuthMiddleware } = require('../middleware/auth.middleware');

// ─── GET /api/blocklists/apps ───────────────────────────────────────────────
// Query: ?since=2025-01-01T00:00:00Z (optional delta sync)
router.get('/apps', optionalAuthMiddleware, async (req, res) => {
  try {
    const { since } = req.query;

    let query = supabaseAdmin
      .from('blocked_apps')
      .select('id, package_name, display_name, category, is_active, updated_at')
      .eq('is_active', true);

    if (since) {
      query = query.gt('updated_at', since);
    }

    const { data, error } = await query.order('display_name', { ascending: true });

    if (error) {
      console.error('[Blocklist] Apps fetch error:', error.message);
      return res.status(500).json({ error: 'Failed to retrieve app blocklist.' });
    }

    res.json({
      success: true,
      count: data.length,
      syncTimestamp: new Date().toISOString(),
      apps: data,
    });
  } catch (err) {
    console.error('[Blocklist] Apps error:', err);
    res.status(500).json({ error: 'Failed to retrieve app blocklist.' });
  }
});

// ─── GET /api/blocklists/domains ────────────────────────────────────────────
// Query: ?since=2025-01-01T00:00:00Z (optional delta sync)
router.get('/domains', optionalAuthMiddleware, async (req, res) => {
  try {
    const { since } = req.query;

    let query = supabaseAdmin
      .from('blocked_domains')
      .select('id, domain, category, is_active, updated_at')
      .eq('is_active', true);

    if (since) {
      query = query.gt('updated_at', since);
    }

    const { data, error } = await query.order('domain', { ascending: true });

    if (error) {
      console.error('[Blocklist] Domains fetch error:', error.message);
      return res.status(500).json({ error: 'Failed to retrieve domain blocklist.' });
    }

    res.json({
      success: true,
      count: data.length,
      syncTimestamp: new Date().toISOString(),
      domains: data,
    });
  } catch (err) {
    console.error('[Blocklist] Domains error:', err);
    res.status(500).json({ error: 'Failed to retrieve domain blocklist.' });
  }
});

// ─── POST /api/blocklists/sync ──────────────────────────────────────────────
// Body: { items: [{ type: 'app'|'domain', value: 'com.example.app' }] }
// Mobile pushes user-specific custom blocks to the server
router.post('/sync', authMiddleware, async (req, res) => {
  try {
    const { items } = req.body;

    if (!items || !Array.isArray(items)) {
      return res.status(400).json({ error: 'items array is required.' });
    }

    const rows = items
      .filter(item => item.type && item.value)
      .map(item => ({
        user_id: req.user.id,
        type: item.type,
        value: item.value.toLowerCase().trim(),
      }));

    if (rows.length === 0) {
      return res.json({ success: true, synced: 0 });
    }

    // Upsert — if (user_id, type, value) already exists, skip
    const { error } = await supabaseAdmin
      .from('user_blocklist')
      .upsert(rows, { onConflict: 'user_id,type,value', ignoreDuplicates: true });

    if (error) {
      console.error('[Blocklist] Sync error:', error.message);
      return res.status(500).json({ error: 'Failed to sync blocklist.' });
    }

    res.json({ success: true, synced: rows.length });
  } catch (err) {
    console.error('[Blocklist] Sync error:', err);
    res.status(500).json({ error: 'Failed to sync blocklist.' });
  }
});

// ─── GET /api/blocklists/user ───────────────────────────────────────────────
// Fetch the user's personal custom blocks
router.get('/user', authMiddleware, async (req, res) => {
  try {
    const { data, error } = await supabaseAdmin
      .from('user_blocklist')
      .select('id, type, value, blocked_at')
      .eq('user_id', req.user.id)
      .order('blocked_at', { ascending: false });

    if (error) {
      console.error('[Blocklist] User fetch error:', error.message);
      return res.status(500).json({ error: 'Failed to fetch user blocklist.' });
    }

    res.json({
      success: true,
      count: data.length,
      items: data,
    });
  } catch (err) {
    console.error('[Blocklist] User fetch error:', err);
    res.status(500).json({ error: 'Failed to fetch user blocklist.' });
  }
});

// ─── DELETE /api/blocklists/user/:id ────────────────────────────────────────
// Remove a specific user custom block
router.delete('/user/:id', authMiddleware, async (req, res) => {
  try {
    const { id } = req.params;

    const { error } = await supabaseAdmin
      .from('user_blocklist')
      .delete()
      .eq('id', id)
      .eq('user_id', req.user.id);

    if (error) {
      console.error('[Blocklist] Delete error:', error.message);
      return res.status(500).json({ error: 'Failed to remove block.' });
    }

    res.json({ success: true, message: 'Block removed.' });
  } catch (err) {
    console.error('[Blocklist] Delete error:', err);
    res.status(500).json({ error: 'Failed to remove block.' });
  }
});

module.exports = router;
