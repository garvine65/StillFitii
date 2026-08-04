/**
 * User Profile Routes
 */

const express = require('express');
const router = express.Router();
const { supabaseAdmin } = require('../services/supabase.service');
const { authMiddleware } = require('../middleware/auth.middleware');

// ─── GET /api/user/profile ──────────────────────────────────────────────────
router.get('/profile', authMiddleware, async (req, res) => {
  try {
    const { data: profile, error } = await supabaseAdmin
      .from('profiles')
      .select('id, username, clean_date, addiction_type, created_at, updated_at, pin_hash')
      .eq('id', req.user.id)
      .single();

    if (error || !profile) {
      return res.status(404).json({ error: 'Profile not found.' });
    }

    res.json({
      success: true,
      profile: {
        id: profile.id,
        email: req.user.email,
        username: profile.username,
        cleanDate: profile.clean_date,
        addictionType: profile.addiction_type,
        hasPin: !!(profile.pin_hash),
        createdAt: profile.created_at,
        updatedAt: profile.updated_at,
      },
    });
  } catch (err) {
    console.error('[User] Profile fetch error:', err);
    res.status(500).json({ error: 'Failed to fetch profile.' });
  }
});

// ─── PATCH /api/user/profile ────────────────────────────────────────────────
// Body: { username?, cleanDate?, addictionType? }
router.patch('/profile', authMiddleware, async (req, res) => {
  try {
    const { username, cleanDate, addictionType } = req.body;

    const updates = { updated_at: new Date().toISOString() };
    if (username !== undefined) updates.username = username.trim();
    if (cleanDate !== undefined) updates.clean_date = cleanDate;
    if (addictionType !== undefined) updates.addiction_type = addictionType;

    const { data: profile, error } = await supabaseAdmin
      .from('profiles')
      .update(updates)
      .eq('id', req.user.id)
      .select('id, username, clean_date, addiction_type, updated_at')
      .single();

    if (error) {
      console.error('[User] Profile update error:', error.message);
      return res.status(500).json({ error: 'Failed to update profile.' });
    }

    res.json({
      success: true,
      profile: {
        id: profile.id,
        email: req.user.email,
        username: profile.username,
        cleanDate: profile.clean_date,
        addictionType: profile.addiction_type,
        updatedAt: profile.updated_at,
      },
    });
  } catch (err) {
    console.error('[User] Profile update error:', err);
    res.status(500).json({ error: 'Failed to update profile.' });
  }
});

module.exports = router;
