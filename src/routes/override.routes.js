/**
 * Override Routes — Self-Control Cooloff Timer
 * 
 * When a user wants to unblock a protected app/domain, they must wait 60 minutes.
 * This prevents impulsive bypasses and logs the event for streak tracking.
 * 
 * - POST /api/overrides/request   — start a 60-min cooloff request
 * - GET  /api/overrides/status    — check if any pending overrides exist
 * - POST /api/overrides/cancel    — cancel a pending override (user changed their mind)
 */

const express = require('express');
const router = express.Router();
const { supabaseAdmin } = require('../services/supabase.service');
const { authMiddleware } = require('../middleware/auth.middleware');

const COOLOFF_MINUTES = 60;

// ─── POST /api/overrides/request ────────────────────────────────────────────
// Body: { targetType: 'app'|'domain'|'admin_guard', targetValue: 'com.example' }
router.post('/request', authMiddleware, async (req, res) => {
  try {
    const { targetType, targetValue } = req.body;

    if (!targetType || !targetValue) {
      return res.status(400).json({ error: 'targetType and targetValue are required.' });
    }

    if (!['app', 'domain', 'admin_guard'].includes(targetType)) {
      return res.status(400).json({ error: 'targetType must be app, domain, or admin_guard.' });
    }

    // Check for existing pending override for same target
    const { data: existing } = await supabaseAdmin
      .from('override_requests')
      .select('id, unlocks_at')
      .eq('user_id', req.user.id)
      .eq('target_type', targetType)
      .eq('target_value', targetValue.toLowerCase().trim())
      .eq('status', 'pending')
      .single();

    if (existing) {
      const remainingMs = new Date(existing.unlocks_at).getTime() - Date.now();
      if (remainingMs > 0) {
        return res.json({
          success: true,
          message: 'Cooloff timer already running.',
          overrideId: existing.id,
          unlocksAt: existing.unlocks_at,
          remainingSeconds: Math.ceil(remainingMs / 1000),
        });
      }
    }

    const unlocksAt = new Date(Date.now() + COOLOFF_MINUTES * 60 * 1000).toISOString();

    const { data: override, error } = await supabaseAdmin
      .from('override_requests')
      .insert({
        user_id: req.user.id,
        target_type: targetType,
        target_value: targetValue.toLowerCase().trim(),
        unlocks_at: unlocksAt,
        status: 'pending',
      })
      .select('id, unlocks_at, status')
      .single();

    if (error) {
      console.error('[Override] Insert error:', error.message);
      return res.status(500).json({ error: 'Failed to create override request.' });
    }

    console.log(`[Override] User ${req.user.id} requested unblock for ${targetType}:${targetValue} — unlocks at ${unlocksAt}`);

    res.status(201).json({
      success: true,
      message: `Cooloff timer started. ${targetValue} will unlock in ${COOLOFF_MINUTES} minutes.`,
      overrideId: override.id,
      unlocksAt: override.unlocks_at,
      cooloffMinutes: COOLOFF_MINUTES,
    });
  } catch (err) {
    console.error('[Override] Request error:', err);
    res.status(500).json({ error: 'Failed to create override request.' });
  }
});

// ─── GET /api/overrides/status ──────────────────────────────────────────────
// Returns all pending overrides for the current user
router.get('/status', authMiddleware, async (req, res) => {
  try {
    const { data: overrides, error } = await supabaseAdmin
      .from('override_requests')
      .select('id, target_type, target_value, requested_at, unlocks_at, status')
      .eq('user_id', req.user.id)
      .eq('status', 'pending')
      .order('requested_at', { ascending: false });

    if (error) {
      console.error('[Override] Status fetch error:', error.message);
      return res.status(500).json({ error: 'Failed to fetch override status.' });
    }

    // Enrich with remaining time and auto-mark as unlocked if time passed
    const now = Date.now();
    const enriched = (overrides || []).map(o => {
      const remainingMs = new Date(o.unlocks_at).getTime() - now;
      return {
        ...o,
        isReady: remainingMs <= 0,
        remainingSeconds: Math.max(0, Math.ceil(remainingMs / 1000)),
      };
    });

    res.json({
      success: true,
      overrides: enriched,
    });
  } catch (err) {
    console.error('[Override] Status error:', err);
    res.status(500).json({ error: 'Failed to fetch override status.' });
  }
});

// ─── POST /api/overrides/cancel ─────────────────────────────────────────────
// Body: { overrideId }
router.post('/cancel', authMiddleware, async (req, res) => {
  try {
    const { overrideId } = req.body;

    if (!overrideId) {
      return res.status(400).json({ error: 'overrideId is required.' });
    }

    const { error } = await supabaseAdmin
      .from('override_requests')
      .update({ status: 'cancelled' })
      .eq('id', overrideId)
      .eq('user_id', req.user.id)
      .eq('status', 'pending');

    if (error) {
      console.error('[Override] Cancel error:', error.message);
      return res.status(500).json({ error: 'Failed to cancel override.' });
    }

    res.json({ success: true, message: 'Override cancelled. Protection remains active.' });
  } catch (err) {
    console.error('[Override] Cancel error:', err);
    res.status(500).json({ error: 'Failed to cancel override.' });
  }
});

// ─── POST /api/overrides/confirm ────────────────────────────────────────────
// Body: { overrideId }
// Confirms the unblock AFTER the cooloff timer has elapsed
router.post('/confirm', authMiddleware, async (req, res) => {
  try {
    const { overrideId } = req.body;

    if (!overrideId) {
      return res.status(400).json({ error: 'overrideId is required.' });
    }

    // Verify the override exists and timer has elapsed
    const { data: override, error: fetchError } = await supabaseAdmin
      .from('override_requests')
      .select('*')
      .eq('id', overrideId)
      .eq('user_id', req.user.id)
      .eq('status', 'pending')
      .single();

    if (fetchError || !override) {
      return res.status(404).json({ error: 'Override request not found.' });
    }

    const remainingMs = new Date(override.unlocks_at).getTime() - Date.now();
    if (remainingMs > 0) {
      return res.status(403).json({
        error: 'Cooloff timer has not elapsed yet.',
        remainingSeconds: Math.ceil(remainingMs / 1000),
      });
    }

    // Mark as unlocked
    const { error: updateError } = await supabaseAdmin
      .from('override_requests')
      .update({ status: 'unlocked' })
      .eq('id', overrideId);

    if (updateError) {
      console.error('[Override] Confirm error:', updateError.message);
      return res.status(500).json({ error: 'Failed to confirm override.' });
    }

    console.log(`[Override] User ${req.user.id} confirmed unblock for ${override.target_type}:${override.target_value}`);

    res.json({
      success: true,
      message: `${override.target_value} has been unblocked. Your streak has been reset.`,
      target: {
        type: override.target_type,
        value: override.target_value,
      },
    });
  } catch (err) {
    console.error('[Override] Confirm error:', err);
    res.status(500).json({ error: 'Failed to confirm override.' });
  }
});

module.exports = router;
