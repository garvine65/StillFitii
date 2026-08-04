/**
 * Telemetry Routes — Recovery Session Events & Mood Logging
 *
 * - POST /api/telemetry/event        — log any recovery event (streak reset, mood, etc.)
 * - POST /api/telemetry/streak-reset — specific streak reset logger
 * - POST /api/telemetry/mood         — log mood check-in
 * - GET  /api/telemetry/history      — user's recent events (last 30)
 */

const express = require('express');
const router = express.Router();
const { supabaseAdmin } = require('../services/supabase.service');
const { authMiddleware } = require('../middleware/auth.middleware');

// ─── POST /api/telemetry/event ──────────────────────────────────────────────
// Body: { eventType, payload? }
router.post('/event', authMiddleware, async (req, res) => {
  try {
    const { eventType, payload } = req.body;

    if (!eventType) {
      return res.status(400).json({ error: 'eventType is required.' });
    }

    const { data: event, error } = await supabaseAdmin
      .from('telemetry_events')
      .insert({
        user_id: req.user.id,
        event_type: eventType,
        payload: payload || {},
      })
      .select('id, event_type, recorded_at')
      .single();

    if (error) {
      console.error('[Telemetry] Event insert error:', error.message);
      return res.status(500).json({ error: 'Failed to record event.' });
    }

    res.status(201).json({ success: true, event });
  } catch (err) {
    console.error('[Telemetry] Event error:', err);
    res.status(500).json({ error: 'Failed to record event.' });
  }
});

// ─── POST /api/telemetry/streak-reset ───────────────────────────────────────
// Body: { reason?, daysHeld?, cooloffSeconds? }
// Records a streak reset AND resets clean_date in profiles
router.post('/streak-reset', authMiddleware, async (req, res) => {
  try {
    const { reason, daysHeld, cooloffSeconds } = req.body;

    const resetDate = new Date().toISOString();

    // Log the telemetry event
    const { data: event, error: eventError } = await supabaseAdmin
      .from('telemetry_events')
      .insert({
        user_id: req.user.id,
        event_type: 'streak_reset',
        payload: {
          reason: reason || 'User unblocked a protected item',
          days_held: daysHeld || 0,
          cooloff_seconds: cooloffSeconds || 3600,
          reset_at: resetDate,
        },
      })
      .select('id')
      .single();

    if (eventError) {
      console.error('[Telemetry] Streak reset event error:', eventError.message);
      return res.status(500).json({ error: 'Failed to record streak reset.' });
    }

    // Reset clean_date in profiles
    await supabaseAdmin
      .from('profiles')
      .update({ clean_date: resetDate.split('T')[0], updated_at: resetDate })
      .eq('id', req.user.id);

    res.status(201).json({
      success: true,
      message: 'Streak reset recorded. Your recovery journey continues.',
      eventId: event.id,
      newCleanDate: resetDate.split('T')[0],
    });
  } catch (err) {
    console.error('[Telemetry] Streak reset error:', err);
    res.status(500).json({ error: 'Failed to record streak reset.' });
  }
});

// ─── POST /api/telemetry/mood ────────────────────────────────────────────────
// Body: { emoji, note? }
router.post('/mood', authMiddleware, async (req, res) => {
  try {
    const { emoji, note } = req.body;

    if (!emoji) {
      return res.status(400).json({ error: 'emoji is required.' });
    }

    const { data: mood, error } = await supabaseAdmin
      .from('telemetry_events')
      .insert({
        user_id: req.user.id,
        event_type: 'mood_checkin',
        payload: { emoji, note: note || '' },
      })
      .select('id, recorded_at')
      .single();

    if (error) {
      console.error('[Telemetry] Mood insert error:', error.message);
      return res.status(500).json({ error: 'Failed to record mood.' });
    }

    res.status(201).json({ success: true, mood });
  } catch (err) {
    console.error('[Telemetry] Mood error:', err);
    res.status(500).json({ error: 'Failed to record mood.' });
  }
});

// ─── GET /api/telemetry/history ──────────────────────────────────────────────
// Returns last 30 telemetry events for the user
router.get('/history', authMiddleware, async (req, res) => {
  try {
    const { data: events, error } = await supabaseAdmin
      .from('telemetry_events')
      .select('id, event_type, payload, recorded_at')
      .eq('user_id', req.user.id)
      .order('recorded_at', { ascending: false })
      .limit(30);

    if (error) {
      console.error('[Telemetry] History fetch error:', error.message);
      return res.status(500).json({ error: 'Failed to fetch telemetry history.' });
    }

    res.json({ success: true, count: events.length, events });
  } catch (err) {
    console.error('[Telemetry] History error:', err);
    res.status(500).json({ error: 'Failed to fetch telemetry history.' });
  }
});

module.exports = router;
