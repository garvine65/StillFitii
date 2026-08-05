/**
 * Auth Routes: Register, Login, Google OAuth, Refresh, PIN Management
 * 
 * Uses Supabase Auth for email/password and Google OAuth.
 * 4-digit PIN is stored as a bcrypt-hashed value in the profiles table
 * for app-level privacy (not security — JWT handles that).
 */

const express = require('express');
const router = express.Router();
const bcrypt = require('bcrypt');
const { supabase, supabaseAdmin } = require('../services/supabase.service');
const { authMiddleware } = require('../middleware/auth.middleware');

const PIN_SALT_ROUNDS = 10;

// ─── Helper: Hash PIN with bcrypt ─────────────────────────────────────────────
async function hashPin(pin) {
  return bcrypt.hash(pin.toString(), PIN_SALT_ROUNDS);
}

async function verifyPin(pin, hash) {
  return bcrypt.compare(pin.toString(), hash);
}

// ─── POST /api/auth/register ─────────────────────────────────────────────────
// Body: { email, password, username, cleanDate? }
router.post('/register', async (req, res) => {
  try {
    const { email, password, username, cleanDate } = req.body;

    if (!email || !password || !username) {
      return res.status(400).json({ error: 'Email, password, and username are required.' });
    }
    if (password.length < 6) {
      return res.status(400).json({ error: 'Password must be at least 6 characters.' });
    }

    // Register via Supabase Auth
    const { data, error } = await supabase.auth.signUp({
      email: email.trim().toLowerCase(),
      password,
      options: {
        data: {
          username: username.trim(),
          clean_date: cleanDate || new Date().toISOString().split('T')[0],
        },
      },
    });

    if (error) {
      console.error('[Auth] Registration error:', error.message);
      return res.status(400).json({ error: error.message });
    }

    res.status(201).json({
      success: true,
      message: 'Account created successfully.',
      user: {
        id: data.user?.id,
        email: data.user?.email,
        username: username.trim(),
      },
      session: data.session ? {
        accessToken: data.session.access_token,
        refreshToken: data.session.refresh_token,
        expiresIn: data.session.expires_in,
      } : null,
    });
  } catch (err) {
    console.error('[Auth] Unexpected registration error:', err);
    res.status(500).json({ error: 'Failed to create account.' });
  }
});

// ─── POST /api/auth/login ────────────────────────────────────────────────────
// Body: { email, password }
router.post('/login', async (req, res) => {
  try {
    const { email, password } = req.body;

    if (!email || !password) {
      return res.status(400).json({ error: 'Email and password are required.' });
    }

    const { data, error } = await supabase.auth.signInWithPassword({
      email: email.trim().toLowerCase(),
      password,
    });

    if (error) {
      return res.status(401).json({ error: 'Invalid email or password.' });
    }

    // Check if user has a PIN set
    let hasPin = false;
    if (supabaseAdmin) {
      const { data: profile } = await supabaseAdmin
        .from('profiles')
        .select('pin_hash')
        .eq('id', data.user.id)
        .single();
      hasPin = !!(profile?.pin_hash);
    }

    res.json({
      success: true,
      user: {
        id: data.user.id,
        email: data.user.email,
        username: data.user.user_metadata?.username,
        hasPin,
      },
      session: {
        accessToken: data.session.access_token,
        refreshToken: data.session.refresh_token,
        expiresIn: data.session.expires_in,
      },
    });
  } catch (err) {
    console.error('[Auth] Login error:', err);
    res.status(500).json({ error: 'Failed to authenticate.' });
  }
});

// ─── POST /api/auth/google ──────────────────────────────────────────────────
// Body: { idToken } — Google ID token from Flutter's google_sign_in
router.post('/google', async (req, res) => {
  try {
    const { idToken } = req.body;

    if (!idToken) {
      return res.status(400).json({ error: 'Google ID token is required.' });
    }

    const { data, error } = await supabase.auth.signInWithIdToken({
      provider: 'google',
      token: idToken,
    });

    if (error) {
      console.error('[Auth] Google sign-in error:', error.message);
      return res.status(401).json({ error: 'Google authentication failed.' });
    }

    // Check if user has a PIN set
    let hasPin = false;
    if (supabaseAdmin) {
      const { data: profile } = await supabaseAdmin
        .from('profiles')
        .select('pin_hash')
        .eq('id', data.user.id)
        .single();
      hasPin = !!(profile?.pin_hash);
    }

    res.json({
      success: true,
      user: {
        id: data.user.id,
        email: data.user.email,
        username: data.user.user_metadata?.full_name || data.user.user_metadata?.username,
        hasPin,
      },
      session: {
        accessToken: data.session.access_token,
        refreshToken: data.session.refresh_token,
        expiresIn: data.session.expires_in,
      },
    });
  } catch (err) {
    console.error('[Auth] Google sign-in error:', err);
    res.status(500).json({ error: 'Google authentication failed.' });
  }
});

// ─── POST /api/auth/refresh ─────────────────────────────────────────────────
// Body: { refreshToken }
router.post('/refresh', async (req, res) => {
  try {
    const { refreshToken } = req.body;

    if (!refreshToken) {
      return res.status(400).json({ error: 'Refresh token is required.' });
    }

    const { data, error } = await supabase.auth.refreshSession({
      refresh_token: refreshToken,
    });

    if (error) {
      return res.status(401).json({ error: 'Invalid or expired refresh token.' });
    }

    res.json({
      success: true,
      session: {
        accessToken: data.session.access_token,
        refreshToken: data.session.refresh_token,
        expiresIn: data.session.expires_in,
      },
    });
  } catch (err) {
    console.error('[Auth] Refresh error:', err);
    res.status(500).json({ error: 'Failed to refresh session.' });
  }
});

// ─── POST /api/auth/logout ──────────────────────────────────────────────────
router.post('/logout', authMiddleware, async (req, res) => {
  try {
    await supabase.auth.signOut();
    res.json({ success: true, message: 'Logged out successfully.' });
  } catch (err) {
    res.status(500).json({ error: 'Failed to log out.' });
  }
});

// ─── POST /api/auth/pin/set ─────────────────────────────────────────────────
// Body: { pin } — 4-digit string
// Sets the user's privacy PIN (required after first login)
router.post('/pin/set', authMiddleware, async (req, res) => {
  try {
    const { pin } = req.body;

    if (!pin || !/^\d{4}$/.test(pin)) {
      return res.status(400).json({ error: 'PIN must be exactly 4 digits.' });
    }

    const pinHash = await hashPin(pin);

    const { error } = await supabaseAdmin
      .from('profiles')
      .update({ pin_hash: pinHash, updated_at: new Date().toISOString() })
      .eq('id', req.user.id);

    if (error) {
      console.error('[Auth] PIN set error:', error.message);
      return res.status(500).json({ error: 'Failed to set PIN.' });
    }

    res.json({ success: true, message: 'Privacy PIN set successfully.' });
  } catch (err) {
    console.error('[Auth] PIN set error:', err);
    res.status(500).json({ error: 'Failed to set PIN.' });
  }
});

// ─── POST /api/auth/pin/verify ──────────────────────────────────────────────
// Body: { pin } — 4-digit string
// Verifies the user's privacy PIN on app launch
router.post('/pin/verify', authMiddleware, async (req, res) => {
  try {
    const { pin } = req.body;

    if (!pin || !/^\d{4}$/.test(pin)) {
      return res.status(400).json({ error: 'PIN must be exactly 4 digits.' });
    }

    const { data: profile, error } = await supabaseAdmin
      .from('profiles')
      .select('pin_hash')
      .eq('id', req.user.id)
      .single();

    if (error || !profile?.pin_hash) {
      return res.status(404).json({ error: 'No PIN set for this account.' });
    }

    const isValid = await verifyPin(pin, profile.pin_hash);

    if (!isValid) {
      return res.status(401).json({ error: 'Incorrect PIN.' });
    }

    res.json({ success: true, message: 'PIN verified.' });
  } catch (err) {
    console.error('[Auth] PIN verify error:', err);
    res.status(500).json({ error: 'Failed to verify PIN.' });
  }
});

module.exports = router;
