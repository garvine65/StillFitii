/**
 * StillFiti Backend Environment Configuration
 */

require('dotenv').config();

module.exports = {
  PORT: process.env.PORT || 3001,
  NODE_ENV: process.env.NODE_ENV || 'development',
  DOMAIN: process.env.DOMAIN || 'stillfiti.co.ke',
  ADMIN_EMAIL: process.env.ADMIN_EMAIL || 'admin@stillfiti.co.ke',

  // Supabase
  SUPABASE_URL: process.env.SUPABASE_URL,
  SUPABASE_ANON_KEY: process.env.SUPABASE_ANON_KEY,
  SUPABASE_SERVICE_ROLE_KEY: process.env.SUPABASE_SERVICE_ROLE_KEY,

  // AI Providers
  GROQ_API_KEY: process.env.GROQ_API_KEY || null,
  GOOGLE_API_KEY: process.env.GOOGLE_API_KEY || null,

  // Email Config
  SMTP_HOST: process.env.SMTP_HOST || 'smtp.zoho.com',
  SMTP_PORT: process.env.SMTP_PORT || 465,
  SMTP_USER: process.env.SMTP_USER,
  SMTP_PASS: process.env.SMTP_PASS,
};
