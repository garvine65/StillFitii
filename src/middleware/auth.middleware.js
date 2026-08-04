/**
 * Supabase JWT Authentication Middleware
 * 
 * Validates the Bearer token from Supabase Auth.
 * Sets req.user = { id, email, ... } on success.
 */

const { supabase } = require('../services/supabase.service');

/**
 * Required auth — returns 401 if token is missing or invalid
 */
async function authMiddleware(req, res, next) {
  const authHeader = req.headers.authorization;
  if (!authHeader || !authHeader.startsWith('Bearer ')) {
    return res.status(401).json({ error: 'Authentication required. Missing Bearer token.' });
  }

  const token = authHeader.substring(7);

  try {
    const { data, error } = await supabase.auth.getUser(token);
    if (error || !data?.user) {
      return res.status(401).json({ error: 'Invalid or expired access token.' });
    }

    req.user = {
      id: data.user.id,
      email: data.user.email,
      metadata: data.user.user_metadata || {},
    };
    req.accessToken = token;
    next();
  } catch (err) {
    console.error('[Auth Middleware] Error verifying token:', err.message);
    return res.status(401).json({ error: 'Authentication failed.' });
  }
}

/**
 * Optional auth — sets req.user if token is valid, continues regardless
 */
async function optionalAuthMiddleware(req, res, next) {
  const authHeader = req.headers.authorization;
  if (authHeader && authHeader.startsWith('Bearer ')) {
    const token = authHeader.substring(7);
    try {
      const { data, error } = await supabase.auth.getUser(token);
      if (!error && data?.user) {
        req.user = {
          id: data.user.id,
          email: data.user.email,
          metadata: data.user.user_metadata || {},
        };
        req.accessToken = token;
      }
    } catch (_) {}
  }
  next();
}

module.exports = {
  authMiddleware,
  optionalAuthMiddleware,
};
